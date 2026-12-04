import ApplicationServices
import Foundation

struct NotesTableSelection: Equatable {
    let cells: [AXUIElement]
    let bounds: CGRect

    static func read(in focused: AXUIElement) -> Self? {
        // A cell editor lives below AXTable. A block selection can instead
        // leave focus on the enclosing note editor.
        var candidate = focused
        for _ in 0..<12 {
            let role = AXHelpers.attribute(kAXRoleAttribute, of: candidate) as? String
            if role == kAXTableRole {
                return read(table: candidate)
            }
            if role == kAXTextAreaRole {
                var queue: [(AXUIElement, Int)] = [(candidate, 0)]
                var seen: [AXUIElement] = []
                var index = 0
                while index < queue.count, seen.count < 60 {
                    let (node, depth) = queue[index]
                    index += 1
                    guard !seen.contains(where: { CFEqual($0, node) }) else { continue }
                    seen.append(node)
                    if depth > 0, AXHelpers.attribute(kAXRoleAttribute, of: node) as? String == kAXTableRole {
                        if let selection = read(table: node) { return selection }
                        continue
                    }
                    guard depth < 3 else { continue }
                    let children = AXHelpers.attribute(kAXChildrenAttribute, of: node) as? [AXUIElement] ?? []
                    queue.append(contentsOf: children.map { ($0, depth + 1) })
                }
            }
            guard let parent = AXHelpers.attribute(kAXParentAttribute, of: candidate),
                  CFGetTypeID(parent) == AXUIElementGetTypeID() else { break }
            candidate = parent as! AXUIElement
        }
        return nil
    }

    static func read(table: AXUIElement) -> Self? {
        let attributes = ["AXSelectedCells", kAXSelectedChildrenAttribute,
                          kAXSelectedRowsAttribute, kAXSelectedColumnsAttribute]
        var cells: [AXUIElement] = []
        for attribute in attributes {
            let selected = AXHelpers.attribute(attribute, of: table) as? [AXUIElement] ?? []
            for element in selected {
                let role = AXHelpers.attribute(kAXRoleAttribute, of: element) as? String
                let candidates = role == kAXCellRole ? [element] :
                    (AXHelpers.attribute(kAXChildrenAttribute, of: element) as? [AXUIElement] ?? [])
                for cell in candidates where AXHelpers.attribute(kAXRoleAttribute, of: cell) as? String == kAXCellRole {
                    if !cells.contains(cell) { cells.append(cell) }
                }
            }
        }
        guard cells.count > 1 else { return nil }
        let bounds = cells.compactMap { AXHelpers.rect(of: $0) }.reduce(CGRect.null) { $0.union($1) }
        guard !bounds.isEmpty else { return nil }
        return Self(cells: cells, bounds: bounds)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.cells.count == rhs.cells.count && lhs.cells.allSatisfy(rhs.cells.contains)
    }
}
