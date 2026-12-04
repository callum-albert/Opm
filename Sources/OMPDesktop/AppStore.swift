import SwiftUI
import AppKit
import UniformTypeIdentifiers

@MainActor @Observable final class AppStore {
    var updater = AppUpdater()
    var workspaces: [Workspace] = []
    var conversations: [Conversation] = []
    var selectedID: UUID?
    var workspaceID: UUID?
    var messages: [TranscriptItem] = []
    var tools: [ToolRun] = []
    var draft = ""
    var attachments: [Attachment] = []
    var models: [ModelOption] = []
    var selectedModel: ModelOption?
    var thinking = "high"
    var thinkingLevels = ["off", "minimal", "low", "medium", "high", "xhigh", "max", "auto"]
    var connected = false
    var connecting = false
    var loadingHistory = false
    var busy = false
    var error: String?
    var notice: String?
    var diagnostics = ""
    var requests: [UIRequest] = []
    var settingsTab = 0
    var showSettings = false
    var catalogSkills: [CatalogSkill] = []
    var catalogExtensions: [CatalogExtension] = []
    var catalogLoading = false
    var catalogError: String?
    var showInspector = false
    var sidebarVisible = true
    var inspectorTab = 0
    var search = ""
    var showCapabilities = false
    var capabilityTab = 0
    var commandLog: [String] = []
    var fileMentions: [String] = []
    var usageReport: JSON = .null
    var usageLoading = false
    var sessionIndex: [SessionSummary] = []
    var sessionLoading = false
    var marketBusy = false
    var marketLog = ""
    var skillHits: [JSON] = []
    var gitFiles: [GitFile] = []
    var gitDiff = ""
    var gitSelected: String?
    var gitMessage = ""
    var gitBusy = false
    var mode = "agent"
    var approval = "write"
    var providers: [JSON] = []
    var availableCommands: [JSON] = []
    var showSessionTree = false
    var sessionTree: [SessionTreeRow] = []
    var treeSelection: String?
    var treeLoading = false
    var treeError: String?
    var showBtw = false
    var btwTopics: [BtwTopic] = []
    var btwStarting = false
    var btwError: String?
    var savingCredential = false
    var subagents: [JSON] = []
    var todos: [JSON] = []
    var context: JSON = .null
    var stats: JSON = .null
    var taskRuns: [TaskRun] = []
    var activeTaskID: UUID?
    var usageTotals = TokenUsage()
    var modelContextWindow = 0.0
    var compactionPoint: JSON = .null
    var compactionMode = UserDefaults.standard.string(forKey: "compactionMode") ?? "default"
    var compactionThreshold = UserDefaults.standard.object(forKey: "compactionThreshold") as? Int ?? 80
    var fileNodes: [FileNode] = []
    var browsingPath: URL?
    var preview = ""
    var previewTitle = ""
    var terminalCommand = ""
    var terminalOutput = ""
    var terminalBusy = false
    var executable: String { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/omp-engine").path }
    var engineManifest: JSON {
        guard let data = try? Data(contentsOf: Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/engine-manifest.json")), let value = try? JSONDecoder().decode(JSON.self, from: data) else { return .null }
        return value
    }
    var agentDirectory: URL { stateURL.deletingLastPathComponent().appendingPathComponent("Agent") }
    var appearance: String = UserDefaults.standard.string(forKey: "appearance") ?? "dark"
    var fontSize: Double = UserDefaults.standard.object(forKey: "transcriptFontSize") as? Double ?? 13 {
        didSet { UserDefaults.standard.set(fontSize, forKey: "transcriptFontSize") }
    }
    let rpc = RPCClient()
    private(set) var generation = UUID()
    private var preferredModel: String? = UserDefaults.standard.string(forKey: "selectedModel")
    private var lastAgentRefresh = Date.distantPast
    private let stateURL: URL
    var currentWorkspace: Workspace? { workspaces.first { $0.id == workspaceID } }
    var currentConversation: Conversation? { conversations.first { $0.id == selectedID } }
    var title: String { currentConversation?.title ?? "新会话" }
    var modelLabel: String { selectedModel?.name ?? "选择模型" }
    var filteredConversations: [Conversation] {
        conversations.filter { ($0.workspaceID == workspaceID || !search.isEmpty) && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)) }
            .sorted { $0.pinned == $1.pinned ? $0.updated > $1.updated : $0.pinned }
    }
    init(stateDirectory: URL? = nil) {
        let dir = stateDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("OMPDesktop")
        stateURL = dir.appendingPathComponent("library.json")
        if let data = try? Data(contentsOf: stateURL), let s = try? JSONDecoder().decode(SavedState.self, from: data) {
            workspaces = s.workspaces; conversations = s.conversations; selectedID = s.selectedID
            workspaceID = conversations.first { $0.id == selectedID }?.workspaceID ?? workspaces.first?.id
            loadingHistory = selectedID != nil
            taskRuns = s.taskRuns ?? []
            for i in taskRuns.indices where taskRuns[i].endedAt == nil {
                taskRuns[i].endedAt = taskRuns[i].lastUpdated; taskRuns[i].interrupted = true
            }
        }
        rpc.onEvent = { [weak self] in self?.handle($0) }
        rpc.onExit = { [weak self] s in
            guard let self else { return }
            self.finishTask(interrupted: true)
            self.btwStarting = false
            for i in self.btwTopics.indices { self.btwTopics[i].interrupt() }
            self.connected = false; self.busy = false; self.connecting = false; self.loadingHistory = false
            self.error = self.diagnostics.isEmpty ? s : s + "\n" + String(self.diagnostics.suffix(1800))
        }
        rpc.onDiagnostic = { [weak self] s in
            guard let self else { return }; self.diagnostics = String((self.diagnostics + s).suffix(24_000))
        }
    }
    func persist() {
        let s = SavedState(workspaces: workspaces, conversations: conversations, selectedID: selectedID, taskRuns: taskRuns)
        do { try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true); try JSONEncoder.pretty.encode(s).write(to: stateURL, options: .atomic) }
        catch { self.error = "无法保存会话索引：\(error.localizedDescription)" }
    }
    func chooseWorkspace() {
        let p = NSOpenPanel(); p.canChooseFiles = false; p.canChooseDirectories = true; p.prompt = "打开工作区"
        guard p.runModal() == .OK, let url = p.url else { return }
        if let w = workspaces.first(where: { $0.path == url.path }) { workspaceID = w.id }
        else { let w = Workspace(path: url.path); workspaces.append(w); workspaceID = w.id }
        newConversation()
    }
    func conversations(in workspaceID: UUID) -> [Conversation] {
        conversations.filter { $0.workspaceID == workspaceID && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search)) }
            .sorted { $0.pinned == $1.pinned ? $0.updated > $1.updated : $0.pinned }
    }
    func selectWorkspace(_ w: Workspace) {
        guard !busy else { notice = "请先停止当前任务再切换工作区"; return }
        workspaceID = w.id
        if let c = filteredConversations.first { selectConversation(c) } else { newConversation() }
    }
    func newConversation() {
        guard !busy else { notice = "请先停止当前任务再新建会话"; return }
        guard let workspaceID else { chooseWorkspace(); return }
        startConversation(in: workspaceID)
    }
    func newConversation(in workspace: Workspace) {
        guard !busy else { notice = "请先停止当前任务再新建会话"; return }
        startConversation(in: workspace.id)
    }
    private func startConversation(in id: UUID) {
        workspaceID = id
        let c = Conversation(workspaceID: id); conversations.insert(c, at: 0); selectedID = c.id
        loadingHistory = false
        messages = []; tools = []; draft = ""; attachments = []; persist(); connect()
    }
    func selectConversation(_ c: Conversation) {
        guard !busy else { notice = "请先停止当前任务再切换会话"; return }
        loadingHistory = true
        selectedID = c.id; workspaceID = c.workspaceID; messages = []; tools = []; attachments = []; draft = ""; persist(); connect()
    }
    func deleteConversation(_ c: Conversation) {
        guard !busy else { return }
        if selectedID == c.id { selectedID = nil; messages = []; tools = []; rpc.stop(); connected = false }
        if let path = c.sessionPath, FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
        }
        conversations.removeAll { $0.id == c.id }
        taskRuns.removeAll { $0.conversationID == c.id }
        persist()
    }
    func togglePin(_ c: Conversation) {
        guard let i = conversations.firstIndex(where: { $0.id == c.id }) else { return }
        conversations[i].pinned.toggle(); persist()
    }
    func rename(_ c: Conversation, to title: String) {
        guard let i = conversations.firstIndex(where: { $0.id == c.id }), !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        conversations[i].title = title; persist()
        if c.id == selectedID { command("set_session_name", ["name": .string(title)]) }
    }
    func connect() {
        guard let w = currentWorkspace else { return }
        finishTask(interrupted: true)
        showSessionTree = false; sessionTree = []; treeSelection = nil; treeLoading = false; treeError = nil
        showBtw = false; btwTopics = []; btwStarting = false; btwError = nil
        usageTotals = TokenUsage(); modelContextWindow = 0; compactionPoint = .null; context = .null
        generation = UUID(); let gen = generation
        connected = false; connecting = true; error = nil; busy = false; requests = []; diagnostics = ""
        do {
            guard engineManifest["integration"].string == "source-sdk", FileManager.default.isExecutableFile(atPath: executable) else { throw RPCError.message("应用缺少从上游源码构建的内置 Agent 引擎。请完成源码构建后重新打包。") }
            Task {
              do {
            try await rpc.start(executable: executable, cwd: w.path, session: currentConversation?.sessionPath, approval: approval, plan: mode == "plan", model: preferredModel, isolated: agentDirectory.path, compactionMode: compactionMode, compactionThreshold: compactionThreshold)
                    guard generation == gen else { return }
                    _ = try await rpc.request("negotiate_protocol", ["protocolVersion": .number(2)], timeout: 60)
                    let state = try await rpc.request("get_state", timeout: 60)
                    guard generation == gen else { return }
                    connected = true; connecting = false; applyState(state)
                    let history = try await rpc.request("get_messages")
                    guard generation == gen else { return }
                    messages = history["messages"].array.enumerated().map { TranscriptItem.parse($0.element, id: "history-\($0.offset)") }
                    loadingHistory = false
                    restoreTools()
                    let m = try await rpc.request("get_available_models"); guard generation == gen else { return }; models = m["models"].array.map(ModelOption.init)
                    if let commands = try? await rpc.request("get_available_commands") { guard generation == gen else { return }; availableCommands = commands["commands"].array }
                    refreshFileMentions()
                    try? rpc.send("set_subagent_subscription", ["level": .string("progress")])
                    try? rpc.send("set_ask_dialog", ["enabled": .bool(true)])
                } catch { guard generation == gen else { return }; self.loadingHistory = false; self.error = error.localizedDescription; connecting = false }
            }
        } catch { loadingHistory = false; connecting = false; self.error = error.localizedDescription }
    }
    func applyState(_ s: JSON) {
        if !s["model"]["id"].string.isEmpty { selectedModel = ModelOption(s["model"]) }
        let window = s["model"]["contextWindow"].number
        if window > 0 && window != modelContextWindow { modelContextWindow = window; compactionPoint = .null }
        let level = s["configuredThinkingLevel"].string.isEmpty ? s["thinkingLevel"].string : s["configuredThinkingLevel"].string
        if !level.isEmpty { thinking = level }
        if !s["thinkingLevels"].array.isEmpty { thinkingLevels = s["thinkingLevels"].array.map(\.string) }
        busy = s["isStreaming"].bool || s["hasPendingAsyncWork"].bool || s["queuedMessageCount"].number > 0
        context = s["contextUsage"]; todos = s["todoPhases"].array
        if let i = conversations.firstIndex(where: { $0.id == selectedID }) {
            let path = s["sessionFile"].string; if !path.isEmpty { conversations[i].sessionPath = path; persist() }
        }
    }
    func command(_ type: String, _ fields: [String: JSON] = [:]) {
        Task { do { _ = try await rpc.request(type, fields); if ["set_model", "set_thinking_level", "compact", "fork"].contains(type) { applyState(try await rpc.request("get_state")) } }
            catch { self.error = error.localizedDescription } }
    }
    func selectModel(_ model: ModelOption) {
        Task { do { let m = try await rpc.request("set_model", ["provider": .string(model.provider), "modelId": .string(model.modelID)]); selectedModel = ModelOption(m); preferredModel = model.id; UserDefaults.standard.set(model.id, forKey: "selectedModel"); applyState(try await rpc.request("get_state")) } catch { self.error = error.localizedDescription } }
    }
    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.split(whereSeparator: { $0.isWhitespace }).first == "/btw" { sendSlash(text); return }
        guard requests.isEmpty else { notice = "请先处理当前权限或输入请求"; return }
        if text.hasPrefix("/") { sendSlash(text); return }
        guard connected, !text.isEmpty || !attachments.isEmpty else { return }
        var message = text; var images: [JSON] = []
        do {
            for a in attachments {
                if a.isImage {
                    let data = try Data(contentsOf: a.url)
                    guard data.count <= 20 * 1024 * 1024 else { throw RPCError.message("图片过大，请使用 20 MB 以下的图片") }
                    let ext = a.url.pathExtension.lowercased(); let mime = ext == "jpg" ? "jpeg" : ext
                    images.append(.object(["type": .string("image"), "mimeType": .string("image/" + mime), "data": .string(data.base64EncodedString())]))
                } else { message += "\n附加文件（请用 read 工具读取）：" + a.url.path }
            }
            let wasBusy = busy
            try rpc.send(wasBusy ? "follow_up" : "prompt", ["message": .string(message), "images": .array(images)], id: UUID().uuidString)
            if !wasBusy { beginTask(); busy = true }
            else if wasBusy { notice = "已加入后续消息队列" }
            if let i = conversations.firstIndex(where: { $0.id == selectedID }) {
                if conversations[i].title == "新会话" { conversations[i].title = String(text.prefix(32)) }
                conversations[i].updated = Date(); persist()
            }
            draft = ""; attachments = []
        } catch { self.error = error.localizedDescription }
    }
    func abort() { command("abort") }
    func runSlash(_ text: String) {
        draft = text
        send()
    }
    func attach() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.prompt = "添加到上下文"
        if p.runModal() == .OK { attachments.append(contentsOf: p.urls.map { Attachment(url: $0) }) }
    }
    func respond(_ request: UIRequest, fields: [String: JSON]) {
        guard requests.first?.id == request.id else { return }
        do { try rpc.send("extension_ui_response", fields, id: request.id); requests.removeAll { $0.id == request.id } } catch { self.error = error.localizedDescription }
    }
    func handle(_ f: JSON) {
        switch f["type"].string {
        case "engine_error": error = f["message"].string; connecting = false; connected = false; finishTask(interrupted: true)
        case "available_commands_update": availableCommands = f["commands"].array
        case "btw_record": receiveBtw(f["record"])
        case "btw_delta":
            if let i = btwTopics.firstIndex(where: { $0.id == f["recordId"].string }) { btwTopics[i].append(f["delta"].string) }
        case "notice":
            if f["source"].string == "btw-history" { btwError = f["message"].string }
        case "config_update": refreshState()
        case "session_info_update":
            if let i = conversations.firstIndex(where: { $0.id == selectedID }), !f["title"].string.isEmpty {
                conversations[i].title = f["title"].string; persist()
            }
        case "command_output":
            if !f["text"].string.isEmpty {
                let text = f["text"].string
                messages.append(TranscriptItem(id: "command-\(UUID().uuidString)", role: "assistant", text: text))
                commandLog.append(text); if commandLog.count > 40 { commandLog.removeFirst(commandLog.count - 40) }
            }
        case "agent_start": beginTask(); busy = true
        case "session_settled": busy = false; finishTask(); refreshState()
        case "agent_end": refreshState()
        case "prompt_result":
            busy = !f["sessionSettled"].bool
            if f["status"].string == "error" { error = f["error"]["message"].string }
            if f["sessionSettled"].bool { finishTask(interrupted: f["status"].string == "error" || f["status"].string == "aborted") }
            refreshState()
            if f["agentInvoked"] == .bool(false) {
                let gen = generation
                Task { await reloadAfterSlash(generation: gen) }
            }
        case "message_start", "message_update", "message_end":
            let m = f["message"]; guard !m["role"].string.isEmpty else { return }
            let id = f["messageId"].string.isEmpty ? "live-\(messages.count)" : f["messageId"].string
            let item = TranscriptItem.parse(m, id: id)
            if item.role == "assistant", let i = taskRuns.firstIndex(where: { $0.id == activeTaskID }),
               taskRuns[i].firstAssistantMessageID == nil || taskRuns[i].firstAssistantMessageID == id,
               m["timestamp"].number > 0 {
                taskRuns[i].firstAssistantMessageID = id
                taskRuns[i].firstAssistantTimestamp = m["timestamp"].number
            }
            if let i = messages.firstIndex(where: { $0.id == id }) { messages[i] = item } else { messages.append(item) }
            if !m["errorMessage"].string.isEmpty { error = m["errorMessage"].string }
        case "tool_execution_start":
            tools.append(ToolRun(id: f["toolCallId"].string, name: f["toolName"].string, arguments: f["args"]))
        case "tool_execution_update", "tool_execution_end":
            guard let i = tools.firstIndex(where: { $0.id == f["toolCallId"].string }) else { return }
            let result = f["type"].string == "tool_execution_end" ? f["result"] : f["partialResult"]
            tools[i].output = result["content"].array.map { $0["text"].string }.joined(separator: "\n")
            tools[i].finished = f["type"].string == "tool_execution_end"; tools[i].isError = f["isError"].bool
        case "extension_ui_request":
            let method = f["method"].string
            if method == "setStatus", f["statusKey"].string == "omp.task-metrics",
               let data = f["statusText"].string.data(using: .utf8), let snapshot = try? JSONDecoder().decode(JSON.self, from: data) {
                receiveTaskMetrics(snapshot)
            }
            else if ["select", "confirm", "input", "editor", "ask", "form", "open_url"].contains(method) { requests.append(UIRequest(frame: f)) }
            else if method == "notify" { notice = f["message"].string }
            else if method == "cancel" { requests.removeAll { $0.id == f["targetId"].string } }
            else if method == "set_editor_text" { draft = f["text"].string }
        case "subagent_lifecycle", "subagent_progress": refreshAgents()
        case "response":
            if !f["success"].bool { error = f["error"].string; if f["command"].string == "prompt" { busy = false; finishTask(interrupted: true) } }
        case "auto_compaction_start": notice = "正在整理上下文…"
        case "auto_compaction_end": notice = "上下文已整理"; refreshState()
        default: break
        }
    }
    func toolsForMessage(_ item: TranscriptItem) -> [ToolRun] {
        let ids = Set(item.raw["content"].array.filter { $0["type"].string == "toolCall" }.map { $0["id"].string })
        return tools.filter { ids.contains($0.id) }
    }
    var orphanTools: [ToolRun] {
        let ids = Set(messages.flatMap { $0.raw["content"].array }.filter { $0["type"].string == "toolCall" }.map { $0["id"].string })
        return tools.filter { !ids.contains($0.id) }
    }
    func restoreTools() {
        var restored: [ToolRun] = []
        for m in messages {
            for call in m.raw["content"].array where call["type"].string == "toolCall" {
                restored.append(ToolRun(id: call["id"].string, name: call["name"].string, arguments: call["arguments"]))
            }
            if m.role == "toolResult", let i = restored.firstIndex(where: { $0.id == m.raw["toolCallId"].string }) {
                restored[i].output = m.text; restored[i].finished = true; restored[i].isError = m.raw["isError"].bool
            }
        }
        tools = restored
    }
    func refreshState() {
        Task { if let s = try? await rpc.request("get_state") { applyState(s) }; if let s = try? await rpc.request("get_session_stats") { stats = s } }
    }
    func refreshAgents() { guard Date().timeIntervalSince(lastAgentRefresh) > 0.5 else { return }; lastAgentRefresh = Date(); Task { if let s = try? await rpc.request("get_subagents") { subagents = s["subagents"].array } } }
    func saveAPIKey(provider: String, key: String) {
        let name = provider.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !key.isEmpty, !busy, !savingCredential else { return }
        savingCredential = true
        Task {
            defer { savingCredential = false }
            do {
                try await EngineCredentials.save(executable: executable, directory: agentDirectory.path, provider: name, key: key)
                preferredModel = nil; UserDefaults.standard.removeObject(forKey: "selectedModel")
                notice = "API Key 已安全保存"; if currentWorkspace != nil { connect() }
            } catch { self.error = error.localizedDescription }
        }
    }
    func loadProviders() { Task { do { let s = try await rpc.request("get_login_providers"); providers = s["providers"].array } catch { self.error = error.localizedDescription } } }
    func exportMarkdown() {
        let p = NSSavePanel(); p.nameFieldStringValue = title + ".md"; p.allowedContentTypes = [.plainText]
        guard p.runModal() == .OK, let url = p.url else { return }
        let text = "# \(title)\n\n" + messages.filter { ["user", "assistant"].contains($0.role) }.map { "## \($0.role == "user" ? "You" : "OMP")\n\n\($0.text)" }.joined(separator: "\n\n")
        do { try text.write(to: url, atomically: true, encoding: .utf8) } catch { self.error = error.localizedDescription }
    }
    func importSession() {
        guard !busy, let workspaceID else { return }; let p = NSOpenPanel(); p.allowedContentTypes = [.json, .data]
        guard p.runModal() == .OK, let url = p.url else { return }
        let c = Conversation(title: url.deletingPathExtension().lastPathComponent, workspaceID: workspaceID, sessionPath: url.path)
        conversations.insert(c, at: 0); selectConversation(c)
    }
    func browse(_ url: URL? = nil) {
        guard let root = currentWorkspace else { return }; let url = url ?? URL(fileURLWithPath: root.path); browsingPath = url
        do { fileNodes = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]).map { FileNode(url: $0, directory: (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false) }.sorted { $0.directory == $1.directory ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.directory } }
        catch { self.error = error.localizedDescription }
    }
    func openFile(_ node: FileNode) {
        if node.directory { browse(node.url); return }
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: node.url.path)
            guard (attrs[.size] as? Int ?? 0) <= 2_000_000 else { throw RPCError.message("文件过大，请在编辑器中打开") }
            preview = try String(contentsOf: node.url, encoding: .utf8); previewTitle = node.name
        } catch { self.error = error.localizedDescription }
    }
    func runTerminal() {
        guard connected, !terminalBusy, !terminalCommand.isEmpty else { return }
        terminalBusy = true; let c = terminalCommand; terminalCommand = ""; terminalOutput += "\n❯ \(c)\n"
        Task { defer { terminalBusy = false }; do { let r = try await rpc.request("bash", ["command": .string(c)], timeout: 600); terminalOutput += r["output"].string + "\nexit \(Int(r["exitCode"].number))\n" } catch { terminalOutput += error.localizedDescription + "\n" } }
    }
    func showDiff() {
        guard connected else { return }; previewTitle = "工作区变更"
        Task { do { let r = try await rpc.request("bash", ["command": .string("git diff --no-ext-diff --stat && git diff --no-ext-diff -- ." )]); preview = r["output"].string; if preview.isEmpty { preview = "工作区没有未暂存的变更。" } } catch { self.error = error.localizedDescription } }
    }
    func shutdown() { finishTask(interrupted: true); rpc.stop() }
}
