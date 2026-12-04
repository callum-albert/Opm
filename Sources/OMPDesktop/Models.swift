import Foundation

struct Workspace: Identifiable, Codable, Hashable {
    var id = UUID(); var path: String
    var name: String { URL(fileURLWithPath: path).lastPathComponent }
}
struct Conversation: Identifiable, Codable {
    var id = UUID(); var title = "新会话"; var workspaceID: UUID; var sessionPath: String?; var updated = Date(); var pinned = false
}
struct TranscriptItem: Identifiable, Equatable {
    var id: String; var role: String; var text: String; var thinking: String = ""; var raw: JSON = .null
    static func parse(_ m: JSON, id: String) -> Self {
        let content = m["content"]
        let text: String
        if case .string(let s) = content { text = s }
        else { text = content.array.filter { $0["type"].string == "text" }.map { $0["text"].string }.joined(separator: "\n") }
        let thinking = content.array.filter { $0["type"].string == "thinking" }.map { $0["thinking"].string }.joined(separator: "\n")
        return Self(id: id, role: m["role"].string, text: text, thinking: thinking, raw: m)
    }
}
struct ToolRun: Identifiable, Equatable {
    var id: String; var name: String; var arguments: JSON; var output = ""; var finished = false; var isError = false
    var summary: String {
        for key in ["path", "command", "pattern", "query", "description", "task"] { let s = arguments[key].string; if !s.isEmpty { return s } }
        return ""
    }
    var icon: String {
        switch name { case "bash": return "terminal"; case "read": return "doc.text"; case "edit", "write", "ast_edit": return "pencil.line"; case "grep", "glob", "find": return "magnifyingglass"; case "task": return "person.2"; case "web_search": return "globe"; default: return "wrench.and.screwdriver" }
    }
}
struct ModelOption: Identifiable, Equatable {
    var provider: String; var modelID: String; var name: String
    var id: String { provider + "/" + modelID }
    init(_ j: JSON) { provider = j["provider"].string; modelID = j["id"].string; name = j["name"].string.isEmpty ? modelID : j["name"].string }
}
struct Attachment: Identifiable { var id = UUID(); var url: URL; var isImage: Bool { ["png", "jpg", "jpeg", "gif", "webp"].contains(url.pathExtension.lowercased()) } }
struct UIRequest: Identifiable {
    var frame: JSON
    var id: String { frame["id"].string }
    var method: String { frame["method"].string }
    var approvalOption: String? {
        guard method == "select" else { return nil }
        let options = frame["options"].array.map(\.string)
        guard options.contains("Deny") else { return nil }
        return options.first { $0 == "Approve Once" } ?? options.first { $0 == "Approve" }
    }
    var isApproval: Bool { method == "confirm" || approvalOption != nil }
    func approvalResponse(allow: Bool) -> [String: JSON] {
        method == "confirm" ? ["confirmed": .bool(allow)] : ["value": .string(allow ? approvalOption ?? "Deny" : "Deny")]
    }
    func keyboardResponse(keyCode: UInt16) -> [String: JSON]? {
        guard isApproval else { return nil }
        if keyCode == 36 || keyCode == 76 { return approvalResponse(allow: true) }
        if keyCode == 53 { return approvalResponse(allow: false) }
        return nil
    }
}
struct FileNode: Identifiable { var url: URL; var directory: Bool; var id: String { url.path }; var name: String { url.lastPathComponent } }
struct GitFile: Identifiable, Equatable {
    var path: String; var index: String; var worktree: String
    var id: String { path }
    var staged: Bool { index != " " && index != "?" }
    var untracked: Bool { index == "?" }
    var label: String { (index + worktree).trimmingCharacters(in: .whitespaces) }
}
struct SessionSummary: Identifiable, Equatable {
    var id: String; var title: String; var cwd: String; var path: String; var updated: Date
}
struct SavedState: Codable { var workspaces: [Workspace]; var conversations: [Conversation]; var selectedID: UUID?; var taskRuns: [TaskRun]? = nil }
