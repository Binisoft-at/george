import SwiftUI
import BinisoftKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// The bundled CSV format documentation (docs/CSV_FORMAT.md), with its tables as real tables.
struct FormatGuideView: View {
    static func bundledText(named name: String) -> String? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "md") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }

    var body: some View {
        ScrollView {
            MarkdownBlocksView(blocks: MarkdownBlock.parse(FormatGuideView.bundledText(named: "CSV_FORMAT") ?? "Format guide not found."))
                .padding()
        }
        .groundedListBackground()
        .navigationTitle("CSV Format")
        .inlineTitle()
    }
}

/// The prompt for another AI (docs/AI_PROMPT.md) as it is copied: read it, then copy it.
struct PromptView: View {
    @State private var copied = false

    static var text: String { FormatGuideView.bundledText(named: "AI_PROMPT") ?? "Write a George program CSV v2." }

    static func copy() {
        #if os(iOS)
        UIPasteboard.general.string = text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }

    var body: some View {
        ScrollView {
            Text(PromptView.text)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .groundedListBackground()
        .navigationTitle("Prompt for Another AI")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    PromptView.copy()
                    copied = true
                    Haptics.success()
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }
            }
        }
    }
}

/// The parts of the Markdown the docs use: headings, paragraphs, bullet lists, code blocks and tables.
enum MarkdownBlock: Hashable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case bullet(String)
    case code(String)
    case table(header: [String], rows: [[String]])

    static func parse(_ markdown: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var table: [[String]] = []
        var code: [String]?
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
            if let header = table.first { blocks.append(.table(header: header, rows: Array(table.dropFirst()))) }
            table = []
        }
        for line in markdown.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if var lines = code {
                if trimmed.hasPrefix("```") {
                    blocks.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    lines.append(line)
                    code = lines
                }
                continue
            }
            if trimmed.hasPrefix("```") {
                flush()
                code = []
            } else if trimmed.hasPrefix("|") {
                if !paragraph.isEmpty { flush() }
                let cells = cells(of: trimmed)
                // The |---|---| line under the header.
                if !cells.allSatisfy({ $0.allSatisfy { "-: ".contains($0) } }) { table.append(cells) }
            } else if trimmed.isEmpty {
                flush()
            } else if let level = headingLevel(trimmed) {
                flush()
                blocks.append(.heading(level: level, text: String(trimmed.dropFirst(level + 1))))
            } else if trimmed.hasPrefix("- ") {
                flush()
                blocks.append(.bullet(String(trimmed.dropFirst(2))))
            } else if line.hasPrefix("  "), case .bullet(let text)? = blocks.last, paragraph.isEmpty, table.isEmpty {
                // A bullet that goes on over the next line.
                blocks[blocks.count - 1] = .bullet(text + " " + trimmed)
            } else {
                if !table.isEmpty { flush() }
                paragraph.append(trimmed)
            }
        }
        flush()
        if let code { blocks.append(.code(code.joined(separator: "\n"))) }
        return blocks
    }

    private static func headingLevel(_ line: String) -> Int? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...4).contains(hashes), line.dropFirst(hashes).hasPrefix(" ") else { return nil }
        return hashes
    }

    /// "| a | b \| c |" -> ["a", "b | c"].
    private static func cells(of line: String) -> [String] {
        var cells: [String] = []
        var current = ""
        var escaped = false
        for character in line.dropFirst() {
            if escaped {
                current.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(character)
            }
        }
        let last = current.trimmingCharacters(in: .whitespaces)
        if !last.isEmpty { cells.append(last) }
        return cells
    }
}

/// Renders `MarkdownBlock`s; inline Markdown (code, bold, links) inside them stays styled.
struct MarkdownBlocksView: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Self.inline(text))
                .font(Self.headingFont(level))
                .padding(.top, level <= 2 ? 8 : 2)
        case .paragraph(let text):
            Text(Self.inline(text)).font(.callout)
        case .bullet(let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("•")
                Text(Self.inline(text))
            }
            .font(.callout)
        case .code(let text):
            ScrollView(.horizontal) {
                Text(text)
                    .font(.caption.monospaced())
                    .padding(10)
            }
            .background(Ground.raised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        case .table(let header, let rows):
            ScrollView(.horizontal) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        ForEach(Array(header.enumerated()), id: \.offset) { column, cell in
                            Text(Self.inline(cell))
                                .font(.caption.bold())
                                .frame(minWidth: 0, idealWidth: Self.columnWidth(column), maxWidth: Self.columnWidth(column), alignment: .leading)
                        }
                    }
                    Divider()
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow(alignment: .firstTextBaseline) {
                            ForEach(Array(header.indices), id: \.self) { column in
                                Text(Self.inline(column < row.count ? row[column] : ""))
                                    .font(.caption)
                                    .frame(minWidth: 0, idealWidth: Self.columnWidth(column), maxWidth: Self.columnWidth(column), alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title2.bold()
        case 2: return .title3.bold()
        default: return .headline
        }
    }

    /// Columns wrap at this width; the table scrolls sideways when it is wider than the screen.
    private static func columnWidth(_ column: Int) -> CGFloat {
        column == 0 ? 170 : 240
    }

    private static func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}
