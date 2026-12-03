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
    var installer: URL? { assets.first { $0.name == "OMP-macOS-arm64.dmg" }?.browser_download_url }
}
@MainActor @Observable final class AppUpdater {
    let repository = "callum-albert/Opm"
    var automatic = UserDefaults.standard.object(forKey: "updates.automatic") as? Bool ?? true {
        didSet { UserDefaults.standard.set(automatic, forKey: "updates.automatic") }
    }
    var checking = false
    var latest: GitHubRelease?
    var status = ""
    var showUpdate = false
    var lastChecked = UserDefaults.standard.object(forKey: "updates.lastChecked") as? Date
    var currentVersion: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0" }
    private var timer: Task<Void, Never>?
    func start() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.automatic && Date().timeIntervalSince(self.lastChecked ?? .distantPast) >= 86400 { await self.check(manual: false) }
                try? await Task.sleep(for: .seconds(3600))
            }
        }
    }
    func check(manual: Bool = true) async {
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
                if manual || UserDefaults.standard.string(forKey: "updates.dismissed") != release.tag_name { showUpdate = true }
            } else { latest = nil; status = "当前已是最新版本（\(currentVersion)）" }
        } catch { status = "无法检查更新：\(error.localizedDescription)" }
    }
    func later() { if let latest { UserDefaults.standard.set(latest.tag_name, forKey: "updates.dismissed") }; showUpdate = false }
    func download() {
        guard let latest else { return }
        let url = latest.installer ?? latest.html_url
        guard url.scheme == "https", url.host == "github.com", url.path.hasPrefix("/\(repository)/releases/") else { status = "下载地址无效"; return }
        NSWorkspace.shared.open(url); showUpdate = false
    }
}
struct UpdateSettings: View {
    @Bindable var updater: AppUpdater
    var body: some View {
        Form {
            Section("应用更新") {
                LabeledContent("当前版本", value: updater.currentVersion)
                Toggle("自动检查 GitHub 正式版本", isOn: $updater.automatic)
                Text("启动后及运行期间每天检查一次；发现新版本时提示。下载安装包后，将新 App 拖入应用程序替换。").font(.system(size: 11)).foregroundStyle(.secondary)
                HStack {
                    Button(updater.checking ? "正在检查…" : "立即检查更新") { Task { await updater.check() } }.disabled(updater.checking)
                    if updater.latest != nil { Button("下载安装包", action: updater.download) }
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
            HStack { Button("稍后提醒", action: updater.later); Spacer(); Button("下载更新", action: updater.download).buttonStyle(.borderedProminent) }
        }.padding(26).frame(width: 520, height: 360)
    }
}
