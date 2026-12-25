#!/bin/sh
# Uninstaller for luci-app-concord

set -eu

if [ "$(id -u)" -ne 0 ]; then
	echo "Please run as root." >&2
	exit 1
fi

echo "[luci-app-concord] Stopping service and cleaning firewall rules..."
if [ -x /etc/init.d/concord ]; then
	/etc/init.d/concord stop >/dev/null 2>&1 || true
	/etc/init.d/concord disable >/dev/null 2>&1 || true
fi

if [ -x /usr/libexec/concord/dnsmasq.sh ]; then
	/usr/libexec/concord/dnsmasq.sh stop >/dev/null 2>&1 || true
fi
if [ -x /usr/libexec/concord/firewall.sh ]; then
	/usr/libexec/concord/firewall.sh stop >/dev/null 2>&1 || true
fi

echo "[luci-app-concord] Removing installed files..."
rm -f /etc/init.d/concord
rm -rf /usr/libexec/concord
rm -f /usr/libexec/rpcd/luci.concord
rm -f /usr/share/luci/menu.d/luci-app-concord.json
rm -f /usr/share/rpcd/acl.d/luci-app-concord.json
rm -f /www/luci-static/resources/tools/concord.js
rm -rf /www/luci-static/resources/view/concord
rm -rf /var/run/concord

rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
/etc/init.d/uhttpd restart >/dev/null 2>&1 || true

echo "[luci-app-concord] Uninstalled."
echo "Note: User profiles (/etc/concord), UCI config (/etc/config/concord), and binary (/usr/local/bin/concord) were preserved."
echo "Remove them manually if you want a full purge."
