import Foundation

/// Locates a selected passage after edits elsewhere in the same note.
/// An ambiguous repeated passage is never accepted as a restored selection.
struct SelectionResultAnchor {
    private static let contextLength = 80
    let originalValue: String
    let originalRange: NSRange
    let selectedText: String
    private let before: String
    private let after: String

    init?(value: String, range: NSRange, selectedText: String) {
        let document = value as NSString
        guard range.location != NSNotFound, range.length > 0,
              NSMaxRange(range) <= document.length,
              document.substring(with: range) == selectedText else { return nil }
        originalValue = value
        originalRange = range
        self.selectedText = selectedText
        let leftLength = min(Self.contextLength, range.location)
        before = document.substring(with: NSRange(
            location: range.location - leftLength, length: leftLength
        ))
        let rightStart = NSMaxRange(range)
        let rightLength = min(Self.contextLength, document.length - rightStart)
        after = document.substring(with: NSRange(
            location: rightStart, length: rightLength
        ))
    }

    func matches(value: String, range: NSRange, selectedText: String) -> Bool {
        guard selectedText == self.selectedText else { return false }
        let document = value as NSString
        guard range.location != NSNotFound, range.length == originalRange.length,
              NSMaxRange(range) <= document.length,
              document.substring(with: range) == selectedText else { return false }

        // With no edits, the original range distinguishes identical text.
        if value == originalValue { return range == originalRange }

        let oldDocument = originalValue as NSString
        let prefixLength = Self.commonPrefix(originalValue, value)
        let suffixLength = Self.commonSuffix(originalValue, value)
        let prefixTarget: NSRange? = NSMaxRange(originalRange) <= prefixLength
            ? originalRange : nil
        let suffixTarget: NSRange? = originalRange.location >= oldDocument.length - suffixLength
            ? NSRange(location: originalRange.location + document.length - oldDocument.length,
                      length: originalRange.length) : nil
        switch (prefixTarget, suffixTarget) {
        case let (prefix?, suffix?) where prefix == suffix:
            return range == prefix
        case let (prefix?, nil):
            return range == prefix
        case let (nil, suffix?):
            return range == suffix
        default:
            // Conflicting alignments can occur when an identical block was
            // inserted. Use the surrounding text only if it is unambiguous.
            break
        }

        let chosenScore = contextScore(in: document, at: range)
        let available = (before as NSString).length + (after as NSString).length
        guard available > 0, chosenScore >= min(16, available) else { return false }

        // Require this occurrence to have a strictly better context match than
        // every other copy of the same text in the edited note.
        var searchLocation = 0
        var examined = 0
        let needleLength = (self.selectedText as NSString).length
        while searchLocation <= document.length - needleLength {
            let found = document.range(
                of: self.selectedText,
                range: NSRange(location: searchLocation,
                               length: document.length - searchLocation)
            )
            if found.location == NSNotFound { break }
            examined += 1
            if examined > 512 { return false }
            if found.location != range.location,
               contextScore(in: document, at: found) >= chosenScore {
                return false
            }
            searchLocation = NSMaxRange(found)
        }
        return true
    }

    private func contextScore(in document: NSString, at range: NSRange) -> Int {
        let leftLength = min((before as NSString).length, range.location)
        let rightStart = NSMaxRange(range)
        let rightLength = min((after as NSString).length, document.length - rightStart)
        let left = document.substring(with: NSRange(
            location: range.location - leftLength, length: leftLength
        ))
        let right = document.substring(with: NSRange(
            location: rightStart, length: rightLength
        ))
        return Self.commonSuffix(before, left) + Self.commonPrefix(after, right)
    }

    private static func commonSuffix(_ lhs: String, _ rhs: String) -> Int {
        let a = lhs as NSString, b = rhs as NSString
        var count = 0
        while count < min(a.length, b.length),
              a.character(at: a.length - count - 1) == b.character(at: b.length - count - 1) {
            count += 1
        }
        return count
    }

    private static func commonPrefix(_ lhs: String, _ rhs: String) -> Int {
        let a = lhs as NSString, b = rhs as NSString
        var count = 0
        while count < min(a.length, b.length),
              a.character(at: count) == b.character(at: count) {
            count += 1
        }
        return count
    }
}
