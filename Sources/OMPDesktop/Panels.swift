import SwiftUI
import AppKit

struct Inspector: View {
    @Bindable var store: AppStore
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("工作区").font(.system(size: 13, weight: .semibold)); Spacer(); IconButton(icon: "xmark", help: "关闭检查器") { store.showInspector = false } }.padding(.horizontal, 18).frame(height: 52)
            Picker("检查器", selection: $store.inspectorTab) { Text("文件").tag(0); Text("任务").tag(1); Text("终端").tag(2); Text("Git").tag(3) }.pickerStyle(.segmented).padding(.horizontal, 15).padding(.bottom, 15)
            Divider().opacity(0.4)
            switch store.inspectorTab {
            case 0: files
            case 1: tasks
            case 2: terminal
            default: git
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
    private var git: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Git 变更").font(.system(size: 12, weight: .semibold))
                Spacer()
                if store.gitBusy { ProgressView().controlSize(.mini) }
                Button("暂存全部") { store.stageAllGit() }.font(.system(size: 10)).buttonStyle(.plain).disabled(!store.connected || store.gitBusy)
                IconButton(icon: "arrow.clockwise", help: "刷新 Git 状态") { store.refreshGit() }
            }.padding(.horizontal, 14).padding(.vertical, 8)
            Divider().opacity(0.4)
            if store.gitFiles.isEmpty {
                ContentUnavailableView("工作区干净", systemImage: "checkmark.seal", description: Text(store.connected ? "没有未提交的变更。" : "连接引擎后查看 Git 变更。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(store.gitFiles) { file in
                            HStack(spacing: 8) {
                                Text(file.label.isEmpty ? "?" : file.label).font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(file.untracked ? Color.orange : Color.secondary).frame(width: 20)
                                Text(file.path).font(.system(size: 11)).lineLimit(1)
                                Spacer(minLength: 4)
                                Button(file.staged ? "取消暂存" : "暂存") { file.staged ? store.unstageGit(file) : store.stageGit(file) }.font(.system(size: 9)).buttonStyle(.plain).disabled(store.gitBusy)
                            }
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(store.gitSelected == file.path ? Color.primary.opacity(0.06) : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                            .contentShape(Rectangle())
                            .onTapGesture { Task { await store.loadGitDiff(file.path) } }
                        }
                    }.padding(8)
                }.frame(maxHeight: 220)
                Divider().opacity(0.4)
                ScrollView {
                    Text(store.gitDiff.isEmpty ? "选择文件查看差异。" : store.gitDiff)
                        .font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                }
                Divider().opacity(0.4)
                VStack(spacing: 6) {
                    TextField("提交说明", text: $store.gitMessage).textFieldStyle(.roundedBorder).font(.system(size: 11)).onSubmit(store.commitGit)
                    Button("提交") { store.commitGit() }.buttonStyle(.borderedProminent).controlSize(.small).frame(maxWidth: .infinity).disabled(store.gitBusy || store.gitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.padding(10)
            }
        }.onAppear { store.refreshGit() }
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
    @ViewState private var pendingSkillDelete: CatalogSkill?
    @ViewState private var pendingExtensionDelete: CatalogExtension?
    @ViewState private var showSystemSkills = false
    @ViewState private var showSystemExtensions = false
    @ViewState private var draftCompactionMode = "default"
    @ViewState private var draftCompactionThreshold = 80
    var body: some View {
        TabView(selection: $store.settingsTab) {
            general.tabItem { Label("通用", systemImage: "slider.horizontal.3") }.tag(0)
            accounts.tabItem { Label("模型账户", systemImage: "person.crop.circle") }.tag(1)
            extensions.tabItem { Label("技能与扩展", systemImage: "puzzlepiece.extension") }.tag(2)
            UpdateSettings(updater: store.updater).tabItem { Label("更新", systemImage: "arrow.down.circle") }.tag(4)
            diagnostics.tabItem { Label("诊断", systemImage: "waveform.path.ecg") }.tag(3)
        }
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 20)
        .frame(width: 680, height: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .background(SettingsWindowBackground())
        .alert("删除技能？", isPresented: Binding(get: { pendingSkillDelete != nil }, set: { if !$0 { pendingSkillDelete = nil } })) {
            Button("删除", role: .destructive) { if let skill = pendingSkillDelete { store.deleteSkill(skill) }; pendingSkillDelete = nil }
            Button("取消", role: .cancel) { pendingSkillDelete = nil }
        } message: { Text("技能目录将移到废纸篓。") }
        .alert("删除扩展？", isPresented: Binding(get: { pendingExtensionDelete != nil }, set: { if !$0 { pendingExtensionDelete = nil } })) {
            Button("删除", role: .destructive) { if let ext = pendingExtensionDelete { store.deleteExtension(ext) }; pendingExtensionDelete = nil }
            Button("取消", role: .cancel) { pendingExtensionDelete = nil }
        } message: { Text("扩展或插件会被卸载/移到废纸篓。") }
    }
    private var general: some View {
        Form {
            Section("外观") { Picker("主题", selection: $store.appearance) { Text("跟随系统").tag("system"); Text("深色").tag("dark"); Text("浅色").tag("light") }.onChange(of: store.appearance) { _, v in UserDefaults.standard.set(v, forKey: "appearance") } }
            Section("对话") {
                HStack(spacing: 12) {
                    Text("字体大小")
                    Slider(value: $store.fontSize, in: 11...20, step: 1)
                    Text("\(Int(store.fontSize))").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
                }
            }
            Section("自动压缩上下文") {
                Picker("触发方式", selection: $draftCompactionMode) {
                    Text("OMP 默认").tag("default")
                    Text("按窗口百分比").tag("percent")
                    Text("按 Token 数").tag("tokens")
                    Text("关闭自动压缩").tag("off")
                }.onChange(of: draftCompactionMode) { _, mode in
                    if mode == "percent" { draftCompactionThreshold = 80 }
                    else if mode == "tokens" { draftCompactionThreshold = 150_000 }
                }
                if draftCompactionMode == "percent" || draftCompactionMode == "tokens" {
                    TextField(draftCompactionMode == "percent" ? "窗口百分比（1–99）" : "触发 Token 数", value: $draftCompactionThreshold, format: .number)
                }
                if store.modelContextWindow > 0 {
                    LabeledContent("当前模型窗口", value: "\(TaskUsageFooter.tokens(store.modelContextWindow)) Token")
                }
                if case .number(let tokens) = store.compactionPoint {
                    LabeledContent("当前生效触发点", value: "\(TaskUsageFooter.tokens(tokens)) Token")
                }
                Text("默认按模型窗口预留空间后触发。自定义阈值适用于本桌面应用；超过窗口的固定阈值由 OMP 自动限制。保存后重新连接，任务执行中不可修改。")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
                Button("保存并应用") { store.applyCompaction(mode: draftCompactionMode, threshold: draftCompactionThreshold) }
                    .disabled(store.busy || store.activeTaskID != nil)
            }.onAppear {
                draftCompactionMode = store.compactionMode; draftCompactionThreshold = store.compactionThreshold
            }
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
                    HStack { VStack(alignment: .leading, spacing: 4) { Text(p["name"].string).font(.system(size: 12, weight: .medium)); Text(p["authenticated"].bool ? "已登录" : p["id"].string).font(.system(size: 10)).foregroundStyle(.secondary) }; Spacer(); Button(p["authenticated"].bool ? "重新登录" : "登录") { store.command("login", ["providerId": p["id"]]); NSApp.keyWindow?.performClose(nil) }.disabled(!p["available"].bool) }.padding(12); Divider().opacity(0.4)
                } }
            }
        }.padding(.horizontal, 18).onAppear { if store.connected { store.loadProviders() } }
    }
    private var extensions: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("技能与扩展").font(.headline)
                Spacer()
                if store.catalogLoading { ProgressView().controlSize(.small) }
                Button("刷新") { store.refreshCatalog() }.disabled(store.catalogLoading)
            }
            if let error = store.catalogError { Text(error).font(.system(size: 11)).foregroundStyle(.orange).lineLimit(2) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    sectionHeader("技能", count: userSkills.count)
                    if userSkills.isEmpty && !store.catalogLoading { Text("未发现技能。").font(.system(size: 11)).foregroundStyle(.tertiary) }
                    ForEach(userSkills) { skill in skillRow(skill) }
                    if !systemSkills.isEmpty { systemGroup(title: "系统技能", skills: systemSkills, expanded: $showSystemSkills) }
                    sectionHeader("扩展", count: userExtensions.count)
                    if userExtensions.isEmpty && !store.catalogLoading { Text("未发现扩展。").font(.system(size: 11)).foregroundStyle(.tertiary) }
                    ForEach(userExtensions) { ext in extensionRow(ext) }
                    if !systemExtensions.isEmpty { systemGroup(title: "系统扩展", extensions: systemExtensions, expanded: $showSystemExtensions) }
                }.padding(.vertical, 2)
            }
            Text("系统项来自引擎或应用自身，默认收起。用户项来自 ~/.agents、~/.omp 或项目目录；插件由 omp plugin 管理。")
                .font(.system(size: 10)).foregroundStyle(.tertiary)
        }.padding(18).onAppear { store.refreshCatalog() }
    }
    private var userSkills: [CatalogSkill] { store.catalogSkills.filter { !$0.system } }
    private var systemSkills: [CatalogSkill] { store.catalogSkills.filter { $0.system } }
    private var userExtensions: [CatalogExtension] { store.catalogExtensions.filter { !$0.system } }
    private var systemExtensions: [CatalogExtension] { store.catalogExtensions.filter { $0.system } }
    private func skillRow(_ skill: CatalogSkill) -> some View {
        CatalogRow(name: skill.name, detail: skill.detail, category: skill.category,
                   enabled: Binding(get: { skill.enabled }, set: { store.setSkill(skill, enabled: $0) }),
                   canDelete: skill.deletable, onDelete: { pendingSkillDelete = skill })
    }
    private func extensionRow(_ ext: CatalogExtension) -> some View {
        CatalogRow(name: ext.name, detail: ext.detail, category: ext.category,
                   enabled: Binding(get: { ext.enabled }, set: { store.setExtension(ext, enabled: $0) }),
                   canDelete: ext.deletable, onDelete: { pendingExtensionDelete = ext })
    }
    private func systemGroup(title: String, skills: [CatalogSkill], expanded: Binding<Bool>) -> some View {
        DisclosureGroup(isExpanded: expanded) {
            VStack(alignment: .leading, spacing: 8) { ForEach(skills) { skillRow($0) } }.padding(.top, 6)
        } label: {
            sectionHeader(title, count: skills.count)
        }
    }
    private func systemGroup(title: String, extensions: [CatalogExtension], expanded: Binding<Bool>) -> some View {
        DisclosureGroup(isExpanded: expanded) {
            VStack(alignment: .leading, spacing: 8) { ForEach(extensions) { extensionRow($0) } }.padding(.top, 6)
        } label: {
            sectionHeader(title, count: extensions.count)
        }
    }
    private func sectionHeader(_ title: String, count: Int) -> some View {
        Text("\(title) · \(count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
    }
    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Label(store.connected ? "引擎已连接" : "引擎未连接", systemImage: "circle.fill").font(.system(size: 12)); Spacer(); Button("重新连接", action: store.connect).disabled(store.busy) }
            ScrollView { Text(store.diagnostics.isEmpty ? "暂无引擎诊断信息。" : store.diagnostics).font(.system(size: 10, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
        }.padding(20)
    }
}
struct SettingsWindowBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.isOpaque = true
            view.window?.backgroundColor = .windowBackgroundColor
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
struct CatalogRow: View {
    var name: String
    var detail: String
    var category: String
    @Binding var enabled: Bool
    var canDelete: Bool
    var onDelete: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: $enabled).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(name).font(.system(size: 12, weight: .medium))
                    Text(category).font(.system(size: 9, weight: .medium)).foregroundStyle(.tertiary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(.primary.opacity(0.06), in: Capsule())
                }
                if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2) }
            }
            Spacer(minLength: 4)
            if canDelete {
                Button(action: onDelete) { Image(systemName: "trash").font(.system(size: 11)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("删除")
            }
        }
        .padding(10)
        .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 9))
    }
}
