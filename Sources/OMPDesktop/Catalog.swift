import Foundation
import AppKit

struct CatalogSkill: Identifiable, Equatable {
    var name: String
    var detail: String
    var source: String
    var category: String
    var path: String?
    var enabled: Bool
    var deletable: Bool
    var system: Bool
    var id: String { source + "|" + name }
}

struct CatalogExtension: Identifiable, Equatable {
    enum Kind: String { case plugin, file }
    var name: String
    var detail: String
    var category: String
    var path: String?
    var enabled: Bool
    var deletable: Bool
    var kind: Kind
    var system: Bool
    var id: String { kind.rawValue + "|" + (path ?? name) }
}

extension AppStore {
    func refreshCatalog() {
        guard !catalogLoading else { return }
        catalogLoading = true; catalogError = nil
        Task {
            do {
                let ignored = await readIgnoredSkills()
                let skillData = try await runEngine(["skill", "list", "--json"])
                let root = try JSONDecoder().decode(JSON.self, from: skillData)
                var skills = root["skills"].array.map { item -> CatalogSkill in
                    let name = item["name"].string
                    let source = item["source"].string
                    let base = item["baseDir"].string
                    let path = base.isEmpty ? item["filePath"].string : base
                    return CatalogSkill(name: name, detail: item["description"].string, source: source,
                                        category: AppStore.skillCategory(source), path: path.isEmpty ? nil : path,
                                        enabled: !ignored.contains(name), deletable: AppStore.skillDeletable(source),
                                        system: AppStore.skillSystem(source, hidden: item["hide"].bool))
                }
                for name in ignored where !skills.contains(where: { $0.name == name }) {
                    skills.append(CatalogSkill(name: name, detail: "已禁用", source: "disabled", category: "已禁用",
                                               path: nil, enabled: false, deletable: false, system: false))
                }
                catalogSkills = skills.sorted { ($0.category, $0.name) < ($1.category, $1.name) }

                var extensions = scanFileExtensions()
                if let pluginData = try? await runEngine(["plugin", "list", "--json"]),
                   let pluginRoot = try? JSONDecoder().decode(JSON.self, from: pluginData) {
                    for group in ["npm", "marketplace"] {
                        for item in pluginRoot[group].array {
                            let name = item["name"].string.isEmpty ? item["package"].string : item["name"].string
                            guard !name.isEmpty else { continue }
                            let version = item["version"].string
                            let manifest = item["manifest"]
                            let extensionCount = manifest["extensions"].array.count
                            let skillCount = manifest["skills"].array.count
                            var detail = "插件"
                            if !version.isEmpty { detail += " · v\(version)" }
                            if extensionCount > 0 { detail += " · 扩展 \(extensionCount)" }
                            if skillCount > 0 { detail += " · 技能 \(skillCount)" }
                            let pluginPath = item["path"].string
                            extensions.append(CatalogExtension(name: name, detail: detail, category: "插件",
                                                               path: pluginPath, enabled: item["enabled"].bool,
                                                               deletable: true, kind: .plugin,
                                                               system: item["system"].bool || item["builtin"].bool
                                                                   || pluginPath.hasPrefix(Bundle.main.bundlePath)))
                        }
                    }
                }
                catalogExtensions = extensions.sorted { ($0.category, $0.name) < ($1.category, $1.name) }
            } catch {
                catalogError = error.localizedDescription
            }
            catalogLoading = false
        }
    }

    func setSkill(_ skill: CatalogSkill, enabled: Bool) {
        Task {
            do {
                var ignored = await readIgnoredSkills()
                if enabled { ignored.removeAll { $0 == skill.name } }
                else if !ignored.contains(skill.name) { ignored.append(skill.name) }
                try await writeIgnoredSkills(ignored)
                if let i = catalogSkills.firstIndex(where: { $0.id == skill.id }) { catalogSkills[i].enabled = enabled }
                notice = "技能已\(enabled ? "启用" : "禁用")"
                if currentWorkspace != nil { connect() }
            } catch { catalogError = error.localizedDescription }
        }
    }

    func deleteSkill(_ skill: CatalogSkill) {
        guard let path = skill.path, skill.deletable else { return }
        Task {
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                var ignored = await readIgnoredSkills()
                ignored.removeAll { $0 == skill.name }
                try? await writeIgnoredSkills(ignored)
                catalogSkills.removeAll { $0.id == skill.id }
                notice = "技能已移到废纸篓"
                if currentWorkspace != nil { connect() }
            } catch { catalogError = error.localizedDescription }
        }
    }

    func setExtension(_ ext: CatalogExtension, enabled: Bool) {
        Task {
            do {
                switch ext.kind {
                case .plugin:
                    _ = try await runEngine(["plugin", enabled ? "enable" : "disable", ext.name])
                    if let i = catalogExtensions.firstIndex(where: { $0.id == ext.id }) { catalogExtensions[i].enabled = enabled }
                    notice = "插件已\(enabled ? "启用" : "禁用")"
                case .file:
                    guard let path = ext.path else { return }
                    let source = URL(fileURLWithPath: path)
                    let container = source.deletingLastPathComponent()
                    let disabled = container.deletingLastPathComponent().appendingPathComponent(container.lastPathComponent + "-disabled")
                    try FileManager.default.createDirectory(at: disabled, withIntermediateDirectories: true)
                    let target = disabled.appendingPathComponent(source.lastPathComponent)
                    if enabled {
                        try FileManager.default.moveItem(at: target, to: source)
                    } else {
                        try FileManager.default.moveItem(at: source, to: target)
                    }
                    notice = "扩展已\(enabled ? "启用" : "禁用")"
                }
                if currentWorkspace != nil { connect() }
            } catch { catalogError = error.localizedDescription }
        }
    }

    func deleteExtension(_ ext: CatalogExtension) {
        Task {
            do {
                switch ext.kind {
                case .plugin:
                    _ = try await runEngine(["plugin", "uninstall", ext.name, "--force"])
                    catalogExtensions.removeAll { $0.id == ext.id }
                case .file:
                    guard let path = ext.path else { return }
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                    catalogExtensions.removeAll { $0.id == ext.id }
                }
                notice = "扩展已删除"
                if currentWorkspace != nil { connect() }
            } catch { catalogError = error.localizedDescription }
        }
    }

    private func scanFileExtensions() -> [CatalogExtension] {
        let fm = FileManager.default
        var specs: [(URL, String)] = [
            (agentDirectory.appendingPathComponent("extensions"), "用户（桌面）"),
            (FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".omp/agent/extensions"), "用户（终端）"),
        ]
        if let workspace = currentWorkspace {
            specs.append((URL(fileURLWithPath: workspace.path).appendingPathComponent(".omp/extensions"), "项目"))
        }
        var result: [CatalogExtension] = []
        var seen = Set<String>()
        for (directory, category) in specs {
            let disabled = directory.deletingLastPathComponent().appendingPathComponent(directory.lastPathComponent + "-disabled")
            for (url, enabled) in [(directory, true), (disabled, false)] {
                guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) else { continue }
                for child in children where !child.lastPathComponent.hasPrefix(".") {
                    guard seen.insert(child.standardizedFileURL.path).inserted else { continue }
                    let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                    result.append(CatalogExtension(name: child.deletingPathExtension().lastPathComponent,
                                                   detail: isDir ? "扩展目录" : "扩展模块",
                                                   category: category, path: child.path, enabled: enabled,
                                                   deletable: true, kind: .file,
                                                   system: child.path.hasPrefix(Bundle.main.bundlePath)))
                }
            }
        }
        return result
    }

    private func readIgnoredSkills() async -> [String] {
        guard let data = try? await runEngine(["config", "get", "skills.ignoredSkills", "--json"]),
              let root = try? JSONDecoder().decode(JSON.self, from: data) else { return [] }
        return root["value"].array.map(\.string)
    }

    private func writeIgnoredSkills(_ names: [String]) async throws {
        let data = try JSONEncoder().encode(names)
        let json = String(data: data, encoding: .utf8) ?? "[]"
        _ = try await runEngine(["config", "set", "skills.ignoredSkills", json])
    }

    func runEngine(_ arguments: [String], cwd: String? = nil) async throws -> Data {
        guard let executable = ompCLIPath else {
            throw RPCError.message("未找到 omp CLI（~/.local/bin/omp）。技能与扩展管理需要本机安装的 omp。")
        }
        let agent = agentDirectory.path
        let cwd = cwd ?? currentWorkspace?.path
        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            var environment = ProcessInfo.processInfo.environment
            environment["PI_CODING_AGENT_DIR"] = agent
            process.environment = environment
            if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }
            let out = Pipe(); let err = Pipe()
            process.standardOutput = out
            process.standardError = err
            process.standardInput = FileHandle.nullDevice
            try process.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let errorData = err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let message = String(data: errorData, encoding: .utf8) ?? "引擎命令失败"
                throw RPCError.message(message.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return data
        }.value
    }

    var ompCLIPath: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidates = ["\(home)/.local/bin/omp", "/opt/homebrew/bin/omp", "/usr/local/bin/omp", "/usr/bin/omp"]
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            candidates.append(contentsOf: path.split(separator: ":").map { "\($0)/omp" })
        }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func skillCategory(_ source: String) -> String {
        if source.hasPrefix("agents:user") || source.hasPrefix("native:user") { return "用户" }
        if source.hasPrefix("native:project") { return "项目" }
        if source.hasPrefix("omp-plugins") || source.hasPrefix("skillshare") { return "插件" }
        if source.contains("managed") { return "自动学习" }
        if source.isEmpty || source.hasPrefix("builtin") { return "内置" }
        return source
    }

    private static func skillSystem(_ source: String, hidden: Bool) -> Bool {
        hidden || source.isEmpty || source.hasPrefix("builtin") || source.contains("managed")
    }

    private static func skillDeletable(_ source: String) -> Bool {
        source.hasPrefix("agents:user") || source.hasPrefix("native:user") || source.hasPrefix("native:project")
    }
}
