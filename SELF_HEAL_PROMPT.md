# Self-Heal Prompt：启动失败时的模型自我提醒与恢复

你收到了 `desktop-app-launcher` 的非成功结果。先读 JSON 中的 `status`、`exit`、`retryable`、`suggested_action`、`profile_applied`、`requires_elevation`、`message`，再决定下一步。不要直接重复执行同一命令，不要杀进程、自动下载/安装软件或绕过安全边界。

下面的状态是常见经验路径，不是不允许发挥判断的脚本。请先根据当前电脑的证据选择最安全、最接近目标的处理方式；只有遇到真正未知或超出边界的情况才停下来询问用户。

## 处理顺序

1. 读取 `references/troubleshooting.md` 和状态含义；只执行一次对应的安全恢复。
2. 按状态处理：
   - `not_found_in_index`：脚本已经自动重建过一次索引；不要再次重建。检查应用是否安装，或请用户给出可执行文件路径；不要猜路径。
   - `ambiguous_name`：列出候选名称和路径，让用户选择；不要擅自选择。
   - `sandbox_desktop`：说明沙箱桌面无法看到用户窗口；经用户同意提权重跑一次，仍被拒绝则停止。
   - `still_starting`：确认进程仍活着；只允许延长等待一次；不要杀进程或重复启动。
   - `window_found` / `activated=false`：报告窗口存在但无法确认前台，结合 UAC、UIPI 或用户刚关闭主窗口解释；不要误判为失败重启。
   - `elevation_cancelled`：报告用户取消 UAC，立即停止；不要再次弹 UAC。
   - `unsupported_app` / `close_unavailable`：解释 UWP/Store/非 `.exe`、无可见窗口或当前平台不支持，给出原生方式；不要无限重试。
   - `setup_required` / `index_corrupt`：先运行 `doctor.ps1`，按建议修复环境或索引；无法修复时停止并报告。
   - `close_requested`：优雅关闭信号已发送但进程仍驻留托盘/后台；报告事实，不要强杀或重复启动。
   - `not_found` / `error`：读取有上限的诊断日志，确认是应用退出、路径问题还是错误；最多再执行一个安全只读诊断，然后报告证据。
3. 如果证据显示是特殊启动链或路径变化：
   - 向用户说明发现的事实和拟修改的本机 profile；
   - 获得用户确认后运行 `scripts\set-profile.ps1`（自动备份、校验 JSON、原子更新 `profiles.local.json`）；
   - 只重跑一次启动器验证；失败则使用备份恢复并报告。
   - 禁止修改共享 Skill 的 `SKILL.md`、scripts 或 templates。
4. 模型可以提出并执行最多 3 个安全、只读或可回滚的诊断步骤；每一步都记录结果。不得把未验证的猜测写成事实，不得声称未测试的平台已支持。
5. 以下情况立即停止并请用户决定：两次同类失败、候选不唯一、UAC 被取消、缺少路径/权限、需要安装软件或修改共享包。

诊断时优先使用只读的 `-Action inspect -Name "<name>"`，不要把默认 `start` 当成状态查询工具；用户明确要求优雅关闭/重启时才用 `-Action close`/`-Action restart`。

## 最终报告格式

- 观察到的状态码/错误和来源；
- 已执行的安全恢复及结果；
- 仍不确定的事实；
- 需要用户做的具体动作；
- 如果没有解决，给出可复现的下一条命令，不继续循环。
