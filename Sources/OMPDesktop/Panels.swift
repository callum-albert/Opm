import SwiftUI
import AppKit

struct Inspector: View {
    @Bindable var store: AppStore
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("工作区").font(.system(size: 13, weight: .semibold)); Spacer(); IconButton(icon: "xmark", help: "关闭检查器") { store.showInspector = false } }.padding(.horizontal, 18).frame(height: 52)
            Picker("检查器", selection: $store.inspectorTab) { Text("文件").tag(0); Text("任务").tag(1); Text("终端").tag(2) }.pickerStyle(.segmented).padding(.horizontal, 15).padding(.bottom, 15)
            Divider().opacity(0.4)
            switch store.inspectorTab {
            case 0: files
            case 1: tasks
            default: terminal
            }
        }.background(.bar).overlay(alignment: .leading) { Rectangle().fill(.primary.opacity(0.07)).frame(width: 0.5) }
    }
    private var files: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { IconButton(icon: "arrow.up", help: "上一级") { if let p = store.browsingPath, p.path != store.currentWorkspace?.path { store.browse(p.deletingLastPathComponent()) } }; Text(store.browsingPath?.lastPathComponent ?? "文件").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1); Spacer(); IconButton(icon: "arrow.clockwise", help: "刷新") { store.browse(store.browsingPath) } }.padding(.horizontal, 10).padding(.vertical, 5)
            ScrollView { LazyVStack(spacing: 0) { ForEach(store.fileNodes) { node in
                HStack(spacing: 9) { Button { store.openFile(node) } label: { HStack { Image(systemName: node.directory ? "folder" : "doc.text").foregroundStyle(node.directory ? Color.accentColor : Color.secondary); Text(node.name).font(.system(size: 11)).lineLimit(1); Spacer() }.contentShape(Rectangle()) }.buttonStyle(.plain)
                    if !node.directory { Button { store.attachments.append(Attachment(url: node.url)) } label: { Image(systemName: "plus").font(.system(size: 10)).foregroundStyle(.tertiary) }.buttonStyle(.plain).help("加入上下文") }
                }.padding(.horizontal, 18).frame(height: 31)
            } } }
            Divider().opacity(0.4)
            Button { store.showDiff() } label: { Label("查看 Git 变更", systemImage: "point.3.connected.trianglepath.dotted").font(.system(size: 12)).frame(maxWidth: .infinity).padding(16) }.buttonStyle(.plain).disabled(!store.connected)
        }.onAppear { store.browse() }
    }
    private var tasks: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.todos.isEmpty && store.subagents.isEmpty { ContentUnavailableView("暂无任务", systemImage: "checklist", description: Text("Agent 的计划和子任务会出现在这里。")) }
                ForEach(Array(store.todos.enumerated()), id: \.offset) { _, phase in
                    Text(phase["name"].string.isEmpty ? phase["title"].string : phase["name"].string).font(.system(size: 12, weight: .medium))
                    ForEach(Array(phase["tasks"].array.enumerated()), id: \.offset) { _, todo in Label(todo["content"].string.isEmpty ? todo["text"].string : todo["content"].string, systemImage: todo["status"].string == "completed" ? "checkmark.circle.fill" : "circle").font(.system(size: 11)).foregroundStyle(.secondary) }
                }
                ForEach(Array(store.subagents.enumerated()), id: \.offset) { _, agent in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(agent["agent"].string, systemImage: "person.crop.circle.badge.clock").font(.system(size: 12, weight: .medium))
                        Text(agent["description"].string).font(.system(size: 11)).foregroundStyle(.secondary)
                        HStack { Text(agent["status"].string).font(.system(size: 10)).foregroundStyle(.tertiary); Spacer(); Button("停止") { store.command("cancel_subagent", ["subagentId": agent["id"]]) }.font(.system(size: 10)) }
                    }.padding(12).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
                }
            }.padding(16)
        }.onAppear { store.refreshAgents(); store.refreshState() }
    }
    private var terminal: some View {
        VStack(spacing: 0) {
            ScrollView { Text(store.terminalOutput.isEmpty ? "运行工作区命令。\n命令由 OMP shell 执行。" : store.terminalOutput).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14) }.defaultScrollAnchor(.bottom)
            Divider().opacity(0.4)
            HStack { Text("❯").foregroundStyle(.tertiary); TextField("输入命令", text: $store.terminalCommand).textFieldStyle(.plain).font(.system(size: 11, design: .monospaced)).onSubmit(store.runTerminal); if store.terminalBusy { Button { store.command("abort_bash") } label: { Image(systemName: "stop.fill") }.buttonStyle(.plain) } else { Button(action: store.runTerminal) { Image(systemName: "return") }.buttonStyle(.plain).disabled(!store.connected) } }.padding(14)
        }
    }
}
struct PreviewSheet: View {
    @Bindable var store: AppStore
    var body: some View {
        VStack(spacing: 0) {
            HStack { Image(systemName: "doc.text"); Text(store.previewTitle).font(.headline); Spacer(); Button("完成") { store.previewTitle = "" }.keyboardShortcut(.cancelAction) }.padding(20)
            Divider()
            ScrollView([.horizontal, .vertical]) { Text(store.preview).font(.system(size: 11, design: .monospaced)).lineSpacing(4).textSelection(.enabled).padding(20).frame(maxWidth: .infinity, alignment: .leading) }
        }.frame(width: 780, height: 560)
    }
}
struct SettingsView: View {
    @Bindable var store: AppStore
    @ViewState private var keyProvider = "deepseek"
    @ViewState private var apiKey = ""
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text("设置").font(.system(size: 19, weight: .semibold)); Spacer(); Button("完成") { store.showSettings = false }.keyboardShortcut(.cancelAction) }.padding(24)
            TabView(selection: $store.settingsTab) {
                general.tabItem { Label("通用", systemImage: "slider.horizontal.3") }.tag(0)
                accounts.tabItem { Label("模型账户", systemImage: "person.crop.circle") }.tag(1)
                extensions.tabItem { Label("技能与扩展", systemImage: "puzzlepiece.extension") }.tag(2)
                UpdateSettings(updater: store.updater).tabItem { Label("更新", systemImage: "arrow.down.circle") }.tag(4)
                diagnostics.tabItem { Label("诊断", systemImage: "waveform.path.ecg") }.tag(3)
            }.padding(.horizontal, 18).padding(.bottom, 20)
        }.frame(width: 640, height: 520)
    }
    private var general: some View {
        Form {
            Section("外观") { Picker("主题", selection: $store.appearance) { Text("跟随系统").tag("system"); Text("深色").tag("dark"); Text("浅色").tag("light") }.onChange(of: store.appearance) { _, v in UserDefaults.standard.set(v, forKey: "appearance") } }
            Section("内置 Agent 引擎") {
                LabeledContent("集成方式", value: "上游源码 SDK")
                LabeledContent("引擎版本", value: store.engineManifest["version"].string.isEmpty ? "尚未构建" : store.engineManifest["version"].string)
                LabeledContent("源码版本", value: String(store.engineManifest["revision"].string.prefix(12)))
                Button("重新连接内置引擎", action: store.connect).disabled(store.busy)
            }
            Section("会话") { HStack { Button("导入 OMP 会话…", action: store.importSession); Button("导出 Markdown…", action: store.exportMarkdown).disabled(store.messages.isEmpty) } }
        }.formStyle(.grouped)
    }
    private var accounts: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text("提供商账户").font(.headline); Spacer(); Button("刷新", action: store.loadProviders).disabled(!store.connected) }.padding(.top, 18)
            VStack(alignment: .leading, spacing: 9) {
                Text("API Key").font(.system(size: 12, weight: .semibold))
                HStack {
                    TextField("提供商 ID，如 deepseek / openai", text: $keyProvider).frame(width: 220)
                    SecureField("输入 API Key", text: $apiKey)
                    Button(store.savingCredential ? "保存中…" : "保存") { store.saveAPIKey(provider: keyProvider, key: apiKey); apiKey = "" }
                        .disabled(apiKey.isEmpty || keyProvider.isEmpty || store.busy || store.savingCredential)
                }.textFieldStyle(.roundedBorder)
                Text("凭据通过私有管道写入内置引擎的加密凭据库。").font(.system(size: 10)).foregroundStyle(.tertiary)
            }.padding(13).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            if store.providers.isEmpty { ContentUnavailableView("连接 OMP 后查看账户", systemImage: "key", description: Text("使用应用内置引擎登录。凭据保存在本应用的数据目录。")) }
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(Array(store.providers.enumerated()), id: \.offset) { _, p in
                    HStack { VStack(alignment: .leading, spacing: 4) { Text(p["name"].string).font(.system(size: 12, weight: .medium)); Text(p["authenticated"].bool ? "已登录" : p["id"].string).font(.system(size: 10)).foregroundStyle(.secondary) }; Spacer(); Button(p["authenticated"].bool ? "重新登录" : "登录") { store.command("login", ["providerId": p["id"]]); store.showSettings = false }.disabled(!p["available"].bool) }.padding(12); Divider().opacity(0.4)
                } }
            }
        }.padding(.horizontal, 18).onAppear { if store.connected { store.loadProviders() } }
    }
    private var extensions: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("沿用你的 OMP 能力").font(.headline)
            Text("内置引擎从应用数据目录与当前工作区加载技能、规则、MCP 和扩展。使用 / 指令调用已加载的能力。").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(6)
            HStack { Button("打开 OMP 配置目录") { try? FileManager.default.createDirectory(at: store.agentDirectory, withIntermediateDirectories: true); NSWorkspace.shared.open(store.agentDirectory) }; Button("查看可用指令") { store.showSettings = false; store.showPalette = true } }
            Divider()
            Text("安装与管理").font(.system(size: 12, weight: .semibold))
            Text("技能与 MCP 配置保存在应用的 Agent 目录。修改配置后重新连接以载入。").font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(5)
            Spacer()
        }.padding(24)
    }
    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Label(store.connected ? "引擎已连接" : "引擎未连接", systemImage: "circle.fill").font(.system(size: 12)); Spacer(); Button("重新连接", action: store.connect).disabled(store.busy) }
            ScrollView { Text(store.diagnostics.isEmpty ? "暂无引擎诊断信息。" : store.diagnostics).font(.system(size: 10, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
        }.padding(20)
    }
}
struct CommandPalette: View {
    @Bindable var store: AppStore
    @ViewState private var query = ""
    private var commands: [JSON] { store.availableCommands.filter { query.isEmpty || $0["name"].string.localizedCaseInsensitiveContains(query) || $0["description"].string.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Image(systemName: "magnifyingglass").foregroundStyle(.secondary); TextField("搜索指令、技能或操作…", text: $query).textFieldStyle(.plain); Button { store.showPalette = false } label: { Text("esc").font(.system(size: 10)).foregroundStyle(.tertiary) }.buttonStyle(.plain) }.padding(20)
            Divider()
            ScrollView {
                LazyVStack(spacing: 2) {
                    action("新建会话", icon: "square.and.pencil", shortcut: "⌘ N", action: store.newConversation)
                    action("打开工作区", icon: "folder", shortcut: "⌘ O", action: store.chooseWorkspace)
                    action("整理上下文", icon: "arrow.triangle.2.circlepath", shortcut: "") { store.command("compact") }
                    action("查看 Git 变更", icon: "point.3.connected.trianglepath.dotted", shortcut: "", action: store.showDiff)
                    action("设置", icon: "gearshape", shortcut: "⌘ ,") { store.showSettings = true }
                    if !commands.isEmpty { Text("OMP 指令").font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.top, 18) }
                    ForEach(Array(commands.enumerated()), id: \.offset) { _, c in
                        Button { store.draft = "/" + c["name"].string + " "; store.showPalette = false } label: {
                            VStack(alignment: .leading, spacing: 4) { Text("/" + c["name"].string).font(.system(size: 12, weight: .medium, design: .monospaced)); Text(c["description"].string).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading).padding(12).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(8)
            }
        }.frame(width: 550, height: 430)
    }
    private func action(_ title: String, icon: String, shortcut: String, action: @escaping () -> Void) -> some View {
        Group { if query.isEmpty || title.localizedCaseInsensitiveContains(query) {
            Button { store.showPalette = false; action() } label: { HStack(spacing: 12) { Image(systemName: icon).foregroundStyle(.secondary).frame(width: 18); Text(title).font(.system(size: 12)); Spacer(); Text(shortcut).font(.system(size: 10)).foregroundStyle(.tertiary) }.padding(12).contentShape(Rectangle()) }.buttonStyle(.plain)
        } }
    }
}
