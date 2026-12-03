# OMP Desktop

原生 macOS 27 桌面客户端。SwiftUI + AppKit，系统 Liquid Glass，参照提供的 DSH 工作区布局。

![原生界面预览](docs/interface.png)

## 使用

打开 `dist/OMP-macOS-arm64.dmg`，将 OMP 拖入 Applications，再打开 App 并选择项目文件夹。也提供 ZIP 版本。在「设置 → 模型账户」保存 API Key 或登录 OAuth 账户，再选择模型即可开始。

运行 App 不需要安装 OMP、Node、Bun 或 Rust。桌面端直接创建上游 SDK 会话，使用从本工程源码编译并内置于 `Contents/Helpers/omp-engine` 的引擎。上游核心保留 TypeScript / Rust；界面由原生 SwiftUI / AppKit 构建。

## 已接通的功能

- 多工作区、会话搜索 / 置顶 / 重命名、JSONL 导入、Markdown 导出、关闭后恢复。
- 流式对话、模型选择、思考强度、计划模式、停止、后续消息队列、上下文整理。
- 工具参数与输出卡片、错误显示、审批、多问题回答、扩展交互表单。
- 文件 / 图片附件、拖入文件、文件浏览与预览、Git 差异、内置 shell。
- 子 Agent 状态 / 停止、任务面板、技能与指令搜索、MCP 与扩展加载。
- 原生 API Key 保存入口和 OAuth 登录交互。凭据通过私有管道交给 SDK 加密保存。
- 深色 / 浅色 / 系统主题、中文输入法、撤销、降低动态效果适配。

`⌘N` 新会话，`⌘O` 工作区，`⌘K` 指令，`⌘,` 设置，`⌘.` 停止；Return 发送，Shift+Return 换行。

## 源码集成

上游：[can1357/oh-my-pi](https://github.com/can1357/oh-my-pi)，版本 19.4.1。用户提供的源码快照位于 `upstream/oh-my-pi`，原始文件树指纹记录在 `upstream/source.json`。源码归档不含 Git 元数据，因此使用真实 snapshot SHA-256，不伪造 Git commit。

`Engine/session-host.ts` 使用 `createAgentSession` 创建会话，原有 RPC 模块仅承担进程间传输。上游 worker 调度器抽为共享模块，保留子 Agent、JS eval 子进程、原生 shell 和后台任务的重新进入机制。没有本机 OMP 路径探测或 CLI 回退。

应用数据独立保存在 `~/Library/Application Support/OMPDesktop/`：会话索引、Agent 凭据与配置、原生模块缓存和日志均不依赖本机 OMP 安装的数据。

## 构建

构建机需要 macOS 27 SDK、Swift 6.2+。准备脚本在工程内安装 Bun 1.4.4、上游指定的 Rust 工具链和源码依赖，通过 Homebrew 安装缺少的 CMake / Ninja / pkgconf。

```sh
# 已导入源码时，准备构建依赖（需要联网）：
zsh scripts/bootstrap-build.sh
# 完整构建并验证内置引擎，然后打包：
zsh scripts/build.sh
# 只重新编译 UI 并打包已验证的引擎：
zsh scripts/package.sh
# 从已验证的 ZIP 单独生成安装镜像：
zsh scripts/dmg.sh
# 原生客户端回归测试：
zsh scripts/test.sh
# 加上真实引擎的客户端集成测试：
OMP_TEST_ENGINE="$PWD/.build/engine/omp-engine" zsh scripts/test.sh
```

构建产物：`dist/OMP-macOS-arm64.zip`、`dist/OMP-macOS-arm64.dmg` 及其 SHA-256 校验文件（`dist/` 不保留可启动的 `.app` 副本，避免它和 `/Applications` 中的安装版同时出现在应用列表）。在系统临时目录签名并进行严格校验后归档，避开 Documents 的 File Provider 元数据对签名检查的影响。应用采用本地 ad-hoc 签名；公开分发前需要 Developer ID 签名与公证。

N-API 构建暂存目录已迁至系统临时目录，修正 Rust 编译成功后发布 `.node` 文件时出现的 `Filesystem transaction file changed while it was read` 错误。

## 验证

- 原生客户端 15 项 Swift Testing 回归测试与 1 项真实内置引擎集成测试通过，包含版本比较、UTF-8、审批等待、工具失败、索引恢复、进程 RPC、大消息输入和分片输出。
- 上游 coding-agent 及其导入图 5,946 个 TypeScript 文件类型检查通过。
- 实际编译后的内置引擎通过子 Agent worker、JS eval 子进程验证。
- 实际引擎通过独立会话、工作区 shell 执行、超过 1 MiB 的请求与分片历史、持久化和重新启动恢复测试。
- 从应用自己的原生视图导出并检查欢迎页布局。

验证未使用真实提供商付费推理。OAuth 的外部网站登录、所有第三方 MCP / 扩展组合与长期大型项目性能仍需在相应账户和环境下验证。尚未增加独立自动化任务调度器、语音或原生会话分支树。

## 更新与发布

「设置 → 更新」可开关每日自动检查，或手动查询 `callum-albert/Opm` 的最新 GitHub 正式 Release。发现更新后展示版本及发布说明，提供 DMG 下载入口。安装由用户将新版 App 拖入应用程序完成。自动检查不静默安装；预发布版本不会作为正式更新提示。仓库必须公开可读取 Releases API。

后续迭代已获用户授权，验证后直接推送并发布新版本。更新 Info.plist 版本与 release-notes/vX.Y.Z.md、重新打包后运行 `zsh scripts/publish.sh`。脚本不会强制覆盖远端历史或已有 Release。安装包与校验文件见 [GitHub Releases](https://github.com/callum-albert/Opm/releases)。
