import SwiftUI

struct MarkdownMessageView: View {
    let source: String

    private enum Block {
        case paragraph(String)
        case heading(Int, String)
        case quote(String)
        case list(String, String)
        case code(String)
        case divider
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
            inline(text).font(.system(size: 14))
        case .heading(let level, let text):
            inline(text)
                .font(.system(size: level == 1 ? 21 : level == 2 ? 18 : 15,
                              weight: .semibold))
                .padding(.top, 3)
        case .quote(let text):
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor.opacity(0.5))
                    .frame(width: 3)
                inline(text)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 3)
        case .list(let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(marker).frame(width: 22, alignment: .trailing)
                inline(text).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 14))
        case .code(let text):
            ScrollView(.horizontal) {
                Text(text)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(11)
            }
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9))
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
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                if inCode { result.append(.code(code.joined(separator: "\n"))); code.removeAll() }
                inCode.toggle()
                continue
            }
            if inCode { code.append(line); continue }
            if trimmed.isEmpty { flushParagraph(); continue }
            let hashes = trimmed.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).hasPrefix(" ") {
                flushParagraph()
                result.append(.heading(hashes, String(trimmed.dropFirst(hashes + 1))))
                continue
            }
            let compact = trimmed.filter { !$0.isWhitespace }
            if compact.count >= 3,
               ["-", "*", "_"].contains(String(compact.first ?? " ")),
               compact.allSatisfy({ $0 == compact.first }) {
                flushParagraph(); result.append(.divider); continue
            }
            if trimmed.hasPrefix("> ") {
                flushParagraph(); result.append(.quote(String(trimmed.dropFirst(2)))); continue
            }
            if let bullet = trimmed.first, ["-", "*", "+"].contains(String(bullet)),
               trimmed.dropFirst().hasPrefix(" ") {
                flushParagraph(); result.append(.list("•", String(trimmed.dropFirst(2)))); continue
            }
            let digits = trimmed.prefix(while: { $0.isNumber })
            let rest = trimmed.dropFirst(digits.count)
            if !digits.isEmpty, (rest.hasPrefix(". ") || rest.hasPrefix(") ")) {
                flushParagraph()
                result.append(.list(String(digits) + ".", String(rest.dropFirst(2))))
                continue
            }
            paragraph.append(line)
        }
        flushParagraph()
        if inCode { result.append(.code(code.joined(separator: "\n"))) }
        return result
    }
}
