import Foundation

struct EngineCredentials {
    static func save(executable: String, directory: String, provider: String, key: String) async throws {
        try await Task.detached(priority: .userInitiated) {
            let process = Process(), input = Pipe(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = ["--store-api-key"]
            var env = ProcessInfo.processInfo.environment
            let root = URL(fileURLWithPath: directory).deletingLastPathComponent()
            env["PI_CODING_AGENT_DIR"] = directory
            env["OMP_DESKTOP_ROOT"] = root.path
            env["PI_NATIVES_DIR"] = root.appendingPathComponent("Natives").path
            env.removeValue(forKey: "OMP_PROFILE"); env.removeValue(forKey: "PI_PROFILE")
            process.environment = env
            process.standardInput = input; process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 35, execute: timeout)
            defer { timeout.cancel() }
            var data = try JSONEncoder().encode(JSON.object(["provider": .string(provider), "key": .string(key)]))
            data.append(10)
            try input.fileHandleForWriting.write(contentsOf: data)
            try input.fileHandleForWriting.close()
            let response = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let frames = String(decoding: response, as: UTF8.self).split(separator: "\n")
            let saved = frames.contains { line in
                guard let frame = try? JSONDecoder().decode(JSON.self, from: Data(line.utf8)) else { return false }
                return frame["type"].string == "credential_saved" && frame["success"].bool
            }
            guard process.terminationStatus == 0, saved else { throw RPCError.message("API Key 保存失败，请检查提供商名称并重试。") }
        }.value
    }
}
