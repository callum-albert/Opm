import SwiftUI

struct SessionTreeRow: Identifiable {
    var id: String
    var depth: Int
    var title: String
    var role: String
    var active: Bool

    static func parse(_ snapshot: JSON) -> [Self] {
        var stack = snapshot["tree"].array.reversed().map { ($0, 0) }
        var parents: [String: String] = [:], rows: [Self] = []
        while let (node, depth) = stack.popLast() {
            let entry = node["entry"], id = entry["id"].string
            if !id.isEmpty { parents[id] = entry["parentId"].string }
            let role = entry["message"]["role"].string
            let kind = entry["type"].string
            if !id.isEmpty && ((kind == "message" && ["user", "assistant"].contains(role)) || ["compaction", "branch_summary"].contains(kind)) {
                let text = TranscriptItem.parse(entry["message"], id: id).text
                let label = node["label"].string
                rows.append(Self(id: id, depth: depth,
                                 title: String((label.isEmpty ? (text.isEmpty ? (kind == "compaction" ? "上下文压缩" : kind == "branch_summary" ? "分支摘要" : "工具调用／思考") : text) : label).prefix(300)),
                                 role: role, active: false))
            }
            let children = node["children"].array
            stack.append(contentsOf: children.reversed().map { ($0, depth + (children.count > 1 ? 1 : 0)) })
        }
        var cursor = snapshot["leafId"].string, visited = Set<String>()
        let visible = Set(rows.map(\.id))
        while !cursor.isEmpty && visited.insert(cursor).inserted {
            if visible.contains(cursor) {
                if let i = rows.firstIndex(where: { $0.id == cursor }) { rows[i].active = true }
                break
            }
            cursor = parents[cursor] ?? ""
        }
        return rows
    }
}

struct BtwTopic: Identifiable, Equatable {
    var raw: JSON
    var id: String { raw["id"].string }
    var turns: [JSON] { [raw] + raw["followUps"].array }
    var status: String { turns.last?["status"].string ?? "" }
    mutating func append(_ delta: String) {
        guard status == "running" else { return }
        updateLatest { fields in fields["answer"] = .string((fields["answer"]?.string ?? "") + delta) }
    }
    mutating func interrupt() {
        guard status == "running" else { return }
        updateLatest { $0["status"] = .string("interrupted") }
    }
    private mutating func updateLatest(_ update: (inout [String: JSON]) -> Void) {
        guard case .object(var fields) = raw else { return }
        var followUps = fields["followUps"]?.array ?? []
        if let last = followUps.last, case .object(var turn) = last {
            update(&turn)
            followUps[followUps.count - 1] = .object(turn); fields["followUps"] = .array(followUps)
        } else { update(&fields) }
        raw = .object(fields)
    }
}

extension AppStore {
    var btwRunning: Bool { btwStarting || btwTopics.contains { $0.status == "running" } }
    func openSessionTree() {
        guard connected else { notice = "连接工作区后可查看会话树"; return }
        showBtw = false; showSessionTree = true; treeLoading = true; treeError = nil
        let gen = generation
        Task {
            guard generation == gen else { return }
            do {
                let snapshot = try await rpc.request("get_tree")
                guard generation == gen else { return }
                sessionTree = SessionTreeRow.parse(snapshot)
                treeSelection = sessionTree.first(where: \.active)?.id
            } catch { if generation == gen { treeError = error.localizedDescription } }
            if generation == gen { treeLoading = false }
        }
    }
    func navigateTree(to id: String) {
        guard connected, !busy, !treeLoading, sessionTree.contains(where: { $0.id == id }) else { return }
        treeLoading = true; treeError = nil
        let gen = generation
        Task {
            guard generation == gen else { return }
            do {
                let result = try await rpc.request("navigate_tree", ["entryId": .string(id), "summarize": .bool(false)])
                guard generation == gen else { return }
                guard !result["cancelled"].bool else { treeLoading = false; return }
                messages = []; tools = []; loadingHistory = true
                await reloadAfterSlash(generation: gen)
                guard generation == gen else { return }
                if case .string(let text) = result["editorText"] { draft = text }
                btwTopics = []; showSessionTree = false; loadingHistory = false
            } catch { if generation == gen { treeError = error.localizedDescription } }
            if generation == gen { treeLoading = false }
        }
    }
    func openBtw() {
        guard connected else { notice = "连接工作区后可使用旁支问答"; return }
        showSessionTree = false; showInspector = false; showBtw = true; btwError = nil
        let gen = generation
        Task {
            guard generation == gen else { return }
            do {
                let history = try await rpc.request("get_btw_history")
                guard generation == gen else { return }
                // Live records may have advanced while the history request was in flight.
                for record in history["records"].array where !btwTopics.contains(where: { $0.id == record["id"].string }) {
                    btwTopics.append(BtwTopic(raw: record))
                }
                btwTopics.sort { $0.raw["createdAt"].number > $1.raw["createdAt"].number }
            } catch { if generation == gen { btwError = error.localizedDescription } }
        }
    }
    func askBtw(_ question: String, recordID: String? = nil) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard connected, !question.isEmpty else { return }
        guard !btwRunning else { btwError = "请等待当前旁支回答结束，或先停止它"; return }
        showInspector = false; showBtw = true; btwStarting = true; btwError = nil
        let gen = generation
        Task {
            guard generation == gen else { return }
            do {
                var fields: [String: JSON] = ["question": .string(question)]
                if let recordID { fields["recordId"] = .string(recordID) }
                let result = try await rpc.request("btw", fields, timeout: 60)
                guard generation == gen else { return }
                let record = result["record"]
                if !record["id"].string.isEmpty && !btwTopics.contains(where: { $0.id == record["id"].string }) { receiveBtw(record) }
            } catch { if generation == gen { btwError = error.localizedDescription } }
            if generation == gen { btwStarting = false }
        }
    }
    func receiveBtw(_ record: JSON) {
        guard !record["id"].string.isEmpty else { return }
        if let i = btwTopics.firstIndex(where: { $0.id == record["id"].string }) { btwTopics[i] = BtwTopic(raw: record) }
        else { btwTopics.insert(BtwTopic(raw: record), at: 0) }
    }
    func cancelBtw(_ id: String?) {
        command("btw_cancel", id.map { ["recordId": .string($0)] } ?? [:])
    }
}

struct SessionTreeSheet: View {
    @Bindable var store: AppStore
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Label("会话树", systemImage: "point.3.connected.trianglepath.dotted").font(.headline); Spacer(); Button("完成") { store.showSessionTree = false }.keyboardShortcut(.cancelAction) }
            Text("选择节点切换分支，原分支会保留。选择用户指令会回到该指令发送前，并将它放回输入框。")
                .font(.system(size: 11)).foregroundStyle(.secondary)
            if let error = store.treeError { Text(error).font(.system(size: 11)).foregroundStyle(.orange).textSelection(.enabled) }
            if store.treeLoading { ProgressView().controlSize(.small) }
            List(selection: $store.treeSelection) {
                ForEach(store.sessionTree) { row in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: row.role == "user" ? "person" : "arrow.triangle.branch").frame(width: 16).foregroundStyle(.secondary)
                        Text(row.title.replacingOccurrences(of: "\n", with: " ")).font(.system(size: 12)).lineLimit(2)
                        Spacer()
                        if row.active { Text("当前位置").font(.system(size: 10)).foregroundStyle(.secondary) }
                    }.padding(.leading, CGFloat(min(row.depth, 12)) * 14).padding(.vertical, 4).tag(row.id)
                }
            }.listStyle(.inset).overlay { if store.sessionTree.isEmpty && !store.treeLoading { Text("当前会话还没有可切换的节点").foregroundStyle(.secondary) } }
            HStack {
                Button("刷新") { store.openSessionTree() }.disabled(store.treeLoading)
                Spacer()
                Button("切换到所选节点") { if let id = store.treeSelection { store.navigateTree(to: id) } }
                    .buttonStyle(.borderedProminent).disabled(store.treeSelection == nil || store.busy || store.treeLoading)
            }
            if store.busy { Text("主任务运行时可以查看；停止任务后才能切换分支。").font(.system(size: 10)).foregroundStyle(.secondary) }
        }.padding(20).frame(width: 700, height: 540)
            .foregroundStyle(.primary).background(Color(nsColor: .windowBackgroundColor))
    }
}

struct BtwPanel: View {
    @Bindable var store: AppStore
    @ViewState private var question = ""
    @ViewState private var replyTo: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Label("BTW · 旁支问答", systemImage: "bubble.left.and.bubble.right").font(.headline); Spacer(); Button("收起") { store.showBtw = false }.keyboardShortcut(.cancelAction) }
            Text("基于当前上下文单独回答，不调用工具、不写入主对话；主任务会继续运行。").font(.system(size: 11)).foregroundStyle(.secondary)
            if let error = store.btwError { Text(error).font(.system(size: 11)).foregroundStyle(.orange).textSelection(.enabled) }
            if store.btwStarting { HStack { ProgressView().controlSize(.small); Text("正在启动旁支问答…").font(.system(size: 11)); Spacer(); Button("取消") { store.cancelBtw(nil) } } }
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(store.btwTopics) { topic in
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(topic.turns.enumerated()), id: \.offset) { _, turn in
                                Text(turn["question"].string).font(.system(size: 13, weight: .semibold)).textSelection(.enabled)
                                if !turn["answer"].string.isEmpty { MarkdownBody(text: turn["answer"].string) }
                                if !turn["error"].string.isEmpty { Text(turn["error"].string).foregroundStyle(.orange).font(.system(size: 11)).textSelection(.enabled) }
                            }
                            HStack {
                                if topic.status == "running" { ProgressView().controlSize(.small); Text("正在回答…").font(.system(size: 11)); Spacer(); Button("停止旁支回答") { store.cancelBtw(topic.id) } }
                                else { Text(topic.status == "complete" ? "已完成" : topic.status == "cancelled" ? "已停止" : topic.status == "interrupted" ? "已中断" : "出错").font(.system(size: 10)).foregroundStyle(.secondary); Spacer(); Button("追问这个话题") { replyTo = topic.id }.disabled(store.btwRunning) }
                            }
                            Color.clear.frame(height: 1).id(topic.id + "-end")
                        }.padding(14).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                if store.btwTopics.isEmpty { Text("可以随时问一个旁支问题，例如：/btw 为什么这里需要加锁？").foregroundStyle(.secondary).padding(.top, 40) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: store.btwTopics) { old, topics in
                    if let changed = topics.first(where: { topic in old.first(where: { $0.id == topic.id }) != topic }) {
                        proxy.scrollTo(changed.id + "-end", anchor: .bottom)
                    }
                }
            }
            if let id = replyTo, let topic = store.btwTopics.first(where: { $0.id == id }) {
                HStack { Text("追问：\(topic.raw["question"].string)").lineLimit(1); Spacer(); Button("改为新问题") { replyTo = nil } }.font(.system(size: 11))
            }
            HStack(alignment: .bottom) {
                PromptEditor(text: $question, placeholder: "输入旁支问题…", onSubmit: submit)
                    .frame(height: 54).padding(8).background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 9))
                Button("发送", action: submit).buttonStyle(.borderedProminent).disabled(!canSend)
            }
        }.padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(.primary).background(Color(nsColor: .windowBackgroundColor))
    }
    private var canSend: Bool { !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.btwRunning && store.connected }
    private func submit() { guard canSend else { return }; store.askBtw(question, recordID: replyTo); question = "" }
}
