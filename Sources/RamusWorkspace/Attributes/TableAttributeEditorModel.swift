// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.attribute.table.{TableEditor,
// TableEditorModel, TableEditorTable, ColumnGroup, GroupableTableColumnModel, TableHeader}.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// A column of the table editor.
public struct TableEditorColumn: Equatable, Sendable, Identifiable {
    public var attributeId: Int
    public var title: String
    public var typeKey: String
    /// Column-group header above this column (TableGroupablePropertyPersistent), nil if none.
    public var group: String?
    public var alignment: AttributeValueAlignment
    public var cellEditorKind: AttributeCellEditorKind
    public var id: Int { attributeId }
}

/// A row of the table editor (one element of `TableQualifier_<attributeId>`).
public struct TableEditorRow: Equatable, Sendable, Identifiable {
    public var elementId: Int
    /// Cell texts, one per column.
    public var cells: [String]
    public var id: Int { elementId }
}

/// Model of the Table attribute editor: a grid (row numbers in a row header, grouped column
/// headers, rows draggable to reorder) with toolbar actions `CreateElement` (Cmd+NumPad+,
/// table/add.png), `DeleteElement` (table/delete.png), `Action.SetFormula` (table/formula.png),
/// `Action.MoveTableElementToOtherElement`, `Action.CopyTableElementToOtherElement`. Every change
/// is saved at once (one user transaction each); the panel shows only "Close".
@Observable
public final class TableAttributeEditorModel {
    public let engine: Engine
    /// The element owning the table value.
    public let element: Element
    /// The Core.Table attribute.
    public let attribute: Attribute
    public let accessRules: AccessRules?
    public let language: WorkspaceLanguage

    public private(set) var columns: [TableEditorColumn] = []
    public private(set) var rows: [TableEditorRow] = []
    /// Selected row indices and the focused column (enables the row actions).
    public var selectedRows: [Int] = []
    public var selectedColumn: Int?
    /// Last cell parse error.
    public private(set) var lastError: String?

    @ObservationIgnored private var rowElements: [Element] = []
    @ObservationIgnored private var columnAttributes: [Attribute] = []
    @ObservationIgnored private var listeners: EngineListenerBag
    @ObservationIgnored private let registry: AttributeEditorRegistry

    public init(engine: Engine, element: Element, attribute: Attribute, accessRules: AccessRules? = nil,
                language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage, registry: AttributeEditorRegistry = .shared) {
        self.engine = engine
        self.element = element
        self.attribute = attribute
        self.accessRules = accessRules
        self.language = language
        self.registry = registry
        listeners = EngineListenerBag(engine: engine)
        let q = StandardAttributesPlugin.tableQualifier(engine, forAttribute: attribute)
        listeners.onElementAttributeChanged(qualifier: q) { [weak self] _ in self?.reload() }
        listeners.onElement(qualifier: q, created: { [weak self] _ in self?.reload() }, deleted: { [weak self] _ in self?.reload() })
        listeners.onStream { [weak self] e in
            guard let self = self else { return }
            if e.path == StandardAttributesPlugin.tablePath(elementId: self.element.id, attributeId: self.attribute.id) { self.reload() }
        }
        listeners.onQualifier(updated: { [weak self] e in
            guard let self = self, e.newQualifier?.id == q?.id else { return }
            self.reload()
        })
        reload()
    }

    /// Java `canUpdateElement(element, tableAttribute)`.
    public var isEditable: Bool { accessRules?.canUpdateElement(element.id, attributeId: attribute.id) ?? true }

    public func reload() {
        guard let q = StandardAttributesPlugin.tableQualifier(engine, forAttribute: attribute) else {
            columns = []; rows = []; rowElements = []; columnAttributes = []; return
        }
        columnAttributes = q.attributes
        let groups = (engine.attributeValue(element: nil, attribute: attribute) as? [TableGroupablePropertyPersistent]) ?? []
        columns = columnAttributes.map { a in
            let ed = registry.editor(for: a.attributeType)
            return TableEditorColumn(attributeId: a.id, title: a.name, typeKey: a.attributeType.description,
                                     group: groups.first { $0.otherAttribute == a.id && $0.name != nil }?.name,
                                     alignment: ed.alignment, cellEditorKind: ed.cellEditorKind)
        }
        rowElements = StandardAttributesPlugin.orderedTableElements(engine, attribute: attribute, element: element)
        rows = rowElements.map { e in
            TableEditorRow(elementId: e.id, cells: columnAttributes.map { a in
                let ctx = AttributeEditingContext(engine: engine, attribute: a, element: e, accessRules: accessRules, language: language)
                return registry.editor(for: a.attributeType).displayText(engine.attributeValue(element: e, attribute: a), context: ctx)
            })
        }
        selectedRows = selectedRows.filter { $0 < rows.count }
    }

    /// Column-group headers in column order: (title, column index range).
    public var columnGroups: [(title: String, columns: ClosedRange<Int>)] {
        var res: [(String, ClosedRange<Int>)] = []
        var i = 0
        while i < columns.count {
            guard let g = columns[i].group else { i += 1; continue }
            var j = i
            while j + 1 < columns.count && columns[j + 1].group == g { j += 1 }
            res.append((g, i...j))
            i = j + 1
        }
        return res
    }

    public func rowElement(_ row: Int) -> Element? { rowElements.indices.contains(row) ? rowElements[row] : nil }
    public func columnAttribute(_ column: Int) -> Attribute? { columnAttributes.indices.contains(column) ? columnAttributes[column] : nil }

    /// Editing context of a cell (for inline editors and dialogs).
    public func cellContext(row: Int, column: Int) -> AttributeEditingContext? {
        guard let e = rowElement(row), let a = columnAttribute(column) else { return nil }
        return AttributeEditingContext(engine: engine, attribute: a, element: e, accessRules: accessRules, language: language)
    }

    /// Editing session of a cell whose type has no inline editor (Java `DialogedTableCellEditor`).
    public func makeCellSession(row: Int, column: Int) -> AttributeEditorSessionModel? {
        guard let e = rowElement(row), let a = columnAttribute(column) else { return nil }
        return AttributeEditorSessionModel(engine: engine, element: e, attribute: a, accessRules: accessRules, language: language)
    }

    /// Field value of a cell.
    public func fieldValue(row: Int, column: Int) -> AttributeFieldValue {
        guard let ctx = cellContext(row: row, column: column), let e = ctx.element else { return .empty }
        return registry.editor(for: ctx.attribute.attributeType).fieldValue(from: engine.attributeValue(element: e, attribute: ctx.attribute), context: ctx)
    }

    /// Java `setValueAt`: one user transaction.
    public func setValue(_ field: AttributeFieldValue, row: Int, column: Int) {
        guard isEditable, let ctx = cellContext(row: row, column: column) else { return }
        withAttributeTransaction(engine) { registry.editor(for: ctx.attribute.attributeType).apply(field, context: ctx) }
    }

    /// Inline text edit of a cell; false when the text is invalid.
    @discardableResult
    public func setText(_ text: String, row: Int, column: Int) -> Bool {
        guard let ctx = cellContext(row: row, column: column) else { return false }
        let ed = registry.editor(for: ctx.attribute.attributeType)
        switch ed.parse(text, original: fieldValue(row: row, column: column), context: ctx) {
        case .value(let v): setValue(v, row: row, column: column); lastError = nil; return true
        case .invalid(let m): lastError = m; return false
        }
    }

    // MARK: Actions

    /// `CreateElement`.
    @discardableResult
    public func addRow() -> Element? {
        guard isEditable else { return nil }
        return withAttributeTransaction(engine) {
            StandardAttributesPlugin.createTableElement(engine, attribute: attribute, element: element)
        }
    }

    /// `DeleteElement` (selected rows, one undo step).
    public func removeRows(_ indices: [Int]? = nil) {
        guard isEditable else { return }
        let list = (indices ?? selectedRows).compactMap { rowElement($0) }
        withAttributeTransaction(engine) { for e in list { engine.deleteElement(id: e.id) } }
        selectedRows = []
    }

    /// Drag and drop of rows (Java `TableEditorModel.move`): stores the new order.
    public func moveRows(_ indices: [Int], to index: Int) {
        var index = index
        var elements = rowElements
        var moved: [Element] = []
        for pos in indices.sorted().reversed() where elements.indices.contains(pos) {
            if pos < index { index -= 1 }
            moved.insert(elements.remove(at: pos), at: 0)
        }
        index = max(0, min(index, elements.count))
        elements.insert(contentsOf: moved, at: index)
        StandardAttributesPlugin.saveTableAttributeOrder(engine, tableElement: element, tableAttribute: attribute, elements: elements)
        reload()
    }

    /// `Action.MoveTableElementToOtherElement`: the view first lets the user pick an element of
    /// the owner's qualifier (radio select dialog); ignored for the same element.
    public func moveSelectedRows(to target: Element) {
        guard isEditable, target.id != element.id else { return }
        let list = selectedRows.compactMap { rowElement($0) }
        withAttributeTransaction(engine) { StandardAttributesPlugin.updateTableElementsElement(engine, list, target) }
        selectedRows = []
    }

    /// `Action.CopyTableElementToOtherElement`.
    public func copySelectedRows(to target: Element) {
        guard isEditable, target.id != element.id else { return }
        let list = selectedRows.compactMap { rowElement($0) }
        withAttributeTransaction(engine) {
            for record in list {
                let copy = StandardAttributesPlugin.createTableElement(engine, attribute: attribute, element: target)
                for a in columnAttributes {
                    if let v = engine.attributeValue(element: record, attribute: a) {
                        engine.setAttributeValue(element: copy, attribute: a, value: v)
                    }
                }
            }
        }
    }

    /// Candidate targets of move/copy: elements of the owner's qualifier except the owner.
    public func otherElements() -> [Element] {
        engine.elements(qualifierId: element.qualifierId).filter { $0.id != element.id }
    }

    /// `Action.SetFormula` on the focused cell.
    public func makeFormulaModel() -> FormulaDialogModel? {
        guard let r = selectedRows.first, let c = selectedColumn, let e = rowElement(r), let a = columnAttribute(c) else { return nil }
        return FormulaDialogModel(engine: engine, element: e, attribute: a, language: language)
    }

    /// Toolbar actions with Java enablement (row actions need a selected cell and write access).
    public var actions: [AttributeEditorAction] {
        let cell = !selectedRows.isEmpty && selectedColumn != nil && isEditable
        return [
            AttributeEditorAction(command: "CreateElement", icon: "/com/ramussoft/gui/table/add.png", shortcut: "Cmd+NumPad+", isEnabled: isEditable),
            AttributeEditorAction(command: "DeleteElement", icon: "/com/ramussoft/gui/table/delete.png", shortcut: nil, isEnabled: cell),
            AttributeEditorAction(command: "Action.SetFormula", icon: "/com/ramussoft/gui/table/formula.png", shortcut: nil, isEnabled: cell),
            AttributeEditorAction(command: "Action.MoveTableElementToOtherElement",
                                  icon: "/com/ramussoft/gui/table/move-table-element-to-other-element.png", shortcut: nil, isEnabled: cell),
            AttributeEditorAction(command: "Action.CopyTableElementToOtherElement",
                                  icon: "/com/ramussoft/gui/table/copy-table-element-to-other-element.png", shortcut: nil, isEnabled: cell),
        ]
    }

    public func close() { listeners.removeAll() }
}
