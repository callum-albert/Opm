import Foundation

// JSON values retain unknown upstream fields without coupling the UI to a model vendor.
enum JSON: Codable, Equatable, Sendable {
    case object([String: JSON]), array([JSON]), string(String), number(Double), bool(Bool), null
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSON].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSON].self)) }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
    subscript(_ key: String) -> JSON { if case .object(let o) = self { return o[key] ?? .null }; return .null }
    var string: String { if case .string(let s) = self { return s }; return "" }
    var array: [JSON] { if case .array(let a) = self { return a }; return [] }
    var bool: Bool { if case .bool(let b) = self { return b }; return false }
    var number: Double { if case .number(let n) = self { return n }; return 0 }
    var pretty: String { guard let d = try? JSONEncoder.pretty.encode(self) else { return "" }; return String(decoding: d, as: UTF8.self) }
    static func text(_ s: String) -> JSON { .string(s) }
}
extension JSONEncoder {
    static var pretty: JSONEncoder { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return e }
}

struct LineDecoder {
    private var buffer = Data()
    mutating func append(_ data: Data) throws -> [JSON] {
        buffer.append(data)
        guard buffer.count < 64 * 1024 * 1024 else { buffer.removeAll(); throw RPCError.message("OMP 返回的数据帧过大") }
        var frames: [JSON] = []
        while let end = buffer.firstIndex(of: 10) {
            let line = buffer[..<end]; buffer.removeSubrange(...end)
            if !line.isEmpty, let frame = try? JSONDecoder().decode(JSON.self, from: line) { frames.append(frame) }
        }
        return frames
    }
}
enum RPCError: LocalizedError { case message(String); var errorDescription: String? { if case .message(let s) = self { return s }; return nil } }

@MainActor final class RPCClient {
    var onEvent: ((JSON) -> Void)?
    var onExit: ((String) -> Void)?
    var onDiagnostic: ((String) -> Void)?
    private var process: Process?
    private var input: FileHandle?
    private var outputPipe: Pipe?
    private var errorPipe: Pipe?
    private var decoder = LineDecoder()
    private var launchID = UUID()
    private var reassembler = RPCReassembler()
    private let writeQueue = DispatchQueue(label: "app.omp.desktop.engine-input", qos: .userInitiated)
    private var pending: [String: CheckedContinuation<JSON, Error>] = [:]
    private var timeouts: [String: Task<Void, Never>] = [:]
    private(set) var running = false
    func start(executable: String, cwd: String, session: String?, approval: String, plan: Bool, model: String? = nil, isolated: String? = nil, compactionMode: String = "default", compactionThreshold: Int = 80) async throws {
        let previous = process
        stop()
        let launch = UUID(); launchID = launch
        if let previous {
            let deadline = Date().addingTimeInterval(5)
            while previous.isRunning && Date() < deadline {
                try await Task.sleep(for: .milliseconds(25))
                guard launchID == launch else { throw CancellationError() }
            }
            if previous.isRunning { throw RPCError.message("上一会话仍在关闭，请稍后重连。") }
        }
        guard launchID == launch else { throw CancellationError() }
        let p = Process(), stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        p.executableURL = URL(fileURLWithPath: executable)
        var args = ["--workspace", cwd, "--approval", approval]
        if let model { args += ["--model", model] }
        if let session { args += ["--session", session] }
        if plan { args += ["--plan"] }
        if compactionMode != "default" { args += ["--compaction-mode", compactionMode, "--compaction-threshold", String(compactionThreshold)] }
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ["/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        if let isolated {
            let root = URL(fileURLWithPath: isolated).deletingLastPathComponent()
            env["PI_CODING_AGENT_DIR"] = isolated
            env["OMP_DESKTOP_ROOT"] = root.path
            env["PI_NATIVES_DIR"] = root.appendingPathComponent("Natives").path
            env.removeValue(forKey: "OMP_PROFILE"); env.removeValue(forKey: "PI_PROFILE")
        }
        p.environment = env
        p.standardInput = stdin; p.standardOutput = stdout; p.standardError = stderr
        stdout.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            Task { @MainActor in guard self?.launchID == launch else { return }; self?.receive(d) }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData; guard !d.isEmpty else { return }
            Task { @MainActor in guard self?.launchID == launch else { return }; self?.onDiagnostic?(String(decoding: d, as: UTF8.self)) }
        }
        p.terminationHandler = { [weak self] p in
            Task { @MainActor in
                guard let self, self.process === p else { return }
                self.running = false
                self.failAll("OMP 进程已退出（\(p.terminationStatus)）")
                self.onExit?("OMP 进程已退出（\(p.terminationStatus)）")
            }
        }
        try p.run()
        process = p; input = stdin.fileHandleForWriting; outputPipe = stdout; errorPipe = stderr; running = true
    }
    func send(_ type: String, _ fields: [String: JSON] = [:], id: String? = nil) throws {
        guard running, let input else { throw RPCError.message("OMP 尚未连接") }
        var o = fields; o["type"] = .string(type); if let id { o["id"] = .string(id) }
        let data = try RPCFraming.encodeCommand(.object(o))
        let launch = launchID
        writeQueue.async { [weak self] in
            do { try input.write(contentsOf: data) }
            catch {
                Task { @MainActor in
                    guard let self, self.launchID == launch else { return }
                    self.failAll("引擎连接写入失败"); self.onExit?("引擎连接写入失败")
                }
            }
        }
    }
    func request(_ type: String, _ fields: [String: JSON] = [:], timeout: UInt64 = 30) async throws -> JSON {
        let id = UUID().uuidString
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            do {
                try send(type, fields, id: id)
                timeouts[id] = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: timeout * 1_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.pending.removeValue(forKey: id)?.resume(throwing: RPCError.message("请求 \(type) 超时")); self.timeouts.removeValue(forKey: id)
                }
            } catch { pending.removeValue(forKey: id)?.resume(throwing: error) }
        }
    }
    private func receive(_ data: Data) {
        do {
            for physicalFrame in try decoder.append(data) {
                guard let frame = try reassembler.append(physicalFrame) else { continue }
                if frame["type"].string == "response", let continuation = pending.removeValue(forKey: frame["id"].string) {
                    timeouts.removeValue(forKey: frame["id"].string)?.cancel()
                    if frame["success"].bool { continuation.resume(returning: frame["data"]) }
                    else { continuation.resume(throwing: RPCError.message(frame["error"].string)) }
                } else { onEvent?(frame) }
            }
        } catch { onExit?(error.localizedDescription); stop() }
    }
    private func failAll(_ message: String) {
        let all = pending; pending.removeAll(); timeouts.values.forEach { $0.cancel() }; timeouts.removeAll()
        all.values.forEach { $0.resume(throwing: RPCError.message(message)) }
    }
    func stop() {
        launchID = UUID()
        outputPipe?.fileHandleForReading.readabilityHandler = nil; errorPipe?.fileHandleForReading.readabilityHandler = nil
        let old = process; process = nil; running = false
        try? input?.close(); input = nil
        if let old, old.isRunning { old.terminate() }
        outputPipe = nil; errorPipe = nil; decoder = LineDecoder(); reassembler = RPCReassembler(); failAll("连接已关闭")
    }
}
