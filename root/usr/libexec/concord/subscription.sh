#!/bin/sh
# Concord multi-subscription downloader & atomic validator

. /lib/functions.sh

PROFILES_DIR="/etc/concord/profiles"
LOG_FILE="/var/log/concord.log"

log_msg() {
	local level="$1"
	shift
	local ts
	ts="$(date '+%Y-%m-%d %H:%M:%S')"
	logger -t concord-sub "[$level] $*"
	mkdir -p "$(dirname "$LOG_FILE")"
	printf '%s [SUB/%s] %s\n' "$ts" "$level" "$*" >> "$LOG_FILE"
}

load_core_env() {
	config_load concord
	config_get BIN_PATH core binary_path "/usr/local/bin/concord"
	config_get HOME_DIR core home_dir "/etc/concord/run"
	config_get ACTIVE_PROFILE config profile "default.yaml"
	config_get MIXED_PORT mixin mixed_port "7890"
}

detect_local_proxy() {
	[ -n "$MIXED_PORT" ] || return 0
	if netstat -tln 2>/dev/null | grep -q ":${MIXED_PORT}[[:space:]]" || \
		ss -tln 2>/dev/null | grep -q ":${MIXED_PORT}[[:space:]]"; then
		echo "http://127.0.0.1:${MIXED_PORT}"
	fi
}

sanitize_name() {
	# Keep safe filename characters only
	echo "$1" | sed 's/[^A-Za-z0-9._-]/_/g'
}

update_one() {
	local section="$1"
	local name url ua enabled filename tmp_file dst_file

	config_get name "$section" name "$section"
	config_get url "$section" url ""
	config_get ua "$section" user_agent "FlClash/0.9.7 clash-verge mihomo"
	config_get_bool enabled "$section" enabled 1
	config_get filename "$section" filename ""

	if [ "$enabled" -ne 1 ]; then
		log_msg "INFO" "Skip disabled subscription: $name"
		return 0
	fi

	if [ -z "$url" ]; then
		log_msg "ERROR" "Subscription '$name' has empty URL"
		return 1
	fi

	if [ -z "$filename" ]; then
		filename="sub_$(sanitize_name "$name").yaml"
		uci -q set "concord.$section.filename=$filename"
		uci -q commit concord
	fi

	mkdir -p "$PROFILES_DIR"
	tmp_file="/tmp/concord_sub_${section}.yaml.tmp"
	dst_file="$PROFILES_DIR/$filename"

	log_msg "INFO" "Downloading subscription '$name' -> $filename"

	local hdr_file="/tmp/concord_sub_${section}.hdr"
	rm -f "$tmp_file" "$hdr_file"

	if ! curl -fsSL --connect-timeout 15 --max-time 60 \
		-A "$ua" \
		-D "$hdr_file" \
		-o "$tmp_file" \
		"$url" 2>>"$LOG_FILE"; then
		local lp
		lp="$(detect_local_proxy)"
		if [ -n "$lp" ]; then
			log_msg "WARN" "Direct download failed for '$name', retrying via local proxy ($lp)"
			rm -f "$tmp_file" "$hdr_file"
			if ! curl -fsSL -x "$lp" --connect-timeout 15 --max-time 60 \
				-A "$ua" \
				-D "$hdr_file" \
				-o "$tmp_file" \
				"$url" 2>>"$LOG_FILE"; then
				rm -f "$tmp_file" "$hdr_file"
				log_msg "ERROR" "Download failed for subscription '$name'"
				return 1
			fi
		else
			rm -f "$tmp_file" "$hdr_file"
			log_msg "ERROR" "Download failed for subscription '$name'"
			return 1
		fi
	fi

	if [ ! -s "$tmp_file" ]; then
		rm -f "$tmp_file" "$hdr_file"
		log_msg "ERROR" "Downloaded empty file for subscription '$name'"
		return 1
	fi

	# Basic Clash YAML sanity check (must contain proxies/proxy-providers/proxy-groups/rules)
	if ! grep -Eq '^(proxies|proxy-providers|proxy-groups|rules):' "$tmp_file"; then
		rm -f "$tmp_file" "$hdr_file"
		log_msg "ERROR" "Subscription '$name' does not appear to be a valid Clash YAML profile"
		return 1
	fi

	# Validate with Concord core if installed
	if [ -x "$BIN_PATH" ]; then
		local test_file="/tmp/concord_sub_${section}_built.yaml"
		if /usr/libexec/concord/config_builder.uc "$tmp_file" "$test_file" 2>>"$LOG_FILE"; then
			local check_out
			check_out="$("$BIN_PATH" -t -c "$test_file" 2>&1)"
			local rc=$?
			rm -f "$test_file"
			if [ "$rc" -ne 0 ]; then
				rm -f "$tmp_file" "$hdr_file"
				log_msg "ERROR" "Concord validation rejected '$name': $check_out"
				return 1
			fi
		fi
		rm -f "$test_file"
	fi

	mv -f "$tmp_file" "$dst_file"

	# Parse subscription-userinfo header if present
	local userinfo
	userinfo="$(grep -i '^subscription-userinfo:' "$hdr_file" 2>/dev/null | head -n1 | sed 's/^[^:]*:[[:space:]]*//;s/\r$//')"
	rm -f "$hdr_file"

	local now
	now="$(date '+%Y-%m-%d %H:%M:%S')"
	uci -q set "concord.$section.last_updated=$now"
	[ -n "$userinfo" ] && uci -q set "concord.$section.userinfo=$userinfo"
	uci -q commit concord

	log_msg "INFO" "Subscription '$name' updated successfully ($dst_file)"

	# Hot reload Concord if this subscription is currently active
	if [ "$ACTIVE_PROFILE" = "$filename" ]; then
		/etc/init.d/concord reload >/dev/null 2>&1 || true
	fi
	return 0
}

update_all() {
	local fail=0
	handle_sub() {
		update_one "$1" || fail=1
	}
	config_load concord
	config_foreach handle_sub subscription
	return "$fail"
}

load_core_env
case "${1:-all}" in
	all)
		update_all
		;;
	one)
		[ -n "${2:-}" ] || { echo "Usage: $0 one <section_id>" >&2; exit 1; }
		config_load concord
		update_one "$2"
		;;
	*)
		echo "Usage: $0 {all|one <section_id>}" >&2
		exit 1
		;;
esac
