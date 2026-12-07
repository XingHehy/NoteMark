import Darwin
import Foundation
import SQLite3
import zlib

enum NotesDatabaseError: LocalizedError {
    case accessDenied
    case openFailed(String)
    case queryFailed(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied: L10n.tr("access.notesDb.permissionRequired")
        case .openFailed(let message), .queryFailed(let message): message
        }
    }
}

enum NotesDatabaseReader {
    static var databaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Group Containers/group.com.apple.notes/NoteStore.sqlite")
    }

    static func canAccessDatabase() -> Bool {
        let path = databaseURL.path
        guard FileManager.default.isReadableFile(atPath: path) else { return false }
        let fd = Darwin.open(path, O_RDONLY)
        guard fd >= 0 else { return false }
        Darwin.close(fd)
        return true
    }

    static func loadAll() throws -> [NotesSearchItem] {
        guard canAccessDatabase() else { throw NotesDatabaseError.accessDenied }
        let rawNotes = try withDatabase { db in
            try queryActiveNotes(db: db)
        }
        return rawNotes.enumerated().map { index, row in
            buildSearchItem(from: row, orderIndex: index + 1)
        }.sorted { $0.precedesInDefaultOrder($1) }
    }

    static func loadNote(matchingTitle title: String, plainText: String) throws -> NotesSearchItem? {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty, canAccessDatabase() else { return nil }
        let rawNotes = try withDatabase { db in
            try queryActiveNotes(db: db, matchingTitle: trimmedTitle)
        }
        guard !rawNotes.isEmpty else { return nil }
        let items = rawNotes.enumerated().map { index, row in
            buildSearchItem(from: row, orderIndex: index + 1)
        }
        if items.count == 1 { return items[0] }
        let target = normalizeComparable(plainText)
        if !target.isEmpty,
           let exact = items.first(where: { normalizeComparable($0.text) == target }) {
            return exact
        }
        return items.sorted { $0.precedesInDefaultOrder($1) }.first
    }

    // MARK: - SQLite Reading

    private struct RawNoteRow {
        let id: String
        let title: String
        let snippet: String
        let folder: String
        let modifiedAt: Date?
        let isPinned: Bool
        let isLocked: Bool
        let data: Data?
    }

    private struct FolderInfo {
        let name: String
        let isTrash: Bool
    }

    private static func withDatabase<T>(_ work: (OpaquePointer) throws -> T) throws -> T {
        do {
            return try openReadOnly(at: databaseURL.path, work: work)
        } catch {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("notemark-notesdb-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let copiedDB = tempDir.appendingPathComponent("NoteStore.sqlite")
            try FileManager.default.copyItem(at: databaseURL, to: copiedDB)
            for suffix in ["-wal", "-shm"] {
                let sidecar = URL(fileURLWithPath: databaseURL.path + suffix)
                if FileManager.default.fileExists(atPath: sidecar.path) {
                    try? FileManager.default.copyItem(
                        at: sidecar,
                        to: URL(fileURLWithPath: copiedDB.path + suffix)
                    )
                }
            }
            return try openReadOnly(at: copiedDB.path, work: work)
        }
    }

    private static func openReadOnly<T>(at path: String, work: (OpaquePointer) throws -> T) throws -> T {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let status = sqlite3_open_v2(path, &db, flags, nil)
        guard status == SQLITE_OK, let db else {
            let message = db.flatMap { sqlite3_errmsg($0) }.map { String(cString: $0) }
                ?? "sqlite open failed (\(status))"
            if let db { sqlite3_close(db) }
            throw NotesDatabaseError.openFailed(message)
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 500)
        return try work(db)
    }

    private static func queryActiveNotes(db: OpaquePointer, matchingTitle: String? = nil) throws -> [RawNoteRow] {
        let storeUUID = try readMetadataUUID(db: db)
        let entities = try readEntityIDs(db: db)
        guard let noteEnt = entities["ICNote"] else { return [] }
        let folderEnt = entities["ICFolder"]
        let columns = try readTableColumns(db: db, table: "ZICCLOUDSYNCINGOBJECT")
        let folders = try folderEnt.map { try readFolders(db: db, folderEnt: $0, columns: columns) } ?? [:]

        let modDateColumn = columns.contains("ZMODIFICATIONDATE1")
            ? "n.ZMODIFICATIONDATE1"
            : (columns.contains("ZMODIFICATIONDATE") ? "n.ZMODIFICATIONDATE" : "NULL")
        let pinnedColumn = columns.contains("ZISPINNED") ? "COALESCE(n.ZISPINNED, 0)" : "0"
        let lockedColumn = columns.contains("ZISPASSWORDPROTECTED")
            ? "COALESCE(n.ZISPASSWORDPROTECTED, 0)" : "0"
        let deletedFilter = columns.contains("ZMARKEDFORDELETION")
            ? "AND COALESCE(n.ZMARKEDFORDELETION, 0) = 0" : ""
        let titleFilter = matchingTitle != nil ? "AND n.ZTITLE1 = ?" : ""

        let sql = """
        SELECT n.Z_PK,
               COALESCE(n.ZTITLE1, ''),
               COALESCE(n.ZSNIPPET, ''),
               n.ZFOLDER,
               \(modDateColumn),
               \(pinnedColumn),
               \(lockedColumn),
               d.ZDATA
        FROM ZICCLOUDSYNCINGOBJECT n
        LEFT JOIN ZICNOTEDATA d ON n.ZNOTEDATA = d.Z_PK
        WHERE n.Z_ENT = ? \(deletedFilter) \(titleFilter)
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw NotesDatabaseError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_int64(stmt, 1, noteEnt)
        if let matchingTitle {
            sqlite3_bind_text(stmt, 2, matchingTitle, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }

        var rows: [RawNoteRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pk = sqlite3_column_int64(stmt, 0)
            let title = columnString(stmt, index: 1)
            let snippet = columnString(stmt, index: 2)
            let folderInfo: FolderInfo? = sqlite3_column_type(stmt, 3) == SQLITE_NULL
                ? nil
                : folders[sqlite3_column_int64(stmt, 3)]
            if folderInfo?.isTrash == true { continue }

            let modifiedAt: Date? = sqlite3_column_type(stmt, 4) == SQLITE_NULL
                ? nil
                : Date(timeIntervalSinceReferenceDate: sqlite3_column_double(stmt, 4))
            let isPinned = sqlite3_column_int(stmt, 5) != 0
            let isLocked = sqlite3_column_int(stmt, 6) != 0
            let data = columnBlob(stmt, index: 7)
            let noteID = storeUUID.map { "x-coredata://\($0)/ICNote/p\(pk)" } ?? "notedb://p\(pk)"
            rows.append(RawNoteRow(
                id: noteID,
                title: title,
                snippet: snippet,
                folder: folderInfo?.name ?? "",
                modifiedAt: modifiedAt,
                isPinned: isPinned,
                isLocked: isLocked,
                data: data
            ))
        }
        return rows
    }

    private static func readMetadataUUID(db: OpaquePointer) throws -> String? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT Z_UUID FROM Z_METADATA LIMIT 1", -1, &stmt, nil) == SQLITE_OK,
              let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        let uuid = columnString(stmt, index: 0)
        return uuid.isEmpty ? nil : uuid
    }

    private static func readEntityIDs(db: OpaquePointer) throws -> [String: Int64] {
        let sql = "SELECT Z_NAME, Z_ENT FROM Z_PRIMARYKEY WHERE Z_NAME IN ('ICNote', 'ICFolder')"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw NotesDatabaseError.queryFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        var map: [String: Int64] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            map[columnString(stmt, index: 0)] = sqlite3_column_int64(stmt, 1)
        }
        return map
    }

    private static func readTableColumns(db: OpaquePointer, table: String) throws -> Set<String> {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK,
              let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var cols: Set<String> = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            cols.insert(columnString(stmt, index: 1))
        }
        return cols
    }

    private static func readFolders(
        db: OpaquePointer,
        folderEnt: Int64,
        columns: Set<String>
    ) throws -> [Int64: FolderInfo] {
        let typeCol = columns.contains("ZFOLDERTYPE") ? "COALESCE(ZFOLDERTYPE, 0)" : "0"
        let sql = "SELECT Z_PK, COALESCE(ZTITLE2, ''), \(typeCol) FROM ZICCLOUDSYNCINGOBJECT WHERE Z_ENT = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [:] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, folderEnt)
        var folders: [Int64: FolderInfo] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pk = sqlite3_column_int64(stmt, 0)
            let name = columnString(stmt, index: 1)
            let isTrash = sqlite3_column_int(stmt, 2) == 1
            folders[pk] = FolderInfo(name: name, isTrash: isTrash)
        }
        return folders
    }

    private static func columnString(_ stmt: OpaquePointer, index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }

    private static func columnBlob(_ stmt: OpaquePointer, index: Int32) -> Data? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let bytes = sqlite3_column_blob(stmt, index) else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, index))
        guard count > 0 else { return nil }
        return Data(bytes: bytes, count: count)
    }

    private static func buildSearchItem(from row: RawNoteRow, orderIndex: Int) -> NotesSearchItem {
        var text = row.snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        if !row.isLocked, let data = row.data, let rendered = renderMarkdown(fromNoteData: data) {
            if rendered.tableCount > 0, row.id.hasPrefix("x-coredata://"),
               let html = fetchBodyHTMLViaAppleScript(noteID: row.id) {
                let tables = NotesSearchService.extractMarkdownTables(fromHTML: html)
                if !tables.isEmpty,
                   let withTables = renderMarkdown(fromNoteData: data, tableMarkdowns: tables) {
                    text = withTables.markdown
                } else {
                    text = rendered.markdown
                }
            } else {
                text = rendered.markdown
            }
        }
        return NotesSearchItem(
            id: row.id,
            title: row.title,
            text: text,
            folder: row.folder,
            modifiedAt: row.modifiedAt,
            orderIndex: orderIndex,
            isPinned: row.isPinned
        )
    }

    private static func fetchBodyHTMLViaAppleScript(noteID: String) -> String? {
        let quotedID = noteID
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application id "com.apple.Notes"
            set matches to every note whose id is "\(quotedID)"
            if (count of matches) is 0 then return ""
            return body of item 1 of matches as text
        end tell
        """
        guard let script = NSAppleScript(source: source) else { return nil }
        var details: NSDictionary?
        let result = script.executeAndReturnError(&details)
        guard details == nil else { return nil }
        let body = result.stringValue ?? ""
        return body.isEmpty ? nil : body
    }

    private static func normalizeComparable(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{FFFC}", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Gzip + Protobuf Decoder

    static func gunzip(_ data: Data) -> Data? {
        guard !data.isEmpty else { return Data() }
        var stream = z_stream()
        let initStatus = inflateInit2_(
            &stream,
            16 + MAX_WBITS,
            ZLIB_VERSION,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard initStatus == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var output = Data()
        let chunkSize = 65_536
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        var status: Int32 = Z_OK

        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return }
            stream.next_in = UnsafeMutablePointer(mutating: base)
            stream.avail_in = uInt(data.count)

            repeat {
                let wrote: Int = chunk.withUnsafeMutableBufferPointer { outBuf in
                    stream.next_out = outBuf.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    status = inflate(&stream, Z_NO_FLUSH)
                    return chunkSize - Int(stream.avail_out)
                }
                if wrote > 0 {
                    output.append(contentsOf: chunk[0..<wrote])
                }
            } while status == Z_OK
        }
        return status == Z_STREAM_END ? output : nil
    }

    struct NoteChecklist: Sendable {
        var done: Bool = false
    }

    struct NoteParagraphStyle: Sendable {
        var styleType: Int = -1
        var indentAmount: Int = 0
        var checklist: NoteChecklist?
        var blockQuote: Int = 0
    }

    struct NoteAttachmentInfo: Sendable {
        var identifier: String?
        var typeUti: String?
    }

    struct AttributeRun: Sendable {
        var length: Int = 0
        var paragraphStyle: NoteParagraphStyle?
        var fontWeight: Int = 0
        var strikethrough: Int = 0
        var link: String?
        var attachmentInfo: NoteAttachmentInfo?
    }

    struct ParsedNote: Sendable {
        var text: String = ""
        var runs: [AttributeRun] = []
    }

    static func renderMarkdown(
        fromNoteData data: Data,
        tableMarkdowns: [String] = []
    ) -> (markdown: String, tableCount: Int)? {
        let payload: Data
        if data.count >= 2 && data[data.startIndex] == 0x1f && data[data.index(after: data.startIndex)] == 0x8b {
            guard let decompressed = gunzip(data) else { return nil }
            payload = decompressed
        } else {
            payload = data
        }
        guard let parsed = parseNoteProto(payload) else { return nil }
        return formatMarkdown(from: parsed, tableMarkdowns: tableMarkdowns)
    }

    private struct InlinePiece {
        let text: String
        let bold: Bool
        let italic: Bool
        let strikethrough: Bool
        let link: String?
        let isTablePlaceholder: Bool
        let paragraphStyle: NoteParagraphStyle?
    }

    private static func formatMarkdown(
        from note: ParsedNote,
        tableMarkdowns: [String]
    ) -> (markdown: String, tableCount: Int) {
        let nsText = note.text as NSString
        var cursor = 0
        var pieces: [InlinePiece] = []
        var tableCount = 0

        for run in note.runs where run.length > 0 {
            guard cursor < nsText.length else { break }
            let clampedLength = min(run.length, nsText.length - cursor)
            let chunk = nsText.substring(with: NSRange(location: cursor, length: clampedLength))
            cursor += clampedLength

            let isTable = run.attachmentInfo?.typeUti == "com.apple.notes.table"
            if isTable {
                tableCount += 1
            }
            let bold = run.fontWeight == 1 || run.fontWeight == 3
            let italic = run.fontWeight == 2 || run.fontWeight == 3
            let strike = run.strikethrough != 0

            // Split chunk on newlines so paragraph breaks preserve per-line style metadata.
            var start = chunk.startIndex
            while start <= chunk.endIndex {
                if let nl = chunk[start...].firstIndex(of: "\n") {
                    let sub = String(chunk[start..<nl])
                    pieces.append(InlinePiece(
                        text: sub,
                        bold: bold,
                        italic: italic,
                        strikethrough: strike,
                        link: run.link,
                        isTablePlaceholder: isTable && sub.contains("\u{FFFC}"),
                        paragraphStyle: run.paragraphStyle
                    ))
                    pieces.append(InlinePiece(
                        text: "\n",
                        bold: false,
                        italic: false,
                        strikethrough: false,
                        link: nil,
                        isTablePlaceholder: false,
                        paragraphStyle: run.paragraphStyle
                    ))
                    start = chunk.index(after: nl)
                } else {
                    let sub = String(chunk[start...])
                    if !sub.isEmpty {
                        pieces.append(InlinePiece(
                            text: sub,
                            bold: bold,
                            italic: italic,
                            strikethrough: strike,
                            link: run.link,
                            isTablePlaceholder: isTable && sub.contains("\u{FFFC}"),
                            paragraphStyle: run.paragraphStyle
                        ))
                    }
                    break
                }
            }
        }
        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            for line in tail.components(separatedBy: "\n") {
                if !line.isEmpty {
                    pieces.append(InlinePiece(
                        text: line, bold: false, italic: false, strikethrough: false,
                        link: nil, isTablePlaceholder: false, paragraphStyle: nil
                    ))
                }
                pieces.append(InlinePiece(
                    text: "\n", bold: false, italic: false, strikethrough: false,
                    link: nil, isTablePlaceholder: false, paragraphStyle: nil
                ))
            }
        }

        // Group into paragraphs separated by "\n" pieces.
        var paragraphs: [[InlinePiece]] = [[]]
        for piece in pieces {
            if piece.text == "\n" {
                if paragraphs[paragraphs.count - 1].isEmpty {
                    paragraphs[paragraphs.count - 1].append(piece)
                } else if let idx = paragraphs.indices.last,
                          paragraphs[idx].allSatisfy({ $0.paragraphStyle == nil }),
                          let style = piece.paragraphStyle {
                    paragraphs[idx].append(InlinePiece(
                        text: "", bold: false, italic: false, strikethrough: false,
                        link: nil, isTablePlaceholder: false, paragraphStyle: style
                    ))
                }
                paragraphs.append([])
            } else {
                paragraphs[paragraphs.count - 1].append(piece)
            }
        }

        var lines: [String] = []
        var orderedListCounter = 0
        var nextTableIndex = 0

        for paragraph in paragraphs {
            let style = paragraph.compactMap(\.paragraphStyle).first
            let styleType = style?.styleType ?? -1
            let isNumbered = styleType == 102 && style?.checklist == nil
            if isNumbered {
                orderedListCounter += 1
            } else {
                orderedListCounter = 0
            }

            // Build merged inline string (handling table placeholders cleanly).
            let rawParagraphText = renderInlineParagraph(
                paragraph,
                tableMarkdowns: tableMarkdowns,
                nextTableIndex: &nextTableIndex
            )
            if rawParagraphText.isEmpty {
                lines.append("")
                continue
            }

            if rawParagraphText.hasPrefix("\n\n| ") {
                lines.append(rawParagraphText.trimmingCharacters(in: .newlines))
                continue
            }

            let indentPrefix = String(repeating: "  ", count: max(0, min(style?.indentAmount ?? 0, 6)))
            if let checklist = style?.checklist ?? (styleType == 103 ? NoteChecklist(done: false) : nil) {
                let prefix = checklist.done ? "- [x] " : "- [ ] "
                lines.append(indentPrefix + prefix + rawParagraphText)
            } else if style?.blockQuote != nil && style?.blockQuote != 0 {
                lines.append("> " + rawParagraphText)
            } else {
                switch styleType {
                case 0: lines.append("# " + rawParagraphText)
                case 1: lines.append("## " + rawParagraphText)
                case 2: lines.append("### " + rawParagraphText)
                case 100, 101: lines.append(indentPrefix + "- " + rawParagraphText)
                case 102: lines.append(indentPrefix + "\(orderedListCounter). " + rawParagraphText)
                default: lines.append(rawParagraphText)
                }
            }
        }

        var output = lines.joined(separator: "\n")
            .replacingOccurrences(of: "\u{FFFC}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
        while output.contains("\n\n\n") {
            output = output.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        return (output.trimmingCharacters(in: .whitespacesAndNewlines), tableCount)
    }

    private struct RunGroup {
        var text: String
        let bold: Bool
        let italic: Bool
        let strikethrough: Bool
        let link: String?
    }

    private static func renderInlineParagraph(
        _ paragraph: [InlinePiece],
        tableMarkdowns: [String],
        nextTableIndex: inout Int
    ) -> String {
        var rendered = ""
        var groups: [RunGroup] = []
        for piece in paragraph {
            if piece.text == "\n" { continue }
            if piece.isTablePlaceholder {
                let tableIdx = nextTableIndex
                nextTableIndex += 1
                if tableMarkdowns.indices.contains(tableIdx) {
                    if !groups.isEmpty {
                        rendered += flushRunGroups(groups)
                        groups.removeAll()
                    }
                    rendered += "\n\n" + tableMarkdowns[tableIdx] + "\n\n"
                }
                continue
            }
            let clean = piece.text.replacingOccurrences(of: "\u{FFFC}", with: "")
            if clean.isEmpty { continue }
            if let last = groups.last,
               last.bold == piece.bold &&
               last.italic == piece.italic &&
               last.strikethrough == piece.strikethrough &&
               last.link == piece.link {
                groups[groups.count - 1].text += clean
            } else {
                groups.append(RunGroup(
                    text: clean,
                    bold: piece.bold,
                    italic: piece.italic,
                    strikethrough: piece.strikethrough,
                    link: piece.link
                ))
            }
        }
        if !groups.isEmpty {
            rendered += flushRunGroups(groups)
        }
        return rendered.trimmingCharacters(in: CharacterSet(charactersIn: " \t"))
    }

    private static func flushRunGroups(_ groups: [RunGroup]) -> String {
        groups.map { group in
            let text = group.text
            let leading = String(text.prefix(while: { $0 == " " || $0 == "\t" }))
            let afterLeading = text.dropFirst(leading.count)
            let trailing = String(afterLeading.reversed().prefix(while: { $0 == " " || $0 == "\t" }).reversed())
            var core = String(afterLeading.dropLast(trailing.count))
            guard !core.isEmpty else { return text }

            if group.strikethrough { core = "~~\(core)~~" }
            if group.italic && group.bold {
                core = "***\(core)***"
            } else if group.bold {
                core = "**\(core)**"
            } else if group.italic {
                core = "*\(core)*"
            }
            if let link = group.link, !link.isEmpty {
                core = "[\(core)](\(link))"
            }
            return "\(leading)\(core)\(trailing)"
        }.joined()
    }

    // MARK: - Minimal Wire-Format Protobuf Parser

    private struct ProtoReader {
        let data: Data
        var offset: Int = 0

        var hasMore: Bool { offset < data.count }

        mutating func readVarint() -> UInt64? {
            var value: UInt64 = 0
            var shift: UInt64 = 0
            while offset < data.count {
                let byte = data[offset]
                offset += 1
                value |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 {
                    return value
                }
                shift += 7
                if shift >= 64 { return nil }
            }
            return nil
        }

        mutating func readInt() -> Int? {
            guard let raw = readVarint() else { return nil }
            return Int(Int32(truncatingIfNeeded: raw))
        }

        mutating func readLengthDelimited() -> Data? {
            guard let length = readVarint() else { return nil }
            let count = Int(length)
            guard count >= 0, offset + count <= data.count else { return nil }
            let slice = data.subdata(in: offset..<(offset + count))
            offset += count
            return slice
        }

        mutating func skipField(wireType: UInt64) -> Bool {
            switch wireType {
            case 0: return readVarint() != nil
            case 1:
                guard offset + 8 <= data.count else { return false }
                offset += 8
                return true
            case 2: return readLengthDelimited() != nil
            case 5:
                guard offset + 4 <= data.count else { return false }
                offset += 4
                return true
            default:
                return false
            }
        }
    }

    static func parseNoteProto(_ data: Data) -> ParsedNote? {
        var reader = ProtoReader(data: data)
        while reader.hasMore {
            guard let tag = reader.readVarint() else { break }
            let field = tag >> 3
            let wire = tag & 0x07
            if field == 2 && wire == 2, let docData = reader.readLengthDelimited() {
                if let note = parseDocument(docData) {
                    return note
                }
            } else if !reader.skipField(wireType: wire) {
                break
            }
        }
        return nil
    }

    private static func parseDocument(_ data: Data) -> ParsedNote? {
        var reader = ProtoReader(data: data)
        while reader.hasMore {
            guard let tag = reader.readVarint() else { break }
            let field = tag >> 3
            let wire = tag & 0x07
            if field == 3 && wire == 2, let noteData = reader.readLengthDelimited() {
                return parseNote(noteData)
            } else if !reader.skipField(wireType: wire) {
                break
            }
        }
        return nil
    }

    private static func parseNote(_ data: Data) -> ParsedNote {
        var reader = ProtoReader(data: data)
        var note = ParsedNote()
        while reader.hasMore {
            guard let tag = reader.readVarint() else { break }
            let field = tag >> 3
            let wire = tag & 0x07
            switch (field, wire) {
            case (2, 2):
                if let textData = reader.readLengthDelimited(),
                   let str = String(data: textData, encoding: .utf8) {
                    note.text = str
                }
            case (5, 2):
                if let runData = reader.readLengthDelimited() {
                    note.runs.append(parseAttributeRun(runData))
                }
            default:
                if !reader.skipField(wireType: wire) { return note }
            }
        }
        return note
    }

    private static func parseAttributeRun(_ data: Data) -> AttributeRun {
        var reader = ProtoReader(data: data)
        var run = AttributeRun()
        while reader.hasMore {
            guard let tag = reader.readVarint() else { break }
            let field = tag >> 3
            let wire = tag & 0x07
            switch (field, wire) {
            case (1, 0):
                run.length = reader.readInt() ?? 0
            case (2, 2):
                if let psData = reader.readLengthDelimited() {
                    run.paragraphStyle = parseParagraphStyle(psData)
                }
            case (5, 0):
                run.fontWeight = reader.readInt() ?? 0
            case (7, 0):
                run.strikethrough = reader.readInt() ?? 0
            case (9, 2):
                if let linkData = reader.readLengthDelimited(),
                   let str = String(data: linkData, encoding: .utf8) {
                    run.link = str
                }
            case (12, 2):
                if let infoData = reader.readLengthDelimited() {
                    run.attachmentInfo = parseAttachmentInfo(infoData)
                }
            default:
                if !reader.skipField(wireType: wire) { return run }
            }
        }
        return run
    }

    private static func parseParagraphStyle(_ data: Data) -> NoteParagraphStyle {
        var reader = ProtoReader(data: data)
        var style = NoteParagraphStyle()
        while reader.hasMore {
            guard let tag = reader.readVarint() else { break }
            let field = tag >> 3
            let wire = tag & 0x07
            switch (field, wire) {
            case (1, 0):
                style.styleType = reader.readInt() ?? -1
            case (4, 0):
                style.indentAmount = reader.readInt() ?? 0
            case (5, 2):
                if let checklistData = reader.readLengthDelimited() {
                    style.checklist = parseChecklist(checklistData)
                }
            case (8, 0):
                style.blockQuote = reader.readInt() ?? 0
            default:
                if !reader.skipField(wireType: wire) { return style }
            }
        }
        return style
    }

    private static func parseChecklist(_ data: Data) -> NoteChecklist {
        var reader = ProtoReader(data: data)
        var checklist = NoteChecklist()
        while reader.hasMore {
            guard let tag = reader.readVarint() else { break }
            let field = tag >> 3
            let wire = tag & 0x07
            if field == 2 && wire == 0 {
                checklist.done = (reader.readInt() ?? 0) != 0
            } else if !reader.skipField(wireType: wire) {
                break
            }
        }
        return checklist
    }

    private static func parseAttachmentInfo(_ data: Data) -> NoteAttachmentInfo {
        var reader = ProtoReader(data: data)
        var info = NoteAttachmentInfo()
        while reader.hasMore {
            guard let tag = reader.readVarint() else { break }
            let field = tag >> 3
            let wire = tag & 0x07
            switch (field, wire) {
            case (1, 2):
                if let d = reader.readLengthDelimited() {
                    info.identifier = String(data: d, encoding: .utf8)
                }
            case (2, 2):
                if let d = reader.readLengthDelimited() {
                    info.typeUti = String(data: d, encoding: .utf8)
                }
            default:
                if !reader.skipField(wireType: wire) { return info }
            }
        }
        return info
    }
}
