import Testing
import Foundation
@testable import OMPDesktop

struct ProtocolTests {
    @Test func testSplitUTF8AndMultipleFrames() throws {
        let wire = Data("{\"type\":\"message_update\",\"text\":\"你好 🌊\"}\n{\"type\":\"agent_end\"}\n".utf8)
        var decoder = LineDecoder(), frames: [JSON] = []
        for byte in wire { frames += try decoder.append(Data([byte])) }
        #expect(frames.count == 2)
        #expect(frames[0]["text"].string == "你好 🌊")
        #expect(frames[1]["type"].string == "agent_end")
    }
    @Test func testNonJSONDiagnosticsDoNotCorruptFrames() throws {
        var decoder = LineDecoder()
        let frames = try decoder.append(Data("diagnostic\n\n{\"success\":true}\n".utf8))
        #expect(frames.count == 1); #expect(frames[0]["success"].bool)
    }
    @Test func testJSONRoundTripRetainsUnknownFields() throws {
        let value: JSON = .object(["newCapability": .array([.bool(true), .null, .number(42), .string("中文")])])
        #expect(try JSONDecoder().decode(JSON.self, from: JSONEncoder().encode(value)) == value)
    }
    @Test func testTranscriptSeparatesThinkingAndText() {
        let message: JSON = .object(["role": .string("assistant"), "content": .array([
            .object(["type": .string("thinking"), "thinking": .string("reason")]),
            .object(["type": .string("text"), "text": .string("answer")]),
            .object(["type": .string("toolCall"), "name": .string("bash")])])])
        let item = TranscriptItem.parse(message, id: "1")
        #expect(item.text == "answer"); #expect(item.thinking == "reason")
    }
    @Test @MainActor func testMessageSnapshotsReplaceRatherThanDuplicate() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = AppStore(stateDirectory: dir)
        func frame(_ type: String, _ text: String) -> JSON { .object(["type": .string(type), "messageId": .string("m1"), "message": .object(["role": .string("assistant"), "content": .array([.object(["type": .string("text"), "text": .string(text)])])])]) }
        store.handle(frame("message_start", "")); store.handle(frame("message_update", "a")); store.handle(frame("message_end", "answer"))
        #expect(store.messages.count == 1); #expect(store.messages[0].text == "answer")
    }
    @Test func testGitStatusParsing() {
        let files = AppStore.parseGitStatus(" M Sources/App.swift\nA  New.swift\n?? notes.txt\nR  old.swift -> new.swift\n")
        #expect(files.count == 4)
        #expect(files[0].path == "Sources/App.swift" && !files[0].staged)
        #expect(files[1].path == "New.swift" && files[1].staged)
        #expect(files[2].path == "notes.txt" && files[2].untracked)
        #expect(files[3].path == "new.swift")
    }
    @Test func testSessionIndexParsesTitleAndCwd() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("2026-01-01T00-00-00-000Z_test.jsonl")
        let lines = """
        {"type":"title","v":1,"title":"恢复测试","source":"auto","updatedAt":"2026-01-02T03:04:05.000Z"}
        {"type":"session","version":3,"id":"session-1","timestamp":"2026-01-01T00:00:00.000Z","cwd":"/tmp/workspace"}
        """
        try lines.write(to: file, atomically: true, encoding: .utf8)
        let sessions = AppStore.scanSessions([root])
        #expect(sessions.count == 1)
        #expect(sessions[0].title == "恢复测试")
        #expect(sessions[0].cwd == "/tmp/workspace")
        #expect(sessions[0].path == file.resolvingSymlinksInPath().path)
    }
    @Test func testFileMentionsStayRelative() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let nested = root.appendingPathComponent("Sources")
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try "x".write(to: nested.appendingPathComponent("App.swift"), atomically: true, encoding: .utf8)
        try "x".write(to: nested.appendingPathComponent("skip.md"), atomically: true, encoding: .utf8)
        let files = AppStore.scanFiles(root.path)
        #expect(files.contains("Sources/App.swift"))
        #expect(!files.contains { $0.hasPrefix("/") })
    }
    @Test @MainActor func testCommandOutputAndCatalogUpdateAreVisible() {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.handle(.object(["type": .string("available_commands_update"), "commands": .array([
            .object(["name": .string("compact"), "description": .string("Compact the conversation")])])]))
        #expect(store.availableCommands.count == 1)
        store.handle(.object(["type": .string("command_output"), "text": .string("Context compacted")]))
        #expect(store.messages.last?.text == "Context compacted")
    }
    @Test @MainActor func testApprovalRemainsPendingUntilUserResponse() {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.handle(.object(["type": .string("extension_ui_request"), "id": .string("approval"), "method": .string("confirm"), "title": .string("Run command?")]))
        #expect(store.requests.count == 1)
        store.handle(.object(["type": .string("extension_ui_request"), "method": .string("cancel"), "targetId": .string("approval")]))
        #expect(store.requests.isEmpty)
    }
    @Test @MainActor func testToolLifecycleAndFailure() {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.handle(.object(["type": .string("tool_execution_start"), "toolCallId": .string("t"), "toolName": .string("bash"), "args": .object(["command": .string("false")])]))
        store.handle(.object(["type": .string("tool_execution_end"), "toolCallId": .string("t"), "isError": .bool(true), "result": .object(["content": .array([.object(["text": .string("exit 1")])])])]))
        #expect(store.tools.count == 1); #expect(store.tools[0].finished); #expect(store.tools[0].isError); #expect(store.tools[0].output == "exit 1")
    }
    @Test @MainActor func testRestoredConversationStartsInHistoryLoadingState() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let original = AppStore(stateDirectory: dir)
        let workspace = Workspace(path: "/tmp")
        let conversation = Conversation(title: "Restored", workspaceID: workspace.id)
        original.workspaces = [workspace]; original.conversations = [conversation]; original.selectedID = conversation.id; original.persist()
        let restored = AppStore(stateDirectory: dir)
        #expect(restored.loadingHistory)
        #expect(restored.messages.isEmpty)
    }
    @Test @MainActor func testWorkspaceIndexPersistsWithoutCopyingTranscript() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AppStore(stateDirectory: dir); let w = Workspace(path: "/tmp")
        let c = Conversation(title: "Persistent", workspaceID: w.id, sessionPath: "/tmp/session.jsonl")
        store.workspaces = [w]; store.conversations = [c]; store.selectedID = c.id; store.persist()
        let restored = AppStore(stateDirectory: dir)
        #expect(restored.currentConversation?.title == "Persistent"); #expect(restored.currentWorkspace?.path == "/tmp")
    }
    @Test @MainActor func testDisconnectedRequestFailsImmediately() async {
        let client = RPCClient()
        do { _ = try await client.request("get_state"); Issue.record("Expected disconnected error") } catch { #expect(error.localizedDescription.contains("尚未连接")) }
    }
    private func makeServerFrames(_ value: JSON) throws -> [Data] {
        let payload = try JSONEncoder().encode(value), size = 256 * 1024
        let count = (payload.count + size - 1) / size
        return try (0..<count).map { index in
            let chunk: JSON = .object(["type": .string("rpc_chunk"), "chunkId": .string("server-test"), "index": .number(Double(index)), "count": .number(Double(count)), "byteLength": .number(Double(payload.count)), "data": .string(payload.subdata(in: index * size..<min((index + 1) * size, payload.count)).base64EncodedString())])
            var data = try JSONEncoder().encode(chunk); data.append(10); return data
        }
    }
    @Test func testLargeCommandsRemainSingleLogicalInputLines() throws {
        let value: JSON = .object(["type": .string("prompt"), "message": .string(String(repeating: "x", count: 1_200_000))])
        let data = try RPCFraming.encodeCommand(value)
        #expect(data.count > RPCFraming.frameLimit)
        #expect(data.filter { $0 == 10 }.count == 1)
        #expect(try JSONDecoder().decode(JSON.self, from: data) == value)
    }
    @Test func testLargeImageFramesRoundTripWithoutTruncation() throws {
        let value: JSON = .object(["type": .string("prompt"), "message": .string("中文"), "images": .array([.object(["data": .string(String(repeating: "a", count: 1_200_000))])])])
        let frames = try makeServerFrames(value)
        #expect(frames.count > 1)
        var lines = LineDecoder(), decoder = RPCReassembler()
        var result: JSON?
        for line in frames {
            #expect(line.count <= RPCFraming.frameLimit)
            for frame in try lines.append(line) { if let decoded = try decoder.append(frame) { result = decoded } }
        }
        #expect(result == value)
    }
    @Test func testBrokenChunkOrderIsRejected() throws {
        let frames = try makeServerFrames(.object(["text": .string(String(repeating: "x", count: 1_200_000))]))
        let second = try JSONDecoder().decode(JSON.self, from: frames[1])
        var decoder = RPCReassembler()
        do { _ = try decoder.append(second); Issue.record("Out-of-order image chunks must fail") } catch { #expect(error.localizedDescription.contains("顺序")) }
    }
    @Test @MainActor func testEngineResolutionIsConfinedToApplicationBundle() {
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        let expected = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/omp-engine").path
        #expect(store.executable == expected)
        #expect(!store.executable.contains(".local/bin"))
        #expect(store.engineManifest == .null)
    }
    @Test @MainActor func testRPCProcessCorrelatesResponsesAndReportsErrors() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let executable = dir.appendingPathComponent("fixture")
        let script = """
        #!/usr/bin/python3
        import sys,json
        if '--mode' in sys.argv or '--cwd' in sys.argv or '--workspace' not in sys.argv:
            raise SystemExit('Desktop host received CLI arguments')
        for line in sys.stdin:
            x=json.loads(line)
            print(json.dumps({'id':x.get('id'),'type':'response','command':x['type'],'success':x['type']!='fail','data':{'echo':x['type']},'error':'rejected'}),flush=True)
        """
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        let client = RPCClient(); try await client.start(executable: executable.path, cwd: dir.path, session: nil, approval: "write", plan: false)
        defer { client.stop() }
        let result = try await client.request("get_state")
        #expect(result["echo"].string == "get_state")
        do { _ = try await client.request("fail"); Issue.record("Expected rejection") } catch { #expect(error.localizedDescription == "rejected") }
    }
}
