# Bootstrap Prompt：在新电脑上部署 desktop-app-launcher

你正在一台新电脑上配置 `desktop-app-launcher`。按以下步骤执行并向用户报告结果。不要修改共享 Skill 包；不要把本机路径、profile 或日志写回包目录。

以下是指导性流程，不是固定命令或路径模板。请先观察当前电脑的实际环境，再选择安全、等价的执行方式；遇到环境中没有的情况，按目标和边界自行调整。

1. 阅读 `SKILL.md`，确认当前平台。v0.2 只正式支持 Windows 10/11；如果是 macOS，停止正式安装，只能标记为实验分支并说明尚未验证。不要假装支持。
2. 运行：
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\doctor.ps1
   ```
   记录返回的 JSON。不要用一次性修复掩盖 `doctor` 已经指出的阻塞问题。
3. 如果 `interop_build_input` 失败：
   - 运行 `scripts\ensure-interop.ps1`。
   - 如果缺少 `csc.exe` 且包内没有可信发布方提供的预编译 DLL，停止并告诉用户缺少什么；不要擅自下载或安装工具。
4. 如果索引缺失或损坏，运行：
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts\build-app-index.ps1
   ```
   首次权限扫描可能需要几十秒，先告知用户预计等待；不要为此提前启动其他应用。索引失败时报告错误和路径，不要反复循环。
5. 运行 `scripts\self-test.ps1`；如需测试特定名称，使用 `-Name "<应用名>"`。确认 `status=pass`。
6. 请用户指定一个要测试的应用，按 `SKILL.md` 用 `-Name` 调用 `scripts\app-launch.ps1`。如果失败，转入 `SELF_HEAL_PROMPT.md` 的流程。
7. 只有在用户明确确认后，才修改本机 profile：
   - 先说明发现的事实和要写入的字段；
   - 调用 `scripts\set-profile.ps1 -Name "<名称>" -Path "<exe路径>" [-ProcessName "<进程名>"] [-RequiresElevation]`；
   - 脚本会备份、校验 JSON 并原子替换 `%LOCALAPPDATA%\codex-app-launcher\profiles.local.json`；不要手改共享包中的 `SKILL.md`、`templates/` 或脚本。
8. 最终报告包含：系统/版本、`doctor` 结果、索引应用数、`self-test` 结果、实际启动测试结果、新增本机 profile（如有）、仍未解决的 blocker 和下一步。

边界：不下载/安装应用，不杀进程，不绕过 UAC/沙箱/安全软件，不把猜测当成事实。无法安全解决时停止并请求用户输入。
