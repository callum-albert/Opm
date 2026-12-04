import AppKit
import SwiftUI
import Testing
@testable import OMPDesktop

struct TranscriptLayoutTests {
    @Test @MainActor func historyRemainsVisibleAfterSwitchingConversations() async throws {
        _ = NSApplication.shared
        let store = AppStore(stateDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.sidebarVisible = false
        let view = NSHostingView(rootView: ContentView(store: store).environment(\.colorScheme, .dark))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = view
        window.orderFront(nil)
        defer { window.orderOut(nil) }

        for count in [60, 2, 90, 1, 60, 2, 3, 2] {
            store.messages = []
            store.loadingHistory = true
            store.selectedID = UUID()
            try await Task.sleep(for: .milliseconds(80))
            store.messages = (0..<count).map { index in
                TranscriptItem(id: "history-\(index)", role: index.isMultiple(of: 2) ? "user" : "assistant",
                               text: String(repeating: "Visible conversation text with variable message height.\n\n", count: index == count - 1 ? 160 : index % 8 + 1))
            }
            store.loadingHistory = false
            try await Task.sleep(for: .milliseconds(250))
            view.layoutSubtreeIfNeeded()
            // Inspect only the transcript, excluding the toolbar and composer.
            let region = NSRect(x: 100, y: 350, width: 800, height: 130)
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: region))
            view.cacheDisplay(in: region, to: bitmap)
            var textPixels = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                    if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                       min(color.redComponent, color.greenComponent, color.blueComponent) > 0.5 {
                        textPixels += 1
                    }
                }
            }
            #expect(textPixels > 30, "Conversation with \(count) messages rendered a blank transcript")
        }
    }
}
