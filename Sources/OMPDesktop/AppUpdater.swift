import SwiftUI
import AppKit

struct ReleaseVersion: Comparable, Equatable {
    let parts: [Int]
    init?(_ text: String) {
        let value = text.hasPrefix("v") ? String(text.dropFirst()) : text
        let components = value.split(separator: ".", omittingEmptySubsequences: false)
        guard components.count == 3, components.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }), components.allSatisfy({ Int($0) != nil }) else { return nil }
        parts = components.compactMap { Int($0) }
    }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}
struct GitHubRelease: Decodable, Identifiable {
    struct Asset: Decodable { let name: String; let browser_download_url: URL }
    let id: Int
    let tag_name: String
    let html_url: URL
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]
    var installer: URL? { assets.first { $0.name == "OMP-macOS-arm64.zip" }?.browser_download_url }
}
@MainActor @Observable final class AppUpdater {
    let repository = "callum-albert/Opm"
    var checking = false
    var installing = false
    var latest: GitHubRelease?
    var status = ""
    var showUpdate = false
    var lastChecked = UserDefaults.standard.object(forKey: "updates.lastChecked") as? Date
    private var stagedApp: URL?
    var readyToRestart: Bool { stagedApp != nil }
    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0" }

    func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("OMPDesktop/\(currentVersion)", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw RPCError.message("更新服务器响应无效") }
            if http.statusCode == 404 { status = "仓库尚无公开正式版本，或仓库不可公开访问。"; return }
            guard http.statusCode == 200 else { throw RPCError.message(http.statusCode == 403 || http.statusCode == 429 ? "GitHub 请求受限，请稍后重试。" : "检查更新失败（HTTP \(http.statusCode)）") }
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard !release.draft, !release.prerelease, let remote = ReleaseVersion(release.tag_name), let local = ReleaseVersion(currentVersion) else { throw RPCError.message("发布版本格式无效") }
            lastChecked = Date(); UserDefaults.standard.set(lastChecked, forKey: "updates.lastChecked")
            if remote > local {
                latest = release; status = "发现新版本 \(release.tag_name)"
                showUpdate = true
            } else {
                latest = nil; status = "当前已是最新版本（\(currentVersion)）"
            }
        } catch { status = "无法检查更新：\(error.localizedDescription)" }
    }

    func later() { showUpdate = false }

    func install() async {
        guard let latest, let installer = latest.installer, !installing else { return }
        guard installer.scheme == "https", installer.host == "github.com", installer.path.hasPrefix("/\(repository)/releases/") else { status = "下载地址无效"; return }
        installing = true
        defer { installing = false }
        do {
            status = "正在下载 \(latest.tag_name)…"
            let (download, response) = try await URLSession.shared.download(from: installer)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw RPCError.message("下载更新失败") }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("OMPUpdate-\(UUID().uuidString)")
            let extract = directory.appendingPathComponent("extract")
            try FileManager.default.createDirectory(at: extract, withIntermediateDirectories: true)
            try run("/usr/bin/ditto", ["-x", "-k", download.path, extract.path])
            try? FileManager.default.removeItem(at: download)
            guard let app = findApp(in: extract) else { throw RPCError.message("安装包中缺少 OMP.app") }
            try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", app.path])
            let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  let version = info?["CFBundleShortVersionString"] as? String,
                  let staged = ReleaseVersion(version), let remote = ReleaseVersion(latest.tag_name), !(staged < remote) else {
                throw RPCError.message("安装包校验失败")
            }
            guard FileManager.default.isWritableFile(atPath: Bundle.main.bundleURL.deletingLastPathComponent().path) else {
                throw RPCError.message("当前应用所在位置不可写，请将 OMP 放入“应用程序”后重试")
            }
            stagedApp = app
            status = "更新 \(latest.tag_name) 已就绪，重启后完成安装。"
            showUpdate = false
            promptRestart(version: latest.tag_name)
        } catch {
            status = "更新失败：\(error.localizedDescription)"
        }
    }

    func installAndRestart() {
        guard let stagedApp else { return }
        let destination = Bundle.main.bundleURL
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("omp-update-\(UUID().uuidString).zsh")
        let body = """
        #!/bin/zsh
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        sleep 0.4
        DEST=\(shellQuote(destination.path))
        SRC=\(shellQuote(stagedApp.path))
        BACKUP="${DEST}.old-$$"
        if mv "$DEST" "$BACKUP"; then
          if /usr/bin/ditto "$SRC" "$DEST"; then
            rm -rf "$BACKUP"
          else
            rm -rf "$DEST"
            mv "$BACKUP" "$DEST"
          fi
        fi
        rm -rf "$(dirname "$SRC")"
        /usr/bin/open "$DEST"
        rm -f "$0"
        """
        do {
            try body.write(to: script, atomically: true, encoding: .utf8)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
            process.arguments = ["/bin/zsh", script.path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            NSApp.terminate(nil)
        } catch {
            status = "无法启动更新：\(error.localizedDescription)"
        }
    }

    private func promptRestart(version: String) {
        let alert = NSAlert()
        alert.messageText = "更新已就绪"
        alert.informativeText = "重启 OMP 以完成 \(version) 的安装。"
        alert.addButton(withTitle: "立即重启")
        alert.addButton(withTitle: "稍后")
        if alert.runModal() == .alertFirstButtonReturn { installAndRestart() }
    }

    private func findApp(in directory: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else { return nil }
        while let url = enumerator.nextObject() as? URL {
            if url.lastPathComponent == "OMP.app" { return url }
        }
        return nil
    }

    private func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw RPCError.message("解压更新失败") }
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
struct UpdateSettings: View {
    @Bindable var updater: AppUpdater
    var body: some View {
        Form {
            Section("应用更新") {
                LabeledContent("当前版本", value: updater.currentVersion)
                Text("仅在你点击检查时访问 GitHub；发现新版本后由应用自动下载并替换，重启即可完成安装。").font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    Button(updater.checking ? "正在检查…" : "检查更新") { Task { await updater.check() } }.disabled(updater.checking || updater.installing)
                    if updater.latest != nil {
                        Button(updater.installing ? "正在下载…" : "下载并安装") { Task { await updater.install() } }.disabled(updater.installing)
                    }
                    if updater.readyToRestart { Button("重启并安装", action: updater.installAndRestart).buttonStyle(.borderedProminent) }
                }
                if !updater.status.isEmpty { Text(updater.status).font(.system(size: 11)).textSelection(.enabled) }
                if let date = updater.lastChecked { LabeledContent("上次成功检查", value: date.formatted(date: .abbreviated, time: .shortened)) }
                Link("查看 GitHub 发布记录", destination: URL(string: "https://github.com/\(updater.repository)/releases")!)
            }
        }.formStyle(.grouped)
    }
}
struct UpdatePrompt: View {
    @Bindable var updater: AppUpdater
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("OMP 有新版本", systemImage: "arrow.down.circle").font(.title2)
            Text("\(updater.currentVersion) → \(updater.latest?.tag_name ?? "")").foregroundStyle(.secondary)
            ScrollView { Text(updater.latest?.body ?? "性能改进与问题修复。").font(.system(size: 13)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            if !updater.status.isEmpty { Text(updater.status).font(.system(size: 11)).foregroundStyle(.secondary) }
            HStack {
                Button("稍后", action: updater.later)
                Spacer()
                if updater.readyToRestart {
                    Button("重启并安装", action: updater.installAndRestart).buttonStyle(.borderedProminent)
                } else {
                    Button(updater.installing ? "正在下载…" : "下载并安装") { Task { await updater.install() } }.buttonStyle(.borderedProminent).disabled(updater.installing)
                }
            }
        }.padding(26).frame(width: 520, height: 360)
    }
}
