import AppKit
import Testing
@testable import OMPDesktop

struct InteractionTests {
    private func command(_ name: String, description: String = "", aliases: [String] = []) -> JSON {
        .object(["name": .string(name), "description": .string(description), "aliases": .array(aliases.map(JSON.string))])
    }
    private func key(_ code: UInt16, window: NSWindow? = nil, flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: window?.windowNumber ?? 0, context: nil,
                         characters: code == 48 ? "\t" : "\r", charactersIgnoringModifiers: "", isARepeat: repeatKey, keyCode: code)!
    }
    @Test func slashRankingPrefersExactThenPrefixThenFuzzyAndDescription() {
        let commands = [command("other", description: "compact something"), command("mycompact"), command("compare"), command("compact")]
        #expect(SlashCommands.suggestions("/compact", commands: commands).first?["name"].string == "compact")
        #expect(SlashCommands.suggestions("/compa", commands: commands).map { $0["name"].string } == ["compare", "compact", "mycompact", "other"])
        #expect(SlashCommands.suggestions("/cmpct", commands: commands).first?["name"].string == "compact")
        #expect(SlashCommands.suggestions("/models", commands: [command("model", aliases: ["models"])]).first?["name"].string == "model")
        #expect(SlashCommands.suggestions("hello /comp", commands: commands).isEmpty)
        #expect(SlashCommands.suggestions("/", commands: SlashCommands.catalog(commands)).isEmpty == false)
    }
    @Test func subcommandsCompleteWithoutReplacingArguments() {
        let commands: [JSON] = [.object(["name": .string("mcp"), "subcommands": .array([
            .object(["name": .string("list")]), .object(["name": .string("add")])])])]
        #expect(SlashCommands.suggestions("/mcp a", commands: commands).first?["name"].string == "mcp add")
        #expect(SlashCommands.suggestions("/mcp add server-url", commands: commands).isEmpty)
    }
    @Test @MainActor func returnExecutesFirstMatchWhilePreservingArguments() {
        let commands = SlashCommands.catalog([command("compact")])
        #expect(SlashCommands.submission("/comp", commands: commands) == "/compact")
        #expect(SlashCommands.submission("/tr", commands: commands) == "/tree")
        #expect(SlashCommands.submission("/btw 为什么加锁", commands: commands) == "/btw 为什么加锁")
        #expect(SlashCommands.submission("normal prompt", commands: commands) == "normal prompt")
        #expect(SlashCommands.submission("/no-such-command", commands: commands) == "/no-such-command")
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.draft = SlashCommands.submission("/set", commands: commands)
        store.send()
        #expect(store.showSettings)
        #expect(store.draft.isEmpty)
    }
    @Test func returnApprovesOnlyThisCallAndNeverBroadensGrants() {
        let request = UIRequest(frame: .object(["method": .string("select"), "options": .array([
            .string("Approve Directory: /tmp"), .string("Always Approve Directory: /tmp"), .string("Approve Once"), .string("Deny")])]))
        #expect(request.keyboardResponse(keyCode: 36) == ["value": .string("Approve Once")])
        #expect(request.keyboardResponse(keyCode: 76) == ["value": .string("Approve Once")])
        #expect(request.keyboardResponse(keyCode: 53) == ["value": .string("Deny")])
        let unrelated = UIRequest(frame: .object(["method": .string("select"), "options": .array([.string("Yes"), .string("No")])]))
        #expect(unrelated.keyboardResponse(keyCode: 36) == nil)
    }
    @Test @MainActor func staleApprovalCannotAnswerTheNextRequest() {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let previous = UIRequest(frame: .object(["id": .string("old"), "method": .string("confirm")]))
        let current = UIRequest(frame: .object(["id": .string("new"), "method": .string("select")]))
        store.requests = [current]
        store.respond(previous, fields: previous.approvalResponse(allow: true))
        #expect(store.requests.first?.id == "new")
        #expect(store.error == nil)
    }
    @Test @MainActor func tabCompletesWithoutSendingAndReturnSubmits() {
        _ = NSApplication.shared
        let editor = ComposerTextView(); editor.isRichText = false; editor.allowsUndo = true
        editor.string = "/comp"
        var sent = 0
        editor.onComplete = { "/compact " }
        editor.onSubmit = { sent += 1 }
        editor.keyDown(with: key(48))
        #expect(editor.string == "/compact ")
        #expect(sent == 0)
        editor.keyDown(with: key(36))
        #expect(sent == 1)
        editor.keyDown(with: key(76))
        #expect(sent == 2)
        editor.setMarkedText("中", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.keyDown(with: key(36))
        #expect(sent == 2)
    }
    @Test @MainActor func desktopCommandsAreLocalAndUnknownSlashKeepsDraft() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AppStore(stateDirectory: dir)
        store.draft = "/settings"; store.send()
        #expect(store.showSettings)
        #expect(store.draft.isEmpty)
        store.draft = "/not-a-real-command"; store.send()
        #expect(store.error?.contains("不可用") == true)
        #expect(store.draft == "/not-a-real-command")
        #expect(store.taskRuns.isEmpty)
    }
    @Test @MainActor func slashUsesCommandDispatcherEvenWhileAgentIsBusy() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let executable = dir.appendingPathComponent("fixture")
        try """
        #!/usr/bin/python3
        import sys,json
        for line in sys.stdin:
            value=json.loads(line)
            with open('requests.jsonl','a') as f: f.write(line)
            data={'agentInvoked':False} if value['type']=='prompt' else {'isStreaming':True}
            print(json.dumps({'type':'response','id':value['id'],'success':True,'data':data}),flush=True)
        """.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let store = AppStore(stateDirectory: dir)
        try await store.rpc.start(executable: executable.path, cwd: dir.path, session: nil, approval: "write", plan: false)
        defer { store.rpc.stop() }
        store.connected = true; store.busy = true; store.availableCommands = [command("model")]
        store.draft = "/model"; store.send()
        let log = dir.appendingPathComponent("requests.jsonl")
        for _ in 0..<40 {
            if FileManager.default.fileExists(atPath: log.path) { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let line = try #require(String(contentsOf: log, encoding: .utf8).split(separator: "\n").first)
        let request = try JSONDecoder().decode(JSON.self, from: Data(line.utf8))
        #expect(request["type"].string == "prompt")
        #expect(request["message"].string == "/model")
        #expect(store.taskRuns.isEmpty)
    }
}
