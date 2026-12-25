#!/bin/sh
# Optional dnsmasq forwarding takeover & clean rollback for Concord

set -u

. /lib/functions.sh

STATE_DIR="/var/run/concord"
BACKUP_FILE="$STATE_DIR/dnsmasq.backup"

load_uci() {
	config_load concord
	config_get_bool TAKEOVER proxy dnsmasq_takeover 0
	config_get DNS_LISTEN mixin dns_listen "0.0.0.0:1053"
	DNS_PORT="${DNS_LISTEN##*:}"
	[ -n "$DNS_PORT" ] || DNS_PORT="1053"
}

takeover_start() {
	[ "$TAKEOVER" -eq 1 ] || return 0
	mkdir -p "$STATE_DIR"

	# Save previous settings once so stop restores cleanly
	if [ ! -f "$BACKUP_FILE" ]; then
		{
			echo "NO_RESOLV=$(uci -q get dhcp.@dnsmasq[0].noresolv || true)"
			echo "REBIND=$(uci -q get dhcp.@dnsmasq[0].rebind_protection || true)"
			echo "CACHE=$(uci -q get dhcp.@dnsmasq[0].cachesize || true)"
			echo "SERVERS=$(uci -q get dhcp.@dnsmasq[0].server || true)"
		} > "$BACKUP_FILE"
	fi

	uci -q delete dhcp.@dnsmasq[0].server
	uci -q add_list dhcp.@dnsmasq[0].server="127.0.0.1#$DNS_PORT"
	uci -q set dhcp.@dnsmasq[0].noresolv='1'
	uci -q set dhcp.@dnsmasq[0].rebind_protection='0'
	uci -q set dhcp.@dnsmasq[0].cachesize='0'
	uci -q commit dhcp
	/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
}

takeover_stop() {
	[ -f "$BACKUP_FILE" ] || return 0
	# shellcheck disable=SC1090
	. "$BACKUP_FILE"

	uci -q delete dhcp.@dnsmasq[0].server
	if [ -n "${SERVERS:-}" ]; then
		for s in $SERVERS; do
			uci -q add_list dhcp.@dnsmasq[0].server="$s"
		done
	fi

	if [ -n "${NO_RESOLV:-}" ]; then
		uci -q set dhcp.@dnsmasq[0].noresolv="$NO_RESOLV"
	else
		uci -q delete dhcp.@dnsmasq[0].noresolv
	fi

	if [ -n "${REBIND:-}" ]; then
		uci -q set dhcp.@dnsmasq[0].rebind_protection="$REBIND"
	else
		uci -q delete dhcp.@dnsmasq[0].rebind_protection
	fi

	if [ -n "${CACHE:-}" ]; then
		uci -q set dhcp.@dnsmasq[0].cachesize="$CACHE"
	else
		uci -q delete dhcp.@dnsmasq[0].cachesize
	fi

	uci -q commit dhcp
	rm -f "$BACKUP_FILE"
	/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true
}

load_uci
case "${1:-}" in
	start) takeover_start ;;
	stop)  takeover_stop ;;
	*)
		echo "Usage: $0 {start|stop}" >&2
		exit 1
		;;
esac
