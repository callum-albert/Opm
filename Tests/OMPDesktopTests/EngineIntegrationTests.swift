import Testing
import Foundation
@testable import OMPDesktop

struct EngineIntegrationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["OMP_TEST_ENGINE"] != nil))
    @MainActor func nativeClientRunsBundledEngineAndRestoresSession() async throws {
        let engine = try #require(ProcessInfo.processInfo.environment["OMP_TEST_ENGINE"])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("omp-native-client-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let client = RPCClient()
        defer { client.stop() }
        try await client.start(executable: engine, cwd: root.path, session: nil, approval: "write", plan: false, isolated: root.appendingPathComponent("Agent").path)
        _ = try await client.request("negotiate_protocol", ["protocolVersion": .number(2)], timeout: 60)
        let state = try await client.request("get_state", timeout: 60)
        let path = state["sessionFile"].string
        #expect(FileManager.default.fileExists(atPath: path))
        let script = "printf 'native-client-ok' > native.txt; cat native.txt #" + String(repeating: "x", count: 1_100_000)
        let execution = try await client.request("bash", ["command": .string(script)], timeout: 60)
        #expect(execution["exitCode"].number == 0)
        #expect(execution["output"].string.contains("native-client-ok"))
        let messages = try await client.request("get_messages", timeout: 60)
        #expect(messages["messages"].array.contains { $0["command"].string == script })
        _ = try await client.request("set_session_name", ["name": .string("Native client integration")])
        try await client.start(executable: engine, cwd: root.path, session: path, approval: "write", plan: false, isolated: root.appendingPathComponent("Agent").path)
        let resumed = try await client.request("get_state", timeout: 60)
        #expect(resumed["sessionId"].string == state["sessionId"].string)
        #expect(resumed["sessionName"].string == "Native client integration")
        client.stop()
        try await EngineCredentials.save(executable: engine, directory: root.appendingPathComponent("Agent").path, provider: "desktop-verification", key: "not-a-real-provider-credential")
    }
}
