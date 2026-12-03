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

struct ListItem { var marker: String; var ordered: Bool; var text: String }

struct MarkdownBody: View {
    var text: String
    private var blocks: [MDBlock] { MDBlock.parse(text) }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let text):
                    Text(inline(text)).font(.system(size: headingSize(level), weight: .semibold)).textSelection(.enabled)
                case .paragraph(let text):
                    Text(inline(text)).font(.system(size: 13)).lineSpacing(5).textSelection(.enabled)
                case .list(let items):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text(item.marker).font(.system(size: 12, design: item.ordered ? .default : .monospaced)).foregroundStyle(.tertiary).frame(minWidth: 14, alignment: .trailing)
                                Text(inline(item.text)).font(.system(size: 13)).textSelection(.enabled)
                            }
                        }
                    }
                case .quote(let text):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1).fill(.primary.opacity(0.18)).frame(width: 2)
                        Text(inline(text)).font(.system(size: 13)).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                case .code(let language, let code):
                    CodeBlock(text: code, language: language)
                case .table(let rows):
                    tableView(rows)
                case .rule:
                    Divider().opacity(0.4)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func inline(_ string: String) -> AttributedString {
        (try? AttributedString(markdown: string, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(string)
    }
    private func headingSize(_ level: Int) -> CGFloat {
        [26, 22, 18, 15, 14, 13][min(max(level, 1), 6) - 1]
    }
    private func tableView(_ rows: [[String]]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(rows[r].indices, id: \.self) { c in
                            Text(inline(rows[r][c])).font(.system(size: 12, weight: r == 0 ? .semibold : .regular)).textSelection(.enabled)
                                .padding(.horizontal, 10).padding(.vertical, 7).frame(minWidth: 70, alignment: .leading)
                        }
                    }
                    if r < rows.count - 1 { Divider().opacity(0.35) }
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.08)))
        }
    }
}

struct CodeBlock: View {
    var text: String
    var language: String
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(language.isEmpty ? "code" : language).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary); Spacer(); Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) } label: { Label("复制", systemImage: "doc.on.doc").font(.system(size: 10)) }.buttonStyle(.plain).foregroundStyle(.secondary) }.padding(11)
            Divider().opacity(0.3)
            ScrollView(.horizontal) { Text(text).font(.system(size: 11, design: .monospaced)).lineSpacing(4).textSelection(.enabled).padding(13).frame(maxWidth: .infinity, alignment: .leading) }
        }.background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.05)))
    }
}

enum MDBlock {
    case heading(Int, String)
    case paragraph(String)
    case list([ListItem])
    case quote(String)
    case code(String, String)
    case table([[String]])
    case rule

    static func parse(_ text: String) -> [MDBlock] {
        var out: [MDBlock] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { i += 1; continue }
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = String(trimmed.prefix(3))
                let language = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                var body: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(fence) { body.append(lines[i]); i += 1 }
                if i < lines.count { i += 1 }
                out.append(.code(language, body.joined(separator: "\n")))
                continue
            }
            if let (level, title) = heading(trimmed) {
                out.append(.heading(level, title)); i += 1; continue
            }
            if isRule(trimmed) { out.append(.rule); i += 1; continue }
            if isTableStart(lines, i) {
                var rows: [[String]] = [cells(lines[i])]
                i += 2
                while i < lines.count {
                    let line = lines[i].trimmingCharacters(in: .whitespaces)
                    if line.isEmpty || !line.contains("|") { break }
                    rows.append(cells(line)); i += 1
                }
                let width = rows.map(\.count).max() ?? 0
                rows = rows.map { $0 + Array(repeating: "", count: max(0, width - $0.count)) }
                out.append(.table(rows)); continue
            }
            if trimmed.hasPrefix(">") {
                var quote: [String] = []
                while i < lines.count {
                    let line = lines[i].trimmingCharacters(in: .whitespaces)
                    guard line.hasPrefix(">") else { break }
                    quote.append(String(line.dropFirst()).trimmingCharacters(in: .whitespaces)); i += 1
                }
                out.append(.quote(quote.joined(separator: " "))); continue
            }
            if listItem(trimmed) != nil {
                var items: [ListItem] = []
                while i < lines.count, let item = listItem(lines[i].trimmingCharacters(in: .whitespaces)) {
                    items.append(item); i += 1
                }
                out.append(.list(items)); continue
            }
            var paragraph: [String] = []
            while i < lines.count {
                if !paragraph.isEmpty && startsBlock(lines, i) { break }
                paragraph.append(lines[i].trimmingCharacters(in: .whitespaces)); i += 1
            }
            if !paragraph.isEmpty { out.append(.paragraph(paragraph.joined(separator: " "))) }
        }
        return out
    }

    private static func heading(_ line: String) -> (Int, String)? {
        let hashes = line.prefix { $0 == "#" }
        guard (1...6).contains(hashes.count), line.dropFirst(hashes.count).hasPrefix(" ") else { return nil }
        return (hashes.count, String(line.dropFirst(hashes.count)).trimmingCharacters(in: .whitespaces))
    }
    private static func isRule(_ line: String) -> Bool {
        let body = line.filter { $0 != " " }
        guard body.count >= 3, let first = body.first, "-*_".contains(first) else { return false }
        return body.allSatisfy { $0 == first }
    }
    private static func listItem(_ line: String) -> ListItem? {
        for marker in ["- ", "* ", "+ "] where line.hasPrefix(marker) {
            return ListItem(marker: "•", ordered: false, text: String(line.dropFirst(2)))
        }
        let digits = line.prefix { $0.isNumber }
        if !digits.isEmpty, line.dropFirst(digits.count).hasPrefix(". ") {
            return ListItem(marker: String(digits) + ".", ordered: true, text: String(line.dropFirst(digits.count + 2)))
        }
        return nil
    }
    private static func cells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }
    private static func isTableStart(_ lines: [String], _ i: Int) -> Bool {
        guard i + 1 < lines.count, lines[i].contains("|") else { return false }
        let separator = cells(lines[i + 1])
        guard !separator.isEmpty else { return false }
        return separator.allSatisfy { cell in
            cell.count >= 3 && cell.contains("-") && cell.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }
    private static func startsBlock(_ lines: [String], _ i: Int) -> Bool {
        let line = lines[i].trimmingCharacters(in: .whitespaces)
        return line.isEmpty || line.hasPrefix("```") || line.hasPrefix("~~~") || line.hasPrefix(">")
            || heading(line) != nil || isRule(line) || listItem(line) != nil || isTableStart(lines, i)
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
