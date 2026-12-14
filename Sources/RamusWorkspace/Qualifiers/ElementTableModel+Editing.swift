// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the actions of com.ramussoft.gui.qualifier.table
// {AbstractTableView (Create/CreateChild/SetIcon/SortByName/SelectUnconnected/JoinElements/
// SetElementQualifier/Delete), TableTabView (ElementsToQualifier), RowTreeTableModel.setValueAt,
// RowTreeTable drag & drop (RowTransferHandle + RowMover)}; database.common.RowSet.resort.

import Foundation
import RamusCore
import RamusAttributes

/// Result of `ElementTableModel.setValue(...)`.
public enum SetValueResult: Equatable {
    case applied
    /// The name already exists on other elements (Java "Warning.ElementsExists" Yes/No); call
    /// again with `allowDuplicateName: true` to apply.
    case duplicateName(elementIds: [Int])
    case notEditable
}

public extension ElementTableModel {

    // MARK: Enablement (Java refreshActions)

    private var selectedRealRows: [Row]? {
        if selectionContainsGroups { return nil }
        let rows = selectedElementIds.compactMap { rowSet.findRow($0) }
        return rows.isEmpty ? nil : rows
    }

    private var hAttributeId: Int { rowSet.hAttribute.id }

    /// Java `refreshActions()` of AbstractTableView / TableView / TableTabView / SelectableTableView.
    func isEnabled(_ action: QualifierAction) -> Bool {
        let canCreate = options.isEditable && accessRules.canCreateElement(qualifierId: qualifier.id)
        switch action {
        case .createElement:
            return canCreate
        case .createChildElement, .insertElement:
            return canCreate && selectedRealRows?.count == 1
        case .setElementIcon:
            guard options.isEditable, let rows = selectedRealRows, let first = rows.first else { return false }
            return accessRules.canUpdateAttribute(qualifierId: first.element?.qualifierId ?? qualifier.id,
                                                  attributeId: hAttributeId)
        case .sortByName:
            return options.isEditable && accessRules.canUpdateQualifier(qualifier.id)
        case .selectUnconnected, .expandAll, .collapseAll, .find:
            return true
        case .tablePreferences:
            return options.settingsViewClassName != nil
        case .deleteElement, .joinElements, .setElementQualifier:
            guard options.isEditable, let rows = selectedRealRows else { return false }
            if rows.contains(where: { $0.childCount > 0 }) { return false }
            return accessRules.canDeleteElements(rows.map(\.elementId))
        case .copyElementsToQualifier:
            return selectedRealRows != nil
        case .elementsToQualifier:
            return options.isEditable && options.isCatalogTab && accessRules.canCreateQualifier()
                && rowSet.root.childCount > 0
        case .moveUp, .moveDown, .moveLeft, .moveRight:
            let dir: MoveDirection = action == .moveUp ? .up : action == .moveDown ? .down : action == .moveLeft ? .left : .right
            return canMoveSelection(dir)
        case .cut:
            guard options.isEditable, let rows = selectedRealRows else { return false }
            return rows.allSatisfy { accessRules.canUpdateElement($0.elementId, attributeId: hAttributeId) }
        case .copy:
            return !selection.isEmpty
        case .paste:
            guard options.isEditable, let c = ElementClipboard.content else { return false }
            if c.isCut && c.qualifierId == qualifier.id { return true }
            return canCreate
        case .findNext:
            return !findText.isEmpty
        case .rename:
            guard let rows = selectedRealRows, rows.count == 1, let r = rows.first,
                  let nameAttr = attribute(qualifier.attributeForName) else { return false }
            return options.isEditable && accessRules.canUpdateElement(r.elementId, attributeId: nameAttr.id)
                && engine.calculateInfo(elementId: r.elementId, attributeId: nameAttr.id) == nil
        case .checkAll, .uncheckAll:
            return selectType == .check
        case .setFormula:
            guard let rows = selectedRealRows, let r = rows.first, let c = selectedColumn else { return false }
            return accessRules.canUpdateElement(r.elementId, attributeId: c)
        case .showHistory:
            guard let rows = selectedRealRows, let e = rows.first?.element, let c = selectedColumn,
                  let a = attribute(c), StandardAttributesPlugin.standardPluginIfPresent(engine) != nil else { return false }
            return StandardAttributesPlugin.hasHistory(engine, element: e, attribute: a)
        case .recalculate:
            return false // needs RamusEval (EvalGUIPlugin); not part of this port
        case .print, .pageSetup, .printPreview:
            return true
        default:
            return false
        }
    }

    // MARK: Creating

    private func singleSelectedRow() -> Row? {
        guard let id = leadSelection.flatMap({ rowIdToElement($0) }) ?? selectedElementIds.first else { return nil }
        return rowSet.findRow(id)
    }

    private func rowIdToElement(_ rowId: String) -> Int? {
        guard let last = rowId.split(separator: "/").last, last.hasPrefix("e") else { return nil }
        return Int(last.dropFirst())
    }

    /// Java CreateElementAction / `createRow()`: a new item after the last sibling of the selected
    /// row (top level when nothing is selected). Returns the new element id (selected).
    @discardableResult
    func addElement() -> Int? {
        guard isEnabled(.createElement) else { return nil }
        let parent = singleSelectedRow()?.parent ?? rowSet.root!
        let row = performUserAction(engine) { rowSet.createRow(parent) }
        select(elementIds: [row.elementId])
        return row.elementId
    }

    /// Java CreateChildElementAction: a new last child of the selected row.
    @discardableResult
    func addChildElement() -> Int? {
        guard isEnabled(.createChildElement), let parent = singleSelectedRow() else { return nil }
        guard parent.canAddChild() else { return nil }
        let row = performUserAction(engine) { rowSet.createRow(parent) }
        select(elementIds: [row.elementId])
        return row.elementId
    }

    /// Inserts a new item directly before the selected row (Swift addition).
    @discardableResult
    func insertElement() -> Int? {
        guard isEnabled(.insertElement), let target = singleSelectedRow(), let parent = target.parent else { return nil }
        let id: Int = performUserAction(engine) {
            let row = rowSet.createRow(parent)
            var list = parent.children.filter { $0 != row }
            let i = list.firstIndex(of: target) ?? list.count
            list.insert(row, at: i)
            applyLayout([(parent, list)])
            return row.elementId
        }
        select(elementIds: [id])
        return id
    }

    // MARK: Editing values (Java RowTreeTableModel.setValueAt)

    /// Writes a cell value in one user transaction. For the name attribute an existing equal name on
    /// another element is reported first (Java "Warning.ElementsExists").
    @discardableResult
    func setValue(_ value: Any?, elementId: Int, attributeId: Int, allowDuplicateName: Bool = false) -> SetValueResult {
        guard let row = rowSet.findRow(elementId), let a = attribute(attributeId) else { return .notEditable }
        guard options.isEditable, accessRules.canUpdateElement(elementId, attributeId: attributeId),
              engine.calculateInfo(elementId: elementId, attributeId: attributeId) == nil else { return .notEditable }
        if !allowDuplicateName, a.id == qualifier.attributeForName, let s = value as? String {
            let others = engine.findElements(qualifierId: qualifier.id, attribute: a, value: s)
                .map(\.id).filter { $0 != elementId }
            if !others.isEmpty { return .duplicateName(elementIds: others) }
        }
        performUserAction(engine) { row.setAttribute(a, value) }
        return .applied
    }

    /// In-place rename (F2 / slow click): sets the name attribute.
    @discardableResult
    func rename(elementId: Int, to name: String, allowDuplicateName: Bool = false) -> SetValueResult {
        setValue(name, elementId: elementId, attributeId: qualifier.attributeForName, allowDuplicateName: allowDuplicateName)
    }

    // MARK: Deleting (Java DeleteElementAction)

    /// Prepares deleting `ids` (default: the selection): what to ask the user. Nothing is deleted.
    func delete(ids: [Int]? = nil) -> DeleteConfirmation {
        let ids = ids ?? selectedElementIds
        let lang = options.language
        let question = QualifierStrings.string("DeleteActiveElementsDialog.Warning", language: lang)
        let title = QualifierStrings.string("ConfirmMessage.Title", language: lang)
        if ids.isEmpty {
            return DeleteConfirmation(elementIds: [], statuses: DeleteStatusList(), problem: .nothingSelected,
                                      detailsHTML: nil, question: question, title: title)
        }
        if ids.contains(where: { (rowSet.findRow($0)?.childCount ?? 0) > 0 }) {
            return DeleteConfirmation(elementIds: ids, statuses: DeleteStatusList(), problem: .hasChildren,
                                      detailsHTML: nil, question: question, title: title)
        }
        if !options.isEditable || !accessRules.canDeleteElements(ids) {
            return DeleteConfirmation(elementIds: ids, statuses: DeleteStatusList(), problem: .notAllowed,
                                      detailsHTML: nil, question: question, title: title)
        }
        let list = accessRules.elementsDeleteStatusList(ids)
        return DeleteConfirmation(elementIds: ids, statuses: list, problem: list.canDelete ? nil : .notAllowed,
                                  detailsHTML: list.isEmpty ? nil : StatusMessageFormat.message(list, language: lang),
                                  question: question, title: title)
    }

    /// Deletes after the user said Yes (one undo step). Returns false if not allowed.
    @discardableResult
    func confirmDelete(_ confirmation: DeleteConfirmation) -> Bool {
        guard confirmation.isAllowed else { return false }
        performUserAction(engine) {
            for id in confirmation.elementIds {
                if let row = rowSet.findRow(id) {
                    rowSet.deleteRow(row) // re-links the next sibling (Java engine.deleteElement did not)
                } else {
                    engine.deleteElement(id: id)
                }
            }
        }
        return true
    }

    // MARK: Structure (layout primitive)

    /// Writes parent/previous links so that each parent's children are in the given order
    /// (only changed links are written). Must run inside a user transaction.
    internal func applyLayout(_ layouts: [(Row, [Row])]) {
        let h = rowSet.hAttribute!
        for (parent, children) in layouts {
            var prev = -1
            for c in children {
                let old = c.hierarchicalPersistent
                if old == nil || old!.parentElementId != parent.elementId || old!.previousElementId != prev {
                    let hp = old.map { HierarchicalPersistent($0) } ?? HierarchicalPersistent()
                    hp.parentElementId = parent.elementId
                    hp.previousElementId = prev
                    c.setAttribute(h, hp)
                }
                prev = c.elementId
            }
        }
    }

    /// Re-derives the in-memory tree from the cached hierarchy values with Java `RowSet.resort`
    /// semantics, so it always equals a freshly loaded RowSet (events of multi-row moves and their
    /// undo can arrive in any order).
    internal func normalizeTree() {
        guard let root = rowSet.root else { return }
        var ordered: [Row] = []
        var seen = Set<Int>()
        func walk(_ r: Row) { for c in r.children where seen.insert(c.elementId).inserted { ordered.append(c); walk(c) } }
        walk(root)
        for (_, r) in rowSet.rowHashTable.entries where !seen.contains(r.elementId) {
            if r.parent == nil && r.hierarchicalPersistent == nil { continue }
            if rowSet.filter(r.element) { continue }
            seen.insert(r.elementId)
            ordered.append(r)
        }
        var byParent: [Int: [Row]] = [:]
        for r in ordered {
            var pid = r.hierarchicalPersistent?.parentElementId ?? (r.parent?.elementId ?? -1)
            if pid != -1 && (pid == r.elementId || rowSet.findRow(pid) == nil) { pid = -1 }
            byParent[pid, default: []].append(r)
        }
        func resort(_ list: inout [Row]) {
            if list.isEmpty { return }
            func replace(_ pos: Int, _ prev: Int) {
                var i = pos
                while i < list.count {
                    if list[i].hierarchicalPersistent?.previousElementId == prev {
                        let row = list.remove(at: i)
                        list.insert(row, at: pos)
                    }
                    i += 1
                }
            }
            replace(0, -1)
            var i = 1
            while i < list.count { replace(i, list[i - 1].elementId); i += 1 }
        }
        func assign(_ parent: Row) {
            var list = byParent[parent.elementId] ?? []
            resort(&list)
            parent.children = list
            for c in list { c.setNativeParent(parent); assign(c) }
        }
        assign(root)
    }

    private func isDescendant(_ row: Row, of ancestor: Row) -> Bool {
        var p = row.parent
        while let q = p { if q === ancestor || q == ancestor { return true }; p = q.parent }
        return false
    }

    /// Selected rows without selected ancestors (a branch moves as a whole; Java `remChilds`).
    private func topSelectedRows(_ ids: [Int]) -> [Row] {
        let rows = ids.compactMap { rowSet.findRow($0) }
        return rows.filter { r in !rows.contains { $0 !== r && isDescendant(r, of: $0) } }
    }

    private func canEditStructure(_ rows: [Row]) -> Bool {
        options.isEditable && !rows.isEmpty && rows.allSatisfy { accessRules.canUpdateElement($0.elementId, attributeId: hAttributeId) }
    }

    /// Computes the layout of a move (nil = not possible).
    private func movePlan(_ direction: MoveDirection, ids: [Int]) -> [(Row, [Row])]? {
        guard settings.currentHierarchy == nil, viewSort == nil else { return nil }
        let moved = topSelectedRows(ids)
        guard canEditStructure(moved) else { return nil }
        let movedSet = Set(moved.map(\.elementId))
        var parents: [Row] = []
        for r in moved { if let p = r.parent, !parents.contains(where: { $0 === p }) { parents.append(p) } }
        var plan: [(Row, [Row])] = []
        var changed = false
        switch direction {
        case .up, .down:
            for p in parents {
                var l = p.children
                if direction == .up {
                    var i = 1
                    while i < l.count {
                        if movedSet.contains(l[i].elementId) && !movedSet.contains(l[i - 1].elementId) { l.swapAt(i, i - 1); changed = true }
                        i += 1
                    }
                } else {
                    var i = l.count - 2
                    while i >= 0 {
                        if movedSet.contains(l[i].elementId) && !movedSet.contains(l[i + 1].elementId) { l.swapAt(i, i + 1); changed = true }
                        i -= 1
                    }
                }
                plan.append((p, l))
            }
        case .right:
            var newChildren: [ObjectIdentifier: (Row, [Row])] = [:]
            var order: [ObjectIdentifier] = []
            for p in parents {
                let l = p.children
                var rest: [Row] = []
                for (i, c) in l.enumerated() {
                    guard movedSet.contains(c.elementId) else { rest.append(c); continue }
                    let target = l[..<i].last { !movedSet.contains($0.elementId) }
                    guard let t = target, t.canAddChild() else { rest.append(c); continue }
                    let key = ObjectIdentifier(t)
                    if newChildren[key] == nil { newChildren[key] = (t, t.children); order.append(key) }
                    newChildren[key]!.1.append(c)
                    changed = true
                }
                plan.append((p, rest))
            }
            plan += order.map { newChildren[$0]! }
        case .left:
            var grand: [ObjectIdentifier: (Row, [Row])] = [:]
            var order: [ObjectIdentifier] = []
            for p in parents {
                guard let g = p.parent else { continue }
                let leaving = p.children.filter { movedSet.contains($0.elementId) }
                guard !leaving.isEmpty, g.canAddChild() else { continue }
                plan.append((p, p.children.filter { !movedSet.contains($0.elementId) }))
                let key = ObjectIdentifier(g)
                if grand[key] == nil { grand[key] = (g, g.children); order.append(key) }
                var gl = grand[key]!.1
                let i = (gl.firstIndex { $0 === p } ?? (gl.count - 1)) + 1
                gl.insert(contentsOf: leaving, at: i)
                grand[key]!.1 = gl
                changed = true
            }
            plan += order.map { grand[$0]! }
        }
        return changed ? plan : nil
    }

    /// True when `moveSelection(direction)` would change something.
    func canMoveSelection(_ direction: MoveDirection) -> Bool { movePlan(direction, ids: selectedElementIds) != nil }

    /// Moves the selected rows up/down among their siblings, left (out of the parent, after it) or
    /// right (into the previous sibling, as Java RowMover.moveRight). One undo step; selection kept.
    @discardableResult
    func moveSelection(_ direction: MoveDirection) -> Bool {
        let ids = selectedElementIds
        guard let plan = movePlan(direction, ids: ids) else { return false }
        performUserAction(engine) { applyLayout(plan) }
        select(elementIds: ids)
        return true
    }

    // MARK: Drag & drop (Java RowTreeTable + RowMover.on / insert)

    private func dropPlan(_ ids: [Int], _ target: ElementDropTarget) -> [(Row, [Row])]? {
        guard settings.currentHierarchy == nil else { return nil }
        let moved = topSelectedRows(ids)
        guard canEditStructure(moved) else { return nil }
        let movedSet = Set(moved.map(\.elementId))
        let parent: Row
        var index: Int
        switch target {
        case .on(let id):
            guard let t = rowSet.findRow(id) else { return nil }
            parent = t
            index = Int.max
        case .before(let id), .after(let id):
            guard let t = rowSet.findRow(id), let p = t.parent else { return nil }
            if movedSet.contains(id) { return nil }
            parent = p
            let rest = p.children.filter { !movedSet.contains($0.elementId) }
            index = (rest.firstIndex { $0 === t } ?? rest.count) + (target == .after(elementId: id) ? 1 : 0)
        case .end:
            parent = rowSet.root
            index = Int.max
        }
        // Java RowMover.isOk: not into the own branch; parent must accept children.
        if parent.element != nil, moved.contains(where: { $0 === parent || isDescendant(parent, of: $0) }) { return nil }
        if parent.element != nil && !parent.canAddChild() { return nil }
        var plan: [(Row, [Row])] = []
        var oldParents: [Row] = []
        for r in moved { if let p = r.parent, p !== parent, !oldParents.contains(where: { $0 === p }) { oldParents.append(p) } }
        for p in oldParents { plan.append((p, p.children.filter { !movedSet.contains($0.elementId) })) }
        var list = parent.children.filter { !movedSet.contains($0.elementId) }
        index = min(index, list.count)
        list.insert(contentsOf: moved, at: index)
        plan.append((parent, list))
        return plan
    }

    /// Java drop validation (`RowMover.isOk`).
    func canDrop(ids: [Int], target: ElementDropTarget) -> Bool { dropPlan(ids, target) != nil }

    /// Performs a drop (one undo step).
    @discardableResult
    func drop(ids: [Int], target: ElementDropTarget) -> Bool {
        guard let plan = dropPlan(ids, target) else { return false }
        performUserAction(engine) { applyLayout(plan) }
        if case .on(let id) = target, let r = rowSet.findRow(id) { expanded.insert("e\(r.elementId)") }
        select(elementIds: ids)
        return true
    }

    // MARK: Clipboard

    /// Copies the selection: returns Java's tab-separated text and remembers the rows.
    @discardableResult
    func copySelection() -> String {
        let text = clipboardText()
        ElementClipboard.content = ElementClipboard.Content(qualifierId: qualifier.id, elementIds: selectedElementIds,
                                                            isCut: false, text: text)
        return text
    }

    /// Cuts the selection (rows move on paste).
    @discardableResult
    func cutSelection() -> String {
        let text = clipboardText()
        ElementClipboard.content = ElementClipboard.Content(qualifierId: qualifier.id, elementIds: selectedElementIds,
                                                            isCut: true, text: text)
        return text
    }

    /// Pastes the clipboard rows as last children of `parentElementId` (top level when nil):
    /// a cut moves them (to this catalog if needed), a copy duplicates them with their subtrees.
    /// Returns the pasted element ids. One undo step.
    @discardableResult
    func paste(into parentElementId: Int? = nil) -> [Int] {
        guard isEnabled(.paste), let c = ElementClipboard.content else { return [] }
        let target: ElementDropTarget = parentElementId.map { .on(elementId: $0) } ?? .end
        var result: [Int] = []
        if c.isCut {
            if c.qualifierId == qualifier.id {
                if drop(ids: c.elementIds, target: target) { result = c.elementIds }
            } else {
                performUserAction(engine) {
                    moveElementsIn(c.elementIds, to: qualifier)
                    rowSet.refresh()
                    if let p = parentElementId.flatMap({ rowSet.findRow($0) }) {
                        let moved = c.elementIds.compactMap { rowSet.findRow($0) }
                        applyLayout([(p, p.children.filter { r in !moved.contains(r) } + moved)])
                    }
                }
                result = c.elementIds
                refresh()
                select(elementIds: result)
            }
            ElementClipboard.content = nil
        } else {
            guard let source = engine.qualifier(withId: c.qualifierId) else { return [] }
            result = performUserAction(engine) {
                duplicate(c.elementIds, from: source, under: parentElementId.flatMap { rowSet.findRow($0) } ?? rowSet.root)
            }
            select(elementIds: result)
        }
        return result
    }

    /// Creates copies of the elements (and their subtrees) in this qualifier under `parent`;
    /// values of attributes both qualifiers have are copied (except tables and projections).
    private func duplicate(_ ids: [Int], from source: Qualifier, under parent: Row) -> [Int] {
        let h = StandardAttributesPlugin.hierarchicalAttribute(engine)
        let sourceRows = RowSet(engine: engine, qualifier: source, attributes: [], readOnly: true)
        defer { sourceRows.close() }
        let idSet = Set(ids)
        let top = ids.compactMap { sourceRows.findRow($0) }.filter { r in
            var p = r.parent
            while let q = p { if idSet.contains(q.elementId) { return false }; p = q.parent }
            return true
        }
        let shared = source.attributes.filter { a in
            qualifier.attributes.contains(a) && a.attributeType.description != "Core.Table"
                && a.attributeType.description != "Core.ElementList"
        }
        var created: [Int] = []
        var prev = parent.children.last?.elementId ?? -1
        func copy(_ r: Row, parentId: Int, prevId: Int) -> Int {
            guard let e = r.element else { return -1 }
            let n = engine.createElement(qualifierId: qualifier.id)
            for a in shared {
                if let v = engine.attributeValue(element: e, attribute: a) {
                    engine.setAttributeValue(element: n, attribute: a, value: v)
                }
            }
            let hp = HierarchicalPersistent()
            hp.parentElementId = parentId
            hp.previousElementId = prevId
            if let icon = r.hierarchicalPersistent?.iconId { hp.iconId = icon }
            engine.setAttributeValue(element: n, attribute: h, value: hp)
            var p = -1
            for c in r.children { p = copy(c, parentId: n.id, prevId: p) }
            return n.id
        }
        for r in top {
            let id = copy(r, parentId: parent.elementId, prevId: prev)
            created.append(id)
            prev = id
        }
        return created
    }

    // MARK: Join / move / copy to another catalog

    /// Java JoinElements: every other element is replaced by `survivor` (references re-pointed,
    /// others deleted by the engine). One undo step.
    func join(ids: [Int], into survivor: Int) {
        guard let s = engine.element(withId: survivor) else { return }
        let others = ids.filter { $0 != survivor }.compactMap { engine.element(withId: $0) }
        guard !others.isEmpty else { return }
        performUserAction(engine) { engine.replaceElements(others, with: s) }
    }

    /// Java SetElementQualifierAction (`RowSet.setRowQualifier` for each row, appended at the end of
    /// the target's top level). The source siblings are re-linked first. One undo step.
    func moveElements(ids: [Int], to target: Qualifier) {
        guard target.id != qualifier.id, !ids.isEmpty else { return }
        performUserAction(engine) { moveElementsIn(ids, to: target) }
    }

    private func moveElementsIn(_ ids: [Int], to target: Qualifier) {
        guard let first = ids.first, let source = engine.qualifier(withId: engine.qualifierId(forElement: first)) else { return }
        let rs = source.id == qualifier.id ? rowSet! : RowSet(engine: engine, qualifier: source, attributes: [])
        defer { if rs !== rowSet { rs.close() } }
        let rows = ids.compactMap { rs.findRow($0) }
        var parents: [Row] = []
        for r in rows { if let p = r.parent, !parents.contains(where: { $0 === p }) { parents.append(p) } }
        let movedSet = Set(ids)
        let plan = parents.map { p in (p, p.children.filter { !movedSet.contains($0.elementId) }) }
        let h = rs.hAttribute!
        for (parent, children) in plan {
            var prev = -1
            for c in children {
                if let old = c.hierarchicalPersistent, old.parentElementId != parent.elementId || old.previousElementId != prev {
                    let hp = HierarchicalPersistent(old)
                    hp.parentElementId = parent.elementId
                    hp.previousElementId = prev
                    c.setAttribute(h, hp)
                }
                prev = c.elementId
            }
        }
        for r in rows { rs.setRowQualifier(r, target) }
    }

    /// Copies the elements (with subtrees) to the end of another catalog's top level. Returns the
    /// new element ids. One undo step.
    @discardableResult
    func copyElements(ids: [Int], to target: Qualifier) -> [Int] {
        guard !ids.isEmpty else { return [] }
        return performUserAction(engine) {
            let other = ElementTableModel(engine: engine, accessRules: accessRules, qualifier: target,
                                          options: Options(settingsViewClassName: nil))
            defer { other.close() }
            return other.duplicate(ids, from: qualifier, under: other.rowSet.root)
        }
    }

    // MARK: Other actions

    /// Java SortByName: re-chains all siblings by collated name. One undo step.
    func sortByName() {
        guard isEnabled(.sortByName) else { return }
        performUserAction(engine) { rowSet.sortByName() }
        rebuildNow()
    }

    /// Java SelectUnconnected: expands all and selects every leaf nothing refers to.
    func selectUnconnected() {
        expandAll()
        var ids: [Int] = []
        for r in rowSet.allRows() where r.childCount == 0 && !options.hiddenElementIds.contains(r.elementId) {
            if accessRules.canDeleteElements([r.elementId]) && accessRules.elementsDeleteStatusList([r.elementId]).isEmpty {
                ids.append(r.elementId)
            }
        }
        select(elementIds: ids, reveal: false)
    }

    /// Java SetElementIconAction / `IconFactory.setIcon`: `iconId` is an element of IconsQualifier
    /// (nil = default icon). One undo step.
    func setIcon(ids: [Int]? = nil, iconId: Int?) {
        let rows = (ids ?? selectedElementIds).compactMap { rowSet.findRow($0) }
        guard !rows.isEmpty else { return }
        let h = rowSet.hAttribute!
        performUserAction(engine) {
            for r in rows {
                let hp = r.hierarchicalPersistent.map { HierarchicalPersistent($0) } ?? HierarchicalPersistent()
                hp.iconId = iconId ?? -1
                r.setAttribute(h, hp)
            }
        }
    }

    /// Code/name list shown in the "convert first level to catalogs" confirmation.
    func firstLevelConversionPreview() -> [(code: String, name: String)] {
        rowSet.root.children.map { ($0.code, $0.name) }
    }

    /// Java TableTabView.convertFirstLevelToQualifiers: each top-level item becomes a child catalog
    /// of this catalog (in the Catalogs tree) with all this catalog's attributes; its descendants
    /// move into it as items; this catalog keeps only the name attribute. One undo step.
    func convertFirstLevelToQualifiers() {
        guard isEnabled(.elementsToQualifier) else { return }
        performUserAction(engine) {
            let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
            guard let element = StandardAttributesPlugin.element(engine, qualifierId: qualifier.id) else { return }
            let hAttribute = StandardAttributesPlugin.hierarchicalAttribute(engine)
            let nameAttribute = StandardAttributesPlugin.attributeNameAttribute(engine)
            let current = engine.qualifier(withId: qualifier.id) ?? qualifier
            var prev = -1
            for row in rowSet.root.children {
                guard let e = row.element else { continue }
                let name = row.name
                let children = row.children
                engine.setElementQualifier(elementId: e.id, qualifierId: qq.id)
                e.qualifierId = qq.id
                let hp = HierarchicalPersistent()
                hp.parentElementId = element.id
                hp.previousElementId = prev
                engine.setAttributeValue(element: e, attribute: hAttribute, value: hp)
                engine.setAttributeValue(element: e, attribute: nameAttribute, value: name)
                prev = e.id
                guard let q = StandardAttributesPlugin.qualifier(engine, element: e) else { continue }
                for a in current.attributes where !q.attributes.contains(a) { q.attributes.append(a) }
                engine.updateQualifier(q)
                for row2 in children {
                    moveRows(row2, qualifierId: q.id)
                    if let e2 = row2.element, let h = engine.attributeValue(element: e2, attribute: hAttribute) as? HierarchicalPersistent {
                        let h2 = HierarchicalPersistent(h)
                        h2.parentElementId = -1
                        engine.setAttributeValue(element: e2, attribute: hAttribute, value: h2)
                    }
                }
            }
            let q = engine.qualifier(withId: qualifier.id) ?? current
            let nameAttr = q.attributes.first { $0.id == q.attributeForName }
            q.attributes = nameAttr.map { [$0] } ?? []
            engine.updateQualifier(q)
        }
        refresh()
    }

    private func moveRows(_ row: Row, qualifierId: Int) {
        for c in row.children { moveRows(c, qualifierId: qualifierId) }
        engine.setElementQualifier(elementId: row.elementId, qualifierId: qualifierId)
    }

    /// Forces an immediate rebuild (after operations that bypass events).
    func rebuildNow() { rebuild() }
}
