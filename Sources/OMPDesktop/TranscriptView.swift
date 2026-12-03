import SwiftUI
import AppKit

struct MessageView: View {
    let item: TranscriptItem
    var busy: Bool
    var tools: [ToolRun] = []
    @ViewState private var hovering = false
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                if item.role == "assistant" { BrandMark(size: 16) } else { Image(systemName: "person.crop.circle").foregroundStyle(.secondary) }
                Text(item.role == "assistant" ? "OMP" : "你").font(.system(size: 12, weight: .semibold))
                Spacer()
                Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.text, forType: .string) } label: { Image(systemName: "doc.on.doc").font(.system(size: 11)) }.buttonStyle(.plain).foregroundStyle(.tertiary).opacity(hovering ? 1 : 0).help("复制消息")
            }
            if !item.thinking.isEmpty {
                DisclosureGroup { Text(item.thinking).font(.system(size: 12)).foregroundStyle(.secondary).textSelection(.enabled).padding(.top, 8) } label: { Label("思考过程", systemImage: "sparkle").font(.system(size: 11)).foregroundStyle(.tertiary) }
            }
            if !item.text.isEmpty { MarkdownBody(text: item.text) }
            else if item.role == "assistant" && busy && tools.isEmpty { Text("正在思考…").font(.system(size: 13)).foregroundStyle(.tertiary) }
            ForEach(tools) { ToolCard(tool: $0) }
        }.padding(item.role == "user" ? 17 : 0).frame(maxWidth: .infinity, alignment: .leading).background(item.role == "user" ? Color.primary.opacity(0.035) : .clear, in: RoundedRectangle(cornerRadius: 15)).onHover { hovering = $0 }
    }
}
struct MarkdownBody: View {
    var text: String
    private var blocks: [String] { text.components(separatedBy: "```") }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { i, block in
                if i % 2 == 1 { CodeBlock(text: block) }
                else {
                    Text((try? AttributedString(markdown: block, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(block))
                        .font(.system(size: 13)).lineSpacing(6).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
struct CodeBlock: View {
    var text: String
    private var language: String { text.components(separatedBy: "\n").first ?? "" }
    private var code: String { text.components(separatedBy: "\n").dropFirst().joined(separator: "\n").trimmingCharacters(in: .newlines) }
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(language.isEmpty ? "code" : language).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary); Spacer(); Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string) } label: { Label("复制", systemImage: "doc.on.doc").font(.system(size: 10)) }.buttonStyle(.plain).foregroundStyle(.secondary) }.padding(11)
            Divider().opacity(0.3)
            ScrollView(.horizontal) { Text(code).font(.system(size: 11, design: .monospaced)).lineSpacing(4).textSelection(.enabled).padding(13).frame(maxWidth: .infinity, alignment: .leading) }
        }.background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.05)))
    }
}
struct ToolCard: View {
    let tool: ToolRun
    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text(tool.arguments.pretty).foregroundStyle(.secondary)
                if !tool.output.isEmpty { Divider(); Text(String(tool.output.suffix(20_000))).textSelection(.enabled) }
            }.font(.system(size: 10, design: .monospaced)).padding(12).frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tool.icon).frame(width: 17).foregroundStyle(.secondary)
                Text(tool.name).font(.system(size: 11, weight: .medium))
                Text(tool.summary).font(.system(size: 10, design: .monospaced)).lineLimit(1).foregroundStyle(.tertiary)
                Spacer(); if !tool.finished { ProgressView().controlSize(.mini) } else { Image(systemName: tool.isError ? "exclamationmark.circle" : "checkmark").font(.system(size: 10)).foregroundStyle(tool.isError ? Color.orange : Color.secondary) }
            }
        }.padding(11).background(.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10))
    }
}
