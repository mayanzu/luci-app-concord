#!/bin/sh
# Standardized local benchmark: mihomo (Nikki) vs Concord on OpenWrt / iStoreOS
# Does NOT stop or alter running Nikki / Concord production services.

set -eu

CONCORD_BIN="${CONCORD_BIN:-/usr/local/bin/concord}"
MIHOMO_BIN="${MIHOMO_BIN:-}"
DIRECT_MB="${DIRECT_MB:-150}"
SS_MB="${SS_MB:-100}"
CONN_COUNT="${CONN_COUNT:-80}"

ORIGIN_PORT=18080
SS_PORT=18388
CLIENT_PORT=17895
WORK_DIR="/tmp/concord_bench.$$"

if [ -z "$MIHOMO_BIN" ]; then
	for p in /usr/bin/mihomo /usr/libexec/nikki/mihomo /etc/nikki/mihomo /usr/bin/clash; do
		if [ -x "$p" ]; then
			MIHOMO_BIN="$p"
			break
		fi
	done
fi

if [ ! -x "$CONCORD_BIN" ]; then
	echo "ERROR: Concord binary not found at $CONCORD_BIN" >&2
	exit 1
fi
if [ -z "$MIHOMO_BIN" ] || [ ! -x "$MIHOMO_BIN" ]; then
	echo "ERROR: mihomo binary not found (set MIHOMO_BIN=...)" >&2
	exit 1
fi

PIDS=""
cleanup() {
	for pid in $PIDS; do
		kill "$pid" 2>/dev/null || true
	done
	sleep 1
	for pid in $PIDS; do
		kill -9 "$pid" 2>/dev/null || true
	done
	rm -rf "$WORK_DIR"
}
trap cleanup EXIT INT TERM

mkdir -p "$WORK_DIR/www" "$WORK_DIR/ss_srv" "$WORK_DIR/mihomo" "$WORK_DIR/concord"

echo "============================================================"
echo "  Concord vs mihomo Local Benchmark (OpenWrt / iStoreOS)"
echo "============================================================"
echo "System : $(uname -m) | Kernel $(uname -r)"
echo "CPU    : $(grep -m1 'model name\|Hardware' /proc/cpuinfo 2>/dev/null | cut -d: -f2- | sed 's/^[[:space:]]*//' || echo 'ARM64') ($(nproc 2>/dev/null || grep -c ^processor /proc/cpuinfo) cores)"
echo "Memory : $(awk '/MemTotal/ {printf "%.0f MiB", $2/1024}' /proc/meminfo)"
echo "mihomo : $MIHOMO_BIN ($("$MIHOMO_BIN" -v 2>&1 | head -n1))"
echo "concord: $CONCORD_BIN ($("$CONCORD_BIN" --version 2>&1 | head -n1))"
echo "------------------------------------------------------------"

# 1. Prepare in-memory test payloads in /tmp (tmpfs)
echo "Preparing test payloads (${DIRECT_MB} MiB direct, ${SS_MB} MiB SS-AES-128-GCM)..."
dd if=/dev/zero of="$WORK_DIR/www/direct.bin" bs=1M count="$DIRECT_MB" 2>/dev/null
dd if=/dev/zero of="$WORK_DIR/www/ss.bin" bs=1M count="$SS_MB" 2>/dev/null
printf 'ok\n' > "$WORK_DIR/www/ping.txt"

# 2. Start lightweight local HTTP origin via uhttpd
uhttpd -f -p "127.0.0.1:${ORIGIN_PORT}" -h "$WORK_DIR/www" >/dev/null 2>&1 &
ORIGIN_PID=$!
PIDS="$PIDS $ORIGIN_PID"

# 3. Start fixed local mihomo Shadowsocks AES-128-GCM server
cat <<EOF > "$WORK_DIR/ss_srv/config.yaml"
log-level: silent
listeners:
  - name: bench-ss
    type: shadowsocks
    listen: 127.0.0.1
    port: $SS_PORT
    cipher: aes-128-gcm
    password: bench-password-12345
    udp: true
rules:
  - MATCH,DIRECT
EOF

"$MIHOMO_BIN" -d "$WORK_DIR/ss_srv" -f "$WORK_DIR/ss_srv/config.yaml" >/dev/null 2>&1 &
SS_PID=$!
PIDS="$PIDS $SS_PID"
sleep 1

# Verify origin works
if ! curl -fsS "http://127.0.0.1:${ORIGIN_PORT}/ping.txt" >/dev/null 2>&1; then
	echo "ERROR: Local origin uhttpd failed to start on port $ORIGIN_PORT" >&2
	exit 1
fi

CLK_TCK="$(getconf CLK_TCK 2>/dev/null || echo 100)"

read_cpu_ticks() {
	awk '{print $14 + $15}' "/proc/$1/stat" 2>/dev/null || echo 0
}

read_mem_kb() {
	local pid="$1"
	local rss hwm
	rss="$(awk '/VmRSS:/ {print $2}' "/proc/$pid/status" 2>/dev/null || echo 0)"
	hwm="$(awk '/VmHWM:/ {print $2}' "/proc/$pid/status" 2>/dev/null || echo 0)"
	echo "${rss:-0} ${hwm:-0}"
}

now_ms() {
	# OpenWrt busybox/coreutils: use /proc/uptime for sub-second precision (10ms)
	awk '{printf "%.0f\n", $1 * 1000}' /proc/uptime
}

make_client_cfg() {
	local path="$1"
	cat <<EOF > "$path"
log-level: silent
mixed-port: $CLIENT_PORT
allow-lan: false
mode: rule
proxies:
  - name: local-ss
    type: ss
    server: 127.0.0.1
    port: $SS_PORT
    cipher: aes-128-gcm
    password: bench-password-12345
    udp: true
rules:
  - DOMAIN,direct.bench,DIRECT
  - DOMAIN,ss.bench,local-ss
  - MATCH,DIRECT
EOF
}

bench_core() {
	local label="$1"
	local kind="$2"
	local dir="$WORK_DIR/$label"
	local cfg="$dir/config.yaml"
	make_client_cfg "$cfg"

	local pid=""
	if [ "$kind" = "mihomo" ]; then
		"$MIHOMO_BIN" -d "$dir" -f "$cfg" >/dev/null 2>&1 &
		pid=$!
	else
		"$CONCORD_BIN" run -d "$dir" -c "$cfg" >/dev/null 2>&1 &
		pid=$!
	fi
	PIDS="$PIDS $pid"

	# Wait for proxy port ready
	local tries=0
	while [ "$tries" -lt 40 ]; do
		if curl -fsS -x "http://127.0.0.1:${CLIENT_PORT}" --resolve "direct.bench:${ORIGIN_PORT}:127.0.0.1" "http://direct.bench:${ORIGIN_PORT}/ping.txt" >/dev/null 2>&1; then
			break
		fi
		# Fallback: proxy resolves direct.bench? Wait—when using HTTP proxy, client sends Host direct.bench;
		# add hosts mapping so both cores resolve direct.bench & ss.bench to 127.0.0.1 without external DNS!
		tries=$((tries + 1))
		sleep 0.2
	done

	if ! kill -0 "$pid" 2>/dev/null; then
		echo "ERROR: $label failed to start!" >&2
		return 1
	fi

	# Warmup
	curl -fsS -x "http://127.0.0.1:${CLIENT_PORT}" "http://direct.bench:${ORIGIN_PORT}/ping.txt" >/dev/null 2>&1 || true

	local idle_mem
	idle_mem="$(read_mem_kb "$pid")"

	# Test A: Direct throughput
	local t0 t1 c0 c1 dt_ms dc_ticks mbps cpu_s_per_gb
	t0="$(now_ms)"
	c0="$(read_cpu_ticks "$pid")"
	curl -fsS -x "http://127.0.0.1:${CLIENT_PORT}" "http://direct.bench:${ORIGIN_PORT}/direct.bin" -o /dev/null
	c1="$(read_cpu_ticks "$pid")"
	t1="$(now_ms)"
	dt_ms=$((t1 - t0))
	[ "$dt_ms" -le 0 ] && dt_ms=1
	dc_ticks=$((c1 - c0))
	local direct_mbps direct_cpu_gb
	direct_mbps="$(awk -v mb="$DIRECT_MB" -v ms="$dt_ms" 'BEGIN {printf "%.1f", (mb * 8.0 * 1000.0) / ms}')"
	direct_cpu_gb="$(awk -v tk="$dc_ticks" -v hz="$CLK_TCK" -v mb="$DIRECT_MB" 'BEGIN {printf "%.2f", (tk / hz) / (mb / 1024.0)}')"

	# Test B: Shadowsocks AES-128-GCM throughput
	t0="$(now_ms)"
	c0="$(read_cpu_ticks "$pid")"
	curl -fsS -x "http://127.0.0.1:${CLIENT_PORT}" "http://ss.bench:${ORIGIN_PORT}/ss.bin" -o /dev/null
	c1="$(read_cpu_ticks "$pid")"
	t1="$(now_ms)"
	dt_ms=$((t1 - t0))
	[ "$dt_ms" -le 0 ] && dt_ms=1
	dc_ticks=$((c1 - c0))
	local ss_mbps ss_cpu_gb
	ss_mbps="$(awk -v mb="$SS_MB" -v ms="$dt_ms" 'BEGIN {printf "%.1f", (mb * 8.0 * 1000.0) / ms}')"
	ss_cpu_gb="$(awk -v tk="$dc_ticks" -v hz="$CLK_TCK" -v mb="$SS_MB" 'BEGIN {printf "%.2f", (tk / hz) / (mb / 1024.0)}')"

	# Test C: Short connections over SS-AES-128-GCM
	t0="$(now_ms)"
	c0="$(read_cpu_ticks "$pid")"
	local i=0
	while [ "$i" -lt "$CONN_COUNT" ]; do
		curl -fsS -x "http://127.0.0.1:${CLIENT_PORT}" "http://ss.bench:${ORIGIN_PORT}/ping.txt" -o /dev/null
		i=$((i + 1))
	done
	c1="$(read_cpu_ticks "$pid")"
	t1="$(now_ms)"
	dt_ms=$((t1 - t0))
	[ "$dt_ms" -le 0 ] && dt_ms=1
	dc_ticks=$((c1 - c0))
	local avg_ms conn_cpu_s
	avg_ms="$(awk -v ms="$dt_ms" -v n="$CONN_COUNT" 'BEGIN {printf "%.2f", ms / n}')"
	conn_cpu_s="$(awk -v tk="$dc_ticks" -v hz="$CLK_TCK" 'BEGIN {printf "%.2f", tk / hz}')"

	local peak_mem rss_mb hwm_mb idle_mb
	peak_mem="$(read_mem_kb "$pid")"
	idle_mb="$(echo "$idle_mem" | awk '{printf "%.1f", $1/1024}')"
	rss_mb="$(echo "$peak_mem" | awk '{printf "%.1f", $1/1024}')"
	hwm_mb="$(echo "$peak_mem" | awk '{printf "%.1f", $2/1024}')"

	kill "$pid" 2>/dev/null || true
	wait "$pid" 2>/dev/null || true
	sleep 1

	printf '%-9s | %8s Mbps (%5s s/GB) | %8s Mbps (%5s s/GB) | %6s ms (%4ss) | %5s / %5s MiB\n' \
		"$label" "$direct_mbps" "$direct_cpu_gb" "$ss_mbps" "$ss_cpu_gb" "$avg_ms" "$conn_cpu_s" "$idle_mb" "$hwm_mb"
}

# Add hosts mapping in client config helper (override make_client_cfg)
make_client_cfg() {
	local path="$1"
	cat <<EOF > "$path"
log-level: silent
mixed-port: $CLIENT_PORT
allow-lan: false
mode: rule
hosts:
  direct.bench: 127.0.0.1
  ss.bench: 127.0.0.1
proxies:
  - name: local-ss
    type: ss
    server: 127.0.0.1
    port: $SS_PORT
    cipher: aes-128-gcm
    password: bench-password-12345
    udp: true
rules:
  - DOMAIN,direct.bench,DIRECT
  - DOMAIN,ss.bench,local-ss
  - MATCH,DIRECT
EOF
}

echo ""
printf '%-9s | %-25s | %-25s | %-18s | %-17s\n' \
	"Core" "Direct (Mbps / CPU)" "SS-AES128 (Mbps / CPU)" "SS ${CONN_COUNT}xReq (avg/CPU)" "Mem Idle / Peak"
echo "----------|---------------------------|---------------------------|--------------------|------------------"
bench_core "mihomo" "mihomo"
bench_core "concord" "concord"
echo "============================================================"
echo "Notes: Higher Mbps is better; lower CPU s/GB, ms, and MiB are better."
