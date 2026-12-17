# desktop-app-launcher

A Windows desktop application launching and management **Skill** for AI agents. It lets an agent understand the apps on a machine, then reliably launch, activate, inspect, gracefully close, or safely restart them, with bounded self-guided recovery when something goes wrong.

Current version: **v0.3.0** · English · [中文（默认）](README.md)

## What it is

- A portable Agent Skill: place it in a Codex user skills directory for discovery, or let any agent that can read `SKILL.md` or instruction files use it.
- It is not tied to a specific plugin framework or extra runtime; commands, parameters, statuses, and troubleshooting live in `SKILL.md` and on-demand references.
- The shared package contains no personal paths; app indexes, local profiles, and temporary logs stay in each machine's user directory.

## What it can do

- Build a rebuildable index from Start Menu/Desktop shortcuts and registered system apps; find apps by name.
- Launch or activate an app, reusing an existing instance instead of duplicating it.
- Read-only inspection of running processes and visible windows, without changing focus.
- Graceful close and safe restart: sends a close request without force-killing; relaunches only after the old instance exits.
- Handles common two-stage launchers and administrator permission requirements, asking the user to confirm through the system UAC prompt when needed.
- Returns a consistent status and staged timing result, with on-demand recovery guidance for failures.
- Stores special app details in a machine-local `profiles.local.json`, keeping the shared package clean.

## Why use it instead of raw agent calls

An agent can call `Start-Process` or raw window APIs directly, but then it must improvise path lookup, duplicate-instance handling, permission prompts, window ownership, slow startup, and retries on every run.

This skill codifies that workflow:

- **Less trial and error**: look up the index and local profile first; handle wrong or ambiguous names explicitly.
- **More reliable**: reuse existing instances, discover same-directory child processes, distinguish real windows from tray/floating widgets.
- **Bounded behavior**: never kill on timeout, never force-kill on close, stop when UAC is canceled, limit retries.
- **Consistent across agents**: one structured result contract and one recovery playbook.
- **Portable**: no personal data in the shared package; local specialization stays in the machine overlay.

It does not make an app itself start faster or automate UAC clicks. Its value is removing agent-side searches, misjudgments, ineffective retries, and inconsistent state handling.

## Requirements

- Windows 10 or Windows 11 (64-bit).
- Uses the built-in Windows PowerShell 5.1 and .NET Framework 4.x; most modern Windows PCs already have everything required.

## Install

Send this directly to an agent that can access GitHub:

> Please fetch and install the `desktop-app-launcher` skill from https://github.com/wutong2003/desktop-app-launcher. Read `SKILL.md` and `BOOTSTRAP_PROMPT.md`, inspect this computer, complete setup and verification as described, and report the result. If anything fails, follow `SELF_HEAL_PROMPT.md`. Do not modify the shared package or write local configuration back to the repository.

The agent reads the instructions inside the skill and handles the setup itself; users do not need to memorize or run manual commands from this README.

## Scope

- Supported: Windows 10/11 desktop `.exe` targets and `.lnk` shortcuts to `.exe`, including common two-stage launchers inside the install directory.
- Not supported in v0.3.0: UWP/Store apps, URLs/browser tabs, macOS, Linux, force-killing processes, and window processes outside the install directory that cannot be identified.
- When an app itself starts slowly, requires a UAC click, or only has a tray icon with no visible window, the skill reports the boundary instead of bypassing or force-killing.

## Skill documentation

- [SKILL.md](SKILL.md): main agent instructions and operating rules
- [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md): new-machine setup prompt
- [SELF_HEAL_PROMPT.md](SELF_HEAL_PROMPT.md): failure self-reminder and recovery prompt
- [references/troubleshooting.md](references/troubleshooting.md): status playbook
- [references/methodology.md](references/methodology.md): general workflow experience

## License

MIT, see [LICENSE](LICENSE).
