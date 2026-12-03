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
                    if store.messages.isEmpty { welcome }
                    else { transcript }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                if let req = store.requests.first { RequestCard(store: store, request: req).padding(.horizontal, 32).padding(.bottom, 12) }
                if let error = store.error {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                        Text(error).font(.system(size: 12)).textSelection(.enabled).lineLimit(5)
                        Spacer(); Button("重连") { store.connect() }.buttonStyle(.plain)
                        IconButton(icon: "xmark", help: "关闭错误") { store.error = nil }
                    }.padding(12).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12)).padding(.horizontal, 32).padding(.bottom, 8)
                }
                if !store.messages.isEmpty { Composer(store: store).frame(maxWidth: 850).padding(.horizontal, 32).padding(.bottom, 14) }
                footer
            }
            .background(Color(nsColor: .windowBackgroundColor))
            if store.showInspector { Inspector(store: store).frame(width: 310).transition(.move(edge: .trailing)) }
        }
        .foregroundStyle(.primary)
        .ignoresSafeArea(edges: .top)
        .background(WindowTransparency())
        .onChange(of: store.showSettings) { _, show in if show { openSettings(); store.showSettings = false } }
        .sheet(isPresented: $store.updater.showUpdate) { UpdatePrompt(updater: store.updater) }
        .sheet(isPresented: $store.showPalette) { CommandPalette(store: store) }
        .sheet(isPresented: Binding(get: { !store.previewTitle.isEmpty }, set: { if !$0 { store.previewTitle = "" } })) { PreviewSheet(store: store) }
        .task { store.updater.start(); if store.currentWorkspace != nil { store.connect() } }
        .animation(reduceMotion ? nil : .smooth(duration: 0.22), value: store.showInspector)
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
            HStack(spacing: 5) {
                Circle().fill(store.connected ? Color.green.opacity(0.8) : Color.secondary.opacity(0.6)).frame(width: 5, height: 5)
                Text(store.connecting ? "正在连接" : store.connected ? "OMP 已连接" : "本地 Agent").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            IconButton(icon: "square.and.arrow.up", help: "导出会话") { store.exportMarkdown() }.disabled(store.messages.isEmpty)
            IconButton(icon: "sidebar.right", help: "工作区检查器") { store.showInspector.toggle(); if store.showInspector { store.browse(); store.refreshAgents() } }
        }.padding(.leading, store.sidebarVisible ? 18 : 80).padding(.trailing, 20).frame(height: 52)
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
            }.frame(maxWidth: 810).padding(.horizontal, 40).frame(maxWidth: .infinity, maxHeight: .infinity)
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
                LazyVStack(alignment: .leading, spacing: 28) {
                    ForEach(store.messages.filter { ["user", "assistant"].contains($0.role) }) { item in
                        MessageView(item: item, busy: store.busy, tools: store.toolsForMessage(item))
                    }
                    if !store.orphanTools.isEmpty {
                        DisclosureGroup {
                            LazyVStack(spacing: 7) { ForEach(store.orphanTools) { ToolCard(tool: $0) } }.padding(.top, 8)
                        } label: { Label("\(store.tools.count) 次工具调用", systemImage: "wrench.and.screwdriver").font(.system(size: 12)).foregroundStyle(.secondary) }
                    }
                    if store.busy { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("OMP 正在工作").font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); Button("停止", action: store.abort).font(.system(size: 12)).buttonStyle(.plain) } }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(.vertical, 30).frame(maxWidth: 790).padding(.horizontal, 36).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.bottom)
                .onChange(of: store.messages.count) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }
    private var footer: some View {
        HStack(spacing: 6) {
            Text("⌥").font(.system(size: 11, weight: .semibold))
            Text("OMP Desktop").font(.system(size: 10))
            Spacer()
            if store.context != .null { Text("上下文 \(Int(store.context["percent"].number))% · \(store.thinking)").font(.system(size: 10)) }
            else { Text("本地工作区 · 原生体验").font(.system(size: 10)) }
        }.foregroundStyle(.quaternary).padding(.horizontal, 26).frame(height: 28)
    }
}
struct Sidebar: View {
    @Bindable var store: AppStore
    @Environment(\.colorScheme) private var colorScheme
    @ViewState private var searching = false
    @ViewState private var renaming: Conversation?
    @ViewState private var renameText = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { BrandMark(size: 24); Text("omp").font(.system(size: 25, weight: .semibold, design: .rounded)).tracking(-0.8); Text("DESKTOP").font(.system(size: 8, weight: .bold)).tracking(1.6).foregroundStyle(.tertiary).padding(.top, 5); Spacer() }.padding(.horizontal, 22).padding(.top, 62).padding(.bottom, 27)
            Button(action: store.newConversation) {
                HStack { Image(systemName: "square.and.pencil").font(.system(size: 14)); Text("新会话").font(.system(size: 13, weight: .medium)).foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.9) : Color.black.opacity(0.9)); Spacer(); Text("⌘ N").font(.system(size: 10)).foregroundStyle(.tertiary) }.padding(.horizontal, 15).frame(height: 42).contentShape(Rectangle())
            }.buttonStyle(.plain).glassPanel(12).padding(.horizontal, 14)
            VStack(spacing: 2) {
                nav("命令面板", icon: "command", trailing: "⌘ K") { store.showPalette = true }
                nav("文件与变更", icon: "folder", trailing: nil) { store.showInspector = true; store.inspectorTab = 0; store.browse() }
                nav("技能与扩展", icon: "puzzlepiece.extension", trailing: nil) { store.showSettings = true; store.loadProviders() }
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
                Menu {
                    ForEach(store.workspaces) { w in Button(w.name) { store.selectWorkspace(w) } }
                    Divider(); Button("打开文件夹…", action: store.chooseWorkspace)
                } label: { HStack(spacing: 9) { Image(systemName: "folder").foregroundStyle(Color.accentColor); Text(store.currentWorkspace?.name ?? "选择工作区").font(.system(size: 12, weight: .medium)).lineLimit(1); Spacer(); Image(systemName: "chevron.down").font(.system(size: 9)).foregroundStyle(.tertiary) }.padding(.horizontal, 22).padding(.vertical, 12) }.menuStyle(.borderlessButton).menuIndicator(.hidden)
            }
            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(store.filteredConversations) { c in
                        Button { store.selectConversation(c) } label: {
                            HStack(spacing: 7) { if c.pinned { Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.tertiary) }; Text(c.title).lineLimit(1); Spacer() }.font(.system(size: 12)).foregroundStyle(c.id == store.selectedID ? Color.primary : Color.secondary).padding(.horizontal, 14).frame(height: 36).contentShape(Rectangle()).background(c.id == store.selectedID ? Color.primary.opacity(0.075) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                        }.buttonStyle(.plain).contextMenu {
                            Button("重命名") { renameText = c.title; renaming = c }
                            Button(c.pinned ? "取消置顶" : "置顶") { if let i = store.conversations.firstIndex(where: { $0.id == c.id }) { store.conversations[i].pinned.toggle(); store.persist() } }
                            Button("删除索引", role: .destructive) { store.deleteConversation(c) }
                        }
                    }
                }.padding(.horizontal, 14)
            }
            Spacer(minLength: 10)
            Divider().opacity(0.35).padding(.horizontal, 20)
            Button { store.showSettings = true; if store.connected { store.loadProviders() } } label: {
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle").font(.system(size: 24, weight: .ultraLight)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) { Text("你的工作空间").font(.system(size: 12, weight: .medium)); Text("设置与模型账户").font(.system(size: 10)).foregroundStyle(.tertiary) }
                    Spacer(); Image(systemName: "gearshape").foregroundStyle(.tertiary).font(.system(size: 13))
                }.padding(.horizontal, 21).padding(.vertical, 20).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .background { SidebarMaterial().overlay(alignment: .trailing) { Rectangle().fill(.primary.opacity(0.07)).frame(width: 0.5) } }
        .alert("重命名会话", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("名称", text: $renameText)
            Button("保存") { if let c = renaming { store.rename(c, to: renameText) }; renaming = nil }; Button("取消", role: .cancel) { renaming = nil }
        }
    }
    private func nav(_ title: String, icon: String, trailing: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) { HStack(spacing: 10) { Image(systemName: icon).font(.system(size: 14, weight: .regular)).frame(width: 20); Text(title).font(.system(size: 12)); Spacer(); if let trailing { Text(trailing).font(.system(size: 10)).foregroundStyle(.quaternary) } }.foregroundStyle(.secondary).padding(.horizontal, 10).frame(height: 36).contentShape(Rectangle()) }.buttonStyle(.plain)
    }
}
