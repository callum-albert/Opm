import SwiftUI
import AppKit

struct Composer: View {
    @Bindable var store: AppStore
    @ViewState private var modelPicker = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Button { if store.currentWorkspace == nil { store.chooseWorkspace() } else { NSWorkspace.shared.open(URL(fileURLWithPath: store.currentWorkspace!.path)) } } label: {
                    HStack(spacing: 7) { Image(systemName: "folder"); Text(store.currentWorkspace?.name ?? "选择工作区").lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 8)) }.font(.system(size: 12)).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
                Menu {
                    Button("Agent · 构建与执行") { changeMode("agent") }
                    Button("计划 · 只读分析") { changeMode("plan") }
                } label: { Label(store.mode == "agent" ? "Agent 模式" : "计划模式", systemImage: store.mode == "agent" ? "circle.hexagongrid" : "list.bullet.clipboard").font(.system(size: 12)).foregroundStyle(.secondary) }.menuStyle(.borderlessButton).fixedSize().disabled(store.busy)
                Spacer()
            }.padding(.horizontal, 8)
            if !suggestedCommands.isEmpty { commandSuggestions }
            else if !mentionSuggestions.isEmpty { mentionSuggestionsView }
            VStack(spacing: 0) {
                if !store.attachments.isEmpty {
                    ScrollView(.horizontal) {
                        HStack { ForEach(store.attachments) { a in
                            HStack(spacing: 5) { Image(systemName: a.isImage ? "photo" : "doc.text"); Text(a.url.lastPathComponent).lineLimit(1); Button { store.attachments.removeAll { $0.id == a.id } } label: { Image(systemName: "xmark").font(.system(size: 8)) }.buttonStyle(.plain) }.font(.system(size: 11)).padding(8).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
                        } }.padding(.horizontal, 17).padding(.top, 12)
                    }.scrollIndicators(.hidden)
                }
                PromptEditor(text: $store.draft, placeholder: store.busy ? "补充想法，加入后续队列…" : "描述你想构建的内容，/ 调用指令，@ 引用文件", onSubmit: store.send)
                    .frame(height: 62).padding(.horizontal, 17).padding(.top, 17)
                HStack(spacing: 10) {
                    IconButton(icon: "plus", help: "添加文件或图片", action: store.attach)
                    Menu {
                        Button("每次询问") { setApproval("always-ask") }
                        Button("工作区内修改") { setApproval("write") }
                        Button("完全自动执行") { setApproval("yolo") }
                    } label: { HStack(spacing: 6) { Image(systemName: "checkmark.shield"); Text(approvalLabel); Image(systemName: "chevron.down").font(.system(size: 8)) }.font(.system(size: 11)).foregroundStyle(.secondary) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(store.busy)
                    Spacer(minLength: 4)
                    Button { if store.connected { modelPicker = true } else { store.chooseWorkspace() } } label: { HStack(spacing: 5) { Text(store.modelLabel).lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 8)) }.font(.system(size: 11)).foregroundStyle(.secondary) }.buttonStyle(.plain).disabled(store.busy).popover(isPresented: $modelPicker) { ModelPicker(store: store, dismiss: { modelPicker = false }) }
                    Menu {
                        ForEach(store.thinkingLevels, id: \.self) { level in Button(level.capitalized) { store.command("set_thinking_level", ["level": .string(level)]) } }
                    } label: { Text(store.thinking.capitalized).font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary) }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(!store.connected || store.busy)
                    Button { if store.busy && store.draft.isEmpty { store.abort() } else { store.send() } } label: {
                        Image(systemName: store.busy && store.draft.isEmpty ? "stop.fill" : "arrow.up").font(.system(size: 16, weight: .semibold)).foregroundStyle(canSend ? Color.white : Color.secondary).frame(width: 34, height: 34).background(canSend ? Color.accentColor : Color.primary.opacity(0.06), in: Circle())
                    }.buttonStyle(.plain).disabled(!store.busy && (!store.connected || (store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && store.attachments.isEmpty))).help(store.busy ? "停止任务 / 发送补充" : "发送 · Return").accessibilityLabel("发送消息")
                }.padding(10)
            }
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.06), lineWidth: 0.7))
            .glassPanel(22)
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for p in providers { _ = p.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in store.attachments.append(Attachment(url: url)) } } } }; return !providers.isEmpty
            }
        }
    }
    private var slashQuery: String? {
        let rest = store.draft.dropFirst()
        guard store.draft.hasPrefix("/"), !rest.contains(where: { $0.isWhitespace }) else { return nil }
        return String(rest)
    }
    private var suggestedCommands: [JSON] {
        guard let query = slashQuery else { return [] }
        return Array(store.availableCommands.filter { command in
            query.isEmpty || command["name"].string.localizedCaseInsensitiveContains(query)
                || command["aliases"].array.contains { $0.string.localizedCaseInsensitiveContains(query) }
                || command["description"].string.localizedCaseInsensitiveContains(query)
        }.prefix(8))
    }
    private var commandSuggestions: some View {
        VStack(spacing: 0) {
            ForEach(Array(suggestedCommands.enumerated()), id: \.offset) { index, command in
                Button { store.draft = "/" + command["name"].string + " " } label: {
                    HStack(spacing: 10) {
                        Text("/" + command["name"].string).font(.system(size: 11, weight: .medium, design: .monospaced))
                        Text(command["description"].string).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 8)
                        let source = command["source"].string
                        if !source.isEmpty { Text(source).font(.system(size: 9)).foregroundStyle(.tertiary) }
                    }.padding(.horizontal, 12).padding(.vertical, 7).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if index < suggestedCommands.count - 1 { Divider().opacity(0.35) }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)))
    }
    private var mentionQuery: String? {
        guard let token = store.draft.split(whereSeparator: { $0.isWhitespace }).last, token.hasPrefix("@") else { return nil }
        return String(token.dropFirst())
    }
    private var mentionSuggestions: [String] {
        guard let query = mentionQuery else { return [] }
        return Array(store.fileMentions.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }.prefix(8))
    }
    private var mentionSuggestionsView: some View {
        VStack(spacing: 0) {
            ForEach(Array(mentionSuggestions.enumerated()), id: \.offset) { index, path in
                Button { insertMention(path) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "doc.text").font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(path).font(.system(size: 11)).lineLimit(1)
                        Spacer(minLength: 8)
                    }.padding(.horizontal, 12).padding(.vertical, 6).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if index < mentionSuggestions.count - 1 { Divider().opacity(0.3) }
            }
        }
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)))
    }
    private func insertMention(_ path: String) {
        guard let query = mentionQuery else { return }
        if let range = store.draft.range(of: "@" + query, options: .backwards) {
            store.draft.replaceSubrange(range, with: "@" + path + " ")
        }
    }
    private var canSend: Bool { store.busy || (store.connected && (!store.draft.isEmpty || !store.attachments.isEmpty)) }
    private var approvalLabel: String { store.approval == "yolo" ? "完全自动" : store.approval == "always-ask" ? "每次询问" : "工作区内修改" }
    private func setApproval(_ value: String) { store.approval = value; if store.connected { store.connect() } }
    private func changeMode(_ value: String) { store.mode = value; if store.connected { store.connect() } }
}

// Native NSTextView preserves IME composition, undo, selection and Shift-Return.
struct PromptEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true
        let editor = ComposerTextView(); editor.isRichText = false; editor.drawsBackground = false
        editor.font = .systemFont(ofSize: 14); editor.textColor = .labelColor; editor.insertionPointColor = .controlAccentColor
        editor.textContainerInset = NSSize(width: 0, height: 3); editor.isVerticallyResizable = true; editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]; editor.textContainer?.widthTracksTextView = true
        editor.delegate = context.coordinator; editor.placeholder = placeholder; editor.onSubmit = onSubmit
        editor.setAccessibilityLabel("消息输入框"); scroll.documentView = editor; return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? ComposerTextView else { return }
        if editor.string != text && !editor.hasMarkedText() { editor.string = text }
        editor.placeholder = placeholder; editor.onSubmit = onSubmit; editor.needsDisplay = true
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptEditor; init(_ parent: PromptEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) { if let e = notification.object as? NSTextView { parent.text = e.string } }
    }
}
final class ComposerTextView: NSTextView {
    var placeholder = ""; var onSubmit: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 && !event.modifierFlags.contains(.shift) && !hasMarkedText() { onSubmit?(); return }
        super.keyDown(with: event)
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty { (placeholder as NSString).draw(in: NSRect(x: 4, y: 3, width: bounds.width - 8, height: 50), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.placeholderTextColor]) }
    }
}
struct ModelPicker: View {
    @Bindable var store: AppStore
    var dismiss: () -> Void
    @ViewState private var query = ""
    private var filtered: [ModelOption] { store.models.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("搜索模型或提供商", text: $query).textFieldStyle(.plain).padding(16)
            Divider()
            if filtered.isEmpty { ContentUnavailableView("没有可用模型", systemImage: "cpu", description: Text("在设置中登录模型账户后重新连接。")) }
            ScrollView {
                LazyVStack(spacing: 2) { ForEach(filtered) { m in
                    Button { store.selectModel(m); dismiss() } label: { HStack { VStack(alignment: .leading, spacing: 4) { Text(m.name).font(.system(size: 12, weight: .medium)); Text(m.provider).font(.system(size: 10)).foregroundStyle(.tertiary) }; Spacer(); if m.id == store.selectedModel?.id { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) } }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain)
                } }.padding(6)
            }
        }.frame(width: 340, height: 390)
    }
}
