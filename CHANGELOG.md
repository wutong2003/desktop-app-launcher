# Changelog

## 0.3.0

- Added `-Action start|inspect|close|restart` with read-only inspection and graceful close/restart boundaries.
- Added structured JSON status defaults (`retryable`, `suggested_action`, `next_steps`).
- Added atomic file replacement for the index, helper DLL, and local profile updates.
- Added `doctor.ps1`, `self-test.ps1`, and explicit `set-profile.ps1`.
- Added Known Folder paths for Start Menu/Desktop, elevation cache reuse, UAC cancellation status, and regex/process-name safety improvements.
- Reworked `SKILL.md` around normal usage; detailed setup/recovery guidance loads on demand.
- Moved temp logs to per-call files with cleanup on completion and on the next launch.
