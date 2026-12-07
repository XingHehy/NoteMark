import SwiftUI

struct MarkdownMessageView: View {
    let source: String
    var baseFontSize: CGFloat = 14
    @Environment(\.colorScheme) private var colorScheme

    private enum Block {
        case paragraph(String)
        case heading(Int, String)
        case quote(String)
        case list(String, String, indent: Int)
        case task(checked: Bool, String, indent: Int)
        case code(String)
        case table(headers: [String], rows: [[String]])
        case divider
    }

    var body: some View {
        VStack(alignment: .leading, spacing: baseFontSize <= 12.5 ? 7 : 10) {
            ForEach(Array(Self.blocks(in: source).enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: Block) -> some View {
        switch block {
        case .paragraph(let text):
            inline(text).font(.system(size: baseFontSize))
        case .heading(let level, let text):
            inline(text)
                .font(.system(size: level == 1 ? baseFontSize + 5 : level == 2 ? baseFontSize + 2.5 : baseFontSize + 1,
                              weight: .semibold))
                .padding(.top, 3)
        case .quote(let text):
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor.opacity(0.5))
                    .frame(width: 3)
                inline(text)
                    .font(.system(size: baseFontSize))
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 3)
        case .list(let marker, let text, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(marker).frame(width: 22, alignment: .trailing)
                inline(text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: baseFontSize))
            .padding(.leading, CGFloat(indent) * 18)
        case .task(let checked, let text, let indent):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: max(12, baseFontSize - 0.5)))
                    .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                    .frame(width: 22, alignment: .trailing)
                inline(text)
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: baseFontSize))
            .padding(.leading, CGFloat(indent) * 18)
        case .code(let text):
            ScrollView(.horizontal) {
                Text(text)
                    .font(.system(size: max(11, baseFontSize - 2), design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
            }
            .background(Color.primary.opacity(colorScheme == .dark ? 0.08 : 0.05),
                        in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.07)))
        case .table(let headers, let rows):
            let cellFontSize = max(11, baseFontSize - 1)
            ScrollView(.horizontal) {
                Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(headers.indices, id: \.self) { col in
                            inline(headers[col])
                                .font(.system(size: cellFontSize, weight: .semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .background(Color.primary.opacity(colorScheme == .dark ? 0.10 : 0.06))
                    ForEach(rows.indices, id: \.self) { rowIndex in
                        Divider()
                        GridRow {
                            ForEach(rows[rowIndex].indices, id: \.self) { col in
                                inline(rows[rowIndex][col])
                                    .font(.system(size: cellFontSize))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.02),
                        in: RoundedRectangle(cornerRadius: 8))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.12 : 0.08)))
        case .divider:
            Divider().padding(.vertical, 4)
        }
    }

    private func inline(_ text: String) -> Text {
        guard let rendered = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) else { return Text(text) }
        return Text(rendered)
    }

    private static func blocks(in source: String) -> [Block] {
        let lines = source.components(separatedBy: .newlines)
        var result: [Block] = []
        var paragraph: [String] = []
        var code: [String] = []
        var inCode = false

        func flushParagraph() {
            if !paragraph.isEmpty {
                result.append(.paragraph(paragraph.joined(separator: "\n")))
                paragraph.removeAll()
            }
        }
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                if inCode { result.append(.code(code.joined(separator: "\n"))); code.removeAll() }
                inCode.toggle()
                index += 1
                continue
            }
            if inCode {
                code.append(line)
                index += 1
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }
            if trimmed.contains("|"), index + 1 < lines.count, isTableSeparator(lines[index + 1]) {
                flushParagraph()
                let headers = parseTableRow(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let rowTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") ||
                        rowTrimmed.hasPrefix("```") || rowTrimmed.hasPrefix("~~~") {
                        break
                    }
                    rows.append(parseTableRow(lines[index]))
                    index += 1
                }
                let colCount = max(headers.count, rows.map(\.count).max() ?? 0)
                if colCount > 0 {
                    let paddedHeaders = padRow(headers, to: colCount)
                    let paddedRows = rows.map { padRow($0, to: colCount) }
                    result.append(.table(headers: paddedHeaders, rows: paddedRows))
                }
                continue
            }
            let hashes = trimmed.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).hasPrefix(" ") {
                flushParagraph()
                result.append(.heading(hashes, String(trimmed.dropFirst(hashes + 1))))
                index += 1
                continue
            }
            let compact = trimmed.filter { !$0.isWhitespace }
            if compact.count >= 3,
               ["-", "*", "_"].contains(String(compact.first ?? " ")),
               compact.allSatisfy({ $0 == compact.first }) {
                flushParagraph()
                result.append(.divider)
                index += 1
                continue
            }
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                result.append(.quote(String(trimmed.dropFirst(2))))
                index += 1
                continue
            }
            let leadingSpaces = line.prefix(while: { $0 == " " || $0 == "\t" })
                .reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
            let indentLevel = min(leadingSpaces / 2, 6)
            if let bullet = trimmed.first, ["-", "*", "+"].contains(String(bullet)),
               trimmed.dropFirst().hasPrefix(" ") {
                flushParagraph()
                let rest = String(trimmed.dropFirst(2))
                if rest.hasPrefix("[ ] ") || rest == "[ ]" {
                    let text = rest.count > 4 ? String(rest.dropFirst(4)) : ""
                    result.append(.task(checked: false, text, indent: indentLevel))
                } else if rest.hasPrefix("[x] ") || rest.hasPrefix("[X] ") ||
                    rest == "[x]" || rest == "[X]" {
                    let text = rest.count > 4 ? String(rest.dropFirst(4)) : ""
                    result.append(.task(checked: true, text, indent: indentLevel))
                } else {
                    result.append(.list("•", rest, indent: indentLevel))
                }
                index += 1
                continue
            }
            let digits = trimmed.prefix(while: { $0.isNumber })
            let rest = trimmed.dropFirst(digits.count)
            if !digits.isEmpty, (rest.hasPrefix(". ") || rest.hasPrefix(") ")) {
                flushParagraph()
                result.append(.list(String(digits) + ".", String(rest.dropFirst(2)), indent: indentLevel))
                index += 1
                continue
            }
            paragraph.append(line)
            index += 1
        }
        flushParagraph()
        if inCode { result.append(.code(code.joined(separator: "\n"))) }
        return result
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        guard line.contains("|"), line.contains("-") else { return false }
        let cells = parseTableRow(line)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let stripped = cell.trimmingCharacters(in: CharacterSet(charactersIn: " \t:"))
            return !stripped.isEmpty && stripped.allSatisfy { $0 == "-" }
        }
    }

    private static func parseTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func padRow(_ row: [String], to count: Int) -> [String] {
        if row.count >= count { return Array(row.prefix(count)) }
        return row + Array(repeating: "", count: count - row.count)
    }
}
