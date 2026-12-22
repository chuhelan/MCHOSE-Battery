# MCHOSE Battery for macOS

**Version:** `v1.0.2` · **macOS:** `13.0+` · **GitHub:** https://github.com/chuhelan/MCHOSE-Battery

[中文说明](#中文说明) · [English](#english) · [Screenshots / 截图预览](#screenshots--截图预览)

---

## Screenshots / 截图预览

| 菜单栏与下拉菜单<br>Menu Bar & Dropdown | 原生设置窗口<br>Settings Window | DMG 拖入安装界面<br>DMG Installer |
| :---: | :---: | :---: |
| ![Menu Bar & Dropdown](docs/screenshots/Menu_Bar.png) | ![Settings Window](docs/screenshots/Settings.png) | ![DMG Installer](docs/screenshots/DMG_Installer.png) |

| 连接稳定性与信号监测<br>Connection Stability (`⌘D`) | 电量记录与使用分析<br>Battery Usage & History (`⌘B`) | 软件更新<br>Software Update (`⌘U`) |
| :---: | :---: | :---: |
| ![Connection Stability](docs/screenshots/Stability.png) | ![Battery Usage & History](docs/screenshots/Battery_Usage.png) | ![Software Update](docs/screenshots/Software_%20Update.png) |

---

## 中文说明

一款原生 macOS 菜单栏工具，用于通过 2.4 GHz USB 接收器实时监测 **MCHOSE A7 Pro** 无线鼠标的电量与充电状态。

### 功能特性

- **原生菜单栏界面**：以菜单栏常驻应用运行（无 Dock 图标），使用等宽数字、SF Symbols 模板图标与信号格展示电量与连接状态；点击展开原生 `NSMenu`，顶部提供类控制中心风格的设备状态卡片，并支持原生分组样式（`.formStyle(.grouped)`）的设置窗口（`⌘,`）。
- **连接稳定性与信号监测**：基于实际 HID 查询往返延迟（ms）、活跃移动期响应超时丢包与 USB 接收器断连事件计算 4 格信号强度与稳定度评分；内置「连接稳定性与信号监测」窗口（`⌘D`），支持 **移动连测（10 次）**、**1.0 秒实时监测**（鼠标静止省电休眠时自动暂停等待，不误报红柱丢包）、最近 30 次采样波形与卡顿/断连排查建议。
- **电量记录与使用分析（`v1.0.2`）**：自动持久化最近 30 天的电量变化与充电记录至 `battery-history.json`（首次启动自动迁移已有 `hid-diagnostics.log` 中的历史读数）；内置「电量记录与使用分析」窗口（`⌘B`），支持切换 `24 小时` / `7 天` / `30 天` 电量变化曲线、查看区间消耗、平均耗电速率、预估剩余续航、最近充电记录，并支持一键导出 CSV。
- **Vendor HID 电量查询**：仅匹配 VID `0x5253`（PID `0x0010` / `0x1021`）的厂商自定义 HID 集合（`0xFF01`、`0xFF0B`、`0xFF00`），避免触发常规鼠标/键盘接口的 macOS「输入监控」权限弹窗。
- **开机自启动**：打包为 `MCHOSE Battery.app` 后，可通过原生 `SMAppService.mainApp` 管理「登录时自动打开」。
- **智能休眠保留与热插拔**：鼠标休眠期间保留最近一次电量读数与时间戳；在 USB 接收器插拔、Mac 睡眠唤醒（`NSWorkspace.didWakeNotification`）及打开菜单时自动刷新。
- **个性化设置**：支持切换应用界面语言（`跟随系统` / `简体中文` / `English`）、设置连接信号显示范围（`菜单栏与下拉菜单` / `仅下拉菜单` / `不显示`）、自定义自动刷新间隔（`15 秒` / `30 秒` / `1 分钟` / `5 分钟`）、菜单栏显示样式（`图标 + 电量` / `仅电量` / `仅图标`）以及低电量系统通知阈值（`10%` / `15%` / `20%`）。
- **自动与手动检查更新**：支持从 GitHub Releases 自动或手动（`⌘U`）检查更新；可开启后台自动下载 `.dmg` 安装包（校验文件大小与 SHA-256），支持一键安装替换并自动重启或打开安装包手动更新。
- **诊断日志与轮转**：将 HID 扫描信息与电量读取记录写入 `~/Library/Application Support/MCHOSE Battery/hid-diagnostics.log`（超过 `2 MB` 自动轮转为 `.log.1`）。

### 构建与安装（`.app` / `.dmg`）

在已安装 Xcode 或 Command Line Tools 的 macOS 13 及以上系统中执行：

```zsh
git clone https://github.com/chuhelan/MCHOSE-Battery.git
cd MCHOSE-Battery
./scripts/build-app.sh
```

脚本会读取 [`VERSION`](VERSION) 中的版本号编译 Release 二进制、生成 `AppIcon.icns`，并在 `outputs/` 下输出：

- `outputs/MCHOSE Battery.app`（已完成 ad-hoc 签名）
- `outputs/MCHOSE Battery.dmg`（带自定义图标与拖入 `Applications` 引导界面的安装包）

常用构建参数：

- 打开生成的 DMG 安装包，手动将 `MCHOSE Battery.app` 拖入 `Applications` 文件夹：

  ```zsh
  ./scripts/build-app.sh --open-dmg
  ```

- 仅构建 `.app` 包，跳过 `.dmg` 打包：

  ```zsh
  ./scripts/build-app.sh --app-only
  ```

- 直接安装到 `/Applications`（若无写权限则安装到 `~/Applications`）并立即启动：

  ```zsh
  ./scripts/build-app.sh --install
  ```

> 注意：**登录时自动打开**（`SMAppService.mainApp`）与**低电量系统通知**（`UNUserNotificationCenter`）需要在打包后的 `.app` Bundle 环境中运行（通过 Finder 或 `open` 启动），直接通过 `swift run` 运行裸二进制时不可用。

### 开发调试运行（SwiftPM）

```zsh
swift run --scratch-path work/.build
```

---

## English

A native macOS menu bar utility for monitoring the battery level and charging status of the **MCHOSE A7 Pro** wireless mouse via its 2.4 GHz USB receiver.

### Features

- **Native Menu Bar UI**: Runs as a menu bar accessory app (no Dock icon), pairing SF Symbol template icons, 4-bar signal strength, and tabular digits in `NSStatusItem`, a native `NSMenu` with a Control Center–style device header row, and a native macOS `.formStyle(.grouped)` Settings window (`⌘,`).
- **Connection Stability & Signal Monitor**: Calculates 4-bar signal quality and a stability score from real HID round-trip latency (`ms`), active-movement timeouts/packet loss, and USB receiver disconnect events; includes a dedicated Stability Monitor window (`⌘D`) with a guided 10-probe **Active Test**, live `1.0s` monitoring (automatically pauses when the mouse is stationary/power-saving so idle sleep never creates false red drops), a 30-probe latency/drop timeline, and troubleshooting tips.
- **Battery Usage & History (`v1.0.2`)**: Persists 30 days of battery level and charging history to `battery-history.json` (automatically migrating existing readings from `hid-diagnostics.log`); includes a dedicated Battery Usage window (`⌘B`) with `24h` / `7d` / `30d` curves, net drain, average drain rate, estimated remaining battery life, last charge timestamp, and CSV export.
- **Vendor HID Battery Query**: Targets vendor HID collections (`0xFF01`, `0xFF0B`, `0xFF00`) for VID `0x5253` (PIDs `0x0010` and `0x1021`), avoiding macOS Input Monitoring TCC prompts on standard mouse/keyboard interfaces.
- **Launch at Login**: Integrates with macOS Login Items via `SMAppService.mainApp` when running as `MCHOSE Battery.app`.
- **Smart Sleep & Hotplug Handling**: Retains the latest battery reading and timestamp while the mouse is asleep, and automatically refreshes on USB receiver attach/detach, Mac wake (`NSWorkspace.didWakeNotification`), and menu open.
- **Customizable Preferences**: Switchable UI language (`Follow System` / `简体中文` / `English`), configurable signal display (`Menu Bar & Dropdown` / `Dropdown Only` / `Off`), refresh interval (`15s` / `30s` / `1m` / `5m`), menu bar display style (`Icon + %` / `% Only` / `Icon Only`), and low-battery system notification thresholds (`10%` / `15%` / `20%`).
- **Auto & Manual Updates**: Checks GitHub Releases automatically on a schedule or manually (`⌘U`), with optional background download of `.dmg` assets (with size & SHA-256 verification) and one-click install & relaunch or installer open fallback.
- **Diagnostics Log & Rotation**: Records HID metadata and battery reads to `~/Library/Application Support/MCHOSE Battery/hid-diagnostics.log` (automatically rotates to `.log.1` above `2 MB`).

### Build & Install (`.app` / `.dmg`)

On macOS 13 or later with Xcode / Command Line Tools installed:

```zsh
git clone https://github.com/chuhelan/MCHOSE-Battery.git
cd MCHOSE-Battery
./scripts/build-app.sh
```

This builds a release binary using the version in [`VERSION`](VERSION), generates `AppIcon.icns`, and produces:

- `outputs/MCHOSE Battery.app` (ad-hoc signed)
- `outputs/MCHOSE Battery.dmg` (compressed disk image with a drag-to-`Applications` Finder installer window)

Useful options:

- Mount and open the generated DMG in Finder so you can drag `MCHOSE Battery.app` into `Applications`:

  ```zsh
  ./scripts/build-app.sh --open-dmg
  ```

- Build only the `.app` bundle without packaging the `.dmg`:

  ```zsh
  ./scripts/build-app.sh --app-only
  ```

- Install directly into `/Applications` (or `~/Applications` if `/Applications` is not writable) and launch immediately:

  ```zsh
  ./scripts/build-app.sh --install
  ```

> Note: **Launch at Login** (`SMAppService.mainApp`) and **Low-Battery Notifications** (`UNUserNotificationCenter`) require running the packaged `.app` bundle via Finder or `open` rather than the bare `swift run` binary.

### Run via SwiftPM (Development)

```zsh
swift run --scratch-path work/.build
```
