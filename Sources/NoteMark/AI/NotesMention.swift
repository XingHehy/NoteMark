import Foundation

enum NotesMention {
    static func query(in draft: String) -> String? {
        guard let at = draft.lastIndex(of: "@") else { return nil }
        if at != draft.startIndex {
            let before = draft.index(before: at)
            guard draft[before].isWhitespace else { return nil }
        }
        let query = draft[draft.index(after: at)...]
        guard query.count < 80, !query.contains("\n") else { return nil }
        return String(query)
    }

    static func removingQuery(from draft: String) -> String {
        guard let at = draft.lastIndex(of: "@") else { return draft }
        return String(draft[..<at])
    }
}
