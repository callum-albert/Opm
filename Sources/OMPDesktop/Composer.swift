import SwiftUI
import AppKit

struct Composer: View {
    @Bindable var store: AppStore
    @ViewState private var modelPicker = false
    @ViewState private var commandIndex = 0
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
                PromptEditor(text: $store.draft, placeholder: store.busy ? "补充想法，加入后续队列…" : "描述你想构建的内容，/ 调用指令，@ 引用文件", onSubmit: submit,
                             onComplete: { completion }, onMoveSuggestion: moveSuggestion)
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
                    Button { if store.busy && store.draft.isEmpty { store.abort() } else { submit() } } label: {
                        Image(systemName: store.busy && store.draft.isEmpty ? "stop.fill" : "arrow.up").font(.system(size: 16, weight: .semibold)).foregroundStyle(canSend ? Color.white : Color.secondary).frame(width: 34, height: 34).background(canSend ? Color.accentColor : Color.primary.opacity(0.06), in: Circle())
                    }.buttonStyle(.plain).disabled(!canSend).help(store.busy ? "停止任务 / 发送补充" : "发送 · Return").accessibilityLabel("发送消息")
                }.padding(10)
            }
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.06), lineWidth: 0.7))
            .glassPanel(22)
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                for p in providers { _ = p.loadObject(ofClass: URL.self) { url, _ in if let url { Task { @MainActor in store.attachments.append(Attachment(url: url)) } } } }; return !providers.isEmpty
            }
            TaskUsageFooter(run: store.currentTaskRuns.last, context: store.context, window: store.modelContextWindow)
        }.onChange(of: store.draft) { _, _ in commandIndex = 0 }
            .onChange(of: store.availableCommands) { _, _ in commandIndex = 0 }
    }
    private var slashQuery: String? {
        SlashCommands.query(store.draft)
    }
    private var suggestedCommands: [JSON] {
        SlashCommands.suggestions(store.draft, commands: store.slashCommands)
    }
    private var completion: String? {
        guard suggestedCommands.indices.contains(commandIndex) else { return nil }
        return "/" + suggestedCommands[commandIndex]["name"].string + " "
    }
    private func submit() {
        store.draft = SlashCommands.submission(store.draft, commands: store.slashCommands, selectedIndex: commandIndex)
        store.send()
    }
    private func moveSuggestion(_ delta: Int) -> Bool {
        guard !suggestedCommands.isEmpty else { return false }
        commandIndex = (commandIndex + delta + suggestedCommands.count) % suggestedCommands.count
        return true
    }
    private var commandSuggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
            ScrollView {
            VStack(spacing: 0) {
            ForEach(Array(suggestedCommands.enumerated()), id: \.offset) { index, command in
                Button { store.draft = "/" + command["name"].string + " " } label: {
                    HStack(spacing: 10) {
                        Text("/" + command["name"].string).font(.system(size: 11, weight: .medium, design: .monospaced))
                        Text(command["description"].string).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 8)
                        if index == commandIndex { Text("Tab ↹").font(.system(size: 9)).foregroundStyle(.secondary) }
                    }.padding(.horizontal, 12).frame(height: 33).contentShape(Rectangle())
                        .background(index == commandIndex ? Color.accentColor.opacity(0.10) : Color.clear)
                }.buttonStyle(.plain).id(index)
                if index < suggestedCommands.count - 1 { Divider().opacity(0.35) }
            }
            }
            }.frame(height: min(CGFloat(suggestedCommands.count) * 34, 204))
                .onChange(of: commandIndex) { _, index in proxy.scrollTo(index) }
            }
            Text("↑↓ 选择 · Tab 补全 · Return 执行所选命令 · Shift Return 换行")
                .font(.system(size: 9)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.vertical, 6)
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
    private var canSend: Bool { store.busy || ((store.connected || slashQuery != nil) && (!store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !store.attachments.isEmpty)) }
    private var approvalLabel: String { store.approval == "yolo" ? "完全自动" : store.approval == "always-ask" ? "每次询问" : "工作区内修改" }
    private func setApproval(_ value: String) { store.approval = value; if store.connected { store.connect() } }
    private func changeMode(_ value: String) { store.mode = value; if store.connected { store.connect() } }
}

// Native NSTextView preserves IME composition, undo, selection and Shift-Return.
struct PromptEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void
    var onComplete: (() -> String?)? = nil
    var onMoveSuggestion: ((Int) -> Bool)? = nil
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView(); scroll.drawsBackground = false; scroll.hasVerticalScroller = true
        let editor = ComposerTextView(); editor.isRichText = false; editor.drawsBackground = false; editor.allowsUndo = true
        editor.font = .systemFont(ofSize: 14); editor.textColor = .labelColor; editor.insertionPointColor = .controlAccentColor
        editor.textContainerInset = NSSize(width: 0, height: 3); editor.isVerticallyResizable = true; editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]; editor.textContainer?.widthTracksTextView = true
        editor.delegate = context.coordinator; editor.placeholder = placeholder; editor.onSubmit = onSubmit
        editor.onComplete = onComplete; editor.onMoveSuggestion = onMoveSuggestion
        editor.setAccessibilityLabel("消息输入框"); scroll.documentView = editor; return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let editor = scroll.documentView as? ComposerTextView else { return }
        if editor.string != text && !editor.hasMarkedText() {
            editor.string = text
            editor.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        editor.placeholder = placeholder; editor.onSubmit = onSubmit; editor.needsDisplay = true
        editor.onComplete = onComplete; editor.onMoveSuggestion = onMoveSuggestion
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PromptEditor; init(_ parent: PromptEditor) { self.parent = parent }
        func textDidChange(_ notification: Notification) { if let e = notification.object as? NSTextView { parent.text = e.string } }
    }
}
final class ComposerTextView: NSTextView {
    var placeholder = ""; var onSubmit: (() -> Void)?
    var onComplete: (() -> String?)?
    var onMoveSuggestion: ((Int) -> Bool)?
    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty {
            if event.keyCode == 36 || event.keyCode == 76 { onSubmit?(); return }
            if event.keyCode == 48, let replacement = onComplete?() {
                insertText(replacement, replacementRange: NSRange(location: 0, length: (string as NSString).length))
                return
            }
            if event.keyCode == 125, onMoveSuggestion?(1) == true { return }
            if event.keyCode == 126, onMoveSuggestion?(-1) == true { return }
        }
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
