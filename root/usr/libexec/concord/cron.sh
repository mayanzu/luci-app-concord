#!/bin/sh
# Sync Concord cron jobs (scheduled restart & subscription auto-update)

set -u

. /lib/functions.sh

CRON_FILE="/etc/crontabs/root"
MARK_START="# BEGIN luci-app-concord"
MARK_END="# END luci-app-concord"

sync_cron() {
	config_load concord
	config_get_bool ENABLED config enabled 0
	config_get_bool SCHED_RESTART config scheduled_restart 0
	config_get RESTART_CRON config scheduled_restart_cron "0 4 * * *"
	config_get_bool AUTO_SUBS config auto_update_subs 0
	config_get SUBS_CRON config auto_update_subs_cron "0 3 * * *"

	mkdir -p /etc/crontabs
	[ -f "$CRON_FILE" ] || touch "$CRON_FILE"

	local tmp="/tmp/concord_cron.tmp"
	awk -v s="$MARK_START" -v e="$MARK_END" '
		$0 == s { skip = 1; next }
		$0 == e { skip = 0; next }
		!skip { print }
	' "$CRON_FILE" > "$tmp"

	if [ "$ENABLED" -eq 1 ] && { [ "$SCHED_RESTART" -eq 1 ] || [ "$AUTO_SUBS" -eq 1 ]; }; then
		{
			echo "$MARK_START"
			[ "$SCHED_RESTART" -eq 1 ] && echo "$RESTART_CRON /etc/init.d/concord restart >/dev/null 2>&1"
			[ "$AUTO_SUBS" -eq 1 ] && echo "$SUBS_CRON /usr/libexec/concord/subscription.sh all >/dev/null 2>&1"
			echo "$MARK_END"
		} >> "$tmp"
	fi

	mv -f "$tmp" "$CRON_FILE"
	/etc/init.d/cron reload >/dev/null 2>&1 || /etc/init.d/cron restart >/dev/null 2>&1 || true
}

case "${1:-sync}" in
	sync) sync_cron ;;
	*)
		echo "Usage: $0 sync" >&2
		exit 1
		;;
esac
