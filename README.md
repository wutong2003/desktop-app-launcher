# desktop-app-launcher

一个面向 AI Agent 的 Windows 桌面应用启动与管理 **Skill**。它让 Agent 先理解当前电脑上的应用，再完成可靠的启动、激活、状态检查、优雅关闭和安全重启，并在出现异常时按预设边界自我提醒和恢复。

当前版本：**v0.3.0** · 中文说明（默认）· [English](README.en.md)

## 这是什么

- 一个可移植的 Agent Skill：在 Codex 中放入用户技能目录即可被发现；其他能读取 `SKILL.md` 或指令文件的 Agent 也可以直接使用。
- 不绑定特定 Agent 或插件框架，也不依赖额外运行时；命令、参数、状态和排障均由 `SKILL.md` 与按需文档指导 Agent 执行。
- 通用包不包含个人路径；应用索引、本机 profile 和临时日志只保存在每台电脑自己的用户目录。

## 能做什么

- 从开始菜单、桌面快捷方式和系统应用注册信息建立可重建索引，按名称查找应用。
- 启动或激活应用；已有实例时复用，不重复拉起。
- 只读检查运行状态和可见窗口，不改变焦点、不产生副作用。
- 优雅关闭与安全重启：只发送关闭请求，不强杀进程；旧实例没有退出时不会盲目重新启动。
- 识别常见两级启动器和管理员权限要求，必要时由系统 UAC 提示用户确认。
- 为每次操作返回统一状态与分层结果，并给出按需加载的异常恢复提示。
- 用本机 `profiles.local.json` 保存特殊应用信息，通用包保持干净可分享。

## 相比原生 Agent 直接调用

Agent 原生调用 `Start-Process` 或窗口 API 也能启动应用，但每次都要临时处理路径搜索、重复实例、权限弹窗、窗口归属、启动慢和失败重试，结果质量随模型和当时状态波动。

这个 Skill 把这些经验固化成统一链路：

- **少试错**：先查索引和本机 profile，再启动；名称错误或歧义有明确处理。
- **更可靠**：复用已有实例、识别同目录子进程、正确区分主窗口和托盘/悬浮窗口。
- **有边界**：超时不杀进程，关闭不强制结束，UAC 取消即停止，重试次数受限。
- **更一致**：跨 Agent 返回统一结果，失败时按同一套提示词和规则恢复。
- **可迁移**：共享包不含个人配置，本机特化只写本地 overlay。

它不会让应用自身启动得更快，也不能自动化 UAC 点击；价值在于消除 Agent 侧的搜索、误判、无效重试和状态混乱。

## 环境要求

- Windows 10 或 Windows 11（64 位）。
- 使用系统自带的 Windows PowerShell 5.1 与 .NET Framework 4.x；大多数新 Windows 电脑已具备，无需额外安装运行时。

## 安装

把下面这段直接发给能够访问 GitHub 的 Agent：

> 请从 https://github.com/wutong2003/desktop-app-launcher 获取并安装 `desktop-app-launcher` Skill。阅读仓库里的 `SKILL.md` 和 `BOOTSTRAP_PROMPT.md`，按其中的要求检查当前电脑环境、完成初始化与验证，并报告结果；遇到问题按 `SELF_HEAL_PROMPT.md` 处理。不要修改共享包，也不要把本机配置写回仓库。

Agent 会读取 Skill 内的说明并自行完成后续工作；本仓库不要求用户手工记忆或执行安装命令。

## 适用范围

- 支持：Windows 10/11 桌面 `.exe` 以及指向 `.exe` 的 `.lnk`，包括常见安装目录内的两级启动器。
- 暂不支持：UWP/Store 应用、URL/浏览器标签页、macOS、Linux、强制结束进程，以及窗口进程位于安装目录外且无法识别的情况。
- 应用自身启动很慢、用户需要在 UAC 弹窗中点击确认、应用只驻留托盘而没有可见窗口时，Skill 会如实报告边界，不会绕过或强杀。

## Skill 文档

- [SKILL.md](SKILL.md)：Agent 的主工作说明与运行规则
- [BOOTSTRAP_PROMPT.md](BOOTSTRAP_PROMPT.md)：新电脑初始化提示
- [SELF_HEAL_PROMPT.md](SELF_HEAL_PROMPT.md)：启动失败时的自我提醒与恢复
- [references/troubleshooting.md](references/troubleshooting.md)：状态与故障处理
- [references/methodology.md](references/methodology.md)：通用经验与方法

## License

MIT，见 [LICENSE](LICENSE)。
