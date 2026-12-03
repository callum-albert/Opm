import SwiftUI
import AppKit

// Resolve the stable property wrapper explicitly: the 27 SDK also exports a State macro.
typealias ViewState<Value> = SwiftUI.State<Value>

@main struct OMPApp: App {
    @ViewState private var store = AppStore()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    init() {
        if let path = ProcessInfo.processInfo.environment["OMP_RENDER_PATH"] {
            do { try PreviewRenderer.write(to: path); exit(0) }
            catch { fputs("UI export failed: \(error.localizedDescription)\n", stderr); exit(1) }
        }
    }
    var body: some Scene {
        Window("OMP", id: "main") {
            ContentView(store: store)
                .frame(minWidth: 940, minHeight: 640)
                .preferredColorScheme(store.appearance == "system" ? nil : store.appearance == "dark" ? .dark : .light)
                .onAppear { delegate.store = store }
        }
        .windowStyle(.hiddenTitleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建会话", action: store.newConversation).keyboardShortcut("n")
                Button("打开工作区…", action: store.chooseWorkspace).keyboardShortcut("o")
                Button("导入 OMP 会话…", action: store.importSession)
                Button("导出 Markdown…", action: store.exportMarkdown).disabled(store.messages.isEmpty)
            }
            CommandGroup(after: .sidebar) { Button("显示/隐藏侧栏") { withAnimation(.smooth(duration: 0.22)) { store.sidebarVisible.toggle() } }.keyboardShortcut("s") }
            CommandGroup(after: .appInfo) { Button("检查更新…") { store.settingsTab = 4; store.showSettings = true; Task { await store.updater.check() } } }
            CommandMenu("Agent") {
                Button("OMP 能力…") { store.showCapabilities = true }.keyboardShortcut("k")
                Button("停止任务", action: store.abort).keyboardShortcut(".").disabled(!store.busy)
                Button("整理上下文") { store.command("compact") }.disabled(!store.connected || store.busy)
                Button("工作区检查器") { store.showInspector.toggle() }.keyboardShortcut("i", modifiers: [.command, .option])
            }
        }
        Settings {
            SettingsView(store: store)
                .preferredColorScheme(store.appearance == "system" ? nil : store.appearance == "dark" ? .dark : .light)
        }
    }
}
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: AppStore?
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { store?.shutdown() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular); NSApp.activate(ignoringOtherApps: true)
        if let path = ProcessInfo.processInfo.environment["OMP_CAPTURE"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                guard let view = NSApp.windows.first(where: { $0.isVisible })?.contentView,
                      let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { print("capture unavailable"); return }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                if let png = bitmap.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: path)); print("captured \(path)") }
            }
        }
    }
}
struct BrandMark: View {
    var size: CGFloat = 28
    var body: some View {
        Image(systemName: "option").font(.system(size: size, weight: .medium, design: .rounded)).accessibilityLabel("OMP")
    }
}
struct IconButton: View {
    var icon: String; var help: String; var action: () -> Void
    var body: some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 15)).frame(width: 30, height: 30).contentShape(Rectangle()) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(help).accessibilityLabel(help)
    }
}
struct GlassPanel: ViewModifier {
    var radius: CGFloat = 20
    func body(content: Content) -> some View { content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius)) }
}
extension View { func glassPanel(_ radius: CGFloat = 20) -> some View { modifier(GlassPanel(radius: radius)) } }

// Let the sidebar sample the desktop behind the window, as native sidebars do.
struct SidebarMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) { view.material = .sidebar }
}

struct WindowTransparency: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            view.window?.isOpaque = false
            view.window?.backgroundColor = .clear
        }
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
