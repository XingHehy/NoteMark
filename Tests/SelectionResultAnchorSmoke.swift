import Foundation

@main
enum SelectionResultAnchorSmoke {
    static func main() {
        let first = "标题\n上方说明。\n目标文字\n下方说明。\n结尾"
        let selected = "目标文字"
        let originalRange = (first as NSString).range(of: selected)
        let anchor = SelectionResultAnchor(
            value: first, range: originalRange, selectedText: selected
        )!
        precondition(anchor.matches(value: first, range: originalRange,
                                    selectedText: selected))

        let prepended = "新增的上方段落\n" + first
        let shifted = (prepended as NSString).range(of: selected)
        precondition(anchor.matches(value: prepended, range: shifted,
                                    selectedText: selected))
        precondition(!anchor.matches(value: prepended, range: shifted,
                                     selectedText: "其他文字"))

        let appended = first + "\n新增的下方段落"
        precondition(anchor.matches(value: appended,
                                    range: (appended as NSString).range(of: selected),
                                    selectedText: selected))

        let duplicate = "另一处上下文：目标文字\n" + prepended
        let ranges = allRanges(of: selected, in: duplicate)
        precondition(ranges.count == 2)
        precondition(!anchor.matches(value: duplicate, range: ranges[0],
                                     selectedText: selected))
        precondition(anchor.matches(value: duplicate, range: ranges[1],
                                    selectedText: selected))

        let block = String(repeating: "甲", count: 90) + selected +
            String(repeating: "乙", count: 90)
        let repeated = block + "\n" + block
        let repeatedRanges = allRanges(of: selected, in: repeated)
        let repeatedAnchor = SelectionResultAnchor(
            value: repeated, range: repeatedRanges[0], selectedText: selected
        )!
        let ambiguous = "新增\n" + repeated
        let ambiguousRanges = allRanges(of: selected, in: ambiguous)
        precondition(repeatedAnchor.matches(value: ambiguous,
                                            range: ambiguousRanges[0],
                                            selectedText: selected))
        precondition(!repeatedAnchor.matches(value: ambiguous,
                                             range: ambiguousRanges[1],
                                             selectedText: selected))

        let oneBlockRange = (block as NSString).range(of: selected)
        let oneBlockAnchor = SelectionResultAnchor(
            value: block, range: oneBlockRange, selectedText: selected
        )!
        precondition(!oneBlockAnchor.matches(value: repeated,
                                             range: repeatedRanges[0],
                                             selectedText: selected))
        precondition(!oneBlockAnchor.matches(value: repeated,
                                             range: repeatedRanges[1],
                                             selectedText: selected))

        let checklist = "- [ ] \n- [ ] 11111 框选这里\n- [ ] 22"
        let checklistSelection = "11111 框选这里"
        let checklistRange = (checklist as NSString).range(of: checklistSelection)
        let checklistAnchor = SelectionResultAnchor(
            value: checklist, range: checklistRange,
            selectedText: checklistSelection
        )!
        let extraChecklist = "\n\n- [ ] 1111\n- [ ] 11111 框选这里，就识别不出来了\n- [ ] 22"
        let expandedChecklist = checklist + extraChecklist
        let checklistRanges = allRanges(of: checklistSelection, in: expandedChecklist)
        precondition(checklistRanges.count == 2)
        precondition(checklistAnchor.matches(value: expandedChecklist,
                                             range: checklistRanges[0],
                                             selectedText: checklistSelection))
        precondition(!checklistAnchor.matches(value: expandedChecklist,
                                              range: checklistRanges[1],
                                              selectedText: checklistSelection))
        let newSecondAnchor = SelectionResultAnchor(
            value: expandedChecklist, range: checklistRanges[1],
            selectedText: checklistSelection
        )!
        precondition(newSecondAnchor.matches(value: expandedChecklist,
                                              range: checklistRanges[1],
                                              selectedText: checklistSelection))
        precondition(!newSecondAnchor.matches(value: expandedChecklist,
                                               range: checklistRanges[0],
                                               selectedText: checklistSelection))

        let secondChecklist = "- [ ] 1111\n- [ ] 11111 框选这里，就识别不出来了\n- [ ] 22"
        let secondRange = (secondChecklist as NSString).range(of: checklistSelection)
        let secondAnchor = SelectionResultAnchor(
            value: secondChecklist, range: secondRange,
            selectedText: checklistSelection
        )!
        let beforeSecond = checklist + "\n\n" + secondChecklist
        let bothRanges = allRanges(of: checklistSelection, in: beforeSecond)
        precondition(!secondAnchor.matches(value: beforeSecond, range: bothRanges[0],
                                            selectedText: checklistSelection))
        precondition(secondAnchor.matches(value: beforeSecond, range: bothRanges[1],
                                           selectedText: checklistSelection))

        let unicode = "📌 标题\n🙂 目标文字\n结束"
        let unicodeRange = (unicode as NSString).range(of: selected)
        let unicodeAnchor = SelectionResultAnchor(
            value: unicode, range: unicodeRange, selectedText: selected
        )!
        let unicodeEdited = "📝 新增\n" + unicode
        precondition(unicodeAnchor.matches(
            value: unicodeEdited,
            range: (unicodeEdited as NSString).range(of: selected),
            selectedText: selected
        ))
        print("Passed: shifted checklist selections, duplicate text rejection, ambiguous inserts, and UTF-16")
    }

    private static func allRanges(of needle: String, in value: String) -> [NSRange] {
        let source = value as NSString
        var ranges: [NSRange] = []
        var location = 0
        while location < source.length {
            let range = source.range(
                of: needle,
                range: NSRange(location: location, length: source.length - location)
            )
            if range.location == NSNotFound { break }
            ranges.append(range)
            location = NSMaxRange(range)
        }
        return ranges
    }
}
