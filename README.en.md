# desktop-app-launcher

A Windows desktop application launching and management **Skill** for agents. Instead of running a one-off launch command, it indexes user-facing apps, launches or activates them safely, inspects status, supports graceful close/restart, and returns structured JSON with bounded recovery guidance for permission, name, and window failures.

Current version: **v0.3.0** (Windows 10/11)

Chinese (default): [README.md](README.md)

## What it is

`desktop-app-launcher` is a **portable agent skill**, not a closed plugin tied to one product:

- In Codex, place this repository in the user skills directory; it is discovered as a user-level skill and works through `SKILL.md`, on-demand prompts, and scripts.
- Other agents that can read instruction/skill files can read `SKILL.md`, follow `BOOTSTRAP_PROMPT.md` / `SELF_HEAL_PROMPT.md`, and run the PowerShell scripts.
- Agents without a skill system can use `scripts/` as local CLI tools.

It depends only on Windows 10/11, Windows PowerShell 5.1, and .NET Framework 4.x. It does not depend on Codex-only APIs, Python, Node.js, or network services.

## What it can do

| Capability | Details |
|---|---|
| Local app index | Build a rebuildable index from Start Menu/Desktop shortcuts and `Get-StartApps`; look up apps by name |
| Launch / activate | Reuse an existing instance and try to focus its window; launch only when no instance exists |
| Read-only inspect | `-Action inspect` reports process/window status without launching or stealing focus |
| Graceful close | `-Action close` sends `WM_CLOSE` only; it never force-kills |
| Safe restart | `-Action restart` launches again only after the old processes exit gracefully; returns `close_requested` for tray-resident processes |
| Elevation preflight | Detects administrator requirements from manifests and `AppCompatFlags\Layers`; goes straight to UAC once; canceling UAC stops |
| Two-stage launchers | Detects real window processes inside the install directory, e.g. `Launcher.exe -> QwenWorkCN.exe` or `WorkBuddy.exe -> WorkBuddy-app.exe` |
| Structured results | JSON with `status`, `exit`, `retryable`, `suggested_action`, `next_steps`, PID, window title, and per-stage timings |
| Local specialization | No personal paths in the shared package; `profiles.local.json` stores machine-specific process names/elevation hints with explicit updates and backups |
| Self-checks and recovery | `doctor.ps1`, `self-test.ps1`, `BOOTSTRAP_PROMPT.md`, and `SELF_HEAL_PROMPT.md` guide an agent on a new machine |

## Advantages over raw agent invocations

An agent can call `Start-Process`, process queries, or Win32 APIs directly, but then it must improvise every time. This skill captures the reusable workflow:

| Situation | Raw ad-hoc agent calls | This skill |
|---|---|---|
| Finding an app path | Search directories/shortcuts each time; easy to guess wrong | One-time index; name lookup thereafter |
| App already running | Duplicate launch or wrong window process | Reuses the instance and discovers same-directory child processes |
| Admin-only app | Fails a normal launch, then improvises with UAC | Precomputed elevation hint goes directly through one UAC prompt |
| Wrong/duplicate name | Guesses or fails opaquely | `ambiguous_name` candidates or one index rebuild, then an explicit report |
| Slow startup | Unbounded waiting, killing, or false failure | Bounded wait, `still_starting`, never kills |
| Close/restart | Kills processes and risks data/tray state | Graceful `WM_CLOSE`; restarts only after a graceful exit |
| Diagnostics | Every model improvises retries | Unified statuses + `suggested_action` + on-demand troubleshooting prompts |
| Machine portability | Hard-coded paths leak | Shared package + per-machine `profiles.local.json` overlay |
| Outcome | Free-form prose, unclear success | Stable JSON, bounded retries, explicit stop conditions |

It does not make an application itself start faster, and cannot automate UAC clicks or eliminate a heavy app's initialization. Its value is removing agent-side path searches, failed retries, window confusion, and inconsistent status handling.

## Requirements: Java is not required

- **No Java, JDK, or JRE is required**, and the package does not depend on Python or Node.js.
- It requires Windows PowerShell 5.1 and .NET Framework 4.x that ship with Windows 10/11. `DesktopInterop.dll` is compiled locally in the user cache from the included `DesktopInterop.cs` source using the system `csc.exe`.
- On a stripped or hardened Windows image without `csc.exe`, v0.3.0 has no no-compiler fallback; `doctor.ps1` reports `interop_build_input` as failed instead of silently downloading tools or faking success.

## Install and first-time setup

1. Copy or clone this repository into the Codex user skills directory as `desktop-app-launcher` (or let another agent read the repository structure and follow `SKILL.md`).
2. From the repository root, run with Windows PowerShell 5.1:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\doctor.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\ensure-interop.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\build-app-index.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\self-test.ps1"
```

The first index build checks elevation for every indexed executable and may take tens of seconds. Later rebuilds reuse cached hints. If `csc.exe` is unavailable, `doctor.ps1` reports the blocker instead of faking success.

### Copy-paste prompt for an agent

Send this directly to an agent that can access GitHub:

> Please fetch and install the `desktop-app-launcher` skill from https://github.com/wutong2003/desktop-app-launcher. Read `SKILL.md` and `BOOTSTRAP_PROMPT.md`, inspect this computer, run `scripts\doctor.ps1`, `scripts\ensure-interop.ps1`, `scripts\build-app-index.ps1`, and `scripts\self-test.ps1`, and verify one launch and one status check per `SKILL.md`. If anything fails, follow `SELF_HEAL_PROMPT.md` and report the result. Do not modify the shared skill or write local profiles, index, or logs back to the repository.

## Usage

```powershell
# Launch or activate an app
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Name "Notepad" -TimeoutSeconds 180

# Read-only status check (never launches or focuses)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action inspect -Name "Notepad"

# Graceful close (no force-kill)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action close -Name "Notepad"

# Safe restart (only after graceful exit)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\app-launch.ps1" -Action restart -Name "Notepad"
```

Common options:

- `-AppPath "<exe-or-shortcut>"`: explicit path or app not in the index.
- `-ProcessName "<name>"`: window process outside the installed app directory.
- `-WindowTitlePattern "<regex>"`: disambiguate multiple windows (250ms regex timeout).
- `-Arguments "<args>"`, `-WorkingDirectory "<dir>"`: custom launch parameters.
- `-TimeoutSeconds <5-600>`: bounded window wait; timeout leaves processes running.

Read the JSON before taking another action:

- `started` / `activated` / `window_found` / `restarted` / `running` / `not_running` / `closed` / `close_requested`: report result; do not retry.
- `still_starting`: process is alive; extend wait at most once; never kill or duplicate.
- `not_found_in_index`: one rebuild was already attempted; ask for a path or report not found.
- `ambiguous_name`: show candidates and ask the user.
- `sandbox_desktop`: explain sandbox limitation; rerun once escalated after consent.
- `elevation_cancelled`: stop and report canceled UAC.
- `unsupported_app` / `close_unavailable`: explain scope; do not loop.
- `index_corrupt` / `setup_required` / `error`: run `doctor.ps1`; stop if unresolved.

## Local data and shared package

The shared repo contains no personal paths, index, logs, or profiles. Runtime data lives only in `%LOCALAPPDATA%\codex-app-launcher\`:

- `app-index.json`: rebuildable index
- `DesktopInterop.dll`: locally compiled Win32 helper
- `profiles.local.json`: user-confirmed machine profile overlay (special process name, elevation hint)

Explicit profile update:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "scripts\set-profile.ps1" -Name "MyApp" -Path "C:\Path\To\App.exe" -ProcessName "App"
```

The helper backs up, validates, and atomically replaces the profile. The launch path never writes profiles automatically. Do not copy these local files into the shared repo.

## Safety and generated files

- Never kill processes, auto-download/install apps, or bypass UAC/sandboxes.
- The UAC prompt is the consent boundary; canceling stops the action.
- Persist only under `%LOCALAPPDATA%\codex-app-launcher\`; never write Program Files, PATH, registry, or the shared skill folder.
- Per-call stdout/stderr temp files live under `%TEMP%\codex-app-launcher\` and are removed best-effort; leftovers clear on the next launch of that app.
- Index, DLL, and profile use temporary files plus atomic replacement.

See [SELF_HEAL_PROMPT.md](SELF_HEAL_PROMPT.md) and [references/troubleshooting.md](references/troubleshooting.md) for failure handling, and [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md) for first-run setup.

## Scope and limitations

- Supported: Windows 10/11 desktop `.exe` and `.lnk` to `.exe`, including two-stage launchers inside the install directory.
- Not supported in v0.3.0: UWP/Store apps, URLs/browser tabs, macOS, Linux, force-killing, and window processes outside the install directory without `-ProcessName`.
- UAC confirmation time and application startup time cannot be automated.
- Tray-only apps with no visible window return `close_requested` instead of being force-killed.
- Run a clean Windows 11 VM acceptance pass (normal user, cold cache, non-Chinese locale) before broad public distribution.

## Repository layout

```text
SKILL.md                  Main skill instructions and day-to-day usage
agents/openai.yaml        Skill metadata and implicit invocation policy
BOOTSTRAP_PROMPT.md       On-demand first-run prompt
SELF_HEAL_PROMPT.md       On-demand recovery prompt
references/
  methodology.md          General workflow experience
  troubleshooting.md      Status playbook
scripts/
  app-launch.ps1          Main launcher (start/inspect/close/restart)
  build-app-index.ps1     Index and elevation preflight
  ensure-interop.ps1      Atomic helper DLL build
  DesktopInterop.cs       Win32 interop source
  doctor.ps1              Environment checks
  self-test.ps1           Dry self-test
  set-profile.ps1         Explicit local profile update
templates/profiles.template.json
README.md                 Chinese (default)
VERSION
```

## License

MIT, see [LICENSE](LICENSE).
