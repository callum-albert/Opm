import SwiftUI
import AppKit

/// Exports the application's own native view for visual review; no desktop capture permission.
@MainActor enum PreviewRenderer {
    static func write(to path: String) throws {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let state = FileManager.default.temporaryDirectory.appendingPathComponent("omp-visual-review-\(UUID().uuidString)")
        let store = AppStore(stateDirectory: state)
        let view = NSHostingView(rootView: ContentView(store: store).environment(\.colorScheme, .dark).frame(width: 1320, height: 860))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.contentView = view
        view.setFrameSize(NSSize(width: 1320, height: 860))
        window.orderFront(nil)
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        view.layoutSubtreeIfNeeded(); window.display()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw RPCError.message("无法创建界面预览") }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw RPCError.message("无法导出界面预览") }
        try data.write(to: URL(fileURLWithPath: path))
    }
}
