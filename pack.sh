#!/bin/sh
# Package luci-app-concord into a tarball ready to upload to OpenWrt / iStoreOS

set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$SCRIPT_DIR"

mkdir -p dist
OUT="dist/luci-app-concord-bundle.tar.gz"

tar -czf "$OUT" \
	--transform='s,^,luci-app-concord/,' \
	Makefile README.md install.sh uninstall.sh root htdocs

echo "Created bundle: $OUT"
