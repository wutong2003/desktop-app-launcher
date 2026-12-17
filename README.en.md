# desktop-app-launcher

Help AI agents act like a user who knows this Windows machine: reliably launch, switch to, inspect, gracefully close, and restart desktop applications.

A portable Agent **Skill** for Codex and other agents that can read `SKILL.md`.

Current version: **v0.3.0** · English · [中文（默认）](README.md)

## The problem it solves

When an agent invokes system commands directly, it has to answer the same questions every time: where is the app installed, is it already running, which process owns its window, does it need administrator rights, is slow startup normal, and should a failed attempt be retried?

This skill turns that experience into a stable workflow: **understand the environment, consult the index, launch or reuse the instance, then use a consistent result to decide the next step**. It is not tied to a specific agent framework, and users do not need to memorize commands.

## Typical scenarios

- “Open or switch to a desktop app.”
- “Is this app currently running?”
- “Gracefully close it, or restart it.”
- The app needs administrator rights and a UAC confirmation.
- A two-stage launcher uses a different process for the real window.
- A name is wrong or ambiguous, startup is slow, or several windows match.

## How it works

1. **Build an index**: discover apps from Start Menu/Desktop shortcuts and system app registrations; keep a rebuildable local index.
2. **Resolve a plan**: find the app by name, combine it with machine-local profiles and an elevation preflight.
3. **Launch or reuse**: bring an existing instance forward; launch only when no instance exists.
4. **Confirm and recover**: wait for a valid visible window and return a consistent status; load on-demand recovery prompts with bounded retries when needed.

## Compared with raw agent calls

| Area | Ad-hoc raw calls | This skill |
|---|---|---|
| Finding the app | Search paths every time; easy to guess wrong | Index lookup; explicit handling of ambiguous names |
| Existing instance | Duplicate launches or wrong process guessing | Reuse instances; discover child processes in the install directory |
| Admin rights | Improvise after a failed normal launch | Preflight and go straight through one UAC prompt |
| Close/restart | Risk of killing processes | Graceful close only; no restart while processes remain |
| Failure handling | Each model improvises | Unified statuses, bounded retries, on-demand recovery guidance |
| Machine portability | Hard-coded personal paths leak | Shared package separated from per-machine configuration |

Its value is removing path searches, misjudgments, ineffective retries, and inconsistent state handling, not making an app itself start faster. App initialization and UAC confirmation remain controlled by Windows and the app.

## Requirements

- Windows 10 or Windows 11 (64-bit).
- Uses the built-in Windows PowerShell 5.1 and .NET Framework 4.x; most modern Windows PCs already have everything required.

## Install

Send this directly to an agent that can access GitHub:

> Please fetch and install the `desktop-app-launcher` skill from https://github.com/wutong2003/desktop-app-launcher. Read `SKILL.md` and `BOOTSTRAP_PROMPT.md`, inspect this computer, complete setup and verification as described, and report the result. If anything fails, follow `SELF_HEAL_PROMPT.md`. Do not modify the shared package or write local configuration back to the repository.

The agent reads the skill documentation and handles setup and verification automatically; users do not need to run manual install commands from this README.

## Design principles

- **Portable**: no personal paths, index, logs, or profiles in the shared package.
- **Graceful**: never kill processes, force-close apps, or download/install software automatically.
- **Permission-aware**: never bypass UAC or sandboxes; stop when the user cancels.
- **Readable results**: return consistent status and next-step guidance, not vague prose.
- **Bounded recovery**: one safe recovery per class; stop and explain evidence when user input is needed.

## Scope

- Supported: Windows 10/11 desktop `.exe` and `.lnk` to `.exe`, including common two-stage launchers inside the install directory.
- Not supported in v0.3.0: UWP/Store apps, URLs/browser tabs, macOS, Linux, force-killing, and launchers whose window process cannot be identified.
- Tray-only apps with no visible window report their state instead of being force-killed.

## Skill documentation

- [SKILL.md](SKILL.md): main agent instructions and operating rules
- [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md): new-machine setup prompt
- [SELF_HEAL_PROMPT.md](SELF_HEAL_PROMPT.md): failure self-reminder and recovery prompt
- [references/methodology.md](references/methodology.md): general workflow experience
- [references/troubleshooting.md](references/troubleshooting.md): status playbook

## License

MIT, see [LICENSE](LICENSE).
