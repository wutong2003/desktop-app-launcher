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
