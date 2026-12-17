# desktop-app-launcher

一个用于 Windows 的桌面应用启动与管理 **Skill（技能）**。它让 Agent 不只是“执行一条启动命令”，而是能够先建立应用索引、可靠启动或激活应用、检查运行状态、优雅关闭与重启，并在遇到权限、名称或窗口异常时给出可执行的自我提醒和恢复路径。

当前版本：**v0.3.0**（Windows 10/11）

英文版：[README.en.md](README.en.md)

## 这是什么

`desktop-app-launcher` 是一个 **可移植的 Agent Skill**，不是必须绑定某个插件的封闭工具：

- 在 Codex 中，把本仓库放到用户技能目录后即可作为用户级 Skill 被自动发现，通过 `SKILL.md`、提示词和脚本工作。
- 其他支持读取指令/技能文件的 Agent，可以阅读 `SKILL.md`、遵循 `BOOTSTRAP_PROMPT.md` / `SELF_HEAL_PROMPT.md`，调用 `scripts/` 下的 PowerShell 脚本。
- 不支持 Skill 的 Agent 也可以直接把 `scripts/` 当作一组本地 CLI 使用。

它依赖的是 Windows 10/11、Windows PowerShell 5.1 和 .NET Framework 4.x，不依赖 Codex 专属 API、Python、Node.js 或联网服务。

## 能做什么

| 能力 | 说明 |
|---|---|
| 本地应用索引 | 从开始菜单、桌面快捷方式和 `Get-StartApps` 建立可重建索引，按名称直接查找应用路径 |
| 启动 / 激活 | 已运行则复用现有实例并尝试切到前台；未运行才启动，避免重复拉起 |
| 只读检查 | `-Action inspect` 只查看进程和可见窗口，不启动、不切焦点，适合诊断和确认状态 |
| 优雅关闭 | `-Action close` 只发送 `WM_CLOSE`，不会强杀进程 |
| 安全重启 | `-Action restart` 仅在旧进程优雅退出后才重新启动；托盘驻留时返回 `close_requested`，不强制杀死 |
| 权限预检 | 从可执行文件清单和 `AppCompatFlags\Layers` 预判管理员权限，直接走 UAC；取消后停止，不循环弹窗 |
| 多级启动链 | 自动识别安装目录下的真实窗口进程，例如 `Launcher.exe -> QwenWorkCN.exe` 或 `WorkBuddy.exe -> WorkBuddy-app.exe` |
| 结构化结果 | 返回 JSON：`status`、`exit`、`retryable`、`suggested_action`、`next_steps`、PID、窗口标题、分层耗时 |
| 本机特化 | 不把个人路径写进共享包；用本机 `profiles.local.json` 保存应用专属进程名/提权提示，支持显式更新与备份 |
| 自检与恢复提示 | `doctor.ps1`、`self-test.ps1`、`BOOTSTRAP_PROMPT.md`、`SELF_HEAL_PROMPT.md` 引导 Agent 在新电脑上检查环境并按上限恢复 |

## 相比原生 Agent 直接调用有什么优势

原生 Agent 当然可以自己调用 `Start-Process`、`open`、进程查询或窗口 API，但通常需要临场处理下列问题；本 Skill 把这些经验固化成可复用的流程：

| 场景 | 原生 Agent 临时调用 | 本 Skill |
|---|---|---|
| 找应用路径 | 每次搜索安装目录/快捷方式，容易慢或猜错 | 一次性建索引，之后按名称查表 |
| 应用已在运行 | 容易重复启动，或不知道窗口进程是谁 | 复用实例，自动发现同安装目录的子进程 |
| UAC 提权应用 | 普通启动失败后才临时处理，可能反复弹 UAC | 索引/本机 profile 预判权限，直接走一次 UAC |
| 名称说错/同名 | 随意选一个或直接失败 | 返回 `ambiguous_name` 候选或重建一次索引后明确报告 |
| 启动较慢 | 无界等待、杀掉重来或误判失败 | 有界等待，返回 `still_starting`，不杀进程 |
| 关闭/重启 | 直接杀进程，可能丢数据或破坏托盘应用 | 只做 `WM_CLOSE` 优雅关闭，进程不退出就不重启 |
| 诊断与恢复 | 每个模型自行猜测下一步，质量不稳定 | 统一状态 + `suggested_action` + 按需加载的提示词和故障手册 |
| 本机差异 | 把某台机器的路径写死在代码里 | 通用包与本机 `profiles.local.json` 分离，导出不泄漏个人信息 |
| 结果 | 自然语言、难以判断成功与失败 | 稳定 JSON、可验证、有限重试与明确停止条件 |

需要说明的是：它不会让应用本身启动得更快，也不能自动化 UAC 点击或消除大型应用自身的初始化时间；它的价值是消除 Agent 侧的路径搜索、错误重试、窗口误判和状态混乱。

## 安装与首次准备

1. 把本仓库放入 Codex 用户技能目录，目录名使用 `desktop-app-launcher`。如果使用其他 Agent，保留仓库结构并遵循 `SKILL.md` 即可。
2. 在仓库根目录用 Windows PowerShell 5.1 执行：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\doctor.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\ensure-interop.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\build-app-index.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\self-test.ps1"
```

首次索引会对每个可执行文件做权限预检，可能持续几十秒；之后的重建会复用已有结果。缺少 `csc.exe` 时，`doctor` 会明确报告阻塞原因，不会伪造成功。

## 日常使用

```powershell
# 启动或激活应用
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Name "Notepad" -TimeoutSeconds 180

# 只读检查是否运行、是否有可见窗口（不启动、不抢焦点）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action inspect -Name "Notepad"

# 优雅关闭（不强杀）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action close -Name "Notepad"

# 安全重启（只有旧进程优雅退出后才重新启动）
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action restart -Name "Notepad"
```

常用参数：

- `-AppPath "<exe 或快捷方式>"`：直接指定路径，或应用不在索引中时使用。
- `-ProcessName "<进程名>"`：真实窗口进程不在安装目录内时显式指定。
- `-WindowTitlePattern "<正则>"`：多个窗口匹配时限定标题（正则超时 250ms）。
- `-Arguments "<参数>"`、`-WorkingDirectory "<目录>"`：自定义启动参数。
- `-TimeoutSeconds <5-600>`：窗口等待上限；超时不会杀进程。

Agent 在拿到 JSON 后先看 `status`、`retryable`、`suggested_action` 和 `next_steps`：

- `started` / `activated` / `window_found` / `restarted` / `running` / `not_running` / `closed` / `close_requested`：向用户报告结果，不要重复操作。
- `still_starting`：进程仍在；最多再等一次，不杀进程、不重复启动。
- `not_found_in_index`：已自动重建过一次；请用户给路径或报告未安装，不再盲目重试。
- `ambiguous_name`：列出候选并让用户选择。
- `sandbox_desktop`：说明沙箱限制；经用户同意后提权重跑一次。
- `elevation_cancelled`：用户取消 UAC，立即停止并报告。
- `unsupported_app` / `close_unavailable`：说明边界，不循环尝试。
- `index_corrupt` / `setup_required` / `error`：运行 `doctor.ps1`，无法安全解决时停止并报告证据。

## 本机数据与通用包的分离

通用仓库不包含任何个人路径、索引、日志或 profile。运行数据只写入每台电脑自己的用户目录（Windows 为 `%LOCALAPPDATA%\codex-app-launcher\`）：

- `app-index.json`：可重建应用索引。
- `DesktopInterop.dll`：从随包源码本地编译的 Win32 组件。
- `profiles.local.json`：用户确认后的本机应用 profile（如特殊进程名、提权提示）。

显式更新本机 profile：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\set-profile.ps1" -Name "MyApp" -Path "C:\Path\To\App.exe" -ProcessName "App"
```

该脚本会备份旧文件、校验 JSON、原子替换；启动流程不会自动写入 profile。不要把这些本地文件复制进共享仓库。

## 安全与生成规范

- 不杀进程、不自动下载/安装应用、不绕过 UAC 或沙箱。
- UAC 提示是用户同意边界；用户取消即停止。
- 所有持久化文件只写入 `%LOCALAPPDATA%\codex-app-launcher\`；不写 Program Files、PATH、注册表或共享 Skill 目录。
- 每次非提权启动使用独立临时 stdout/stderr 文件，结束时 best-effort 删除；残留文件会在下次启动该应用时清理。
- 索引、DLL 和 profile 使用临时文件 + 原子替换，避免半成品。

更多异常处理见 [SELF_HEAL_PROMPT.md](SELF_HEAL_PROMPT.md) 与 [references/troubleshooting.md](references/troubleshooting.md)；新电脑引导见 [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md)。

## 适用范围与限制

- **支持**：Windows 10/11 桌面 `.exe` 以及指向 `.exe` 的 `.lnk`，包括常见安装目录内的两级启动器。
- **暂不支持**：UWP/Store 应用、URL/浏览器标签页、macOS、Linux、强制结束进程，以及窗口进程位于安装目录外且未提供 `-ProcessName` 的应用。
- UAC 确认时间和应用自身启动时间无法自动化。
- 仅驻留托盘、没有可见窗口的应用，`close`/`restart` 会返回 `close_requested`，不会强杀。
- 公开分发前建议在干净 Windows 11 VM（普通用户权限、冷缓存、非中文环境）再跑一次完整验收。

## 仓库结构

```text
SKILL.md                  Skill 主说明与日常使用
agents/openai.yaml        Skill 元数据与隐式调用配置
BOOTSTRAP_PROMPT.md       新电脑部署提示词（按需加载）
SELF_HEAL_PROMPT.md       启动失败时的自我提醒/恢复提示词（按需加载）
references/
  methodology.md          通用经验与方法
  troubleshooting.md      状态与故障处理
scripts/
  app-launch.ps1          主启动器（start/inspect/close/restart）
  build-app-index.ps1     索引与权限预检
  ensure-interop.ps1      Win32 组件预编译
  DesktopInterop.cs       Win32 互操作源码
  doctor.ps1              环境自检
  self-test.ps1           不启动应用的干跑自检
  set-profile.ps1         显式更新本机 profile
templates/profiles.template.json
README.en.md              英文 README
VERSION
```

## License

MIT，见 [LICENSE](LICENSE)。
# desktop-app-launcher

A Windows desktop application launcher skill for Codex/agents. It indexes user-facing applications, launches or activates them safely, inspects status, performs graceful close/restart, and returns structured JSON with bounded recovery guidance.

Current version: **0.3.0** (Windows 10/11)

## Features

- Name-based lookup from a rebuildable local index of Start Menu/Desktop shortcuts and `Get-StartApps`.
- Safe launch/activation with existing-instance reuse and two-stage launcher detection.
- Read-only `inspect` for checking whether an app is running and what visible window it has.
- Graceful `close` using `WM_CLOSE` only; never force-kills processes.
- Safe `restart`: relaunches only after the previous instance exits gracefully.
- Precomputed elevation detection from executable manifests and AppCompatFlags `RUNASADMIN` entries; UAC is used when required.
- Machine-local profile overlay for app-specific process names; explicit `set-profile.ps1` writes with backup, validation, and atomic replacement.
- Prompt-guided onboarding and troubleshooting (`BOOTSTRAP_PROMPT.md`, `SELF_HEAL_PROMPT.md`) with bounded retries and user-confirmed local learning.

## Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1
- .NET Framework 4.x `csc.exe` for the local helper build (or a trusted prebuilt `DesktopInterop.dll` supplied by a release)
- A Codex installation that loads user-level skills (or another agent that follows `SKILL.md`)

## Install

Clone or copy this repository into the Codex user skills directory as `desktop-app-launcher`, then run the first-time checks from the repository directory:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\doctor.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\ensure-interop.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\build-app-index.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\self-test.ps1"
```

The first index build checks elevation for every indexed executable and may take tens of seconds. Later rebuilds reuse cached elevation hints and are faster.

## Usage

```powershell
# Launch or activate an app
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Name "Notepad" -TimeoutSeconds 180

# Read-only status check (never launches or focuses the app)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action inspect -Name "Notepad"

# Graceful close (no force-kill)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action close -Name "Notepad"

# Graceful restart (only if the old process exits)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action restart -Name "Notepad"
```

Useful options:

- `-AppPath "<exe-or-shortcut>"`: exact path, or an app not in the index.
- `-ProcessName "<name>"`: window process outside the installed app directory.
- `-WindowTitlePattern "<regex>"`: disambiguate multiple windows (250ms regex timeout).
- `-Arguments "<args>"`, `-WorkingDirectory "<dir>"`: custom launch parameters.
- `-TimeoutSeconds` (5–600): bounded window wait; timeout leaves the process running.

Read the returned JSON fields (`status`, `exit`, `retryable`, `suggested_action`, `next_steps`) before taking another action. See `SKILL.md`, `SELF_HEAL_PROMPT.md`, and `references/troubleshooting.md` for the status playbook.

## Safety and local data

- No process killing, no automatic downloads/installs, no bypassing UAC or sandboxes.
- The UAC prompt is the user's consent boundary.
- Persistent data lives only under `%LOCALAPPDATA%\codex-app-launcher\`:
  - `app-index.json`: rebuildable index
  - `DesktopInterop.dll`: locally built helper
  - `profiles.local.json`: optional user-confirmed app profile overlay
- Per-call stdout/stderr temp files live under `%TEMP%\codex-app-launcher\` and are removed best-effort when the call finishes; leftover files are cleared on the next launch of that app.
- Do not copy local profiles, index, DLL, or logs into the shared skill folder.

## Repository layout

```text
SKILL.md                  Main skill instructions
agents/openai.yaml        Skill metadata and implicit invocation policy
BOOTSTRAP_PROMPT.md       On-demand setup guidance for a new computer
SELF_HEAL_PROMPT.md       On-demand failure-recovery guidance
references/
  methodology.md          General workflow experience
  troubleshooting.md      Status playbook
scripts/
  app-launch.ps1          Main launcher (start/inspect/close/restart)
  build-app-index.ps1     Index builder
  ensure-interop.ps1      Atomic helper DLL build
  DesktopInterop.cs       Win32 interop source
  doctor.ps1              Environment checks
  self-test.ps1           Dry self-test
  set-profile.ps1         Explicit local profile update
templates/profiles.template.json
VERSION
```

## Scope and limitations

- Supported: Windows desktop `.exe` and `.lnk` targets, including common two-stage launchers inside the installed app directory.
- Not supported in v0.3.0: UWP/Store apps, URLs/browser tabs, macOS, Linux, force-killing processes, and window processes outside the install directory without `-ProcessName`.
- UAC confirmation time and application startup time cannot be automated.
- Tray-only apps with no visible window may require the user to open the app from its tray icon; `close`/`restart` report `close_requested` instead of force-killing when processes remain.

## License

MIT. See [LICENSE](LICENSE).
