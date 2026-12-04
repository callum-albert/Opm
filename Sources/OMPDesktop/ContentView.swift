import SwiftUI
import AppKit

struct ContentView: View {
    @Bindable var store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings
    var body: some View {
        HStack(spacing: 0) {
            if store.sidebarVisible { Sidebar(store: store).frame(width: 248).transition(.move(edge: .leading).combined(with: .opacity)) }
            VStack(spacing: 0) {
                toolbar
                ZStack {
                    if store.messages.isEmpty && store.loadingHistory { loadingConversation }
                    else if store.messages.isEmpty { welcome }
                    else { transcript.id(store.selectedID) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let req = store.requests.first { RequestCard(store: store, request: req).id(req.id).padding(.horizontal, 24).padding(.bottom, 12) }
                if let error = store.error {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                        Text(error).font(.system(size: 12)).textSelection(.enabled).lineLimit(5)
                        Spacer(); Button("重连") { store.connect() }.buttonStyle(.plain)
                        IconButton(icon: "xmark", help: "关闭错误") { store.error = nil }
                    }.padding(12).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 24).padding(.bottom, 8)
                }
                if !store.messages.isEmpty { Composer(store: store).frame(maxWidth: 1000).padding(.horizontal, 24).padding(.bottom, 14) }
            }
            .background(Color(nsColor: .windowBackgroundColor))
            if store.showBtw {
                Divider()
                BtwPanel(store: store).frame(width: 380).transition(.move(edge: .trailing))
            } else if store.showInspector { Inspector(store: store).frame(width: 310).transition(.move(edge: .trailing)) }
        }
        .foregroundStyle(.primary)
        .environment(\.transcriptFontSize, CGFloat(store.fontSize))
        .ignoresSafeArea(edges: .top)
        .background(WindowTransparency())
        .onChange(of: store.showSettings) { _, show in if show { openSettings(); store.showSettings = false } }
        .sheet(isPresented: $store.updater.showUpdate) { UpdatePrompt(updater: store.updater) }
        .sheet(isPresented: $store.showCapabilities) { CapabilitiesSheet(store: store) }
        .sheet(isPresented: $store.showSessionTree) { SessionTreeSheet(store: store) }
        .sheet(isPresented: Binding(get: { !store.previewTitle.isEmpty }, set: { if !$0 { store.previewTitle = "" } })) { PreviewSheet(store: store) }
        .task { if store.currentWorkspace != nil { store.connect() } }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: store.showInspector)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: store.showBtw)
        .onChange(of: store.showInspector) { _, visible in if visible { store.showBtw = false } }
        .overlay(alignment: .top) {
            if let notice = store.notice {
                Text(notice).font(.system(size: 12, weight: .medium)).padding(.horizontal, 18).padding(.vertical, 10).glassPanel(14).padding(.top, 50)
                    .task(id: notice) { try? await Task.sleep(for: .seconds(4)); if store.notice == notice { store.notice = nil } }
            }
        }
    }
    private var toolbar: some View {
        HStack(spacing: 12) {
            IconButton(icon: "sidebar.left", help: "显示或隐藏侧栏") { withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { store.sidebarVisible.toggle() } }
            if !store.messages.isEmpty { Text(store.title).font(.system(size: 13, weight: .medium)).lineLimit(1) }
            Spacer()
            IconButton(icon: "square.and.arrow.up", help: "导出会话") { store.exportMarkdown() }.disabled(store.messages.isEmpty)
            IconButton(icon: "sidebar.right", help: "工作区检查器") { store.showInspector.toggle(); if store.showInspector { store.browse(); store.refreshAgents() } }
        }.padding(.leading, store.sidebarVisible ? 18 : 80).padding(.trailing, 20).frame(height: 52)
    }
    private var loadingConversation: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.small)
            Text("正在载入会话…").font(.system(size: 12)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var welcome: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Spacer(minLength: 30)
                VStack(spacing: 18) {
                    HStack(spacing: 12) {
                        BrandMark(size: 42).foregroundStyle(.primary.opacity(0.92))
                        Text("让想法，即刻发生。").font(.system(size: 31, weight: .medium, design: .rounded)).tracking(-0.8)
                    }
                    Text("从一个想法，到下一个作品。与 OMP 一起构建。").font(.system(size: 13)).foregroundStyle(.tertiary)
                }.padding(.bottom, 42)
                Composer(store: store)
                HStack(spacing: 12) {
                    suggestion("梳理项目", icon: "square.stack.3d.up", prompt: "请梳理这个项目的结构、技术栈和主要模块，先阅读文件，不做修改。")
                    suggestion("实现想法", icon: "sparkles", prompt: "帮我实现一个新功能，先了解项目并和我确认方案：")
                    suggestion("检查代码", icon: "checkmark.shield", prompt: "请审查当前项目的代码，找出真实的 bug 和潜在问题，并给出文件和位置。")
                }.padding(.top, 20)
                Spacer(minLength: 30)
                Spacer().frame(height: max(20, geo.size.height * 0.08))
            }.frame(maxWidth: 960).padding(.horizontal, 28).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private func suggestion(_ title: String, icon: String, prompt: String) -> some View {
        Button { store.draft = prompt } label: {
            HStack(spacing: 7) { Image(systemName: icon).font(.system(size: 12)); Text(title).font(.system(size: 12)) }.foregroundStyle(.secondary).padding(.horizontal, 13).padding(.vertical, 9)
                .background(.primary.opacity(0.035), in: Capsule()).overlay(Capsule().strokeBorder(.primary.opacity(0.055)))
        }.buttonStyle(.plain)
    }
    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Measure the full history before bottom anchoring; lazy height estimates can leave the viewport blank.
                VStack(alignment: .leading, spacing: 28) {
                    ForEach(store.messages.filter { ["user", "assistant"].contains($0.role) }) { item in
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(store.currentTaskRuns.filter { $0.firstAssistantTimestamp == item.raw["timestamp"].number && item.role == "assistant" }) { run in
                                TaskDurationHeader(run: run)
                            }
                            MessageView(item: item, busy: store.busy, tools: store.toolsForMessage(item))
                        }
                    }
                    if !store.orphanTools.isEmpty {
                        DisclosureGroup {
                            VStack(spacing: 7) { ForEach(store.orphanTools) { ToolCard(tool: $0) } }.padding(.top, 8)
                        } label: { Label("\(store.tools.count) 次工具调用", systemImage: "wrench.and.screwdriver").font(.system(size: 12)).foregroundStyle(.secondary) }
                    }
                    if store.busy { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("OMP 正在工作").font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); Button("停止", action: store.abort).font(.system(size: 12)).buttonStyle(.plain) } }
                    ForEach(store.currentTaskRuns.filter { $0.firstAssistantTimestamp == nil }) { run in
                        TaskDurationHeader(run: run)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(.vertical, 30).frame(maxWidth: 1000).padding(.horizontal, 24).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.bottom).defaultScrollAnchor(.top, for: .alignment)
                .mask {
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 16)
                    }
                }
                .onChange(of: store.messages.count) { _, count in if count > 0 { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: store.tools.count) { _, _ in if store.busy { proxy.scrollTo("bottom", anchor: .bottom) } }
                .onChange(of: store.messages.last?.text.count ?? 0) { _, _ in if store.busy { proxy.scrollTo("bottom", anchor: .bottom) } }
        }
    }
}
struct Sidebar: View {
    @Bindable var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var searching = false
    @ViewState private var collapsed: Set<UUID> = []
    @ViewState private var renaming: Conversation?
    @ViewState private var deleting: Conversation?
    @ViewState private var renameText = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { BrandMark(size: 24); Text("omp").font(.system(size: 25, weight: .semibold, design: .rounded)).tracking(-0.8); Text("DESKTOP").font(.system(size: 8, weight: .bold)).tracking(1.6).foregroundStyle(.tertiary).padding(.top, 5); Spacer() }.padding(.horizontal, 22).padding(.top, 62).padding(.bottom, 27)
            Button(action: store.newConversation) {
                HStack { Image(systemName: "square.and.pencil").font(.system(size: 14)); Text("新会话").font(.system(size: 13, weight: .medium)).foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.9) : Color.black.opacity(0.9)); Spacer(); Text("⌘ N").font(.system(size: 10)).foregroundStyle(.tertiary) }.padding(.horizontal, 15).frame(height: 42).contentShape(Rectangle())
            }.buttonStyle(.plain).glassPanel(12).padding(.horizontal, 14)
            VStack(spacing: 2) {
                nav("文件与变更", icon: "folder", trailing: nil) { store.showInspector = true; store.inspectorTab = 0; store.browse() }
                nav("技能与扩展", icon: "puzzlepiece.extension", trailing: nil) { store.settingsTab = 2; store.showSettings = true }
                nav("OMP 能力", icon: "command", trailing: "⌘K") { store.showCapabilities = true }
            }.padding(.horizontal, 14).padding(.top, 19)
            HStack {
                Text("工作区").font(.system(size: 11, weight: .medium)).foregroundStyle(.tertiary)
                Spacer()
                IconButton(icon: "magnifyingglass", help: "搜索会话") { searching.toggle(); if !searching { store.search = "" } }
                IconButton(icon: "folder.badge.plus", help: "打开工作区", action: store.chooseWorkspace)
            }.padding(.leading, 23).padding(.trailing, 13).padding(.top, 29)
            if searching { TextField("搜索所有会话", text: $store.search).textFieldStyle(.roundedBorder).padding(.horizontal, 16).padding(.vertical, 6) }
            if store.workspaces.isEmpty {
                Button(action: store.chooseWorkspace) { Label("打开项目文件夹", systemImage: "plus").font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 18) }.buttonStyle(.plain)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(store.workspaces) { w in workspaceGroup(w) }
                    }.padding(.horizontal, 8).padding(.top, 4)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background { SidebarMaterial().overlay(alignment: .trailing) { Rectangle().fill(.primary.opacity(0.07)).frame(width: 0.5) } }
        .alert("重命名会话", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("名称", text: $renameText)
            Button("保存") { if let c = renaming { store.rename(c, to: renameText) }; renaming = nil }
            Button("取消", role: .cancel) { renaming = nil }
        }
        .alert("删除会话？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("删除", role: .destructive) { if let c = deleting { store.deleteConversation(c) }; deleting = nil }
            Button("取消", role: .cancel) { deleting = nil }
        } message: { Text("会话文件将移到废纸篓。") }
    }
    private func nav(_ title: String, icon: String, trailing: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 10) { Image(systemName: icon).font(.system(size: 14, weight: .regular)).frame(width: 20); Text(title).font(.system(size: 12)); Spacer(); if let trailing { Text(trailing).font(.system(size: 10)).foregroundStyle(.quaternary) } }.foregroundStyle(.secondary).padding(.horizontal, 10).frame(height: 36).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
    @ViewBuilder private func workspaceGroup(_ w: Workspace) -> some View {
        let items = store.conversations(in: w.id)
        let expanded = !collapsed.contains(w.id) || !store.search.isEmpty
        if store.search.isEmpty || !items.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.smooth(duration: 0.18)) {
                            if collapsed.contains(w.id) { collapsed.remove(w.id) } else { collapsed.insert(w.id) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: expanded ? "chevron.down" : "chevron.right").font(.system(size: 8, weight: .semibold)).foregroundStyle(.tertiary).frame(width: 10)
                            Image(systemName: "folder").font(.system(size: 11, weight: .regular)).frame(width: 16, height: 16)
                            Text(w.name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Button { store.newConversation(in: w) } label: { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).frame(width: 20, height: 20).contentShape(Rectangle()) }.buttonStyle(.plain).help("在此工作区新建会话")
                }
                .foregroundStyle(w.id == store.workspaceID ? Color.primary : Color.secondary)
                .padding(.leading, 6).padding(.trailing, 5).frame(height: 26)
                .contextMenu {
                    Button("新建会话") { store.newConversation(in: w) }
                    Button(w.id == store.workspaceID ? "当前工作区" : "切换到此工作区") { store.selectWorkspace(w) }.disabled(w.id == store.workspaceID)
                    Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: w.path)]) }
                }
                if expanded {
                    ForEach(items) { c in
                        ConversationRow(store: store, conversation: c,
                                        onRename: { renameText = c.title; renaming = c },
                                        onDelete: { deleting = c })
                        .padding(.leading, 8)
                    }
                }
            }
        }
    }
}

struct ConversationRow: View {
    @Bindable var store: AppStore
    var conversation: Conversation
    var onRename: () -> Void
    var onDelete: () -> Void
    @ViewState private var hovering = false
    var body: some View {
        HStack(spacing: 2) {
            Button { store.selectConversation(conversation) } label: {
                HStack(spacing: 7) {
                    if conversation.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.tertiary) }
                    Text(conversation.title).lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Menu {
                Button("重命名", action: onRename)
                Button(conversation.pinned ? "取消置顶" : "置顶") { store.togglePin(conversation) }
                Divider()
                Button("删除会话", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 11, weight: .semibold)).frame(width: 20, height: 24).contentShape(Rectangle())
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).opacity(hovering || conversation.id == store.selectedID ? 1 : 0.35)
        }
        .font(.system(size: 12))
        .foregroundStyle(conversation.id == store.selectedID ? Color.primary : Color.secondary)
        .padding(.leading, 10).padding(.trailing, 4).frame(height: 34)
        .background(conversation.id == store.selectedID ? Color.primary.opacity(0.075) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        .onHover { hovering = $0 }
    }
}
