import SwiftUI

/// The parts of Markdown that agents actually write. Text that isn't
/// recognised is shown as it came, so nothing a reply says is ever dropped.
enum Markdown {
    enum Block: Equatable {
        case heading(Int, String)
        case paragraph(String)
        case item(marker: String, text: String, indent: Int)
        case code(language: String, text: String)
        case quote(String)
        case table([[String]])
        case rule
    }

    static func parse(_ source: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: "\n"))) }
            paragraph = []
        }
        let lines = source.components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            let line = lines[index], text = line.trimmingCharacters(in: .whitespaces)
            index += 1
            if text.hasPrefix("```") || text.hasPrefix("~~~") {
                flush()
                let fence = String(text.prefix(3))
                var code: [String] = []
                // A reply still being written has no closing fence yet.
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) { code.append(lines[index]); index += 1 }
                index += 1
                blocks.append(.code(language: String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces), text: code.joined(separator: "\n")))
            } else if text.isEmpty {
                flush()
            } else if let level = heading(text) {
                flush()
                blocks.append(.heading(level, String(text.dropFirst(level)).trimmingCharacters(in: .whitespaces)))
            } else if ["---", "***", "___"].contains(text) {
                flush(); blocks.append(.rule)
            } else if text.hasPrefix(">") {
                flush()
                let quote = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
                if case let .quote(previous) = blocks.last { blocks[blocks.count - 1] = .quote(previous + "\n" + quote) }
                else { blocks.append(.quote(quote)) }
            } else if text.hasPrefix("|"), index < lines.count, isTableRule(lines[index]) {
                flush()
                var rows = [cells(text)]
                index += 1
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|") { rows.append(cells(lines[index])); index += 1 }
                blocks.append(.table(rows))
            } else if let (marker, rest) = listItem(text) {
                flush()
                let spaces = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
                blocks.append(.item(marker: marker, text: rest, indent: min(4, spaces / 2)))
            } else if paragraph.isEmpty, line.hasPrefix("  "), case let .item(marker, previous, indent)? = blocks.last {
                blocks[blocks.count - 1] = .item(marker: marker, text: previous + " " + text, indent: indent)
            } else { paragraph.append(text) }
        }
        flush()
        return blocks
    }

    private static func heading(_ text: String) -> Int? {
        let level = text.prefix { $0 == "#" }.count
        return (1...6).contains(level) && text.dropFirst(level).first == " " ? level : nil
    }

    private static func listItem(_ text: String) -> (String, String)? {
        for mark in ["- [ ] ", "- [x] ", "- [X] "] where text.hasPrefix(mark) {
            return (mark == "- [ ] " ? "☐" : "☑", String(text.dropFirst(6)))
        }
        for mark in ["- ", "* ", "+ ", "• "] where text.hasPrefix(mark) { return ("•", String(text.dropFirst(2))) }
        let digits = text.prefix { $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let rest = text.dropFirst(digits.count)
        guard rest.hasPrefix(". ") || rest.hasPrefix(") ") else { return nil }
        return (digits + ".", String(rest.dropFirst(2)))
    }

    private static func isTableRule(_ line: String) -> Bool {
        let text = line.trimmingCharacters(in: .whitespaces)
        return text.hasPrefix("|") && text.contains("-") && text.allSatisfy { "|-: ".contains($0) }
    }

    private static func cells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Bold, italics, code and links. A link is only clickable when it opens
    /// in a browser: a reply can quote text written by anyone.
    static func inline(_ text: String) -> AttributedString {
        guard var result = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else {
            return AttributedString(text)
        }
        for run in result.runs {
            if run.inlinePresentationIntent?.contains(.code) == true {
                result[run.range].font = .system(size: 13, design: .monospaced)
                result[run.range].backgroundColor = .white.opacity(0.10)
            }
            if let link = run.link {
                if ["http", "https"].contains(link.scheme?.lowercased() ?? "") { result[run.range].underlineStyle = .single }
                else { result[run.range].link = nil }
            }
        }
        return result
    }
}

struct MarkdownView: View, Equatable {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Markdown.parse(text).enumerated()), id: \.offset) { _, block in view(block) }
        }
        .font(.system(size: 14)).lineSpacing(4).tint(.white).textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(_ block: Markdown.Block) -> some View {
        switch block {
        case let .heading(level, text):
            Text(Markdown.inline(text)).font(.system(size: level == 1 ? 19 : level == 2 ? 17 : 15, weight: .semibold)).padding(.top, 6)
        case let .paragraph(text): Text(Markdown.inline(text)).fixedSize(horizontal: false, vertical: true)
        case let .item(marker, text, indent):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(marker).foregroundStyle(Theme.secondary).monospacedDigit().frame(minWidth: 14, alignment: .trailing)
                Text(Markdown.inline(text)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(indent) * 16).padding(.top, -4)
        case let .code(language, text): CodeBlock(language: language, text: text)
        case let .quote(text):
            Text(Markdown.inline(text)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.leading, 14)
                .overlay(alignment: .leading) { Capsule().fill(Theme.raised).frame(width: 3) }
        case let .table(rows): table(rows)
        case .rule: Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 4)
        }
    }

    private func table(_ rows: [[String]]) -> some View {
        let columns = rows.map(\.count).max() ?? 0
        return ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .topLeading, horizontalSpacing: 20, verticalSpacing: 8) {
                ForEach(Array(rows.enumerated()), id: \.offset) { row, cells in
                    GridRow {
                        ForEach(0..<columns, id: \.self) { column in
                            Text(Markdown.inline(column < cells.count ? cells[column] : ""))
                                .font(.system(size: 13, weight: row == 0 ? .semibold : .regular)).frame(maxWidth: 300, alignment: .leading)
                        }
                    }
                    if row == 0 { Rectangle().fill(Theme.raised).frame(height: 1).gridCellUnsizedAxes(.horizontal) }
                }
            }
            .padding(12)
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 9))
    }
}

private struct CodeBlock: View {
    let language: String
    let text: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? tr("Code") : language).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.tertiary)
                Spacer()
                IconButton(symbol: copied ? "checkmark" : "doc.on.doc", label: tr("Copy"), size: 11) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                }
            }
            .padding(.leading, 12).padding(.trailing, 4).padding(.top, 3)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(verbatim: text).font(.system(size: 12.5, design: .monospaced)).lineSpacing(3).padding(.horizontal, 12).padding(.bottom, 11).padding(.top, 2)
            }
        }
        .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.hairline))
    }
}
