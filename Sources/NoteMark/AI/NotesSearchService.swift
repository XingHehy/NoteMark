import AppKit
import Foundation

struct NotesSearchItem: Identifiable, Sendable {
    let id: String
    let title: String
    let text: String
    let folder: String
    let modifiedAt: Date?
    let orderIndex: Int
    let isPinned: Bool

    init(
        id: String,
        title: String,
        text: String,
        folder: String,
        modifiedAt: Date? = nil,
        orderIndex: Int = 0,
        isPinned: Bool = false
    ) {
        self.id = id
        self.title = title
        self.text = text
        self.folder = folder
        self.modifiedAt = modifiedAt
        self.orderIndex = orderIndex
        self.isPinned = isPinned
    }

    var previewSnippet: String {
        Self.makePreviewSnippet(title: title, content: text)
    }

    var bodyWithoutDuplicateTitle: String {
        Self.strippingDuplicateTitle(text, title: title)
    }

    static func strippingDuplicateTitle(_ content: String, title: String) -> String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return content }
        let lines = content.components(separatedBy: .newlines)
        guard let firstNonEmptyIndex = lines.firstIndex(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else {
            return content
        }
        let candidate = stripInlineMarkdown(
            stripBlockMarkdownPrefix(lines[firstNonEmptyIndex])
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        guard candidate == trimmedTitle else { return content }

        var remaining = Array(lines.dropFirst(firstNonEmptyIndex + 1))
        while let first = remaining.first,
              first.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            remaining.removeFirst()
        }
        return remaining.joined(separator: "\n")
    }

    static func makePreviewSnippet(title: String, content: String) -> String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = content
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .components(separatedBy: .newlines)
            .compactMap { rawLine -> String? in
                let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !isMarkdownTableSeparator(trimmed) else { return nil }
                let cleaned = cleanSnippetLine(trimmed)
                return cleaned.isEmpty ? nil : cleaned
            }
        let bodyLines = lines.first == trimmedTitle ? Array(lines.dropFirst()) : lines
        return bodyLines.joined(separator: " ")
    }

    private static func isMarkdownTableSeparator(_ line: String) -> Bool {
        guard line.contains("|"), line.contains("-") else { return false }
        let allowed = CharacterSet(charactersIn: "|-: \t")
        return line.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func cleanSnippetLine(_ line: String) -> String {
        var text = line
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        text = stripBlockMarkdownPrefix(text)
        text = stripInlineMarkdown(text)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripBlockMarkdownPrefix(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        if (1...6).contains(hashes), trimmed.dropFirst(hashes).hasPrefix(" ") {
            return String(trimmed.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces)
        }
        if trimmed.hasPrefix("> ") {
            return String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        if let first = trimmed.first, ["-", "*", "+"].contains(first),
           trimmed.dropFirst().hasPrefix(" ") {
            let afterBullet = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if afterBullet.hasPrefix("[ ] ") || afterBullet == "[ ]" {
                return "☐ " + String(afterBullet.dropFirst(min(4, afterBullet.count)))
            }
            if afterBullet.hasPrefix("[x] ") || afterBullet.hasPrefix("[X] ") ||
                afterBullet == "[x]" || afterBullet == "[X]" {
                return "☑ " + String(afterBullet.dropFirst(min(4, afterBullet.count)))
            }
            return afterBullet
        }
        return trimmed
    }

    private static func stripInlineMarkdown(_ line: String) -> String {
        line.replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "~~", with: "")
    }

    func precedesInDefaultOrder(_ other: NotesSearchItem) -> Bool {
        if isPinned != other.isPinned {
            return isPinned
        }
        switch (modifiedAt, other.modifiedAt) {
        case let (lhs?, rhs?):
            if lhs != rhs { return lhs > rhs }
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            break
        }
        return orderIndex < other.orderIndex
    }

    func matches(_ query: String) -> Bool {
        title.localizedStandardContains(query) ||
            folder.localizedStandardContains(query) ||
            text.localizedStandardContains(query)
    }
}

enum NotesSearchError: LocalizedError {
    case script(String)

    var errorDescription: String? {
        switch self {
        case .script(let message): message
        }
    }
}

enum NotesSearchService {
    static var useNotesDatabase: Bool {
        UserDefaults.standard.bool(forKey: "useNotesDatabase")
    }

    static func load() async throws -> [NotesSearchItem] {
        try await Task.detached(priority: .userInitiated) {
            if useNotesDatabase, let items = try? NotesDatabaseReader.loadAll() {
                return items
            }
            let source = """
            tell application id "com.apple.Notes"
                set results to {}
                repeat with theNote in every note
                    set noteID to id of theNote as text
                    set noteName to name of theNote as text
                    set noteBody to ""
                    set notePlain to ""
                    set folderName to ""
                    set modComponents to {}
                    try
                        set noteBody to body of theNote as text
                    end try
                    try
                        set notePlain to plaintext of theNote as text
                    end try
                    try
                        set folderName to name of container of theNote as text
                    end try
                    try
                        set modDate to modification date of theNote
                        set modComponents to {year of modDate, (month of modDate as integer), day of modDate, time of modDate}
                    end try
                    set end of results to {noteID, noteName, noteBody, notePlain, folderName, modComponents}
                end repeat
                return results
            end tell
            """
            let result = try execute(source)
            return parseNoteRows(result)
                .map(\.item)
                .sorted { $0.precedesInDefaultOrder($1) }
        }.value
    }

    static func loadNote(matchingTitle title: String, plainText: String) async throws -> NotesSearchItem? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return nil }
        let quotedTitle = trimmedTitle
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return try await Task.detached(priority: .userInitiated) {
            if useNotesDatabase,
               let item = try? NotesDatabaseReader.loadNote(matchingTitle: trimmedTitle, plainText: plainText) {
                return item
            }
            let source = """
            tell application id "com.apple.Notes"
                set results to {}
                repeat with theNote in (every note whose name is "\(quotedTitle)")
                    set noteID to id of theNote as text
                    set noteName to name of theNote as text
                    set noteBody to ""
                    set notePlain to ""
                    set folderName to ""
                    set modComponents to {}
                    try
                        set noteBody to body of theNote as text
                    end try
                    try
                        set notePlain to plaintext of theNote as text
                    end try
                    try
                        set folderName to name of container of theNote as text
                    end try
                    try
                        set modDate to modification date of theNote
                        set modComponents to {year of modDate, (month of modDate as integer), day of modDate, time of modDate}
                    end try
                    set end of results to {noteID, noteName, noteBody, notePlain, folderName, modComponents}
                end repeat
                return results
            end tell
            """
            let rows = parseNoteRows(try execute(source))
            guard !rows.isEmpty else { return nil }
            if rows.count == 1 { return rows[0].item }
            let target = normalizeComparableText(plainText)
            if !target.isEmpty,
               let exact = rows.first(where: { normalizeComparableText($0.plaintext) == target }) {
                return exact.item
            }
            return rows.map(\.item).sorted { $0.precedesInDefaultOrder($1) }.first
        }.value
    }

    private static func parseNoteRows(_ result: NSAppleEventDescriptor) -> [(item: NotesSearchItem, plaintext: String)] {
        guard result.numberOfItems > 0 else { return [] }
        return (1...result.numberOfItems).compactMap { index -> (NotesSearchItem, String)? in
            guard let row = result.atIndex(index),
                  row.numberOfItems >= 6,
                  let id = row.atIndex(1)?.stringValue,
                  let title = row.atIndex(2)?.stringValue,
                  let body = row.atIndex(3)?.stringValue,
                  let plaintext = row.atIndex(4)?.stringValue,
                  let folder = row.atIndex(5)?.stringValue else { return nil }
            let modifiedAt = parseModifiedDate(row.atIndex(6))
            let cleaned = cleanText(fromHTML: body, fallbackPlaintext: plaintext)
            let item = NotesSearchItem(
                id: id,
                title: title,
                text: cleaned,
                folder: folder,
                modifiedAt: modifiedAt,
                orderIndex: index
            )
            return (item, plaintext)
        }
    }

    private static func normalizeComparableText(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{FFFC}", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func cleanText(fromHTML html: String, fallbackPlaintext: String) -> String {
        var text = html
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = replacingRegex(#"<(style|script)\b[^>]*>[\s\S]*?</\1>"#, in: text, with: "")
            let (withPlaceholders, tables) = extractTablesAsPlaceholders(in: text)
            text = withPlaceholders
            text = replacingRegex(#"</?(?:span|font)\b[^>]*>"#, in: text, with: "")
            text = mergeAdjacentInlineTags(in: text)
            text = replaceInlineTags(in: text, tags: "s|del|strike", marker: "~~")
            text = replaceInlineTags(in: text, tags: "i|em", marker: "*")
            text = replaceInlineTags(in: text, tags: "b|strong", marker: "**")
            text = replaceHeadings(in: text)
            text = replaceOrderedLists(in: text)
            text = replaceListItems(in: text)
            text = replaceBlockquotes(in: text)
            text = replacingRegex(#"<br\s*/?>"#, in: text, with: "\n")
            text = replacingRegex(#"<hr\b[^>]*>"#, in: text, with: "\n\n---\n\n")
            text = replacingRegex(
                #"</(?:div|p|ul|ol|pre)\b[^>]*>"#,
                in: text,
                with: "\n"
            )
            text = replacingRegex(#"<[^>]+>"#, in: text, with: "")
            text = decodeHTMLEntities(in: text)
            for (index, tableMarkdown) in tables.enumerated() {
                text = text.replacingOccurrences(
                    of: "@@NOTEMARK_TABLE_\(index)@@",
                    with: "\n\n\(tableMarkdown)\n\n"
                )
            }
            text = normalizeCleanedText(text)
            if !text.isEmpty { return text }
        }
        return normalizeCleanedText(fallbackPlaintext)
    }

    private static func parseModifiedDate(_ descriptor: NSAppleEventDescriptor?) -> Date? {
        guard let descriptor, descriptor.numberOfItems >= 4,
              let year = descriptor.atIndex(1)?.int32Value,
              let month = descriptor.atIndex(2)?.int32Value,
              let day = descriptor.atIndex(3)?.int32Value,
              let secondsOfDay = descriptor.atIndex(4)?.int32Value else {
            return nil
        }
        let secs = Int(secondsOfDay)
        let components = DateComponents(
            year: Int(year),
            month: Int(month),
            day: Int(day),
            hour: secs / 3600,
            minute: (secs % 3600) / 60,
            second: secs % 60
        )
        return Calendar.current.date(from: components)
    }

    static func extractMarkdownTables(fromHTML html: String) -> [String] {
        let cleanedHTML = replacingRegex(#"<(style|script)\b[^>]*>[\s\S]*?</\1>"#, in: html, with: "")
        guard let regex = try? NSRegularExpression(
            pattern: #"<table\b[^>]*>[\s\S]*?</table>"#,
            options: [.caseInsensitive]
        ) else { return [] }
        let nsHTML = cleanedHTML as NSString
        return regex.matches(in: cleanedHTML, range: NSRange(location: 0, length: nsHTML.length))
            .map { extractMarkdownTable(from: nsHTML.substring(with: $0.range)) }
            .filter { !$0.isEmpty }
    }

    private static func extractTablesAsPlaceholders(in html: String) -> (String, [String]) {
        guard let regex = try? NSRegularExpression(
            pattern: #"<table\b[^>]*>[\s\S]*?</table>"#,
            options: [.caseInsensitive]
        ) else { return (html, []) }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !matches.isEmpty else { return (html, []) }

        var tableMarkdowns = Array(repeating: "", count: matches.count)
        let result = NSMutableString(string: html)
        for (offset, match) in matches.enumerated().reversed() {
            let tableHTML = nsHTML.substring(with: match.range)
            let markdown = extractMarkdownTable(from: tableHTML)
            tableMarkdowns[offset] = markdown
            let replacement = markdown.isEmpty ? "\n" : "\n@@NOTEMARK_TABLE_\(offset)@@\n"
            result.replaceCharacters(in: match.range, with: replacement)
        }
        return (result as String, tableMarkdowns)
    }

    private static func extractMarkdownTable(from tableHTML: String) -> String {
        guard let rowRegex = try? NSRegularExpression(
            pattern: #"<tr\b[^>]*>([\s\S]*?)</tr>"#,
            options: [.caseInsensitive]
        ),
        let cellRegex = try? NSRegularExpression(
            pattern: #"<t[dh]\b[^>]*>([\s\S]*?)</t[dh]>"#,
            options: [.caseInsensitive]
        ) else {
            return ""
        }
        let nsTable = tableHTML as NSString
        let rowMatches = rowRegex.matches(
            in: tableHTML,
            range: NSRange(location: 0, length: nsTable.length)
        )
        var parsedRows: [[String]] = []
        for rowMatch in rowMatches {
            let rowContent = nsTable.substring(with: rowMatch.range(at: 1))
            let nsRow = rowContent as NSString
            let cellMatches = cellRegex.matches(
                in: rowContent,
                range: NSRange(location: 0, length: nsRow.length)
            )
            let cells = cellMatches.map { cellMatch -> String in
                cleanTableCell(nsRow.substring(with: cellMatch.range(at: 1)))
                    .replacingOccurrences(of: "|", with: "｜")
            }
            if cells.contains(where: { !$0.isEmpty }) {
                parsedRows.append(cells)
            }
        }
        guard !parsedRows.isEmpty else { return "" }
        let colCount = parsedRows.map(\.count).max() ?? 0
        guard colCount > 0 else { return "" }

        func formatRow(_ cells: [String]) -> String {
            let padded = cells.count >= colCount
                ? Array(cells.prefix(colCount))
                : cells + Array(repeating: "", count: colCount - cells.count)
            return "| " + padded.joined(separator: " | ") + " |"
        }

        var lines: [String] = [formatRow(parsedRows[0])]
        lines.append("| " + Array(repeating: "---", count: colCount).joined(separator: " | ") + " |")
        for row in parsedRows.dropFirst() {
            lines.append(formatRow(row))
        }
        return lines.joined(separator: "\n")
    }

    private static func replaceInlineTags(in html: String, tags: String, marker: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "<(?:\(tags))\\b[^>]*>([\\s\\S]*?)</(?:\(tags))>",
            options: [.caseInsensitive]
        ) else { return html }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !matches.isEmpty else { return html }

        let result = NSMutableString(string: html)
        for match in matches.reversed() {
            let inner = nsHTML.substring(with: match.range(at: 1))
            if let wrapped = wrapInlineContent(inner, marker: marker) {
                result.replaceCharacters(in: match.range, with: wrapped)
            }
        }
        return result as String
    }

    private static func mergeAdjacentInlineTags(in html: String) -> String {
        var text = html
        var previous: String
        repeat {
            previous = text
            for group in ["b|strong", "i|em", "s|del|strike"] {
                let pattern = "</(?:\(group))>([ \\t]*)<(?:\(group))\\b[^>]*>"
                text = replacingRegex(pattern, in: text, with: "$1")
            }
        } while text != previous
        return text
    }

    private static func wrapInlineContent(_ inner: String, marker: String) -> String? {
        let stripped = replacingRegex(#"<[^>]+>"#, in: inner, with: "")
        guard !stripped.contains("\n"), !stripped.contains("\r") else { return nil }
        let leading = String(stripped.prefix(while: { $0 == " " || $0 == "\t" }))
        let afterLeading = stripped.dropFirst(leading.count)
        let trailing = String(afterLeading.reversed().prefix(while: { $0 == " " || $0 == "\t" }).reversed())
        let core = String(afterLeading.dropLast(trailing.count))
        guard !core.isEmpty else { return nil }
        if core.count > marker.count * 2, core.hasPrefix(marker), core.hasSuffix(marker) {
            return "\(leading)\(core)\(trailing)"
        }
        return "\(leading)\(marker)\(core)\(marker)\(trailing)"
    }

    private static func replaceHeadings(in html: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"<h([1-6])\b[^>]*>([\s\S]*?)</h\1>"#,
            options: [.caseInsensitive]
        ) else { return html }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !matches.isEmpty else { return html }

        let result = NSMutableString(string: html)
        for match in matches.reversed() {
            let level = Int(nsHTML.substring(with: match.range(at: 1))) ?? 1
            let innerHTML = nsHTML.substring(with: match.range(at: 2))
            let cleaned = replacingRegex(#"<[^>]+>"#, in: innerHTML, with: "")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let replacement = cleaned.isEmpty
                ? "\n"
                : "\n\(String(repeating: "#", count: level)) \(cleaned)\n"
            result.replaceCharacters(in: match.range, with: replacement)
        }
        return result as String
    }

    private static func replaceOrderedLists(in html: String) -> String {
        guard let olRegex = try? NSRegularExpression(
            pattern: #"<ol\b[^>]*>([\s\S]*?)</ol>"#,
            options: [.caseInsensitive]
        ),
        let liRegex = try? NSRegularExpression(
            pattern: #"<li\b[^>]*>([\s\S]*?)</li>"#,
            options: [.caseInsensitive]
        ) else { return html }
        let nsHTML = html as NSString
        let olMatches = olRegex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !olMatches.isEmpty else { return html }

        let result = NSMutableString(string: html)
        for olMatch in olMatches.reversed() {
            let olBody = nsHTML.substring(with: olMatch.range(at: 1))
            let nsBody = olBody as NSString
            let liMatches = liRegex.matches(in: olBody, range: NSRange(location: 0, length: nsBody.length))
            var lines: [String] = []
            for (idx, liMatch) in liMatches.enumerated() {
                let item = cleanBlockInlineHTML(nsBody.substring(with: liMatch.range(at: 1)))
                if !item.isEmpty {
                    lines.append("\(idx + 1). \(item)")
                }
            }
            let replacement = lines.isEmpty ? "\n" : "\n\(lines.joined(separator: "\n"))\n"
            result.replaceCharacters(in: olMatch.range, with: replacement)
        }
        return result as String
    }

    private static func replaceListItems(in html: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"<li\b[^>]*>([\s\S]*?)</li>"#,
            options: [.caseInsensitive]
        ) else { return html }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !matches.isEmpty else { return html }

        let result = NSMutableString(string: html)
        for match in matches.reversed() {
            let item = cleanBlockInlineHTML(nsHTML.substring(with: match.range(at: 1)))
            let replacement = item.isEmpty ? "\n" : "\n- \(item)\n"
            result.replaceCharacters(in: match.range, with: replacement)
        }
        return result as String
    }

    private static func replaceBlockquotes(in html: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"<blockquote\b[^>]*>([\s\S]*?)</blockquote>"#,
            options: [.caseInsensitive]
        ) else { return html }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        guard !matches.isEmpty else { return html }

        let result = NSMutableString(string: html)
        for match in matches.reversed() {
            var inner = nsHTML.substring(with: match.range(at: 1))
            inner = replacingRegex(#"<br\s*/?>"#, in: inner, with: "\n")
            inner = replacingRegex(#"</(?:div|p)\b[^>]*>"#, in: inner, with: "\n")
            inner = replacingRegex(#"<[^>]+>"#, in: inner, with: "")
            let quotedLines = inner.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { "> \($0)" }
            let replacement = quotedLines.isEmpty ? "\n" : "\n\(quotedLines.joined(separator: "\n"))\n"
            result.replaceCharacters(in: match.range, with: replacement)
        }
        return result as String
    }

    private static func cleanBlockInlineHTML(_ html: String) -> String {
        var text = replacingRegex(#"<br\s*/?>"#, in: html, with: " ")
        text = replacingRegex(#"<[^>]+>"#, in: text, with: "")
        text = replacingRegex(#"\s+"#, in: text, with: " ")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanTableCell(_ cellHTML: String) -> String {
        var cell = cellHTML
        cell = replacingRegex(#"<br\s*/?>"#, in: cell, with: " ")
        cell = replacingRegex(#"</(?:div|p|li|h[1-6])\b[^>]*>"#, in: cell, with: " ")
        cell = replacingRegex(#"<[^>]+>"#, in: cell, with: "")
        cell = decodeHTMLEntities(in: cell)
        cell = cell
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
        cell = replacingRegex(#"\s+"#, in: cell, with: " ")
        return cell.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replacingRegex(
        _ pattern: String,
        in input: String,
        with replacement: String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return input
        }
        let range = NSRange(location: 0, length: (input as NSString).length)
        return regex.stringByReplacingMatches(in: input, range: range, withTemplate: replacement)
    }

    private static func decodeHTMLEntities(in input: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"&(?:#[xX][0-9a-fA-F]+|#\d+|[a-zA-Z]+);"#,
            options: []
        ) else { return input }
        let nsInput = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: nsInput.length))
        guard !matches.isEmpty else { return input }

        let result = NSMutableString(string: input)
        for match in matches.reversed() {
            let entity = nsInput.substring(with: match.range)
            if let decoded = decodeSingleEntity(entity) {
                result.replaceCharacters(in: match.range, with: decoded)
            }
        }
        return result as String
    }

    private static func decodeSingleEntity(_ entity: String) -> String? {
        switch entity.lowercased() {
        case "&nbsp;": return " "
        case "&amp;": return "&"
        case "&lt;": return "<"
        case "&gt;": return ">"
        case "&quot;": return "\""
        case "&apos;", "&#39;": return "'"
        case "&ndash;": return "–"
        case "&mdash;": return "—"
        case "&hellip;": return "…"
        default:
            break
        }
        if entity.hasPrefix("&#x") || entity.hasPrefix("&#X") {
            let hex = entity.dropFirst(3).dropLast()
            if let code = UInt32(hex, radix: 16), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
        } else if entity.hasPrefix("&#") {
            let dec = entity.dropFirst(2).dropLast()
            if let code = UInt32(dec, radix: 10), let scalar = UnicodeScalar(code) {
                return String(scalar)
            }
        }
        return nil
    }

    private static func normalizeCleanedText(_ input: String) -> String {
        var text = input
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = text.components(separatedBy: "\n").map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
        }
        text = lines.joined(separator: "\n")
        text = replacingRegex(#"\n{3,}"#, in: text, with: "\n\n")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func open(_ id: String) async throws {
        let quotedID = id.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let missingMessage = L10n.tr("notes.error.missing")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application id "com.apple.Notes"
            set matches to every note whose id is "\(quotedID)"
            if (count of matches) is 0 then error "\(missingMessage)"
            show item 1 of matches
            activate
        end tell
        """
        try await Task.detached(priority: .userInitiated) {
            _ = try execute(source)
        }.value
    }

    private static func execute(_ source: String) throws -> NSAppleEventDescriptor {
        guard let script = NSAppleScript(source: source) else {
            throw NotesSearchError.script(L10n.tr("notes.error.prepare"))
        }
        var details: NSDictionary?
        let result = script.executeAndReturnError(&details)
        if details != nil {
            let message = details?[NSAppleScript.errorMessage] as? String
                ?? L10n.tr("notes.error.access")
            throw NotesSearchError.script(message)
        }
        return result
    }
}
