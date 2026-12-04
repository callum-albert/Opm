import SwiftUI
import AppKit
import SwiftMath

struct MessageView: View {
    let item: TranscriptItem
    var busy: Bool
    var tools: [ToolRun] = []
    @ViewState private var hovering = false
    @ViewState private var instructionExpanded = true
    var body: some View {
        Group {
            if item.role == "user" { instructionCard }
            else { response }
        }.onHover { hovering = $0 }
    }
    private var instructionCard: some View {
        let lines = item.text.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        return HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 7) {
                Text(String(lines.first ?? "")).font(.system(size: 13, weight: .semibold))
                    .lineLimit(instructionExpanded ? nil : 2).textSelection(.enabled)
                if lines.count > 1, instructionExpanded {
                    MarkdownBody(text: String(lines[1])).foregroundStyle(.secondary)
                }
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.025), in: RoundedRectangle(cornerRadius: 15))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.14), lineWidth: 0.6))
                .shadow(color: .black.opacity(0.035), radius: 12, y: 4)
            VStack(spacing: 10) {
                Button { instructionExpanded.toggle() } label: {
                    Image(systemName: "line.3.horizontal").font(.system(size: 17)).frame(width: 26, height: 26)
                }.buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(instructionExpanded ? "收起指令" : "展开指令")
                    .accessibilityLabel(instructionExpanded ? "收起指令" : "展开指令")
                Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.text, forType: .string) } label: {
                    Image(systemName: "doc.on.doc").font(.system(size: 11))
                }.buttonStyle(.plain).foregroundStyle(.tertiary).opacity(hovering ? 1 : 0).help("复制指令")
            }.padding(.top, 8)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var response: some View {
        VStack(alignment: .leading, spacing: 14) {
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
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MarkdownBody: View {
    var text: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.transcriptFontSize) private var fontSize
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(MDBlock.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let text):
                    RichText(text: text, size: headingSize(level), weight: .semibold)
                        .padding(.top, level <= 2 ? 8 : 4)
                case .paragraph(let text):
                    RichText(text: text, size: fontSize)
                case .list(let items):
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text(item.marker).font(.system(size: max(10, fontSize - 1), design: item.ordered ? .default : .monospaced)).foregroundStyle(.tertiary).frame(minWidth: 14, alignment: .trailing)
                                RichText(text: item.text, size: fontSize)
                            }
                        }
                    }
                case .quote(let text):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1).fill(.primary.opacity(0.18)).frame(width: 2)
                        RichText(text: text, size: fontSize).foregroundStyle(.secondary)
                    }
                case .code(let language, let code):
                    CodeBlock(text: code, language: language)
                case .table(let rows):
                    tableView(rows)
                case .math(let latex):
                    MathBlock(latex: latex)
                case .rule:
                    Divider().opacity(0.4)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func headingSize(_ level: Int) -> CGFloat {
        let ratios: [CGFloat] = [1.9, 1.65, 1.4, 1.2, 1.1, 1.0]
        return fontSize * ratios[min(max(level, 1), 6) - 1]
    }
    private func tableView(_ rows: [[String]]) -> some View {
        let dark = colorScheme == .dark
        let cellSize = max(10, fontSize - 1)
        return ScrollView(.horizontal, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(rows[r].indices, id: \.self) { c in
                            InlineText.make(rows[r][c], dark: dark, size: cellSize)
                                .font(.system(size: cellSize, weight: r == 0 ? .semibold : .regular))
                                .lineSpacing(cellSize * 0.45)
                                .textSelection(.enabled)
                                .padding(.horizontal, 10).padding(.vertical, 8).frame(minWidth: 70, alignment: .leading)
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

struct RichText: View {
    var text: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular
    @Environment(\.colorScheme) private var colorScheme
    var body: some View {
        InlineText.make(text, dark: colorScheme == .dark, size: size)
            .font(.system(size: size, weight: weight))
            .lineSpacing(size * 0.6)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum InlineText {
    private static let mathPattern = try! NSRegularExpression(pattern: "(?<!\\\\)\\$(?!\\$)([^$\\n]+?)(?<!\\\\)\\$|\\\\\\(([^\\n]+?)\\\\\\)")

    static func make(_ source: String, dark: Bool, size: CGFloat) -> Text {
        var result = Text("")
        for segment in segments(source) {
            if segment.isMath {
                if let image = MathImages.image(latex: segment.text, display: false, fontSize: size, dark: dark) {
                    result = result + Text(Image(nsImage: image)).baselineOffset(baseline(image, size: size))
                } else {
                    result = result + Text("$\(segment.text)$")
                }
            } else if !segment.text.isEmpty {
                result = result + Text(attributed(segment.text, size: size))
            }
        }
        return result
    }

    private static func segments(_ source: String) -> [(text: String, isMath: Bool)] {
        let ns = source as NSString
        let matches = mathPattern.matches(in: source, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [(source, false)] }
        var out: [(String, Bool)] = []
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                out.append((ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)), false))
            }
            let range = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            out.append((ns.substring(with: range), true))
            cursor = match.range.location + match.range.length
        }
        if cursor < ns.length { out.append((ns.substring(from: cursor), false)) }
        return out
    }

    private static func attributed(_ string: String, size: CGFloat) -> AttributedString {
        var value = (try? AttributedString(markdown: string, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(string)
        for run in value.runs {
            guard let intent = run.inlinePresentationIntent else { continue }
            var font: Font?
            if intent.contains(.code) {
                font = .system(size: size - 1, design: .monospaced)
            } else if intent.contains(.stronglyEmphasized) || intent.contains(.emphasized) {
                var chosen = Font.system(size: size, weight: intent.contains(.stronglyEmphasized) ? .semibold : .regular)
                if intent.contains(.emphasized) { chosen = chosen.italic() }
                font = chosen
            }
            if let font { value[run.range].font = font }
        }
        return value
    }

    private static func baseline(_ image: NSImage, size: CGFloat) -> CGFloat {
        -max(0, (image.size.height - size) / 2 + size * 0.2)
    }
}

enum MathImages {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(latex: String, display: Bool, fontSize: CGFloat, dark: Bool) -> NSImage? {
        let key = "\(display ? 1 : 0)|\(fontSize)|\(dark ? 1 : 0)|\(latex)" as NSString
        if let cached = cache.object(forKey: key) { return cached }
        let renderer = MTMathImage(latex: latex, fontSize: fontSize, textColor: dark ? .white : .black,
                                   labelMode: display ? .display : .text)
        let (error, image) = renderer.asImage()
        guard error == nil, let image else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

struct MathBlock: View {
    var latex: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.transcriptFontSize) private var fontSize
    var body: some View {
        if let image = MathImages.image(latex: latex, display: true, fontSize: max(15, fontSize + 4), dark: colorScheme == .dark) {
            ScrollView(.horizontal, showsIndicators: false) {
                Image(nsImage: image).interpolation(.high)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 2)
        } else {
            Text(latex).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
        }
    }
}

struct CodeBlock: View {
    var text: String
    var language: String
    @Environment(\.transcriptFontSize) private var fontSize
    var body: some View {
        let labelSize = max(9, fontSize * 0.75)
        let codeSize = max(10, fontSize * 0.85)
        return VStack(spacing: 0) {
            HStack { Text(language.isEmpty ? "code" : language).font(.system(size: labelSize, design: .monospaced)).foregroundStyle(.tertiary); Spacer(); Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) } label: { Label("复制", systemImage: "doc.on.doc").font(.system(size: labelSize)) }.buttonStyle(.plain).foregroundStyle(.secondary) }.padding(11)
            Divider().opacity(0.3)
            ScrollView(.horizontal) { Text(text).font(.system(size: codeSize, design: .monospaced)).lineSpacing(codeSize * 0.5).textSelection(.enabled).padding(13).frame(maxWidth: .infinity, alignment: .leading) }
        }.background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.05)))
    }
}

private struct TranscriptFontSizeKey: EnvironmentKey {
    static let defaultValue: CGFloat = 13
}
extension EnvironmentValues {
    var transcriptFontSize: CGFloat {
        get { self[TranscriptFontSizeKey.self] }
        set { self[TranscriptFontSizeKey.self] = newValue }
    }
}

struct ListItem { var marker: String; var ordered: Bool; var text: String }

enum MDBlock {
    case heading(Int, String)
    case paragraph(String)
    case list([ListItem])
    case quote(String)
    case code(String, String)
    case table([[String]])
    case math(String)
    case rule

    static func parse(_ text: String) -> [MDBlock] {
        var out: [MDBlock] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { i += 1; continue }
            if trimmed == "$$" || trimmed == "\\[" {
                let close = trimmed == "$$" ? "$$" : "\\]"
                var body: [String] = []
                i += 1
                while i < lines.count && lines[i].trimmingCharacters(in: .whitespaces) != close { body.append(lines[i]); i += 1 }
                if i < lines.count { i += 1 }
                out.append(.math(body.joined(separator: "\n")))
                continue
            }
            if trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$"), trimmed.count > 4 {
                out.append(.math(String(trimmed.dropFirst(2).dropLast(2)))); i += 1; continue
            }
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
            || line == "$$" || line == "\\[" || line.hasPrefix("$$")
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
