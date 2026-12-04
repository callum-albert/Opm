import Foundation

enum SlashCommands {
    static let desktop: [JSON] = [
        ("new", "新建会话"), ("clear", "清空当前会话上下文"), ("settings", "打开设置"),
        ("login", "打开模型账户或登录指定提供商"), ("plan", "切换至只读计划模式"),
        ("agent", "切换至 Agent 模式"), ("resume", "打开历史会话"),
        ("tree", "查看会话树、回到历史节点或切换分支"), ("btw", "旁支问答：[问题]；留空查看历史，不打断主任务")
    ].map { .object(["name": .string($0.0), "description": .string($0.1), "source": .string("desktop")]) }

    static func catalog(_ engine: [JSON]) -> [JSON] {
        desktop + engine.filter { command in !desktop.contains { $0["name"] == command["name"] } }
    }
    static func query(_ draft: String) -> String? {
        guard draft.hasPrefix("/"), !draft.contains("\n") else { return nil }
        return String(draft.dropFirst()).lowercased()
    }
    static func submission(_ draft: String, commands: [JSON], selectedIndex: Int = 0) -> String {
        let matches = suggestions(draft, commands: commands)
        guard !matches.isEmpty else { return draft }
        let index = matches.indices.contains(selectedIndex) ? selectedIndex : 0
        return "/" + matches[index]["name"].string
    }
    static func suggestions(_ draft: String, commands: [JSON]) -> [JSON] {
        guard let query = query(draft) else { return [] }
        var candidates = commands
        if let split = query.firstIndex(where: { $0.isWhitespace }) {
            let root = String(query[..<split])
            guard let command = commands.first(where: { matches(root, command: $0) }) else { return [] }
            candidates = command["subcommands"].array.map { subcommand in
                .object(["name": .string(command["name"].string + " " + subcommand["name"].string),
                         "description": subcommand["description"], "input": .object(["hint": subcommand["usage"]])])
            }
        }
        return candidates.enumerated().compactMap { index, command -> (JSON, Int, Int)? in
            let names = [command["name"].string] + command["aliases"].array.map(\.string)
            let rank = names.compactMap { score(query, name: $0.lowercased()) }.min()
                ?? (command["description"].string.localizedCaseInsensitiveContains(query) ? 10_000 : nil)
            return rank.map { (command, $0, index) }
        }.sorted { $0.1 == $1.1 ? $0.2 < $1.2 : $0.1 < $1.1 }.map { $0.0 }
    }
    private static func score(_ query: String, name: String) -> Int? {
        if query.isEmpty || query == name { return 0 }
        if name.hasPrefix(query) { return 100 + name.count - query.count }
        if let range = name.range(of: query) { return 500 + name.distance(from: name.startIndex, to: range.lowerBound) }
        var remaining = name[...], gaps = 0
        for character in query {
            guard let index = remaining.firstIndex(of: character) else { return nil }
            gaps += remaining.distance(from: remaining.startIndex, to: index)
            remaining = remaining[remaining.index(after: index)...]
        }
        return 1000 + gaps + name.count - query.count
    }
    static func matches(_ name: String, command: JSON) -> Bool {
        command["name"].string == name || command["aliases"].array.contains(.string(name))
    }
}

extension AppStore {
    var slashCommands: [JSON] { SlashCommands.catalog(availableCommands) }

    /// Native UI commands stay local; other advertised commands use the SDK's slash dispatcher.
    func sendSlash(_ text: String) {
        let parts = text.dropFirst().split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard let first = parts.first else { notice = "选择命令后按 Tab 补全，再按回车发送"; return }
        let name = String(first), arguments = parts.count > 1 ? String(parts[1]) : ""
        guard let command = slashCommands.first(where: { SlashCommands.matches(name, command: $0) }) else {
            error = "未知或当前桌面端不可用的命令：/\(name)。输入 / 查看可用命令。"; return
        }
        guard attachments.isEmpty else { notice = "运行命令前请先移除附件"; return }
        if command["source"].string == "desktop" {
            if name == "tree" {
                guard arguments.isEmpty else { notice = "/tree 不需要参数"; return }
                guard connected else { notice = "请先连接工作区"; return }
                draft = ""; openSessionTree(); return
            }
            if name == "btw" {
                guard connected else { notice = "请先连接工作区"; return }
                guard arguments.isEmpty || !btwRunning else { btwError = "请等待当前旁支回答结束，或先停止它"; showBtw = true; return }
                draft = ""; openBtw()
                if !arguments.isEmpty { askBtw(arguments) }
                return
            }
            if name == "settings" { settingsTab = 0; showSettings = true; draft = ""; return }
            guard !busy else { notice = "请先停止当前任务再运行 /\(name)"; return }
            if !arguments.isEmpty && name != "login" { notice = "/\(name) 不需要参数"; return }
            switch name {
            case "new": draft = ""; newConversation()
            case "settings": break
            case "login":
                draft = ""
                if arguments.isEmpty { settingsTab = 1; showSettings = true }
                else if connected { self.command("login", ["providerId": .string(arguments)]) }
                else { notice = "请先连接工作区" }
            case "plan", "agent":
                draft = ""; mode = name
                if currentWorkspace != nil { connect() }
            case "resume": draft = ""; capabilityTab = 1; showCapabilities = true
            case "clear":
                guard connected else { notice = "请先连接工作区"; return }
                draft = ""; let gen = generation
                Task {
                    guard generation == gen else { return }
                    do {
                        _ = try await rpc.request("clear_context")
                        guard generation == gen else { return }
                        messages = []; tools = []; context = .null
                        taskRuns.removeAll { $0.conversationID == selectedID }
                        await reloadAfterSlash(generation: gen)
                    }
                    catch { if generation == gen { self.error = error.localizedDescription } }
                }
            default: break
            }
            return
        }
        guard connected else { notice = "连接后才能运行指令"; return }
        let gen = generation
        Task {
            guard generation == gen else { return }
            do {
                let response = try await rpc.request("prompt", ["message": .string(text)], timeout: 600)
                guard generation == gen else { return }
                if response["agentInvoked"] == .bool(false) { await reloadAfterSlash(generation: gen) }
            } catch { if generation == gen { self.error = error.localizedDescription } }
        }
        draft = ""
    }

    func reloadAfterSlash(generation expected: UUID) async {
        guard generation == expected else { return }
        do {
            let state = try await rpc.request("get_state")
            guard generation == expected else { return }
            applyState(state)
            guard !busy else { return }
            let history = try await rpc.request("get_messages")
            guard generation == expected, !busy else { return }
            // Keep local command output, which the SDK intentionally does not persist in history.
            let output = messages.filter { $0.id.hasPrefix("command-") }
            messages = history["messages"].array.enumerated().map { TranscriptItem.parse($0.element, id: "history-\($0.offset)") } + output
            restoreTools()
        } catch { if generation == expected { self.error = error.localizedDescription } }
    }
}
