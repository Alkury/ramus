// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.common.RowMover.

import Foundation
import RamusCore

/// Java `RowMover`: changes the structure of a group of rows (move, indent/outdent, drop on).
///
/// - `base`: the base row (usually the row set's root);
/// - `group`: all rows as currently displayed (collapsed branches excluded);
/// - `selected`: indexes into `group` of the selected rows.
public final class RowMover {
    private let base: Row
    private let group: [Row]
    private var selected: [Int]
    private let accessor: AccessRules
    private let rowSet: RowSet

    /// Java inner class `Setter`.
    private struct Setter {
        let row: Row
        let hp: HierarchicalPersistent
        func set() { row.setHierarchicalPersistent(hp) }
    }

    public init(base: Row, group: [Row], selected: [Int], accessor: AccessRules, rowSet: RowSet) {
        self.base = base
        self.group = group
        self.selected = selected
        self.accessor = accessor
        self.rowSet = rowSet
    }

    /// Java `moveRight()`: each selected row becomes the last child of its previous sibling.
    public func moveRight() {
        rowSet.startUserTransaction()
        defer { rowSet.commitUserTransaction() }
        remChilds()
        for i in selected where i >= 0 {
            let row = group[i]
            guard let par = row.parent else { continue }
            let index = par.index(of: row)
            if index > 0 {
                let newParent = par.childAt(index - 1)
                row.setParent(newParent)
            }
        }
    }

    /// Java `insert(int position)`: moves the selected rows (as one block) before
    /// `group[position]` (or after `group[position - 1]` / into it when it is the parent).
    public func insert(_ position: Int) {
        rowSet.startUserTransaction()
        defer { rowSet.commitUserTransaction() }
        let parent: Row
        let pos: Int
        if position == 0 {
            parent = base
            pos = -1
        } else if position < group.count - 1, group[position - 1] == (group[position].parent ?? RowMover.noRow) {
            parent = group[position - 1]
            pos = -1
        } else {
            guard let p = group[position - 1].parent else { return }
            parent = p
            pos = parent.index(of: group[position - 1])
        }

        if !isOk(parent) { return }

        remChilds()

        selected = selected.filter { $0 >= 0 }
        if selected.isEmpty { return }

        for i in selected {
            let next = group[i]
            if let s = copyUp(next) { s.set() }
        }

        let first = group[selected[0]]
        var next: Row?
        var p = pos + 1
        while p < parent.childCount {
            if !inGroup(parent.childAt(p)) {
                next = parent.childAt(p)
                break
            }
            p += 1
        }
        var old = first.hierarchicalPersistent ?? HierarchicalPersistent()
        var hp = HierarchicalPersistent(old)
        if parent.childCount > 0 && pos >= 0 {
            let prev = parent.childAt(pos)
            hp.previousElementId = prev.elementId
        } else {
            hp.previousElementId = -1
        }
        hp.parentElementId = parent.elementId
        first.setHierarchicalPersistent(hp)
        let last = group[selected[selected.count - 1]]
        if let next = next {
            old = next.hierarchicalPersistent ?? HierarchicalPersistent()
            hp = HierarchicalPersistent(old)
            hp.previousElementId = last.elementId
            next.setHierarchicalPersistent(hp)
        }

        for i in selected.indices.dropFirst() {
            let s = group[selected[i]]
            let f = group[selected[i - 1]]
            old = s.hierarchicalPersistent ?? HierarchicalPersistent()
            hp = HierarchicalPersistent(old)
            hp.previousElementId = f.elementId
            hp.parentElementId = parent.elementId
            s.setHierarchicalPersistent(hp)
        }
    }

    /// Sentinel that equals no row (Java compared with a possibly null parent).
    private static let noRow = Row()

    /// Java `copyUp(Row)`: when `next` leaves its place, its following sibling (if not moved
    /// too) must point to the previous non-moving sibling.
    private func copyUp(_ next: Row) -> Setter? {
        if next.hierarchicalPersistent == nil { return nil }
        guard let parent = next.parent else { return nil }
        let index = parent.index(of: next)
        if index + 1 < parent.childCount {
            let nn = parent.childAt(index + 1)
            if inGroup(nn) { return nil }
            var prev = -1
            var i = index - 1
            while i >= 0 {
                let childAt = parent.childAt(i)
                if !inGroup(childAt) {
                    prev = childAt.elementId
                    break
                }
                i -= 1
            }
            // Java mutated the row's cached persistent in place before writing it.
            let hp = nn.hierarchicalPersistent ?? HierarchicalPersistent()
            hp.previousElementId = prev
            return Setter(row: nn, hp: hp)
        }
        return nil
    }

    private func inGroup(_ row: Row) -> Bool {
        for i in selected where i >= 0 && group[i] == row { return true }
        return false
    }

    /// Java `remChilds()`: drops selected rows whose ancestor is also selected (a branch moves
    /// as a whole).
    private func remChilds() {
        var i = 0
        while i < selected.count - 1 {
            if selected[i] >= 0 {
                var j = i + 1
                while j < selected.count {
                    if selected[j] >= 0 && isParent(group[selected[j]], group[selected[i]]) {
                        selected[j] = -1
                    }
                    j += 1
                }
            }
            i += 1
        }
    }

    private func isParent(_ row: Row?, _ parent: Row?) -> Bool {
        guard var row = row else { return false }
        guard let parent = parent else { return true }
        while let p = row.parent {
            if p === parent { return true }
            row = p
        }
        return false
    }

    /// Java `isOk(Row)`: no move into the own branch, and the rows must be editable.
    private func isOk(_ parent: Row) -> Bool {
        for index in selected where index >= 0 {
            let row = group[index]
            if row == parent || isParent(parent, row) { return false }
            if !accessor.canUpdateElement(row.elementId, attributeId: row.rowAttributes[0].id) { return false }
        }
        return parent.canAddChild()
    }

    /// Java `on(int position)`: makes the selected rows the last children of `group[position]`.
    public func on(_ position: Int) {
        let parent = group[position]
        if !isOk(parent) { return }
        rowSet.startUserTransaction()
        defer { rowSet.commitUserTransaction() }
        remChilds()
        for i in selected where i >= 0 {
            group[i].setParent(parent)
        }
    }

    /// Java `isEducational()`.
    public static var isEducational: Bool { Metadata.educational }
}
