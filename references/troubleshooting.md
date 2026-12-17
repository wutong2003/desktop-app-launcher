# Desktop App Launcher troubleshooting

Load only after a non-success result or when the user asks for diagnosis. Read `status`, `exit`, `retryable`, `suggested_action`, `message`, `profile_applied`, and `requires_elevation` before acting.

## Status playbook

| Status | Meaning | Safe action | Stop condition |
|---|---|---|---|
| `started` / `activated` / `window_found` / `restarted` | Start/activate/restart succeeded | Report result; do not relaunch | Done |
| `running` / `not_running` | Read-only inspect result | Report process/window facts | Done |
| `closed` | Graceful close completed | Report closed | Done |
| `close_requested` | Close signal sent, processes remain (tray/background) | Report that no force kill was done | Done |
| `close_unavailable` | No visible window to close | Report; do not force kill | Done |
| `still_starting` | Process alive, no window before timeout | Check process still alive; extend wait once if justified | Still no window after one extension |
| `not_found` | Path resolved but process not running | Report; one bounded log/diagnostic check | Do not loop |
| `not_found_in_index` | No match after one automatic index rebuild | Ask for an exact path or report not installed | Do not guess or install |
| `ambiguous_name` | Multiple app candidates | Show names and paths; ask user | User chooses |
| `sandbox_desktop` | Sandbox desktop cannot see user windows | Ask user; rerun once escalated | Permission denied or user declines |
| `elevation_cancelled` | User canceled UAC | Report cancel and stop | Immediately |
| `unsupported_app` | UWP/Store, non-exe, or unsupported target | Explain scope; suggest native method | Do not retry |
| `index_corrupt` | Index unreadable after one rebuild | Report index path; suggest rebuild/doctor | One rebuild failed |
| `setup_required` | Helper or index setup missing | Run `doctor.ps1`; follow its suggested actions | Still blocked |
| `error` | Unexpected failure | Report bounded evidence; stop | No blind retry |

## Rules

- Never kill processes, download/install apps, bypass UAC/sandbox, or interpolate untrusted input into shell commands.
- For a name miss, use `-Action inspect` only to inspect; do not use a side-effecting launch as a probe.
- For diagnosis use `-Action inspect -Name "<name>"` (read-only) instead of default `start`.
- Only one safe recovery per failure; after two failures or when user input is required, stop and report facts.
- Profile updates are explicit user actions: after confirmation use `scripts\set-profile.ps1`; it backs up and atomically replaces `%LOCALAPPDATA%\codex-app-launcher\profiles.local.json`. The launcher never writes profiles automatically.
- Detailed general experience is in `references/methodology.md`; do not load it for routine successful launches.
