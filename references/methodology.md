# Desktop app launching: general experience

Use this as guidance on a new computer, not as a fixed path list. Adapt the order and tools to the actual OS and environment.

1. **Understand the environment first**: OS, shell, permissions, whether the agent is on a sandbox desktop, available compiler/tools, common app sources, and whether the cache directory is writable. Run `doctor.ps1` before setup.
2. **Build a rebuildable index, not a whole-disk exe scan**: index user-launchable apps (Start Menu/Desktop shortcuts + `Get-StartApps` on Windows; app bundles/Info.plist on macOS). Store name, path, arguments, working directory, and elevation hint. Treat the index as cache; rebuild on miss or staleness.
3. **Move reusable preparation off the critical path**: precompile or cache Win32 helpers; do not compile on every launch. If a compiler is unavailable, use a trusted prebuilt fallback or report the blocker.
4. **Prefer lookup and reuse**: resolve `-Name` through the index; if a name is missing or ambiguous, inspect candidates and ask rather than guessing a path. Reuse an existing app instance instead of launching a duplicate.
5. **Keep safety boundaries**: never kill processes, download/install apps, bypass UAC/sandbox, or interpolate untrusted text into shell commands. Let the UAC prompt be the consent boundary. Redirect GUI stdio only into per-call temp files and clean them up.
6. **Use the actual visible window as success**: the first valid visible window is normally the launched app. Users may close it and leave a tray/floating widget; do not treat that as failure or wait forever for a "stable" window.
7. **Troubleshoot with a bounded loop**: observe → classify → one safe recovery → verify → stop or ask. Limit each recovery to one attempt; stop after two failures or if the user must decide.
8. **Be conservative with local learning**: only persist a user-confirmed profile for a special launch chain; validate, back it up, and keep it in the machine-local overlay. Never edit the shared skill during launch.
9. **Respect performance limits**: app startup, UAC confirmation, and first index preparation cannot disappear. The value is removing path search, wrong retries, and state confusion, not claiming every app opens instantly.
