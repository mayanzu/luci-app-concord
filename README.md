# luci-app-concord

面向 **OpenWrt 24.10+ / iStoreOS 24.10**（含斐讯 N1 等 ARM64 / x86_64 软路由）的现代 LuCI 插件，用于管理和编排基于 Rust 的 **[Concord](https://github.com/concord-net/concord)** 核心。

## 特性一览

- **纯现代 OpenWrt 24.10 架构**：零 Lua 依赖，前端采用 LuCI JS + `rpcd` (`ucode`) ubus 接口，后端配置合并采用 OpenWrt 24.10 原生 `ucode` 引擎。
- **双模式透明转发**：
  - **TUN 模式（推荐）**：利用 Concord 原生 `tun.auto-route` + `tun.auto-redirect`（支持 OpenWrt `firewall4`/`fw4` 自动放行与 Linux 5.12+ nftables table owner 自动回收）。
  - **TProxy 模式**：维护独立的 `inet concord_tproxy` nftables 表与 IPv4/IPv6 策略路由，支持 TCP Redirect/TProxy + UDP TProxy、局域网/路由器本机开关、以及基于 IPv4/IPv6/MAC 的白名单/黑名单控制。
- **完整配置管理与覆写 (Mixin)**：
  - 支持多远程订阅增删改、自定义 UA、Cron 定时更新与 `concord -t` 启动前/下载后原子校验。
  - 支持本地 YAML 上传、在线编辑、结构化查看 `concord -t` 校验报告。
  - 支持端口、DNS、Fake-IP、TUN、控制面板 API 与 `memory-watchdog` 内存看门狗覆写。
- **一键核心与 Web 面板管理**：
  - 自动探测 CPU 架构（`aarch64` / `x86_64`）与 C 库（`musl` / `gnu`），从 `concord-net/concord` Releases 下载并校验 SHA256。
  - 支持一键安装与切换 **zashboard / metacubexd / yacd** 面板，并支持在 LuCI 中直接跳转或内嵌预览。
  - 支持自定义 GitHub 下载加速前缀。
- **实时诊断与防冲突**：
  - 自动检测当前是否存在冲突服务运行，一键体检 `kmod-tun`、`nftables`/`fw4`、`kmod-nft-tproxy`、动态库依赖和磁盘空间。
  - 实时查看服务日志、`logread` 内核日志、nftables 规则表及最终生成的运行配置。

## 快速安装（iStoreOS 24.10 / OpenWrt 24.10）

### 方式一：在路由器 SSH 中一键在线安装

```sh
curl -fsSL https://raw.githubusercontent.com/mayanzu/luci-app-concord/main/install.sh | sh
```

如需通过镜像加速下载：

```sh
GITHUB_PROXY="https://gh-proxy.com" sh -c "$(curl -fsSL https://gh-proxy.com/https://raw.githubusercontent.com/mayanzu/luci-app-concord/main/install.sh)"
```

### 方式二：手动上传离线安装

1. 克隆本仓库或运行 `./pack.sh` 生成 `dist/luci-app-concord-bundle.tar.gz`。
2. 上传到路由器 `/tmp` 并执行：

```sh
tar -xzf /tmp/luci-app-concord-bundle.tar.gz -C /tmp
sh /tmp/luci-app-concord/install.sh
```

### 方式三：通过 OpenWrt SDK 编译 `.ipk`

将本仓库放入 OpenWrt 源码或 SDK 的 `package/luci-app-concord` 目录：

```sh
make menuconfig   # LuCI -> 3. Applications -> luci-app-concord
make package/luci-app-concord/compile V=s
```

## 首次使用步骤（以斐讯 N1 + iStoreOS 24.10.5 为例）

1. 登录 LuCI，进入 **服务 -> Concord**。
2. 如之前启用了其他同类插件（如 nikki / openclash / homeproxy），请先停用它们。
3. 在 **基础设置** 中按需配置 GitHub 加速前缀并保存；回到 **运行状态** 点击 **一键下载 Concord 内核** 和 **一键下载 / 切换面板 (zashboard)**。
4. 点击 **环境一键体检**，确认内核、`kmod-tun`、`fw4` 均显示通过（如需 TProxy 模式，执行 `opkg install kmod-nft-tproxy`；若内核执行报缺动态库，执行 `opkg install libgcc1 libstdcpp6`）。
5. 在 **配置与订阅** 中添加订阅并更新（或上传 YAML），点击 **设为当前** 并校验。
6. 在 **运行状态** 点击 **启动服务**，即可打开 zashboard 面板管理节点。

## 卸载

```sh
curl -fsSL https://raw.githubusercontent.com/mayanzu/luci-app-concord/main/uninstall.sh | sh
```

默认保留 `/etc/concord`、`/etc/config/concord` 和 `/usr/local/bin/concord`，如需彻底清理请手动删除。

## 许可证

GPL-3.0-or-later
