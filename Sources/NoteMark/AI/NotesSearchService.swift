import AppKit
import Foundation

struct NotesSearchItem: Identifiable, Sendable {
    let id: String
    let title: String
    let text: String
    let folder: String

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
    // Notes publishes these fields and the show command in its scripting dictionary.
    // Search never reads or writes the private Notes database.
    static func load() async throws -> [NotesSearchItem] {
        try await Task.detached(priority: .userInitiated) {
            let source = """
            tell application id "com.apple.Notes"
                set results to {}
                repeat with theNote in every note
                    set noteID to id of theNote as text
                    set noteName to name of theNote as text
                    set noteText to ""
                    set folderName to ""
                    try
                        set noteText to plaintext of theNote as text
                    end try
                    try
                        set folderName to name of container of theNote as text
                    end try
                    set end of results to {noteID, noteName, noteText, folderName}
                end repeat
                return results
            end tell
            """
            let result = try execute(source)
            guard result.numberOfItems > 0 else { return [] }
            return (1...result.numberOfItems).compactMap { index -> NotesSearchItem? in
                guard let row = result.atIndex(index),
                      row.numberOfItems >= 4,
                      let id = row.atIndex(1)?.stringValue,
                      let title = row.atIndex(2)?.stringValue,
                      let text = row.atIndex(3)?.stringValue,
                      let folder = row.atIndex(4)?.stringValue else { return nil }
                return NotesSearchItem(id: id, title: title, text: text, folder: folder)
            }
        }.value
    }

    static func open(_ id: String) async throws {
        let quotedID = id.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application id "com.apple.Notes"
            set matches to every note whose id is "\(quotedID)"
            if (count of matches) is 0 then error "Note no longer exists"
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
            throw NotesSearchError.script("Could not prepare Notes automation")
        }
        var details: NSDictionary?
        let result = script.executeAndReturnError(&details)
        if details != nil {
            let message = details?[NSAppleScript.errorMessage] as? String
                ?? "Could not access Apple Notes"
            throw NotesSearchError.script(message)
        }
        return result
    }
}
