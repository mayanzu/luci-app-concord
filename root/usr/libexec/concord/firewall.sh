#!/bin/sh
# Concord transparent proxy firewall & policy routing helper for OpenWrt 24.10 (nftables / fw4)

. /lib/functions.sh

TABLE_NAME="concord_tproxy"
FW4_TUN_FILE="/etc/nftables.d/0-concord-auto-redirect.nft"

load_uci() {
	config_load concord
	config_get_bool TRANSPARENT proxy transparent_proxy 1
	config_get PROXY_MODE proxy proxy_mode "tun"
	config_get TCP_MODE proxy tcp_transparent_proxy_mode "redirect"
	config_get UDP_MODE proxy udp_transparent_proxy_mode "tproxy"
	config_get_bool IPV4_PROXY proxy ipv4_proxy 1
	config_get_bool IPV6_PROXY proxy ipv6_proxy 1
	config_get_bool ROUTER_PROXY proxy router_proxy 1
	config_get_bool LAN_PROXY proxy lan_proxy 1
	config_get_bool BYPASS_CN proxy bypass_china_mainland_ip 0
	config_get ACL_MODE proxy access_control_mode "all"
	config_get ROUTING_MARK proxy routing_mark "0x0162"
	config_get TPROXY_FWMARK proxy tproxy_fwmark "0x0163"
	config_get TPROXY_TABLE proxy tproxy_table "162"
	config_get DNS_HIJACK_MODE proxy dns_hijack_mode "auto"
	config_get DNS_HIJACK_PORT proxy dns_hijack_port ""
	config_get PROXY_TCP_DPORT proxy proxy_tcp_dport "0-65535"
	config_get PROXY_UDP_DPORT proxy proxy_udp_dport "0-65535"

	config_get REDIR_PORT mixin redir_port "7891"
	config_get TPROXY_PORT mixin tproxy_port "7892"
	config_get DNS_LISTEN mixin dns_listen "0.0.0.0:1053"
	config_get FAKE_IP_RANGE mixin dns_fake_ip_range "198.18.0.1/16"

	DNS_PORT="${DNS_LISTEN##*:}"
	[ -n "$DNS_PORT" ] || DNS_PORT="1053"
	[ -n "$DNS_HIJACK_PORT" ] || DNS_HIJACK_PORT="$DNS_PORT"

	ACL_IPV4=""
	ACL_IPV6=""
	ACL_MAC=""
	config_list_foreach proxy acl_ip4 append_acl_ip4
	config_list_foreach proxy acl_ip6 append_acl_ip6
	config_list_foreach proxy acl_mac append_acl_mac
}

append_acl_ip4() {
	[ -n "$1" ] && ACL_IPV4="${ACL_IPV4:+$ACL_IPV4, }$1"
}

append_acl_ip6() {
	[ -n "$1" ] && ACL_IPV6="${ACL_IPV6:+$ACL_IPV6, }$1"
}

append_acl_mac() {
	[ -n "$1" ] && ACL_MAC="${ACL_MAC:+$ACL_MAC, }$1"
}

cleanup_tproxy() {
	# Remove our dedicated nftables table without touching fw4
	nft delete table inet "$TABLE_NAME" 2>/dev/null || true

	# Clean policy routing rules and tables (IPv4 & IPv6)
	local table="${TPROXY_TABLE:-162}"
	local fwmark="${TPROXY_FWMARK:-0x0163}"

	while ip -4 rule del fwmark "$fwmark" lookup "$table" 2>/dev/null; do :; done
	ip -4 route flush table "$table" 2>/dev/null || true

	while ip -6 rule del fwmark "$fwmark" lookup "$table" 2>/dev/null; do :; done
	ip -6 route flush table "$table" 2>/dev/null || true
}

cleanup_tun_stale() {
	# Concord cleans up its own nftables table on graceful exit (and kernel cleans table owner on crash),
	# but we also sweep any leftover fw4 include file if Concord was SIGKILLed.
	if [ -f "$FW4_TUN_FILE" ]; then
		rm -f "$FW4_TUN_FILE"
		command -v fw4 >/dev/null 2>&1 && fw4 reload >/dev/null 2>&1 || true
	fi
	nft delete table inet concord 2>/dev/null || true
}

setup_tproxy_routes() {
	local table="$TPROXY_TABLE"
	local fwmark="$TPROXY_FWMARK"

	if [ "$IPV4_PROXY" -eq 1 ]; then
		ip -4 rule add fwmark "$fwmark" lookup "$table" pref 162 2>/dev/null || \
			ip -4 rule add fwmark "$fwmark" lookup "$table"
		ip -4 route replace local 0.0.0.0/0 dev lo table "$table" 2>/dev/null || \
			ip -4 route add local 0.0.0.0/0 dev lo table "$table"
	fi

	if [ "$IPV6_PROXY" -eq 1 ]; then
		ip -6 rule add fwmark "$fwmark" lookup "$table" pref 162 2>/dev/null || \
			ip -6 rule add fwmark "$fwmark" lookup "$table"
		ip -6 route replace local ::/0 dev lo table "$table" 2>/dev/null || \
			ip -6 route add local ::/0 dev lo table "$table"
	fi
}

build_acl_rule() {
	local fam="$1"
	local mode="$ACL_MODE"
	[ "$mode" = "all" ] && return 0

	if [ "$mode" = "allow" ]; then
		if [ "$fam" = "ip" ]; then
			if [ -n "$ACL_IPV4" ] && [ -n "$ACL_MAC" ]; then
				printf '\t\tip saddr != @acl_ip4 ether saddr != @acl_mac return\n'
			elif [ -n "$ACL_IPV4" ]; then
				printf '\t\tip saddr != @acl_ip4 return\n'
			elif [ -n "$ACL_MAC" ]; then
				printf '\t\tether saddr != @acl_mac return\n'
			fi
		else
			if [ -n "$ACL_IPV6" ] && [ -n "$ACL_MAC" ]; then
				printf '\t\tip6 saddr != @acl_ip6 ether saddr != @acl_mac return\n'
			elif [ -n "$ACL_IPV6" ]; then
				printf '\t\tip6 saddr != @acl_ip6 return\n'
			elif [ -n "$ACL_MAC" ]; then
				printf '\t\tether saddr != @acl_mac return\n'
			fi
		fi
	elif [ "$mode" = "block" ]; then
		if [ "$fam" = "ip" ]; then
			[ -n "$ACL_IPV4" ] && printf '\t\tip saddr @acl_ip4 return\n'
			[ -n "$ACL_MAC" ] && printf '\t\tether saddr @acl_mac return\n'
		else
			[ -n "$ACL_IPV6" ] && printf '\t\tip6 saddr @acl_ip6 return\n'
			[ -n "$ACL_MAC" ] && printf '\t\tether saddr @acl_mac return\n'
		fi
	fi
}

apply_tproxy() {
	modprobe nft_tproxy 2>/dev/null || true
	cleanup_tproxy
	setup_tproxy_routes

	local nft_file="/tmp/concord_tproxy.nft"
	local fake_ip_v4="${FAKE_IP_RANGE:-198.18.0.1/16}"
	# Convert host address like 198.18.0.1/16 to network 198.18.0.0/16 if needed
	case "$fake_ip_v4" in
		198.18.0.1/16) fake_ip_v4="198.18.0.0/16" ;;
		198.18.0.1/15) fake_ip_v4="198.18.0.0/15" ;;
	esac

	{
		cat <<EOF
table inet $TABLE_NAME {
	set reserved_ip4 {
		type ipv4_addr
		flags interval
		auto-merge
		elements = {
			0.0.0.0/8,
			10.0.0.0/8,
			100.64.0.0/10,
			127.0.0.0/8,
			169.254.0.0/16,
			172.16.0.0/12,
			192.0.0.0/24,
			192.0.2.0/24,
			192.88.99.0/24,
			192.168.0.0/16,
			198.51.100.0/24,
			203.0.113.0/24,
			224.0.0.0/4,
			240.0.0.0/4
		}
	}

	set reserved_ip6 {
		type ipv6_addr
		flags interval
		auto-merge
		elements = {
			::/128,
			::1/128,
			::ffff:0:0/96,
			64:ff9b::/96,
			100::/64,
			2001:db8::/32,
			fc00::/7,
			fe80::/10,
			ff00::/8
		}
	}
EOF

		if [ -n "$ACL_IPV4" ]; then
			printf '\tset acl_ip4 {\n\t\ttype ipv4_addr\n\t\tflags interval\n\t\tauto-merge\n\t\telements = { %s }\n\t}\n' "$ACL_IPV4"
		fi
		if [ -n "$ACL_IPV6" ]; then
			printf '\tset acl_ip6 {\n\t\ttype ipv6_addr\n\t\tflags interval\n\t\tauto-merge\n\t\telements = { %s }\n\t}\n' "$ACL_IPV6"
		fi
		if [ -n "$ACL_MAC" ]; then
			printf '\tset acl_mac {\n\t\ttype ether_addr\n\t\telements = { %s }\n\t}\n' "$ACL_MAC"
		fi

		local has_cn4=0
		if [ "$BYPASS_CN" -eq 1 ] && [ -s /etc/concord/china_ip4.txt ]; then
			local cn_elems
			cn_elems="$(awk '/^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/[0-9]+$/ {printf "%s%s", sep, $1; sep=", "}' /etc/concord/china_ip4.txt)"
			if [ -n "$cn_elems" ]; then
				printf '\tset china_ip4 {\n\t\ttype ipv4_addr\n\t\tflags interval\n\t\tauto-merge\n\t\telements = { %s }\n\t}\n' "$cn_elems"
				has_cn4=1
			fi
		fi

		# DNS hijack via dstnat (for LAN devices querying port 53 directly)
		if [ "$DNS_HIJACK_MODE" != "off" ] && [ "$LAN_PROXY" -eq 1 ]; then
			cat <<EOF

	chain dstnat_dns {
		type nat hook prerouting priority dstnat + 1; policy accept;
		iifname "lo" return
		meta mark $ROUTING_MARK return
		meta l4proto { tcp, udp } th dport 53 redirect to :$DNS_HIJACK_PORT
	}
EOF
		fi

		# TCP Redirect chain (when TCP mode is redirect)
		if [ "$TCP_MODE" = "redirect" ] && [ "$LAN_PROXY" -eq 1 ]; then
			cat <<EOF

	chain dstnat_tcp {
		type nat hook prerouting priority dstnat + 2; policy accept;
		iifname "lo" return
		meta mark $ROUTING_MARK return
		meta l4proto != tcp return
		fib daddr type { local, broadcast, multicast, anycast } return
EOF
			if [ "$IPV4_PROXY" -eq 1 ]; then
				build_acl_rule "ip"
				cat <<EOF
		meta nfproto ipv4 ip daddr $fake_ip_v4 tcp dport $PROXY_TCP_DPORT redirect to :$REDIR_PORT
		meta nfproto ipv4 ip daddr @reserved_ip4 return
EOF
				[ "$has_cn4" -eq 1 ] && printf '\t\tmeta nfproto ipv4 ip daddr @china_ip4 return\n'
				printf '\t\tmeta nfproto ipv4 tcp dport %s redirect to :%s\n' "$PROXY_TCP_DPORT" "$REDIR_PORT"
			fi
			if [ "$IPV6_PROXY" -eq 1 ]; then
				build_acl_rule "ip6"
				cat <<EOF
		meta nfproto ipv6 ip6 daddr @reserved_ip6 return
		meta nfproto ipv6 tcp dport $PROXY_TCP_DPORT redirect to :$REDIR_PORT
EOF
			fi
			printf '\t}\n'
		fi

		# Mangle prerouting chain for TProxy (UDP always, TCP when TCP_MODE=tproxy, plus router_proxy rerouted packets)
		cat <<EOF

	chain mangle_prerouting {
		type filter hook prerouting priority mangle; policy accept;
		meta mark $ROUTING_MARK return
		# Accept already-intercepted router output traffic looped via lo
		iifname "lo" meta mark $TPROXY_FWMARK jump tproxy_dispatch
		iifname "lo" return
EOF
		if [ "$LAN_PROXY" -eq 1 ]; then
			cat <<EOF
		# Skip DNS port 53 if already hijacked by dstnat_dns
		meta l4proto { tcp, udp } th dport 53 return
		fib daddr type { local, broadcast, multicast, anycast } return
		meta l4proto { icmp, icmpv6 } return
		# Skip DHCP
		udp dport { 67, 68, 546, 547 } return
EOF
			if [ "$IPV4_PROXY" -eq 1 ]; then
				build_acl_rule "ip"
				printf '\t\tmeta nfproto ipv4 ip daddr %s jump tproxy_lan_v4\n' "$fake_ip_v4"
				printf '\t\tmeta nfproto ipv4 ip daddr @reserved_ip4 return\n'
				[ "$has_cn4" -eq 1 ] && printf '\t\tmeta nfproto ipv4 ip daddr @china_ip4 return\n'
				printf '\t\tmeta nfproto ipv4 jump tproxy_lan_v4\n'
			fi
			if [ "$IPV6_PROXY" -eq 1 ]; then
				build_acl_rule "ip6"
				printf '\t\tmeta nfproto ipv6 ip6 daddr @reserved_ip6 return\n'
				printf '\t\tmeta nfproto ipv6 jump tproxy_lan_v6\n'
			fi
		fi
		printf '\t}\n'

		cat <<EOF

	chain tproxy_lan_v4 {
EOF
		if [ "$TCP_MODE" = "tproxy" ]; then
			printf '\t\tmeta l4proto tcp tcp dport %s tproxy ip to 127.0.0.1:%s meta mark set %s accept\n' "$PROXY_TCP_DPORT" "$TPROXY_PORT" "$TPROXY_FWMARK"
		fi
		if [ "$UDP_MODE" = "tproxy" ]; then
			printf '\t\tmeta l4proto udp udp dport %s tproxy ip to 127.0.0.1:%s meta mark set %s accept\n' "$PROXY_UDP_DPORT" "$TPROXY_PORT" "$TPROXY_FWMARK"
		fi
		printf '\t}\n'

		cat <<EOF

	chain tproxy_lan_v6 {
EOF
		if [ "$TCP_MODE" = "tproxy" ]; then
			printf '\t\tmeta l4proto tcp tcp dport %s tproxy ip6 to [::1]:%s meta mark set %s accept\n' "$PROXY_TCP_DPORT" "$TPROXY_PORT" "$TPROXY_FWMARK"
		fi
		if [ "$UDP_MODE" = "tproxy" ]; then
			printf '\t\tmeta l4proto udp udp dport %s tproxy ip6 to [::1]:%s meta mark set %s accept\n' "$PROXY_UDP_DPORT" "$TPROXY_PORT" "$TPROXY_FWMARK"
		fi
		printf '\t}\n'

		cat <<EOF

	chain tproxy_dispatch {
EOF
		if [ "$IPV4_PROXY" -eq 1 ]; then
			printf '\t\tmeta nfproto ipv4 meta l4proto tcp tproxy ip to 127.0.0.1:%s accept\n' "$TPROXY_PORT"
			printf '\t\tmeta nfproto ipv4 meta l4proto udp tproxy ip to 127.0.0.1:%s accept\n' "$TPROXY_PORT"
		fi
		if [ "$IPV6_PROXY" -eq 1 ]; then
			printf '\t\tmeta nfproto ipv6 meta l4proto tcp tproxy ip6 to [::1]:%s accept\n' "$TPROXY_PORT"
			printf '\t\tmeta nfproto ipv6 meta l4proto udp tproxy ip6 to [::1]:%s accept\n' "$TPROXY_PORT"
		fi
		printf '\t}\n'

		# Router own outbound traffic (output hook -> reroute to lo -> mangle_prerouting)
		if [ "$ROUTER_PROXY" -eq 1 ]; then
			cat <<EOF

	chain mangle_output {
		type route hook output priority mangle; policy accept;
		oifname "lo" return
		meta mark $ROUTING_MARK return
		fib daddr type { local, broadcast, multicast, anycast } return
		meta l4proto { icmp, icmpv6 } return
		udp dport { 67, 68, 546, 547 } return
EOF
			if [ "$IPV4_PROXY" -eq 1 ]; then
				cat <<EOF
		meta nfproto ipv4 ip daddr $fake_ip_v4 meta l4proto { tcp, udp } meta mark set $TPROXY_FWMARK accept
		meta nfproto ipv4 ip daddr @reserved_ip4 return
EOF
				[ "$has_cn4" -eq 1 ] && printf '\t\tmeta nfproto ipv4 ip daddr @china_ip4 return\n'
				cat <<EOF
		meta nfproto ipv4 meta l4proto tcp tcp dport $PROXY_TCP_DPORT meta mark set $TPROXY_FWMARK accept
		meta nfproto ipv4 meta l4proto udp udp dport $PROXY_UDP_DPORT meta mark set $TPROXY_FWMARK accept
EOF
			fi
			if [ "$IPV6_PROXY" -eq 1 ]; then
				cat <<EOF
		meta nfproto ipv6 ip6 daddr @reserved_ip6 return
		meta nfproto ipv6 meta l4proto tcp tcp dport $PROXY_TCP_DPORT meta mark set $TPROXY_FWMARK accept
		meta nfproto ipv6 meta l4proto udp udp dport $PROXY_UDP_DPORT meta mark set $TPROXY_FWMARK accept
EOF
			fi
			printf '\t}\n'
		fi

		printf '}\n'
	} > "$nft_file"

	if ! nft -f "$nft_file"; then
		logger -t concord "Failed to apply TProxy nftables ruleset ($nft_file)"
		cleanup_tproxy
		return 1
	fi

	# Ensure IP forwarding is enabled for gateway / side-router mode
	sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
	sysctl -w net.ipv6.conf.all.forwarding=1 >/dev/null 2>&1 || true
	tune_nic_and_cpu
	return 0
}

tune_nic_and_cpu() {
	# On single-queue 4-core ARM64 side-routers (e.g., Phicomm N1), isolate eth0 IRQ CPU
	# from RPS so the IRQ core focuses 100% on NIC hard IRQ + NAPI + TX completion.
	local ncpu
	ncpu="$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo 1)"
	[ "$ncpu" -ge 4 ] || return 0
	[ -w /sys/class/net/eth0/queues/rx-0/rps_cpus ] || return 0

	local irq_cpu
	irq_cpu="$(awk '
		/eth0/ {
			maxv = -1; idx = -1;
			for (i = 2; i <= 5; i++) {
				if ($i + 0 > maxv) { maxv = $i + 0; idx = i - 2; }
			}
			if (idx >= 0) print idx;
			exit;
		}
	' /proc/interrupts 2>/dev/null || true)"

	local mask="7"
	case "$irq_cpu" in
		0) mask="e" ;;
		1) mask="d" ;;
		2) mask="b" ;;
		3) mask="7" ;;
	esac

	echo "$mask" > /sys/class/net/eth0/queues/rx-0/rps_cpus 2>/dev/null || true
	echo 4096 > /proc/sys/net/core/rps_sock_flow_entries 2>/dev/null || true
	echo 4096 > /sys/class/net/eth0/queues/rx-0/rps_flow_cnt 2>/dev/null || true

	sysctl -w net.core.netdev_max_backlog=4096 >/dev/null 2>&1 || true
	sysctl -w net.core.netdev_budget=600 >/dev/null 2>&1 || true

	if command -v ethtool >/dev/null 2>&1; then
		local cur_rx
		cur_rx="$(ethtool -g eth0 2>/dev/null | awk '/Current hardware settings/{f=1;next} f && /^RX:/{print $2;exit}')"
		if [ -n "$cur_rx" ] && [ "$cur_rx" -lt 1024 ] 2>/dev/null; then
			ethtool -G eth0 rx 1024 tx 1024 >/dev/null 2>&1 || true
		fi
	fi

	for gov in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do
		[ -w "$gov" ] && echo performance > "$gov" 2>/dev/null || true
	done

	if command -v taskset >/dev/null 2>&1; then
		local cpid
		cpid="$(pgrep -f '/usr/local/bin/concord run' 2>/dev/null | head -n1 || true)"
		[ -n "$cpid" ] && taskset -p "0x$mask" "$cpid" >/dev/null 2>&1 || true
	fi
}

apply_tun_helpers() {
	cleanup_tproxy
	# Concord manages its own TUN device, routes, nftables auto-redirect table, and fw4 include file.
	# Ensure IP forwarding is enabled so LAN clients can route through the N1 side-router/main-router.
	sysctl -w net.ipv4.ip_forward=1 >/dev/null 2>&1 || true
	sysctl -w net.ipv6.conf.all.forwarding=1 >/dev/null 2>&1 || true
	tune_nic_and_cpu
	return 0
}

cmd="${1:-}"
load_uci

case "$cmd" in
	start)
		if [ "$TRANSPARENT" -ne 1 ]; then
			cleanup_tproxy
			exit 0
		fi
		case "$PROXY_MODE" in
			tproxy)
				apply_tproxy
				;;
			tun)
				apply_tun_helpers
				;;
			*)
				cleanup_tproxy
				;;
		esac
		;;
	stop)
		cleanup_tproxy
		cleanup_tun_stale
		;;
	status)
		echo "=== inet concord (TUN auto-redirect) ==="
		nft list table inet concord 2>/dev/null || echo "(not active)"
		echo ""
		echo "=== inet $TABLE_NAME (TProxy) ==="
		nft list table inet "$TABLE_NAME" 2>/dev/null || echo "(not active)"
		echo ""
		echo "=== fw4 include ==="
		cat "$FW4_TUN_FILE" 2>/dev/null || echo "(not present)"
		;;
	*)
		echo "Usage: $0 {start|stop|status}" >&2
		exit 1
		;;
esac
