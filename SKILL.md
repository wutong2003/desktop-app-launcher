---
name: desktop-app-launcher
description: "Launch, activate, inspect, restart, or gracefully close a Windows desktop application and report structured JSON status. Use when asked to open, show, focus, check whether running, gracefully close, or restart a Windows desktop app, or diagnose launch failures. Do not use for URLs, web apps, UWP/Store apps, force-killing processes, or non-Windows systems in this version."
---

# Desktop App Launcher

## Normal use

Run with Windows PowerShell 5.1 from this skill directory. Prefer `-Name`:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Name "<application name>" -TimeoutSeconds 180
```

| User intent | Command |
|---|---|
| Launch or bring to front | `-Name "<name>"` (default `-Action start`) |
| Check running/window status without launching | `-Action inspect -Name "<name>"` |
| Close gracefully | `-Action close -Name "<name>"` |
| Restart | `-Action restart -Name "<name>"` |

Common options:

- `-AppPath "<exe-or-shortcut>"` when the app is not indexed, the name is ambiguous, or the user supplied a path.
- `-ProcessName "<name>"` when the real window process is outside the install directory.
- `-WindowTitlePattern "<regex>"` when several windows match.
- `-Arguments "<args>"` and `-WorkingDirectory "<dir>"` for custom launches.
- `-TimeoutSeconds <5-600>` (default 180). A timeout leaves the process running; it never kills or relaunches.

How the actions behave:

- `start` launches if needed, otherwise reuses the existing instance and tries to activate its window.
- `inspect` is read-only: it checks processes and visible windows, never launches or changes focus.
- `close` sends `WM_CLOSE` to visible windows only. It cannot force-kill; if tray/background processes remain, it returns `close_requested`.
- `restart` sends the same graceful close, waits up to 5 seconds for processes to exit, and launches only if they exited. Otherwise it returns `close_requested` and does not duplicate the app.

Read the JSON first:

- `started` / `activated` / `window_found` / `restarted` / `running` / `not_running` / `closed` / `close_requested`: report the result; do not retry.
- `still_starting`: process is alive; wait longer at most once; never kill or launch a duplicate.
- `not_found_in_index`: index was already rebuilt once; ask for a path or report not found; do not install or guess.
- `ambiguous_name`: show candidates and ask the user.
- `sandbox_desktop`: explain sandbox limitation; only after user consent rerun once with escalated permissions.
- `elevation_cancelled`: report that UAC was canceled; do not retry automatically.
- `unsupported_app` / `close_unavailable`: explain the supported scope; do not loop.
- `index_corrupt` / `setup_required` / `error`: run `scripts\doctor.ps1`; if not fixed after one safe step, stop and report evidence.

## Hard rules and generated files

- Never kill processes, download/install software, bypass UAC/sandbox, or send untrusted text through a shell.
- The UAC prompt is the user's consent boundary; canceling it stops the action.
- Do not automatically write profile files during launch. The optional local profile is `%LOCALAPPDATA%\codex-app-launcher\profiles.local.json`; after user confirmation use `scripts\set-profile.ps1` (backup, JSON validation, atomic replace), or edit it manually with the same safeguards.
- Persist data only under `%LOCALAPPDATA%\codex-app-launcher\`. Per-call stdout/stderr temp files under `%TEMP%\codex-app-launcher\` are removed best-effort when the call finishes; if the child still holds a handle, the next launch of that app clears the leftover files. Never write into Program Files, the shared skill folder, PATH, or the registry without explicit user request.

## First run or failure

On a new computer, read `BOOTSTRAP_PROMPT.md` only when setting up; run `doctor.ps1`, `ensure-interop.ps1`, `build-app-index.ps1`, `self-test.ps1`. If the index is missing, the launcher builds it once. Detailed experience is in `references/methodology.md`; on non-success status read `SELF_HEAL_PROMPT.md` and `references/troubleshooting.md`. Do not load these references for routine successful launches.

## Scope

Supported: Windows desktop `.exe` and `.lnk` resolving to `.exe`, including two-stage launchers inside the same installed app directory. Not supported: UWP/Store apps, URLs/browser tabs, macOS, Linux, force-killing, and window processes outside the install directory without `-ProcessName`.
