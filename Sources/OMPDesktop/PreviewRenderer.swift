import SwiftUI
import AppKit

/// Exports the application's own native view for visual review; no desktop capture permission.
@MainActor enum PreviewRenderer {
    static func write(to path: String) throws {
        _ = NSApplication.shared
        let dark = ProcessInfo.processInfo.environment["OMP_RENDER_APPEARANCE"] != "light"
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let state = FileManager.default.temporaryDirectory.appendingPathComponent("omp-visual-review-\(UUID().uuidString)")
        let store = AppStore(stateDirectory: state)
        defer { try? FileManager.default.removeItem(at: state) }
        let scene = ProcessInfo.processInfo.environment["OMP_RENDER_SCENE"]
        if ["task-metrics", "commands", "approval", "btw"].contains(scene ?? "") {
            store.sidebarVisible = false; store.selectedID = UUID()
            store.beginTask(at: Date().addingTimeInterval(-65))
            for (role, text, timestamp) in [("user", "帮我检查一下这个项目\n先阅读代码，梳理结构并说明发现的问题。", 1.0), ("assistant", "已检查项目结构，以下是本次检查结果。\n\n- 已阅读主要模块\n- 已核对构建与测试流程", 2.0)] {
                store.handle(.object(["type": .string("message_end"), "messageId": .string(role), "message": .object([
                    "role": .string(role), "content": .string(text), "timestamp": .number(timestamp)
                ])]))
            }
            store.receiveTaskMetrics(.object(["usage": .object(["input": .number(9000), "output": .number(1200), "cacheRead": .number(200)]),
                                              "context": .object(["tokens": .number(155000)]), "contextWindow": .number(200000)]))
            store.finishTask()
            if scene == "commands" {
                store.draft = "/comp"
                store.availableCommands = [.object(["name": .string("compact"), "description": .string("压缩当前会话上下文")])]
            } else if scene == "approval" {
                store.requests = [UIRequest(frame: .object(["id": .string("preview-approval"), "method": .string("select"),
                    "title": .string("需要执行命令\nprintf 'verification'\n工作区：/tmp/project"),
                    "options": .array([.string("Approve Directory: /tmp/project"), .string("Approve Once"), .string("Deny")])]))]
            }
        }
        let content: AnyView
        if scene == "tree" {
            store.connected = true
            store.sessionTree = [
                SessionTreeRow(id: "user", depth: 0, title: "帮我检查一下项目", role: "user", active: false),
                SessionTreeRow(id: "answer-a", depth: 1, title: "第一条分支：检查构建流程", role: "assistant", active: false),
                SessionTreeRow(id: "answer-b", depth: 1, title: "第二条分支：检查界面与权限", role: "assistant", active: true)
            ]
            store.treeSelection = "answer-b"
            content = AnyView(SessionTreeSheet(store: store))
        } else if scene == "btw" {
            store.connected = true; store.showBtw = true
            store.btwTopics = [BtwTopic(raw: .object(["id": .string("preview-topic"), "question": .string("为什么这里需要加锁？"),
                "answer": .string("锁用于避免两个并发任务同时修改共享状态。\n\n主任务可以继续运行，这个回答保存在独立的旁支问答历史中。"), "status": .string("complete")]))]
            content = AnyView(ContentView(store: store))
        } else { content = AnyView(ContentView(store: store)) }
        let view = NSHostingView(rootView: content.environment(\.colorScheme, dark ? .dark : .light).frame(width: 1320, height: 860))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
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
