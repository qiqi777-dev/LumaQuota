<div align="center">

# LumaQuota

**A featherweight, native desktop AI subscription quota widget — concentric dual-layer liquid glass rings, behind-orb sliding drawer, Edge Auto-Peek, and custom low-quota alerts.**

**极致轻量的跨端 AI 订阅额度悬浮监控工具 — 独创单轨双层透明度同心圆、背后滑出毛玻璃抽屉、贴边自动隐身小耳片与自定义低额度呼吸报警。**

[English](#english) · [简体中文](#简体中文)

![Platform](https://img.shields.io/badge/Platform-macOS%2014%2B%20Universal%20%7C%20Windows%2010%2F11-0ea5e9)
![License](https://img.shields.io/badge/License-MIT-22c55e)
![macOS Footprint](https://img.shields.io/badge/macOS%20RAM-~16%20MB%20%7C%200.0%25%20Idle%20CPU-8b5cf6)

</div>

---

<a id="english"></a>

## 🌍 English

### ✨ Highlights

- **Apple Watch–Proportioned Concentric Rings (`1–4` Rings)**  
  Grows gracefully as you enable more platforms (`88 → 94 → 104 → 114 pt`). Hard visual cap at **4 rings** keeps the orb compact and jewel-like; extra enabled platforms remain fully visible inside the Expanded Card.
- **Single-Track Dual-Layer Transparency**  
  Every ring displays **both 5-hour rolling and 7-day weekly quota on one uninterrupted luminous track**:
  - **100% solid brand gradient** = 5-hour remaining quota
  - **~34% translucent brand layer** = 7-day weekly remaining quota (with a delicate inner pearl pip when `weekly ≤ 5h`)
- **Smart Adaptive Center & Behind-Orb Sliding Glass Drawer**  
  - **1 platform**: Shows crisp brand code + `5h` + `Weekly` directly inside the orb center.
  - **2–4 platforms**: Shrinks the center hole into an ultra-clean glass jewel. Hover any ring radius to glide a frosted-glass drawer smoothly out from behind the orb with that platform's exact breakdown and reset countdowns; hover the tiny center hole for an all-platforms overview.
- **Edge Auto-Peek (Screen-Edge Status Sliver)**  
  Drag within `16pt` of the left or right monitor edge to dock. The orb smoothly tucks into a `14pt` translucent status sliver whose full height is evenly divided among your active platforms; hover for `85ms` to spring open at 120Hz.
- **Custom Low-Quota Breathing Beacon Alert**  
  Configure independent thresholds for **Weekly** and **5-hour** remaining quotas (`≤ 5%`–`80%`, or off). Triggers a gentle crimson breathing beacon on the orb, alerting ring, and edge sliver; dismisses automatically the moment you click or hover to inspect (re-arms only after quota recovers).
- **Zero-Config Local CLI Auth & Strict Privacy**  
  No third-party servers, no password logins. Automatically reuses your local CLI sessions (`agy`, `claude`, `codex`, `opencode`). Optional manual tokens are stored in a strict `0600` private credentials file (never plaintext `UserDefaults`).
- **Native Performance**  
  - **macOS** (`Sources/LumaQuota`): Pure Swift 6 + SwiftUI + AppKit (`arm64` + `x86_64` Universal), **~16 MB physical RAM**, **0.0% idle CPU**, zero Electron/WebView.
  - **Windows** (`windows/`): Native Rust + Tauri 2 + WebView2 (`x64`), 1:1 frosted glass UI, NSIS `.exe` / `.msi` / portable `.zip`.

### 🔌 Supported Platforms

| Platform | Short | Default Signature Color | Auto-Detected Local Auth / Data Source |
| :--- | :---: | :--- | :--- |
| **Antigravity (Gemini)** | `AGY` | Aurora Cyan | `agy usage --json` |
| **Claude** | `CLD` | Terracotta Orange | `~/.claude/.credentials.json` (or macOS Keychain) → `api.anthropic.com/api/oauth/usage` |
| **GPT / Codex** | `GPT` | Pearl White (customizable) | `~/.codex/auth.json` → `chatgpt.com/backend-api/wham/usage` + fresh `~/.codex/sessions/*.jsonl` fallback |
| **OpenCode Go** | `OCG` | Electric Indigo | `OPENCODE_API_KEY` / `~/.local/share/opencode/auth.json` / `opencode.json` → `opencode.ai/zen/go/v1/usage` |
| **Custom Shell / JSON** | Any | 7 built-in themes | Any local `zsh` (macOS) or `PowerShell` (Windows) command printing JSON to `stdout` |

### 🧩 Custom Provider JSON Contract

Add any additional AI platform (DeepSeek, OpenRouter, Cursor, Copilot, etc.) in **Settings → Providers → Add Custom Provider**:

```json
{
  "5h": 85,
  "weekly": 70,
  "5hReset": "2026-12-25T15:00:00Z",
  "weeklyReset": "2026-12-30T00:00:00Z",
  "plan": "Pro",
  "note": "Optional extra status"
}
```

### 📦 Download & Install

Grab the latest pre-built binaries from [**GitHub Releases**](../../releases):

- **macOS (Apple Silicon & Intel, macOS 14+)**: Download `LumaQuota-macOS-Universal.dmg` (or `.zip`) and drag `LumaQuota.app` to `Applications`.  
  *First launch note*: Because open-source builds are ad-hoc signed, right-click `LumaQuota.app` → **Open**, or run:
  ```bash
  xattr -cr /Applications/LumaQuota.app
  ```
- **Windows 10 / 11 (x64)**: Download `LumaQuota-Windows-x64-Setup.exe`, `LumaQuota-Windows-x64.msi`, or `LumaQuota-Windows-x64-Portable.zip`.

### 🛠️ Build from Source

**macOS (Swift 5.10+ / Xcode or Command Line Tools):**
```bash
# Build via SwiftPM
swift build -c release

# Build Universal .app + .dmg + .zip (arm64 + x86_64)
chmod +x scripts/package_release.sh
./scripts/package_release.sh
```

**Windows (Rust stable + Tauri CLI v2):**
```powershell
cd windows
cargo install tauri-cli --version "^2" --locked
cargo tauri build
```

---

<a id="简体中文"></a>

## 🇨🇳 简体中文

### ✨ 核心特性

- **随平台生长的精致同心圆（上限 4 环）**  
  采用类似 Apple Watch 圆环的紧凑比例，直径随启用平台数优雅生长（`88 → 94 → 104 → 114 pt`），硬上限 **4 环** 拒绝臃肿；超出上限的平台仍会在展开详情卡片中完整显示。
- **单轨双层透明度编码**  
  同一条发光圆环上同时呈现 **5h 短期额度** 与 **周额度**：
  - **100% 实色品牌渐变** = 5 小时短期剩余额度
  - **~34% 半透明同色底弧** = 7 天周剩余额度（当周额度被 5h 实色覆盖时，轨道内部以一颗极细腻小亮珠标记位置）
- **智能自适应圆心 + 背后滑出毛玻璃抽屉**  
  - **单平台（1 环）**：圆心直接清晰显示品牌缩写（如 `AGY`）+ 5h 百分比 + `周XX%`，单击圆球直接展开/收起。
  - **多平台（2–4 环）**：圆心收拢为极简留白宝石孔；鼠标划过任意圆环时，圆球位置不动，一张更窄的毛玻璃抽屉从圆球背后向屏幕内侧丝滑抽出，实时展示该平台的名称、5h/周百分比与重置倒计时；移入圆心小孔即可速览全部平台概览。
- **贴边自动隐身小耳片（Edge Auto-Peek）**  
  将浮窗拖至屏幕左/右边缘（≤16pt）松手，自动缩进为 **`14pt` 半透明状态竖条**，按启用平台数等分占满全高；鼠标移入停留 `85ms` 即 120Hz 液态弹出完整圆球。
- **自定义低额度红光呼吸报警**  
  可分别设定 **周额度** 与 **5h 短期额度** 的报警阈值（支持关闭或 `≤ 5%–80%`）。触发后浮窗、对应圆环与贴边小耳片同步以柔和珊瑚红光呼吸闪烁；**点击查看或鼠标移入查看后自动消除**，且在额度恢复前不会重复打扰。
- **零配置自动读取本机 CLI 登录态**  
  纯本地运行、零第三方中转服务器、不索要账号密码。只要本机对应的官方 CLI 已登录过（`agy` / `claude` / `codex` / `opencode`），打开即自动同步；也支持在设置中一键唤起终端登录或粘贴手动 Token（macOS 端以严格 `0600` 独立凭证文件保存，不写明文 `UserDefaults`）。
- **双端原生架构与极致轻量**  
  - **macOS 原生版**（`Sources/LumaQuota`）：纯 Swift 6 + SwiftUI + AppKit（Apple Silicon M 系列 + Intel Universal 通用二进制），实测后台物理内存仅 **~16 MB**、静态 CPU **`0.0%`**。
  - **Windows 原生版**（`windows/`）：Rust + Tauri 2 + WebView2，1:1 复刻液态玻璃动效、背后抽屉、贴边小耳片与系统托盘，GitHub Actions 自动产出 `.exe` 安装包、`.msi` 与绿色便携 `.zip`。

### 🔌 支持平台一览

| 平台 | 缩写 | 默认经典色 | 自动检测数据源 / 凭证路径 |
| :--- | :---: | :--- | :--- |
| **Antigravity (Gemini)** | `AGY` | 极光青蓝 | 自动调用 `agy usage --json` |
| **Claude** | `CLD` | 陶土暖橙 | 自动读取 `~/.claude/.credentials.json`（或 macOS 钥匙串）→ `api.anthropic.com/api/oauth/usage` |
| **GPT / Codex** | `GPT` | 珍珠白银（可切翡翠绿） | 自动读取 `~/.codex/auth.json` → `chatgpt.com/backend-api/wham/usage` + 本地新鲜会话日志兜底 |
| **OpenCode Go** | `OCG` | 电光靛紫 | 自动读取 `OPENCODE_API_KEY` / `~/.local/share/opencode/auth.json` / `opencode.json` → `opencode.ai/zen/go/v1/usage` |
| **自定义脚本平台** | 自定义 | 7 套主题色 | 支持任意输出 JSON 的 `zsh`（macOS）或 `PowerShell`（Windows）脚本 |

### 📦 下载与安装

前往 [**GitHub Releases**](../../releases) 下载对应系统安装包：

- **macOS（M 系列 & Intel 通用，macOS 14+）**：下载 `LumaQuota-macOS-Universal.dmg`（或 `.zip`），将 `LumaQuota.app` 拖入「应用程序」文件夹。  
  *首次打开提示*：开源版本采用 Ad-hoc 本地签名，如系统提示“无法验证开发者”，请右键点击 `LumaQuota.app` → **打开**，或在终端执行：
  ```bash
  xattr -cr /Applications/LumaQuota.app
  ```
- **Windows 10 / 11（64 位）**：下载 `LumaQuota-Windows-x64-Setup.exe`、`LumaQuota-Windows-x64.msi` 或绿色版 `LumaQuota-Windows-x64-Portable.zip`。

### 🛠️ 从源码构建

**macOS 端：**
```bash
swift build -c release
chmod +x scripts/package_release.sh
./scripts/package_release.sh
```

**Windows 端：**
```powershell
cd windows
cargo install tauri-cli --version "^2" --locked
cargo tauri build
```

---

## 📄 License

[MIT](./LICENSE) © 2026 LumaQuota Contributors
