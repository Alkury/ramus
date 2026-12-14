// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.qualifier.table.{RowTreeTableModel,
// RowTreeTable, RowTreeTableComponent, TableRowHeader, AbstractTableView, TableView, TableTabView,
// SelectableTableView, RowRootCreater, GroupRootCreater, GroupNode, RowNode, TreeTableNode,
// SelectType, FindPanel}.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// Java `SelectType`: row-header marker mode of the element table.
public enum SelectType: String, Sendable {
    case none, check, radio
}

/// Direction of `ElementTableModel.moveSelection(_:)`.
public enum MoveDirection: String, Sendable {
    case up, down, left, right
}

/// How a column's cells are edited (Java: the attribute plugin's table cell editor).
public enum CellEditorKind: String, Sendable {
    /// Text field in the cell (Text, Double, Long, Currency, Date via picker...).
    case inline
    /// Check box toggled in place (Boolean).
    case checkbox
    /// Pop-up chooser in the cell (Variant, OtherElement).
    case picker
    /// Opens an attribute editor dialog (File, HTML text, Table, Projection, Price;
    /// Java `DialogedTableCellEditor`).
    case dialog
    /// Not editable.
    case none
}

/// One column of the element table (one attribute of the qualifier).
public struct ElementTableColumn: Identifiable, Equatable {
    /// Attribute id.
    public let id: Int
    public let title: String
    /// `AttributeType.description`, e.g. "Core.Text".
    public let typeName: String
    /// The qualifier's name attribute (Java: always the tree column 0).
    public let isNameColumn: Bool
    public let editorKind: CellEditorKind
    public let alignment: CellAlignment
    /// Saved width in points (nil = default).
    public let width: Double?
}

/// One visible row of the outline (Java `TreeTableNode`: `RowNode` or `GroupNode`).
public struct ElementTableRow: Identifiable, Equatable {
    /// Stable id: `"e<elementId>"` in the base hierarchy; path-like for grouped rows.
    public let id: String
    /// Element of the row; nil for group rows.
    public let elementId: Int?
    public let depth: Int
    /// Hierarchical code "1.2.3" (Java `Row.getCode()`; empty for group rows).
    public let code: String
    public let isExpanded: Bool
    public let hasChildren: Bool
    public let isGroup: Bool
    /// Display of every visible column, in `columns` order.
    public let cells: [CellDisplay]
    /// Per-cell editability (Java `isCellEditable`).
    public let editable: [Bool]
    /// Row-header marker (CHECK/RADIO select types); nil when `selectType == .none` or for group
    /// rows in RADIO mode.
    public let checkState: Bool?
    /// Custom icon (`HierarchicalPersistent.iconId`, an element of IconsQualifier), nil = default.
    public let iconId: Int?
    /// Name (tree column text).
    public var title: String { cells.first?.text ?? "" }
}

/// Answer of `ElementTableModel.delete(ids:)`: what the UI must confirm (Java DeleteElementAction
/// + StatusMessageFormat).
public struct DeleteConfirmation {
    public enum Problem: Equatable { case hasChildren, notAllowed, nothingSelected }
    public let elementIds: [Int]
    /// Plugin answers (Java `getElementsDeleteStatusList`); empty = plain warning.
    public let statuses: DeleteStatusList
    /// Non-nil when deletion is impossible.
    public let problem: Problem?
    /// HTML message: the localised plugin answers separated by `<hr>` (Java StatusMessageFormat),
    /// nil when `statuses` is empty.
    public let detailsHTML: String?
    /// "DeleteActiveElementsDialog.Warning" text.
    public let question: String
    /// "ConfirmMessage.Title" text.
    public let title: String

    public var isAllowed: Bool { problem == nil }
}

/// Java `StatusMessageFormat`.
public enum StatusMessageFormat {
    /// Plugin-specific string resolvers (Java `GUIPlugin.getString`), by plugin name.
    nonisolated(unsafe) public static var pluginStrings: [String: (String) -> String?] = [:]

    public static func message(_ list: DeleteStatusList, language: QualifierLanguage = .current) -> String {
        var sb = "<html><body>"
        let statuses = Array(list)
        for (i, status) in statuses.enumerated() {
            sb += format(status.pluginAnswer ?? "", pluginName: status.pluginName, language: language)
            if i < statuses.count - 1 { sb += "<hr>" }
        }
        return sb + "</body></html>"
    }

    static func format(_ answer: String, pluginName: String?, language: QualifierLanguage) -> String {
        var result = answer
        for key in keys(answer) {
            var v: String?
            if let p = pluginName, let r = pluginStrings[p] { v = r(key) }
            if v == nil, QualifierStrings.has(key) { v = QualifierStrings.string(key, language: language) }
            result = result.replacingOccurrences(of: "{" + key + "}", with: v ?? key)
        }
        return result
    }

    static func keys(_ s: String) -> [String] {
        var keys: [String] = []
        var cur = ""
        var inKey = false
        for c in s {
            if inKey {
                if c == "}" { inKey = false; keys.append(cur); cur = "" } else { cur.append(c) }
            } else if c == "{" {
                inKey = true
            }
        }
        return keys
    }
}

/// Where dragged rows go (Java RowTreeTable drop: `RowMover.on` / `RowMover.insert`).
public enum ElementDropTarget: Equatable {
    /// Become the last children of the element.
    case on(elementId: Int)
    /// Inserted before the element, at its level.
    case before(elementId: Int)
    /// Inserted after the element (and its subtree), at its level.
    case after(elementId: Int)
    /// Appended at the end of the top level.
    case end
}

/// Process-wide element clipboard (cut/copy of rows between element tables).
public enum ElementClipboard {
    public struct Content: Equatable {
        public let qualifierId: Int
        public let elementIds: [Int]
        public let isCut: Bool
        /// Java `getClipboardText()`: tab-separated cells, one line per row.
        public let text: String
    }
    nonisolated(unsafe) public static var content: Content?
}

/// View-model of a qualifier's element tree-table (Java RowTreeTableModel + RowTreeTable +
/// AbstractTableView/TableView/TableTabView behaviour).
///
/// Owns a `RowSet` (closed in `close()`); refreshes on engine events once per user action
/// (`EngineChangeCoalescer`), so undo/redo and edits made elsewhere update `rows`.
/// Every intent runs inside one user transaction (one undo step).
@Observable
public final class ElementTableModel {
    /// Construction options.
    public struct Options {
        /// Java view class name used in the settings stream path (`TableViewSettings.tabViewClassName`
        /// for a catalog tab). nil = settings are not loaded/saved.
        public var settingsViewClassName: String?
        /// Java `propertiesPrefix`.
        public var settingsPrefix: String
        /// Java `RowTreeTableModel.setEditable`.
        public var isEditable: Bool
        public var selectType: SelectType
        public var language: QualifierLanguage
        /// Java `setElementsToHide`.
        public var hiddenElementIds: Set<Int>
        /// Fixed attribute list (Java `getAttributes()` override); nil = the qualifier's attributes.
        public var attributes: [Attribute]?
        /// Java tab views: true; Java `QualifierView`: false (no Join/Move/Table preferences).
        public var isCatalogTab: Bool

        public init(settingsViewClassName: String? = TableViewSettings.tabViewClassName, settingsPrefix: String = "",
                    isEditable: Bool = true, selectType: SelectType = .none, language: QualifierLanguage = .current,
                    hiddenElementIds: Set<Int> = [], attributes: [Attribute]? = nil, isCatalogTab: Bool = true) {
            self.settingsViewClassName = settingsViewClassName
            self.settingsPrefix = settingsPrefix
            self.isEditable = isEditable
            self.selectType = selectType
            self.language = language
            self.hiddenElementIds = hiddenElementIds
            self.attributes = attributes
            self.isCatalogTab = isCatalogTab
        }
    }

    // MARK: Public state

    public let engine: Engine
    public let accessRules: AccessRules
    public private(set) var qualifier: Qualifier
    public private(set) var options: Options
    /// Visible columns (name column first).
    public private(set) var columns: [ElementTableColumn] = []
    /// Visible rows of the outline, in display order.
    public private(set) var rows: [ElementTableRow] = []
    /// Selected row ids (`ElementTableRow.id`).
    public var selection: Set<String> = []
    /// Lead selected row (focus).
    public var leadSelection: String?
    /// Selected column (attribute id) for cell actions (history, formula).
    public var selectedColumn: Int?
    /// Expanded row ids.
    public internal(set) var expanded: Set<String> = []
    /// Checked elements (row-header marks, Java `selectedRows` of the model).
    public private(set) var checkedElementIds: Set<Int> = []
    public var selectType: SelectType { options.selectType }
    /// View settings (hidden columns, hierarchies, widths...).
    public private(set) var settings = TableViewSettings()
    /// Find bar.
    public var isFindBarVisible = false
    public var findText = ""
    public var findConsiderWordsOrder = true
    /// True when the last find found nothing (Java: red field background).
    public private(set) var findFailed = false
    /// View-only sort of siblings by a column (Swift addition; "Sort by name" is the persistent one).
    public private(set) var viewSort: (attributeId: Int, ascending: Bool)?
    /// Set when the qualifier was deleted (Java closed the tab).
    public private(set) var isQualifierDeleted = false
    /// Increments on every rebuild (handy for views/tests).
    public private(set) var revision = 0

    /// Called when the qualifier is deleted or must be closed (Java "CloseQualifier").
    @ObservationIgnored public var onClose: (() -> Void)?
    /// Java `Row.canAddChild` override (QualifierView: catalogs).
    @ObservationIgnored public var canAddChild: ((Row) -> Bool)?
    /// Called when a row becomes a parent (QualifierView fires "CloseQualifier" for it).
    @ObservationIgnored public var onRowBecameParent: ((Row) -> Void)?

    // MARK: Internals

    @ObservationIgnored public private(set) var rowSet: RowSet!
    @ObservationIgnored private var coalescer: EngineChangeCoalescer!
    @ObservationIgnored private var qualifierListener: QualifierAdapter?
    @ObservationIgnored private var formulaListener: FormulaAdapter?
    @ObservationIgnored private var tree: [TreeNode] = []
    @ObservationIgnored private var nodeById: [String: TreeNode] = [:]
    @ObservationIgnored private var lastFound: TreeNode?
    @ObservationIgnored private var tableAttributes: [Attribute] = []
    @ObservationIgnored private var closed = false

    final class TreeNode {
        let id: String
        let row: Row?
        let groupText: String?
        var children: [TreeNode] = []
        weak var parent: TreeNode?
        init(id: String, row: Row?, groupText: String?) {
            self.id = id
            self.row = row
            self.groupText = groupText
        }
    }

    /// Row subclass honouring `canAddChild`.
    final class TableRow: Row {
        weak var model: ElementTableModel?
        override func canAddChild() -> Bool { model?.canAddChild?(self) ?? true }
    }

    /// RowSet reporting structural/value changes.
    final class ObservedRowSet: RowSet {
        var onChange: (() -> Void)?
        var onAdded: ((Row, Row) -> Void)?
        override func added(_ parent: Row, _ row: Row, _ index: Int) {
            super.added(parent, row, index)
            onAdded?(parent, row)
            onChange?()
        }
        override func removedFromChildren(_ parent: Row, _ row: Row, _ index: Int) { onChange?() }
        override func attributeChanged(_ row: Row, _ attribute: Attribute, newValue: Any?, oldValue: Any?, journaled: Bool) {
            onChange?()
        }
        override func elementDeleted(_ event: ElementEvent) {
            super.elementDeleted(event)
            onChange?()
        }
    }

    // MARK: Lifecycle

    public init(engine: Engine, accessRules: AccessRules, qualifier: Qualifier, options: Options = Options()) {
        self.engine = engine
        self.accessRules = accessRules
        self.qualifier = qualifier
        self.options = options
        coalescer = EngineChangeCoalescer(engine: engine) { [weak self] in self?.rebuild() }
        if let cls = options.settingsViewClassName {
            settings = TableViewSettings.load(engine: engine, path: TableViewSettings.path(
                viewClassName: cls, qualifierId: qualifier.id, prefix: options.settingsPrefix))
        }
        makeRowSet()
        let ql = QualifierAdapter(
            qualifierDeleted: { [weak self] e in
                guard let self = self, e.oldQualifier?.id == self.qualifier.id else { return }
                self.isQualifierDeleted = true
                self.onClose?()
            },
            qualifierUpdated: { [weak self] e in
                guard let self = self, let q = e.newQualifier, q.id == self.qualifier.id else { return }
                self.qualifierChanged(q)
            })
        qualifierListener = ql
        engine.addQualifierListener(ql)
        let fl = FormulaAdapter { [weak self] _ in self?.coalescer.markDirty() }
        formulaListener = fl
        engine.addFormulaListener(fl)
        rebuild()
        applySavedExpansion()
    }

    /// Convenience: engine and access rules of a document.
    public convenience init(document: RamusDocument, qualifier: Qualifier, options: Options = Options()) {
        self.init(engine: document.engine, accessRules: document.accessRules, qualifier: qualifier, options: options)
    }

    deinit { close() }

    /// Unregisters listeners and closes the RowSet (Java `close()`).
    public func close() {
        guard !closed else { return }
        closed = true
        coalescer?.close()
        if let l = qualifierListener { engine.removeQualifierListener(l) }
        if let l = formulaListener { engine.removeFormulaListener(l) }
        rowSet?.close()
    }

    private func makeRowSet() {
        rowSet?.close()
        tableAttributes = orderedAttributes()
        let rs = ObservedRowSet(engine: engine, qualifier: qualifier, attributes: tableAttributes,
                                rowCreater: { [weak self] element, data, attributes, objects in
                                    if element == nil {
                                        return RowSet.RootRow(qualifier: data.qualifier, rowSet: data,
                                                              attributes: attributes, objects: objects)
                                    }
                                    let r = TableRow(element: element, rowSet: data, attributes: attributes, objects: objects)
                                    r.model = self
                                    return r
                                })
        rs.onChange = { [weak self] in self?.coalescer.markDirty() }
        rs.onAdded = { [weak self] parent, row in
            guard let self = self else { return }
            if parent.parent != nil {
                self.expanded.insert(self.baseId(parent))
                self.onRowBecameParent?(parent)
            }
        }
        rowSet = rs
    }

    /// Java TableView.getAttributes: the qualifier's attributes in the saved order, name first.
    private func orderedAttributes() -> [Attribute] {
        var attrs = options.attributes ?? qualifier.attributes
        if !settings.attributesOrder.isEmpty {
            let order = settings.attributesOrder
            attrs = attrs.enumerated().sorted { a, b in
                let ia = order.firstIndex(of: a.element.id) ?? (order.count + a.offset)
                let ib = order.firstIndex(of: b.element.id) ?? (order.count + b.offset)
                return ia < ib
            }.map { $0.element }
        }
        if let i = attrs.firstIndex(where: { $0.id == qualifier.attributeForName }), i > 0 {
            let a = attrs.remove(at: i)
            attrs.insert(a, at: 0)
        }
        return attrs
    }

    private func qualifierChanged(_ q: Qualifier) {
        let oldIds = (options.attributes ?? qualifier.attributes).map(\.id)
        let oldName = qualifier.attributeForName
        qualifier = q
        if options.attributes == nil && (q.attributes.map(\.id) != oldIds || q.attributeForName != oldName) {
            makeRowSet()
        }
        coalescer.markDirty()
        coalescer.flush()
    }

    /// Re-reads everything from the engine (Java `fullRefresh`).
    public func refresh() {
        if let q = engine.qualifier(withId: qualifier.id) { qualifier = q }
        makeRowSet()
        rebuild()
    }

    // MARK: Building the outline

    private func baseId(_ row: Row) -> String { "e\(row.elementId)" }

    private func visibleColumns() -> [Attribute] {
        tableAttributes.filter { a in
            a.id == qualifier.attributeForName || !settings.hiddenAttributeIds.contains(a.id)
        }
    }

    /// Java `framework.getSystemAttributeName` + the HTML header text.
    public func columnTitle(_ attribute: Attribute) -> String {
        if attribute.isSystem, QualifierStrings.has(attribute.name) {
            return QualifierStrings.string(attribute.name, language: options.language)
        }
        return attribute.name
    }

    private func editorKind(_ a: Attribute) -> CellEditorKind {
        guard a.attributeType.pluginName == "Core" else { return .dialog }
        switch a.attributeType.typeName {
        case "Text", "Double", "Long", "Currency", "Date": return .inline
        case "Boolean": return .checkbox
        case "Variant", "OtherElement": return .picker
        case "Hierarchical", "Icon": return .none
        default: return .dialog
        }
    }

    func rebuild() {
        guard !closed, rowSet?.root != nil else { return }
        normalizeTree()
        let attrs = visibleColumns()
        let typeNameAttribute = StandardAttributesPlugin.standardPluginIfPresent(engine).map {
            _ in StandardAttributesPlugin.attributeTypeNameAttribute(engine)
        }
        columns = attrs.map { a in
            let sample = AttributeDisplayRegistry.formatter(for: a.attributeType)
            let align: CellAlignment = (sample is NumberCellFormatter || sample is CurrencyCellFormatter
                || sample is PriceCellFormatter) ? .trailing : (sample is BooleanCellFormatter ? .center : .leading)
            let width = settings.columnWidths[a.id] ?? settings.legacyColumnWidths[a.name]
            return ElementTableColumn(id: a.id, title: columnTitle(a), typeName: a.attributeType.description,
                                      isNameColumn: a.id == qualifier.attributeForName, editorKind: editorKind(a),
                                      alignment: align, width: width)
        }
        // Tree
        nodeById = [:]
        if let h = settings.currentHierarchy {
            tree = groupNodes(rows: rowSet.allRows().filter { !options.hiddenElementIds.contains($0.elementId) },
                              attributes: h.attributes(in: qualifier.attributes), level: 0, parentId: "",
                              showBase: h.showBaseHierarchy)
        } else {
            tree = baseNodes(rowSet.root.children, parentId: nil)
        }
        if let s = viewSort { sortTree(&tree, attributeId: s.attributeId, ascending: s.ascending) }
        func index(_ nodes: [TreeNode], parent: TreeNode?) {
            for n in nodes {
                n.parent = parent
                nodeById[n.id] = n
                index(n.children, parent: n)
            }
        }
        index(tree, parent: nil)
        // Flatten
        var out: [ElementTableRow] = []
        func flatten(_ nodes: [TreeNode], depth: Int) {
            for n in nodes {
                let isExp = expanded.contains(n.id) && !n.children.isEmpty
                out.append(makeRow(n, depth: depth, expanded: isExp, attrs: attrs, typeNameAttribute: typeNameAttribute))
                if isExp { flatten(n.children, depth: depth + 1) }
            }
        }
        flatten(tree, depth: 0)
        rows = out
        let present = Set(nodeById.keys)
        let sel = selection.intersection(present)
        if sel != selection { selection = sel }
        if let l = leadSelection, !present.contains(l) { leadSelection = selection.first }
        if let lf = lastFound, nodeById[lf.id] !== lf { lastFound = nodeById[lf.id] }
        revision += 1
    }

    private func baseNodes(_ children: [Row], parentId: String?) -> [TreeNode] {
        children.compactMap { r in
            if options.hiddenElementIds.contains(r.elementId) { return nil }
            let id = parentId.map { $0 + "/e\(r.elementId)" } ?? "e\(r.elementId)"
            let n = TreeNode(id: id, row: r, groupText: nil)
            n.children = baseNodes(r.children, parentId: parentId == nil ? nil : id)
            return n
        }
    }

    /// Java GroupRootCreater.createChildren.
    private func groupNodes(rows: [Row], attributes: [Attribute], level: Int, parentId: String, showBase: Bool) -> [TreeNode] {
        if level >= attributes.count {
            return rows.map { r in
                let id = parentId + "/e\(r.elementId)"
                let n = TreeNode(id: id, row: r, groupText: nil)
                if showBase { n.children = baseNodes(r.children, parentId: id) }
                return n
            }
        }
        let a = attributes[level]
        struct Group { var key: String; var text: String; var sortValue: Any?; var rows: [Row] }
        var groups: [Group] = []
        func add(_ key: String, _ text: String, _ sortValue: Any?, _ row: Row) {
            if let i = groups.firstIndex(where: { $0.key == key }) { groups[i].rows.append(row) } else {
                groups.append(Group(key: key, text: text, sortValue: sortValue, rows: [row]))
            }
        }
        let empty = QualifierStrings.string("EmptyGroupNodeValue", language: options.language)
        for row in rows {
            if a.attributeType.description == "Core.ElementList", let e = row.element {
                let ids = ElementListPlugin.elements(engine, attribute: a, element: e)
                if ids.isEmpty { add("nil", empty, nil, row) }
                for id in ids {
                    let name = engine.element(withId: id)?.name ?? ""
                    add("e\(id)", name, name, row)
                }
            } else {
                let v = row.attribute(a)
                if v == nil { add("nil", empty, nil, row); continue }
                let d = AttributeDisplayRegistry.display(v, context: CellContext(engine: engine, attribute: a,
                                                                                element: row.element,
                                                                                language: options.language))
                let text = d.checkState.map { $0 ? "✓" : "✗" } ?? d.text
                add("v" + String(describing: v!), text, v, row)
            }
        }
        // Java GroupNode.compareTo: nil last; strings / non-comparables by collator.
        groups.sort { g1, g2 in
            guard let v1 = g1.sortValue else { return false }
            guard let v2 = g2.sortValue else { return true }
            if let d1 = JavaValue.double(v1), let d2 = JavaValue.double(v2), !(v1 is String) { return d1 < d2 }
            if let d1 = v1 as? Date, let d2 = v2 as? Date { return d1 < d2 }
            return StringCollator.compare(g1.text, g2.text) < 0
        }
        return groups.map { g in
            let id = parentId + "/g\(a.id):" + g.key
            let n = TreeNode(id: id, row: nil, groupText: g.text)
            n.children = groupNodes(rows: g.rows, attributes: attributes, level: level + 1, parentId: id, showBase: showBase)
            return n
        }
    }

    private func sortTree(_ nodes: inout [TreeNode], attributeId: Int, ascending: Bool) {
        guard let a = tableAttributes.first(where: { $0.id == attributeId }) else { return }
        let keyed = nodes.map { n -> (TreeNode, String) in
            if let r = n.row {
                return (n, AttributeDisplayRegistry.display(r.attribute(a), context: CellContext(
                    engine: engine, attribute: a, element: r.element, language: options.language)).text)
            }
            return (n, n.groupText ?? "")
        }
        nodes = keyed.sorted { x, y in
            let c = StringCollator.compare(x.1, y.1)
            return ascending ? c < 0 : c > 0
        }.map { $0.0 }
        for n in nodes { sortTree(&n.children, attributeId: attributeId, ascending: ascending) }
    }

    private func makeRow(_ n: TreeNode, depth: Int, expanded isExp: Bool, attrs: [Attribute],
                         typeNameAttribute: Attribute?) -> ElementTableRow {
        guard let r = n.row, let element = r.element else {
            var cells = [CellDisplay](repeating: .empty, count: attrs.count)
            if !cells.isEmpty { cells[0] = CellDisplay(text: n.groupText ?? "") }
            var check: Bool?
            if selectType == .check { check = allChecked(n) }
            return ElementTableRow(id: n.id, elementId: nil, depth: depth, code: "", isExpanded: isExp,
                                   hasChildren: !n.children.isEmpty, isGroup: true, cells: cells,
                                   editable: [Bool](repeating: false, count: attrs.count), checkState: check, iconId: nil)
        }
        var cells: [CellDisplay] = []
        var editable: [Bool] = []
        for a in attrs {
            let context = CellContext(engine: engine, attribute: a, element: element, language: options.language)
            let f = AttributeDisplayRegistry.formatter(for: a.attributeType)
            var d: CellDisplay
            if f is TypeNameCellFormatter {
                d = f.display(nil, context: context)
            } else {
                d = f.display(r.attribute(a), context: context)
            }
            if let t = typeNameAttribute, a == t, !d.text.isEmpty {
                // Java RowTreeTableComponent localised the "Attribute type" column of AttributesQualifier.
                let key = "AttributeType." + d.text
                if QualifierStrings.has(key) { d.text = QualifierStrings.string(key, language: options.language) }
            }
            cells.append(d)
            editable.append(isCellEditable(row: r, attribute: a))
        }
        let hp = r.hierarchicalPersistent
        let icon = (hp?.iconId).flatMap { $0 >= 0 ? $0 : nil }
        return ElementTableRow(id: n.id, elementId: element.id, depth: depth, code: r.code, isExpanded: isExp,
                               hasChildren: !n.children.isEmpty, isGroup: false, cells: cells, editable: editable,
                               checkState: selectType == .none ? nil : checkedElementIds.contains(element.id),
                               iconId: icon)
    }

    /// Java `RowTreeTableModel.isCellEditable`.
    private func isCellEditable(row: Row, attribute: Attribute) -> Bool {
        guard options.isEditable, editorKind(attribute) != .none else { return false }
        guard accessRules.canUpdateElement(row.elementId, attributeId: attribute.id) else { return false }
        return engine.calculateInfo(elementId: row.elementId, attributeId: attribute.id) == nil
    }

    private func allChecked(_ n: TreeNode) -> Bool {
        var any = false
        func walk(_ m: TreeNode) -> Bool {
            if let id = m.row?.elementId {
                any = true
                if !checkedElementIds.contains(id) { return false }
            }
            for c in m.children where !walk(c) { return false }
            return true
        }
        return walk(n) && any
    }

    // MARK: Queries

    /// The `Row` of an element (nil when not in this table).
    public func row(forElement id: Int) -> Row? { rowSet.findRow(id) }

    /// Raw attribute value of a cell (for editors).
    public func value(elementId: Int, attributeId: Int) -> Any? {
        guard let r = rowSet.findRow(elementId), let a = tableAttributes.first(where: { $0.id == attributeId }) else { return nil }
        return r.attribute(a)
    }

    /// The Attribute of a column.
    public func attribute(_ id: Int) -> Attribute? { tableAttributes.first { $0.id == id } }

    /// Selected element ids in display (pre-order) order, without duplicates.
    public var selectedElementIds: [Int] {
        var res: [Int] = []
        var seen = Set<Int>()
        func walk(_ nodes: [TreeNode]) {
            for n in nodes {
                if selection.contains(n.id), let id = n.row?.elementId, seen.insert(id).inserted { res.append(id) }
                walk(n.children)
            }
        }
        walk(tree)
        return res
    }

    /// True when a group node is part of the selection.
    public var selectionContainsGroups: Bool { selection.contains { nodeById[$0]?.row == nil } }

    /// Selects rows of the given elements (base-hierarchy ids), optionally revealing them.
    public func select(elementIds: [Int], reveal: Bool = true) {
        var ids: Set<String> = []
        for (id, n) in nodeById where n.row.map({ elementIds.contains($0.elementId) }) ?? false {
            ids.insert(id)
            if reveal { revealNode(n) }
        }
        selection = ids
        leadSelection = elementIds.first.flatMap { e in ids.first { nodeById[$0]?.row?.elementId == e } }
        if reveal { rebuild() }
    }

    private func revealNode(_ n: TreeNode) {
        var p = n.parent
        while let q = p { expanded.insert(q.id); p = q.parent }
    }

    /// All element ids in tree pre-order (including collapsed).
    public var allElementIds: [Int] { rowSet.allRows().map(\.elementId) }

    /// Java `getClipboardText()`: visible columns, tab separated, one line per selected row.
    public func clipboardText(rowIds: Set<String>? = nil) -> String {
        let ids = rowIds ?? selection
        var sb = ""
        for r in rows where ids.contains(r.id) {
            sb += r.cells.map(\.text).joined(separator: "\t")
            sb += "\n"
        }
        return sb
    }

    // MARK: Expansion

    public func setExpanded(_ rowId: String, _ value: Bool) {
        if value { expanded.insert(rowId) } else { expanded.remove(rowId) }
        rebuild()
    }

    public func toggleExpanded(_ rowId: String) { setExpanded(rowId, !expanded.contains(rowId)) }

    /// Java ExpandAllAction.
    public func expandAll() {
        expanded = Set(nodeById.values.filter { !$0.children.isEmpty }.map(\.id))
        rebuild()
    }

    /// Java CollapseAllAction.
    public func collapseAll() {
        expanded = []
        rebuild()
    }

    /// Java `setExpandedRows(int[])`: expands the rows at the given visible indexes, ascending.
    private func applySavedExpansion() {
        guard !settings.expandedRows.isEmpty || !settings.selectedRows.isEmpty else { return }
        for i in settings.expandedRows.sorted() where i < rows.count {
            expanded.insert(rows[i].id)
            rebuild()
        }
        selection = Set(settings.selectedRows.filter { $0 < rows.count }.map { rows[$0].id })
        leadSelection = settings.selectedRows.first.flatMap { $0 < rows.count ? rows[$0].id : nil }
    }

    // MARK: Settings

    /// Path of the settings stream, nil when settings are not persisted.
    public var settingsPath: String? {
        options.settingsViewClassName.map {
            TableViewSettings.path(viewClassName: $0, qualifierId: qualifier.id, prefix: options.settingsPrefix)
        }
    }

    /// Replaces the view settings (Table preferences OK) and refreshes.
    public func apply(settings newSettings: TableViewSettings) {
        let orderChanged = newSettings.attributesOrder != settings.attributesOrder
        settings = newSettings
        if orderChanged { makeRowSet() }
        rebuild()
    }

    /// Java `TableViewProperties.store` (on close / before file save).
    public func saveSettings() {
        guard let path = settingsPath, !(options.attributes ?? qualifier.attributes).isEmpty else { return }
        var s = settings
        s.expandedRows = rows.indices.filter { rows[$0].isExpanded }
        s.selectedRows = rows.indices.filter { selection.contains(rows[$0].id) }
        s.attributesOrder = columns.map(\.id)
        s.showFindPanel = isFindBarVisible
        s.store(engine: engine, path: path)
        settings = s
    }

    public func setColumnWidth(_ attributeId: Int, _ width: Double) {
        settings.columnWidths[attributeId] = width
        rebuild()
    }

    /// Moves a visible column (the name column stays first, as in Java).
    public func moveColumn(from: Int, to: Int) {
        var ids = columns.map(\.id)
        guard from > 0, to > 0, from < ids.count, to < ids.count else { return }
        let id = ids.remove(at: from)
        ids.insert(id, at: to)
        let hidden = tableAttributes.map(\.id).filter { !ids.contains($0) }
        settings.attributesOrder = ids + hidden
        makeRowSet()
        rebuild()
    }

    public func setColumnHidden(_ attributeId: Int, _ hidden: Bool) {
        settings.hiddenAttributeIds.removeAll { $0 == attributeId }
        if hidden { settings.hiddenAttributeIds.append(attributeId) }
        rebuild()
    }

    /// View-only sort (nil restores the stored order).
    public func setViewSort(attributeId: Int?, ascending: Bool = true) {
        viewSort = attributeId.map { ($0, ascending) }
        rebuild()
    }

    // MARK: Check marks (SelectableTableView / TableRowHeader)

    /// Java row-header click: toggles a row; on a group toggles all its rows; RADIO is exclusive.
    public func toggleCheck(_ rowId: String) {
        guard selectType != .none, let n = nodeById[rowId] else { return }
        if let id = n.row?.elementId {
            setChecked([id], !checkedElementIds.contains(id))
        } else if selectType == .check {
            var ids: [Int] = []
            func walk(_ m: TreeNode) { if let i = m.row?.elementId { ids.append(i) }; m.children.forEach(walk) }
            walk(n)
            setChecked(ids, !allChecked(n))
        }
    }

    /// Java `setSelectedRows(rows, b)`.
    public func setChecked(_ elementIds: [Int], _ value: Bool) {
        if selectType == .radio { checkedElementIds = [] }
        for id in elementIds {
            if value { checkedElementIds.insert(id) } else { checkedElementIds.remove(id) }
        }
        rebuild()
    }

    /// Changes the row-header marker mode (Java `setSelectType`); NONE clears the marks.
    public func setSelectType(_ type: SelectType) {
        options.selectType = type
        if type == .none { checkedElementIds = [] }
        rebuild()
    }

    /// Java `checkAll()`.
    public func checkAll() {
        guard selectType == .check else { return }
        checkedElementIds = Set(rowSet.allRows().map(\.elementId)).subtracting(options.hiddenElementIds)
        rebuild()
    }

    /// Java `uncheckAll()`.
    public func uncheckAll() {
        checkedElementIds = []
        rebuild()
    }

    /// Checked elements in tree order (Java `getSelectedRows` of the model).
    public var checkedElementIdsInOrder: [Int] { rowSet.allRows().map(\.elementId).filter { checkedElementIds.contains($0) } }

    // MARK: Find (Java RowTreeTable.find / findNext, FindPanel)

    /// Java `isStartSame`.
    public static func matches(_ name: String, _ query: String, considerWordsOrder: Bool) -> Bool {
        let lname = name.lowercased()
        let lq = query.lowercased()
        if considerWordsOrder { return lq.isEmpty || lname.contains(lq) }
        let seps = CharacterSet(charactersIn: "\"+-*/='` \t\n\r\u{000C}")
        let b = lname.components(separatedBy: seps).filter { !$0.isEmpty }
        let a = lq.components(separatedBy: seps).filter { !$0.isEmpty }
        return a.allSatisfy { t in b.contains { $0.hasPrefix(t) } }
    }

    private func preorder() -> [TreeNode] {
        var res: [TreeNode] = []
        func walk(_ ns: [TreeNode]) { for n in ns { res.append(n); walk(n.children) } }
        walk(tree)
        return res
    }

    private func nodeMatches(_ n: TreeNode, _ q: String) -> Bool {
        guard let r = n.row, let e = r.element else {
            return ElementTableModel.matches(n.groupText ?? "", q, considerWordsOrder: findConsiderWordsOrder)
        }
        for a in visibleColumns() {
            let d = AttributeDisplayRegistry.display(r.attribute(a), context: CellContext(
                engine: engine, attribute: a, element: e, language: options.language))
            if !d.text.isEmpty, ElementTableModel.matches(d.text, q, considerWordsOrder: findConsiderWordsOrder) {
                return true
            }
        }
        return false
    }

    /// Java `find`: searches from the first row. Returns true and selects/reveals the match.
    @discardableResult
    public func find(_ text: String? = nil) -> Bool {
        if let t = text { findText = t }
        lastFound = nil
        return findNext()
    }

    /// Java `findNext`: continues after the last match, wrapping around.
    @discardableResult
    public func findNext() -> Bool {
        let all = preorder()
        guard !all.isEmpty else { findFailed = true; return false }
        let start = lastFound.flatMap { lf in all.firstIndex { $0 === lf } } ?? -1
        for k in 1...all.count {
            let n = all[(start + k) % all.count]
            if nodeMatches(n, findText) {
                lastFound = n
                revealNode(n)
                selection = [n.id]
                leadSelection = n.id
                selectedColumn = columns.first?.id
                findFailed = false
                rebuild()
                return true
            }
        }
        findFailed = true
        return false
    }
}
