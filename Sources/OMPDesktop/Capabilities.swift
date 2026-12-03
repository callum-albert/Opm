import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - File mentions

extension AppStore {
    func refreshFileMentions() {
        guard let root = currentWorkspace?.path else { fileMentions = []; return }
        Task.detached(priority: .utility) {
            let files = Self.scanFiles(root)
            await MainActor.run { [weak self] in
                guard let self, self.currentWorkspace?.path == root else { return }
                self.fileMentions = files
            }
        }
    }

    nonisolated static func scanFiles(_ root: String) -> [String] {
        let skip: Set<String> = [".git", ".build", "node_modules", "dist", "build", "DerivedData", ".next", "target", ".venv", "venv", "Pods"]
        let base = URL(fileURLWithPath: root)
        let rootPath = base.standardizedFileURL.path
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return [] }
        var files: [String] = []
        while let url = walker.nextObject() as? URL {
            if files.count >= 5_000 { break }
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                if skip.contains(url.lastPathComponent) { walker.skipDescendants() }
                continue
            }
            let path = url.standardizedFileURL.path
            let relative = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : (url.path.hasPrefix(prefix) ? String(url.path.dropFirst(prefix.count)) : url.lastPathComponent)
            if !relative.isEmpty { files.append(relative) }
        }
        return files.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

// MARK: - Usage, sharing and export

extension AppStore {
    func loadUsage() {
        guard !usageLoading else { return }
        usageLoading = true
        Task {
            defer { usageLoading = false }
            do {
                let data = try await runEngine(["usage", "--json"])
                usageReport = try JSONDecoder().decode(JSON.self, from: data)
            } catch let failure { self.marketLog = failure.localizedDescription }
        }
    }

    func shareSession() {
        guard currentConversation?.sessionPath != nil else { notice = "当前会话尚未保存"; return }
        let alert = NSAlert()
        alert.messageText = "分享当前会话？"
        alert.informativeText = "会话内容会上传并生成加密链接。"
        alert.addButton(withTitle: "分享")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        runSlash("/share")
    }

    func exportHTML() {
        guard let session = currentConversation?.sessionPath else { notice = "当前会话尚未保存"; return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title + ".html"
        panel.allowedContentTypes = [.html]
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        Task { await self.performHTMLExport(session: session, destination: destination) }
    }

    private func performHTMLExport(session: String, destination: URL) async {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("omp-html-\(UUID().uuidString)")
        do {
            try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: temp) }
            _ = try await runEngine(["--export", session], cwd: temp.path)
            let html = try FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)
                .first { $0.pathExtension.lowercased() == "html" }
            guard let html else { throw RPCError.message("引擎没有生成 HTML 文件") }
            if FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.removeItem(at: destination) }
            try FileManager.default.copyItem(at: html, to: destination)
            notice = "已导出 HTML"
        } catch let failure { self.error = failure.localizedDescription }
    }
}

// MARK: - Skill and plugin market

extension AppStore {
    func searchSkills(_ query: String) {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !marketBusy else { skillHits = []; return }
        marketBusy = true; marketLog = ""
        Task {
            defer { marketBusy = false }
            do {
                let data = try await runEngine(["skill", "search", q, "--json"])
                let root = try JSONDecoder().decode(JSON.self, from: data)
                skillHits = root["hits"].array
                if skillHits.isEmpty { marketLog = "没有找到匹配的技能。" }
            } catch let failure { self.marketLog = failure.localizedDescription }
        }
    }

    func installSkill(_ spec: String) {
        let value = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !marketBusy else { return }
        marketBusy = true; marketLog = "正在安装 \(value)…"
        Task {
            defer { marketBusy = false }
            do {
                _ = try await runEngine(["skill", "install", value, "-y"])
                marketLog = "已安装技能 \(value)"
                refreshCatalog()
            } catch let failure { self.marketLog = failure.localizedDescription }
        }
    }

    func installPlugin(_ spec: String) {
        let value = spec.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !marketBusy else { return }
        marketBusy = true; marketLog = "正在安装 \(value)…"
        Task {
            defer { marketBusy = false }
            do {
                let data = try await runEngine(["plugin", "install", value])
                marketLog = String(decoding: data, as: UTF8.self)
                if marketLog.isEmpty { marketLog = "已安装插件 \(value)" }
                refreshCatalog()
            } catch let failure { self.marketLog = failure.localizedDescription }
        }
    }

    func addMarketplace(_ source: String) {
        let value = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !marketBusy else { return }
        marketBusy = true; marketLog = "正在添加 \(value)…"
        Task {
            defer { marketBusy = false }
            do {
                let data = try await runEngine(["plugin", "marketplace", "add", value])
                marketLog = String(decoding: data, as: UTF8.self)
                if marketLog.isEmpty { marketLog = "已添加 Marketplace \(value)" }
            } catch let failure { self.marketLog = failure.localizedDescription }
        }
    }

    func showMarketplaces() {
        guard !marketBusy else { return }
        marketBusy = true
        Task {
            defer { marketBusy = false }
            do {
                let data = try await runEngine(["plugin", "marketplace", "list"])
                marketLog = String(decoding: data, as: UTF8.self)
                if marketLog.isEmpty { marketLog = "没有配置 Marketplace。" }
            } catch let failure { self.marketLog = failure.localizedDescription }
        }
    }

    func discoverPlugins(update: Bool = false) {
        guard !marketBusy else { return }
        marketBusy = true; marketLog = update ? "正在更新市场…" : "正在读取市场…"
        Task {
            defer { marketBusy = false }
            do {
                if update { _ = try await runEngine(["plugin", "marketplace", "update"]) }
                let data = try await runEngine(["plugin", "discover"])
                marketLog = String(decoding: data, as: UTF8.self)
                if marketLog.isEmpty { marketLog = "没有可安装的插件。" }
            } catch let failure { self.marketLog = failure.localizedDescription }
        }
    }
}

// MARK: - Session restore

extension AppStore {
    func loadSessionIndex() {
        guard !sessionLoading else { return }
        sessionLoading = true
        let roots = [
            agentDirectory.appendingPathComponent("sessions"),
            FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".omp/agent/sessions"),
        ]
        Task {
            let result = await Task.detached(priority: .utility) { Self.scanSessions(roots) }.value
            sessionIndex = result
            sessionLoading = false
        }
    }

    nonisolated static func scanSessions(_ roots: [URL]) -> [SessionSummary] {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var seen = Set<String>()
        var sessions: [SessionSummary] = []
        for root in roots {
            guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { continue }
            while let url = walker.nextObject() as? URL {
                guard url.pathExtension == "jsonl", seen.insert(url.path).inserted else { continue }
                guard let handle = try? FileHandle(forReadingFrom: url) else { continue }
                let data = (try? handle.read(upToCount: 16_384)) ?? Data()
                try? handle.close()
                var title = ""; var cwd = ""; var id = ""; var updated = Date.distantPast
                for line in String(decoding: data, as: UTF8.self).split(separator: "\n").prefix(3) {
                    guard let value = try? JSONDecoder().decode(JSON.self, from: Data(line.utf8)) else { continue }
                    switch value["type"].string {
                    case "title":
                        title = value["title"].string
                        if let date = formatter.date(from: value["updatedAt"].string) { updated = date }
                    case "session":
                        cwd = value["cwd"].string; id = value["id"].string
                        if let date = formatter.date(from: value["timestamp"].string), updated == .distantPast { updated = date }
                    default: break
                    }
                }
                if updated == .distantPast {
                    updated = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                }
                let path = url.resolvingSymlinksInPath().path
                sessions.append(SessionSummary(id: id.isEmpty ? path : id, title: title.isEmpty ? url.deletingPathExtension().lastPathComponent : title,
                                               cwd: cwd, path: path, updated: updated))
            }
        }
        return Array(sessions.sorted { $0.updated > $1.updated }.prefix(300))
    }

    func openSession(_ session: SessionSummary) {
        guard !busy else { notice = "请先停止当前任务再恢复会话"; return }
        guard FileManager.default.fileExists(atPath: session.cwd) else { notice = "原工作区已不存在：\(session.cwd)"; return }
        let workspace: Workspace
        if let existing = workspaces.first(where: { $0.path == session.cwd }) { workspace = existing }
        else {
            let created = Workspace(path: session.cwd); workspaces.append(created); workspace = created
        }
        workspaceID = workspace.id
        let conversation = Conversation(title: session.title, workspaceID: workspace.id, sessionPath: session.path, updated: session.updated)
        conversations.removeAll { $0.sessionPath == session.path }
        conversations.insert(conversation, at: 0)
        selectedID = conversation.id
        loadingHistory = true
        messages = []; tools = []; draft = ""; showCapabilities = false
        persist(); connect()
    }
}

// MARK: - Git

extension AppStore {
    func refreshGit() {
        guard connected, !gitBusy else { return }
        gitBusy = true
        Task {
            defer { gitBusy = false }
            do {
                let result = try await rpc.request("bash", ["command": .string("git status --porcelain=v1")], timeout: 60)
                gitFiles = Self.parseGitStatus(result["output"].string)
                if let selected = gitSelected, gitFiles.contains(where: { $0.path == selected }) {
                    await loadGitDiff(selected)
                } else if let first = gitFiles.first {
                    await loadGitDiff(first.path)
                } else {
                    gitSelected = nil; gitDiff = ""
                }
            } catch let failure { self.error = failure.localizedDescription }
        }
    }

    nonisolated static func parseGitStatus(_ output: String) -> [GitFile] {
        output.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            guard line.count >= 3 else { return nil }
            let chars = Array(line)
            let index = String(chars[0]), worktree = String(chars[1])
            var path = String(chars.dropFirst(3))
            if path.hasPrefix("\"") && path.hasSuffix("\"") { path = String(path.dropFirst().dropLast()) }
            if let arrow = path.components(separatedBy: " -> ").last { path = arrow }
            return path.isEmpty ? nil : GitFile(path: path, index: index, worktree: worktree)
        }
    }

    func loadGitDiff(_ path: String) async {
        gitSelected = path
        let quoted = Self.shellQuote(path)
        do {
            let result = try await rpc.request("bash", ["command": .string("git diff --no-ext-diff -- \(quoted); git diff --cached --no-ext-diff -- \(quoted)")], timeout: 60)
            var diff = result["output"].string
            if diff.isEmpty, let file = gitFiles.first(where: { $0.path == path }), file.untracked, let workspace = currentWorkspace {
                let full = URL(fileURLWithPath: workspace.path).appendingPathComponent(path)
                diff = "未跟踪文件：\(path)\n\n" + ((try? String(contentsOf: full, encoding: .utf8)) ?? "")
            }
            gitDiff = String(diff.prefix(200_000))
        } catch let failure { self.error = failure.localizedDescription }
    }

    func stageGit(_ file: GitFile) { gitAction("git add -- \(Self.shellQuote(file.path))") }
    func unstageGit(_ file: GitFile) { gitAction("git restore --staged -- \(Self.shellQuote(file.path))") }
    func stageAllGit() { gitAction("git add -A") }

    func commitGit() {
        let message = gitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty else { notice = "请先填写提交说明"; return }
        gitAction("git commit -m \(Self.shellQuote(message))") { [weak self] in self?.gitMessage = "" }
    }

    private func gitAction(_ command: String, done: (() -> Void)? = nil) {
        guard connected, !gitBusy else { return }
        gitBusy = true
        Task {
            do {
                let result = try await rpc.request("bash", ["command": .string(command + " && echo omp-git-ok")], timeout: 120)
                if !result["output"].string.contains("omp-git-ok") { notice = result["output"].string }
                done?(); gitBusy = false; refreshGit()
            } catch let failure {
                gitBusy = false
                self.error = failure.localizedDescription
            }
        }
    }

    nonisolated static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}

// MARK: - Capability center UI

struct CapabilitiesSheet: View {
    @Bindable var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var commandQuery = ""
    @ViewState private var skillQuery = ""
    @ViewState private var skillSpec = ""
    @ViewState private var pluginSpec = ""
    @ViewState private var marketplaceSource = ""

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "command").font(.system(size: 17, weight: .medium))
                Text("OMP 能力").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(20)
            Divider()
            Picker("能力", selection: $store.capabilityTab) {
                Text("指令").tag(0)
                Text("会话").tag(1)
                Text("市场").tag(2)
                Text("MCP").tag(3)
                Text("用量").tag(4)
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            Group {
                switch store.capabilityTab {
                case 0: commands
                case 1: sessions
                case 2: market
                case 3: mcp
                default: usage
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 820, height: 640)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { if store.sessionIndex.isEmpty { store.loadSessionIndex() } }
    }

    private var filteredCommands: [JSON] {
        let query = commandQuery.trimmingCharacters(in: .whitespaces)
        return store.availableCommands.filter { command in
            query.isEmpty || command["name"].string.localizedCaseInsensitiveContains(query)
                || command["aliases"].array.contains { $0.string.localizedCaseInsensitiveContains(query) }
                || command["description"].string.localizedCaseInsensitiveContains(query)
        }
    }

    private var commands: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索指令，例如 compact、mcp、review", text: $commandQuery).textFieldStyle(.plain)
                Text("\(filteredCommands.count) 条").font(.system(size: 10)).foregroundStyle(.tertiary)
            }.padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 20)
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(filteredCommands.enumerated()), id: \.offset) { _, command in
                        Button {
                            store.draft = "/" + command["name"].string + " "
                            store.showCapabilities = false
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Text("/" + command["name"].string).font(.system(size: 12, weight: .medium, design: .monospaced)).frame(width: 170, alignment: .leading)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(command["description"].string).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                                    if !command["input"]["hint"].string.isEmpty {
                                        Text(command["input"]["hint"].string).font(.system(size: 9, design: .monospaced)).foregroundStyle(.tertiary)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text(command["source"].string).font(.system(size: 9)).foregroundStyle(.quaternary)
                            }.padding(.horizontal, 20).padding(.vertical, 9).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Divider().opacity(0.3)
                    }
                }
            }
        }.padding(.vertical, 12)
    }

    private var sessions: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("刷新") { store.loadSessionIndex() }.disabled(store.sessionLoading)
                if store.sessionLoading { ProgressView().controlSize(.small) }
                Spacer()
                Button("导出 HTML") { store.exportHTML() }
                Button("分享") { store.shareSession() }
            }.padding(.horizontal, 20).padding(.top, 12)
            if store.sessionIndex.isEmpty && !store.sessionLoading {
                ContentUnavailableView("没有可恢复的会话", systemImage: "clock.arrow.circlepath", description: Text("OMP 终端与桌面的历史会话会显示在这里。"))
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(store.sessionIndex) { session in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(session.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    HStack(spacing: 8) {
                                        Text(session.cwd).lineLimit(1)
                                        Text(session.updated, style: .date)
                                    }.font(.system(size: 10)).foregroundStyle(.tertiary)
                                }
                                Spacer()
                                Button("打开") { store.openSession(session) }.buttonStyle(.bordered)
                            }.padding(11).background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 20)
                        }
                    }.padding(.vertical, 8)
                }
            }
        }
    }

    private var market: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("技能市场").font(.system(size: 12, weight: .semibold))
                HStack(spacing: 8) {
                    TextField("搜索技能，例如 git、pdf", text: $skillQuery).textFieldStyle(.roundedBorder).onSubmit { store.searchSkills(skillQuery) }
                    Button("搜索") { store.searchSkills(skillQuery) }.disabled(store.marketBusy)
                }
                ForEach(Array(store.skillHits.enumerated()), id: \.offset) { _, hit in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hit["name"].string).font(.system(size: 12, weight: .medium))
                            Text(hit["description"].string).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Button("安装") { store.installSkill(hit["name"].string) }.disabled(store.marketBusy || hit["name"].string.isEmpty)
                    }.padding(10).background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
                }
                HStack(spacing: 8) {
                    TextField("直接安装规格，例如 @alice/pdf-tools", text: $skillSpec).textFieldStyle(.roundedBorder)
                    Button("安装技能") { store.installSkill(skillSpec); skillSpec = "" }.disabled(store.marketBusy)
                }
                Divider()
                Text("插件与 Marketplace").font(.system(size: 12, weight: .semibold))
                HStack(spacing: 8) {
                    TextField("npm 包名或插件路径", text: $pluginSpec).textFieldStyle(.roundedBorder)
                    Button("安装插件") { store.installPlugin(pluginSpec); pluginSpec = "" }.disabled(store.marketBusy)
                }
                HStack(spacing: 8) {
                    TextField("Marketplace 源，例如 owner/repo", text: $marketplaceSource).textFieldStyle(.roundedBorder)
                    Button("添加") { store.addMarketplace(marketplaceSource); marketplaceSource = "" }.disabled(store.marketBusy)
                    Button("已配置市场") { store.showMarketplaces() }.disabled(store.marketBusy)
                }
                HStack(spacing: 8) {
                    Button("发现插件") { store.discoverPlugins() }.disabled(store.marketBusy)
                    Button("更新市场") { store.discoverPlugins(update: true) }.disabled(store.marketBusy)
                }
                if store.marketBusy { ProgressView().controlSize(.small) }
                if !store.marketLog.isEmpty {
                    Text(store.marketLog).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
                }
                Text("已安装项可在 设置 → 技能与扩展 中启用、禁用或删除。").font(.system(size: 10)).foregroundStyle(.tertiary)
            }.padding(20)
        }
    }

    private var mcp: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("MCP 服务器").font(.system(size: 12, weight: .semibold))
            Text("MCP 通过引擎指令管理。列出、添加或移除后，重新连接会话即可加载工具。").font(.system(size: 11)).foregroundStyle(.secondary).lineSpacing(3)
            HStack(spacing: 8) {
                Button("列出服务器") { store.runSlash("/mcp list") }
                Button("添加服务器") { store.runSlash("/mcp add") }
                Button("管理服务器") { store.runSlash("/mcp") }
                Button("打开配置目录") {
                    try? FileManager.default.createDirectory(at: store.agentDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(store.agentDirectory)
                }
            }
            Divider()
            if let output = store.commandLog.last {
                ScrollView { Text(output).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                Text("运行指令后，输出会显示在这里。").font(.system(size: 11)).foregroundStyle(.tertiary)
                Spacer()
            }
        }.padding(20)
    }

    private var usage: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("提供商用量").font(.system(size: 12, weight: .semibold))
                if store.usageLoading { ProgressView().controlSize(.small) }
                Spacer()
                Button("刷新") { store.loadUsage() }.disabled(store.usageLoading)
            }
            ScrollView {
                Text(store.usageReport == .null ? "点击刷新获取用量。" : store.usageReport.pretty)
                    .font(.system(size: 10, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(20)
    }
}
