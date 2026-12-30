#!/bin/sh
# Concord core & Web UI (zashboard / metacubexd / yacd) downloader & updater

. /lib/functions.sh

STATE_DIR="/var/run/concord"
TASK_LOG="$STATE_DIR/update.log"
TASK_PID="$STATE_DIR/update.pid"
CORE_TAG_FILE="/etc/concord/.core_tag"

log_task() {
	local ts
	ts="$(date '+%H:%M:%S')"
	mkdir -p "$STATE_DIR"
	printf '[%s] %s\n' "$ts" "$*" >> "$TASK_LOG"
	logger -t concord-updater "$*"
}

load_uci() {
	config_load concord
	config_get BIN_PATH core binary_path "/usr/local/bin/concord"
	config_get HOME_DIR core home_dir "/etc/concord/run"
	config_get GH_PROXY core github_proxy ""
	config_get_bool INCLUDE_TSNET core include_tsnet 0
	config_get UI_REPO core ui_repo "zashboard"
	config_get MIXED_PORT mixin mixed_port "7890"
}

detect_local_proxy() {
	[ -n "$GH_PROXY" ] && return 0
	[ -n "$MIXED_PORT" ] || return 0
	if netstat -tln 2>/dev/null | grep -q ":${MIXED_PORT}[[:space:]]" || \
		ss -tln 2>/dev/null | grep -q ":${MIXED_PORT}[[:space:]]"; then
		echo "http://127.0.0.1:${MIXED_PORT}"
	fi
}

curl_api() {
	local lp
	if curl "$@"; then
		return 0
	fi
	lp="$(detect_local_proxy)"
	if [ -n "$lp" ]; then
		curl -x "$lp" "$@"
		return $?
	fi
	return 1
}

curl_dl() {
	local lp
	lp="$(detect_local_proxy)"
	if [ -n "$lp" ]; then
		if curl -x "$lp" "$@"; then
			return 0
		fi
		log_task "WARN: 通过本机代理 ($lp) 下载失败，尝试直连..."
	fi
	curl "$@"
}

prefix_url() {
	local url="$1"
	if [ -n "$GH_PROXY" ]; then
		local p="${GH_PROXY%/}"
		echo "$p/$url"
	else
		echo "$url"
	fi
}

detect_target() {
	local arch libc
	arch="$(uname -m)"
	case "$arch" in
		aarch64|arm64) arch="aarch64" ;;
		x86_64|amd64)  arch="x86_64" ;;
		*)
			echo "unsupported:$arch"
			return 1
			;;
	esac

	if ls /lib/ld-musl-*.so* >/dev/null 2>&1; then
		libc="musl"
	else
		libc="gnu"
	fi

	echo "${arch}-unknown-linux-${libc}"
}

check_latest() {
	local api_url="https://api.github.com/repos/concord-net/concord/releases/latest"
	local resp tag
	resp="$(curl_api -fsSL --connect-timeout 10 --max-time 20 -H "User-Agent: luci-app-concord" "$api_url" 2>/dev/null)" || {
		printf '{"ok":false,"error":"无法连接 GitHub API，请检查网络或设置镜像加速"}\n'
		return 1
	}

	tag="$(printf '%s' "$resp" | jsonfilter -e '@.tag_name' 2>/dev/null || true)"
	if [ -z "$tag" ]; then
		printf '{"ok":false,"error":"解析 Release 版本失败"}\n'
		return 1
	fi

	local cur="未安装"
	if [ -x "$BIN_PATH" ]; then
		cur="$("$BIN_PATH" --version 2>/dev/null | head -n1 || echo "未知")"
		if [ -f "$CORE_TAG_FILE" ]; then
			local saved_tag saved_base cur_base
			saved_tag="$(head -n1 "$CORE_TAG_FILE" 2>/dev/null | tr -d '\r\n')"
			saved_base="$(printf '%s' "$saved_tag" | sed 's/^v//; s/+.*//')"
			cur_base="$(printf '%s' "$cur" | sed 's/^v//; s/+.*//')"
			if [ -n "$saved_tag" ] && [ "$saved_base" = "$cur_base" ] && [ "$saved_tag" != "$cur" ]; then
				cur="${cur} (${saved_tag})"
			fi
		fi
	fi

	local target
	target="$(detect_target || echo "unknown")"

	printf '{"ok":true,"current":"%s","latest":"%s","target":"%s"}\n' "$cur" "$tag" "$target"
}

do_update_core() {
	mkdir -p "$STATE_DIR"
	: > "$TASK_LOG"
	echo $$ > "$TASK_PID"
	trap 'rm -f "$TASK_PID"' EXIT

	local target
	target="$(detect_target)" || {
		log_task "ERROR: 不支持的 CPU 架构: $target"
		return 1
	}
	log_task "检测到系统目标平台: $target"

	local api_url="https://api.github.com/repos/concord-net/concord/releases/latest"
	log_task "正在查询 concord-net/concord 最新版本..."

	local resp tag asset_ver
	resp="$(curl_api -fsSL --connect-timeout 15 --max-time 30 -H "User-Agent: luci-app-concord" "$api_url" 2>>"$TASK_LOG")" || {
		log_task "ERROR: 请求 GitHub API 失败，请确认网络或配置 GitHub 加速前缀"
		return 1
	}

	tag="$(printf '%s' "$resp" | jsonfilter -e '@.tag_name' 2>/dev/null || true)"
	if [ -z "$tag" ]; then
		log_task "ERROR: 无法解析最新 tag_name"
		return 1
	fi
	log_task "最新版本标签: $tag"

	# Concord naming rule: tag v0.1.1+3 -> file concord-v0.1.1.3-<target>
	asset_ver="$(printf '%s' "$tag" | tr '+' '.')"
	local tag_enc
	tag_enc="$(printf '%s' "$tag" | sed 's/+/%2B/g')"

	local file_name
	if [ "$INCLUDE_TSNET" -eq 1 ]; then
		file_name="concord-${asset_ver}-${target}.tar.gz"
	else
		file_name="concord-${asset_ver}-${target}"
	fi

	local raw_url="https://github.com/concord-net/concord/releases/download/${tag_enc}/${file_name}"
	local sum_url="https://github.com/concord-net/concord/releases/download/${tag_enc}/SHA256SUMS"
	local dl_url dl_sum_url
	dl_url="$(prefix_url "$raw_url")"
	dl_sum_url="$(prefix_url "$sum_url")"

	local tmp_dir="/tmp/concord_core_dl"
	rm -rf "$tmp_dir"
	mkdir -p "$tmp_dir"

	local lp
	lp="$(detect_local_proxy)"
	if [ -n "$lp" ]; then
		log_task "开始下载 (使用本机代理 $lp): $dl_url"
	else
		log_task "开始下载: $dl_url"
	fi
	if ! curl_dl -fsSL --connect-timeout 20 --max-time 300 -o "$tmp_dir/$file_name" "$dl_url" 2>>"$TASK_LOG"; then
		log_task "ERROR: 内核文件下载失败"
		rm -rf "$tmp_dir"
		return 1
	fi
	log_task "下载完成，正在校验 SHA256..."

	if curl_dl -fsSL --connect-timeout 15 --max-time 30 -o "$tmp_dir/SHA256SUMS" "$dl_sum_url" 2>/dev/null; then
		local expected actual
		expected="$(grep " ${file_name}\$" "$tmp_dir/SHA256SUMS" | awk '{print $1}' | head -n1)"
		if [ -n "$expected" ] && command -v sha256sum >/dev/null 2>&1; then
			actual="$(sha256sum "$tmp_dir/$file_name" | awk '{print $1}')"
			if [ "$expected" != "$actual" ]; then
				log_task "ERROR: SHA256 校验失败! 期望=$expected 实际=$actual"
				rm -rf "$tmp_dir"
				return 1
			fi
			log_task "SHA256 校验通过: $actual"
		fi
	else
		log_task "WARN: 未能下载 SHA256SUMS，跳过哈希校验"
	fi

	local new_bin="$tmp_dir/$file_name"
	if [ "$INCLUDE_TSNET" -eq 1 ]; then
		log_task "正在解压归档（含 libconcord_tsnet.so）..."
		tar -xzf "$tmp_dir/$file_name" -C "$tmp_dir" || {
			log_task "ERROR: tar 解压失败"
			rm -rf "$tmp_dir"
			return 1
		}
		if [ ! -f "$tmp_dir/concord" ]; then
			log_task "ERROR: 归档内未找到 concord 可执行文件"
			rm -rf "$tmp_dir"
			return 1
		fi
		new_bin="$tmp_dir/concord"
	fi

	local bin_dir
	bin_dir="$(dirname "$BIN_PATH")"
	mkdir -p "$bin_dir"

	# Remember if service was running
	local was_running=0
	pgrep -f "$BIN_PATH run" >/dev/null 2>&1 && was_running=1

	if [ "$was_running" -eq 1 ]; then
		log_task "正在暂停 Concord 服务以便替换二进制..."
		/etc/init.d/concord stop >/dev/null 2>&1 || true
		sleep 1
	fi

	mv -f "$new_bin" "$BIN_PATH"
	if [ "$INCLUDE_TSNET" -eq 1 ] && [ -f "$tmp_dir/libconcord_tsnet.so" ]; then
		mv -f "$tmp_dir/libconcord_tsnet.so" "$bin_dir/libconcord_tsnet.so"
	fi

	chmod 755 "$BIN_PATH"
	rm -rf "$tmp_dir"
	mkdir -p "$(dirname "$CORE_TAG_FILE")"
	printf '%s\n' "$tag" > "$CORE_TAG_FILE"

	local ver
	if ver="$("$BIN_PATH" --version 2>&1)"; then
		log_task "内核安装成功! 版本: $ver"
	else
		log_task "WARN: 内核已写入 $BIN_PATH，但运行 --version 报错: $ver"
		log_task "提示: 请执行 ldd $BIN_PATH 检查是否缺少 libgcc1 / libstdcpp6"
	fi

	if [ "$was_running" -eq 1 ]; then
		log_task "正在重新启动 Concord 服务..."
		/etc/init.d/concord start >/dev/null 2>&1 || true
	fi

	log_task "DONE: 内核更新流程结束"
	return 0
}

do_update_ui() {
	local repo="${1:-$UI_REPO}"
	mkdir -p "$STATE_DIR"
	: > "$TASK_LOG"
	echo $$ > "$TASK_PID"
	trap 'rm -f "$TASK_PID"' EXIT

	local raw_url
	case "$repo" in
		zashboard)
			raw_url="https://github.com/Zephyruso/zashboard/releases/latest/download/dist.zip"
			;;
		metacubexd)
			raw_url="https://github.com/MetaCubeX/metacubexd/releases/latest/download/compressed-dist.tgz"
			;;
		yacd)
			raw_url="https://github.com/MetaCubeX/Yacd-meta/archive/refs/heads/gh-pages.zip"
			;;
		*)
			log_task "ERROR: 未知面板类型: $repo"
			return 1
			;;
	esac

	local dl_url
	dl_url="$(prefix_url "$raw_url")"

	local tmp_dir="/tmp/concord_ui_dl"
	rm -rf "$tmp_dir"
	mkdir -p "$tmp_dir"

	local lp
	lp="$(detect_local_proxy)"
	if [ -n "$lp" ]; then
		log_task "开始下载 Web 面板 ($repo，使用本机代理 $lp): $dl_url"
	else
		log_task "开始下载 Web 面板 ($repo): $dl_url"
	fi
	if ! curl_dl -fsSL --connect-timeout 20 --max-time 180 -o "$tmp_dir/ui_pkg" "$dl_url" 2>>"$TASK_LOG"; then
		log_task "ERROR: 面板下载失败"
		rm -rf "$tmp_dir"
		return 1
	fi

	mkdir -p "$tmp_dir/extract"
	case "$raw_url" in
		*.zip)
			if ! command -v unzip >/dev/null 2>&1; then
				log_task "ERROR: 缺少 unzip 命令，请先执行 opkg install unzip（或切换为 metacubexd 的 tgz 包）"
				rm -rf "$tmp_dir"
				return 1
			fi
			unzip -oq "$tmp_dir/ui_pkg" -d "$tmp_dir/extract" 2>>"$TASK_LOG" || {
				log_task "ERROR: unzip 解压失败"
				rm -rf "$tmp_dir"
				return 1
			}
			;;
		*.tgz|*.tar.gz)
			tar -xzf "$tmp_dir/ui_pkg" -C "$tmp_dir/extract" 2>>"$TASK_LOG" || {
				log_task "ERROR: tar 解压失败"
				rm -rf "$tmp_dir"
				return 1
			}
			;;
	esac

	# Locate directory containing index.html
	local idx_path src_ui_dir
	idx_path="$(find "$tmp_dir/extract" -maxdepth 3 -name 'index.html' | head -n1)"
	if [ -z "$idx_path" ]; then
		log_task "ERROR: 解压内容中未找到 index.html"
		rm -rf "$tmp_dir"
		return 1
	fi
	src_ui_dir="$(dirname "$idx_path")"

	local ui_target="$HOME_DIR/ui"
	mkdir -p "$HOME_DIR"
	rm -rf "$ui_target"
	mv "$src_ui_dir" "$ui_target"
	rm -rf "$tmp_dir"

	uci -q set "concord.core.ui_repo=$repo"
	uci -q set "concord.mixin.ui_name=$repo"
	uci -q commit concord

	log_task "DONE: Web 面板 ($repo) 已成功安装到 $ui_target"

	# Reload Concord so external-ui takes effect
	if pgrep -f "$BIN_PATH run" >/dev/null 2>&1; then
		/etc/init.d/concord reload >/dev/null 2>&1 || true
	fi
	return 0
}

load_uci
case "${1:-}" in
	check)
		check_latest
		;;
	core)
		do_update_core
		;;
	ui)
		do_update_ui "${2:-$UI_REPO}"
		;;
	*)
		echo "Usage: $0 {check|core|ui [zashboard|metacubexd|yacd]}" >&2
		exit 1
		;;
esac
