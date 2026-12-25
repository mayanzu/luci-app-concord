#!/bin/sh
# One-click installer for luci-app-concord on OpenWrt 24.10 / iStoreOS 24.10+

set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_URL="https://github.com/mayanzu/luci-app-concord/archive/refs/heads/main.tar.gz"
TMP_EXTRACT=""

log() {
	printf '[luci-app-concord] %s\n' "$*"
}

cleanup() {
	[ -n "$TMP_EXTRACT" ] && rm -rf "$TMP_EXTRACT"
}
trap cleanup EXIT

if [ "$(id -u)" -ne 0 ]; then
	echo "Please run as root." >&2
	exit 1
fi

SRC_DIR="$SCRIPT_DIR"
if [ ! -d "$SRC_DIR/root" ] || [ ! -d "$SRC_DIR/htdocs" ]; then
	log "Local package files not found beside script; downloading from GitHub..."
	TMP_EXTRACT="/tmp/luci-app-concord-install.$$"
	mkdir -p "$TMP_EXTRACT"
	DL_URL="${GITHUB_PROXY:+${GITHUB_PROXY%/}/}$REPO_URL"
	curl -fSL --connect-timeout 20 --max-time 120 -o "$TMP_EXTRACT/repo.tar.gz" "$DL_URL"
	tar -xzf "$TMP_EXTRACT/repo.tar.gz" -C "$TMP_EXTRACT"
	SRC_DIR="$(find "$TMP_EXTRACT" -maxdepth 2 -type d -name 'luci-app-concord*' | head -n1)"
	if [ -z "$SRC_DIR" ] || [ ! -d "$SRC_DIR/root" ]; then
		echo "Failed to extract luci-app-concord source." >&2
		exit 1
	fi
fi

log "Checking required OpenWrt packages..."
if command -v opkg >/dev/null 2>&1; then
	NEED_PKGS=""
	for pkg in kmod-tun ca-bundle curl unzip; do
		if ! opkg list-installed 2>/dev/null | grep -q "^${pkg} "; then
			NEED_PKGS="$NEED_PKGS $pkg"
		fi
	done
	if [ -n "$NEED_PKGS" ]; then
		log "Installing missing packages:$NEED_PKGS"
		opkg update >/dev/null 2>&1 || true
		# shellcheck disable=SC2086
		opkg install $NEED_PKGS || log "WARN: Some optional packages failed to install; continue."
	fi
fi

log "Installing backend scripts and LuCI resources..."
mkdir -p /etc/config /etc/init.d /etc/concord/profiles /etc/concord/run \
	/usr/libexec/concord /usr/libexec/rpcd \
	/usr/share/luci/menu.d /usr/share/rpcd/acl.d \
	/www/luci-static/resources/tools /www/luci-static/resources/view/concord

# Preserve existing UCI config and default.yaml on upgrade
if [ ! -f /etc/config/concord ]; then
	cp "$SRC_DIR/root/etc/config/concord" /etc/config/concord
else
	log "Existing /etc/config/concord preserved."
fi

if [ ! -f /etc/concord/profiles/default.yaml ]; then
	cp "$SRC_DIR/root/etc/concord/profiles/default.yaml" /etc/concord/profiles/default.yaml
fi

cp "$SRC_DIR/root/etc/init.d/concord" /etc/init.d/concord
cp "$SRC_DIR/root/usr/libexec/concord/"* /usr/libexec/concord/
cp "$SRC_DIR/root/usr/libexec/rpcd/luci.concord" /usr/libexec/rpcd/luci.concord
cp "$SRC_DIR/root/usr/share/luci/menu.d/luci-app-concord.json" /usr/share/luci/menu.d/luci-app-concord.json
cp "$SRC_DIR/root/usr/share/rpcd/acl.d/luci-app-concord.json" /usr/share/rpcd/acl.d/luci-app-concord.json

cp "$SRC_DIR/htdocs/luci-static/resources/tools/concord.js" /www/luci-static/resources/tools/concord.js
cp "$SRC_DIR/htdocs/luci-static/resources/view/concord/"*.js /www/luci-static/resources/view/concord/

# Ensure executable permissions
chmod 755 /etc/init.d/concord \
	/usr/libexec/concord/config_builder.uc \
	/usr/libexec/concord/firewall.sh \
	/usr/libexec/concord/dnsmasq.sh \
	/usr/libexec/concord/subscription.sh \
	/usr/libexec/concord/updater.sh \
	/usr/libexec/concord/cron.sh \
	/usr/libexec/rpcd/luci.concord

/etc/init.d/concord enable >/dev/null 2>&1 || true

log "Refreshing rpcd and LuCI cache..."
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache/*
/etc/init.d/rpcd restart >/dev/null 2>&1 || true
/etc/init.d/uhttpd restart >/dev/null 2>&1 || true

log "Installation complete!"
log "Open LuCI -> Services -> Concord to download the Concord core and manage settings."
