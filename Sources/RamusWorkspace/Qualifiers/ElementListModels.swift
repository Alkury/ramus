// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.elist.{ElistView, ElistComponent,
// CreateOrEditElementListDialog, ElistTableTabView, ElistTableModel, ElistTable, ElistTablePanel,
// TopTablePanel, ElistTabView, ElistPanel} and com.ramussoft.gui.attribute.ElementListPreferenciesEditor.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// A projection (Core.ElementList attribute) linking the elements of two catalogs.
public struct ProjectionInfo: Identifiable, Equatable {
    public let id: Int
    public let name: String
    /// "Catalog 1" (left / rows; element1) and "Catalog 2" (right / columns; element2).
    public let qualifier1Id: Int
    public let qualifier2Id: Int
    /// "State variants" (one per line); empty = plain links (check boxes).
    public let variants: [String]
}

enum ProjectionSupport {
    static func property(_ engine: Engine, _ a: Attribute) -> ElementListPropertyPersistent {
        (engine.attributeValue(element: nil, attribute: a) as? ElementListPropertyPersistent) ?? ElementListPropertyPersistent()
    }

    static func variants(_ s: String?) -> [String] {
        (s ?? "").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    static func info(_ engine: Engine, _ a: Attribute) -> ProjectionInfo {
        let p = property(engine, a)
        return ProjectionInfo(id: a.id, name: a.name, qualifier1Id: p.qualifier1, qualifier2Id: p.qualifier2,
                              variants: variants(p.connectionTypes))
    }

    static func isProjection(_ a: Attribute) -> Bool { a.attributeType.description == "Core.ElementList" }
}

// MARK: - Projections list (ElistView / ElistComponent)

/// View-model of the "Projections" view (Java `ElistView` + `ElistComponent`).
@Observable
public final class ElementListsModel {
    public let engine: Engine
    public let accessRules: AccessRules
    public let language: QualifierLanguage
    /// All projections sorted by name (one column, header "Projection").
    public private(set) var items: [ProjectionInfo] = []
    public var selection: Set<Int> = []
    @ObservationIgnored private var listener: AttributeAdapter?
    @ObservationIgnored private var coalescer: EngineChangeCoalescer!

    public init(engine: Engine, accessRules: AccessRules, language: QualifierLanguage = .current) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        coalescer = EngineChangeCoalescer(engine: engine) { [weak self] in self?.reload() }
        let l = AttributeAdapter(attributeUpdated: { [weak self] _ in self?.coalescer.markDirty() },
                                 attributeCreated: { [weak self] _ in self?.coalescer.markDirty() },
                                 attributeDeleted: { [weak self] _ in self?.coalescer.markDirty() })
        listener = l
        engine.addAttributeListener(l)
        reload()
    }

    public func close() {
        if let l = listener { engine.removeAttributeListener(l) }
        listener = nil
        coalescer.close()
    }

    deinit { close() }

    public var title: String { QualifierStrings.string("ElementListView", language: language) }
    public var columnTitle: String { QualifierStrings.string("AttributeType.Core.ElementList", language: language) }
    public var toolbar: [QualifierAction?] { QualifierActions.elementLists }

    public func reload() {
        items = engine.attributes().filter(ProjectionSupport.isProjection).sorted().map { ProjectionSupport.info(engine, $0) }
        selection = selection.intersection(items.map(\.id))
    }

    public func isEnabled(_ action: QualifierAction) -> Bool {
        switch action {
        case .createElementList: return accessRules.canCreateAttribute()
        case .deleteElementList: return canDeleteSelection
        case .openElementList, .openElementListInTable, .elementListProperties: return !selection.isEmpty
        default: return false
        }
    }

    /// Java ElistComponent.canDeleteAttributes.
    public var canDeleteSelection: Bool {
        !selection.isEmpty && items.filter { selection.contains($0.id) }.allSatisfy {
            accessRules.canDeleteAttribute($0.id) && accessRules.canUpdateQualifier($0.qualifier1Id)
                && accessRules.canUpdateQualifier($0.qualifier2Id)
        }
    }

    /// Delete confirmation question ("Do you really want to delete active items?").
    public var deleteQuestion: String { QualifierStrings.string("DeleteActiveElementsDialog.Warning", language: language) }

    public func isRenamable(_ id: Int) -> Bool { accessRules.canUpdateAttribute(id) }

    /// In-place rename (F2 / slow click): one undo step.
    public func rename(_ id: Int, to name: String) {
        guard isRenamable(id), let a = engine.attribute(withId: id) else { return }
        performUserAction(engine) {
            a.name = name
            engine.updateAttribute(a)
        }
    }

    /// Java `deleteElements()`: removes each projection from both catalogs and deletes it (one undo step).
    public func deleteSelected() {
        guard canDeleteSelection else { return }
        let ids = items.filter { selection.contains($0.id) }
        performUserAction(engine) {
            for info in ids {
                for qid in [info.qualifier1Id, info.qualifier2Id] {
                    if let q = engine.qualifier(withId: qid), q.attributes.contains(where: { $0.id == info.id }) {
                        q.attributes.removeAll { $0.id == info.id }
                        engine.updateQualifier(q)
                    }
                }
                engine.deleteAttribute(id: info.id)
            }
        }
        selection = []
    }

    /// Create dialog (`attributeId == nil`) or edit dialog for a projection.
    public func preferences(for attributeId: Int? = nil) -> ElementListPreferencesModel {
        ElementListPreferencesModel(engine: engine, accessRules: accessRules, attributeId: attributeId, language: language)
    }
}

// MARK: - Create / edit dialog

/// Java `CreateOrEditElementListDialog` + `ElementListPreferenciesEditor`.
@Observable
public final class ElementListPreferencesModel {
    public struct CatalogChoice: Identifiable, Equatable {
        public let id: Int
        public let name: String
    }

    public let engine: Engine
    public let accessRules: AccessRules
    public let language: QualifierLanguage
    public let attributeId: Int?
    /// "Projection Name".
    public var name: String
    /// "Catalog 1" / "Catalog 2" (locked when editing).
    public var qualifier1Id: Int?
    public var qualifier2Id: Int?
    /// "State variants": free text, one variant per line.
    public var variantsText: String
    /// Catalogs offered (those the user may update).
    public let catalogs: [CatalogChoice]

    public init(engine: Engine, accessRules: AccessRules, attributeId: Int?, language: QualifierLanguage = .current) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        self.attributeId = attributeId
        catalogs = engine.qualifiers().filter { accessRules.canUpdateQualifier($0.id) }.map { CatalogChoice(id: $0.id, name: $0.name) }
        if let id = attributeId, let a = engine.attribute(withId: id) {
            let p = ProjectionSupport.property(engine, a)
            name = a.name
            qualifier1Id = p.qualifier1 >= 0 ? p.qualifier1 : nil
            qualifier2Id = p.qualifier2 >= 0 ? p.qualifier2 : nil
            variantsText = p.connectionTypes ?? ""
        } else {
            name = ""
            variantsText = ""
        }
    }

    public var isEditMode: Bool { attributeId != nil }
    /// Catalog combos are disabled in edit mode.
    public var catalogsLocked: Bool { isEditMode }
    public var title: String { QualifierStrings.string("CreateElementListDialog.Title", language: language) }

    /// Java `canApply`: both catalogs chosen and different; else "Some needed preferences are not set".
    public func validate() -> String? {
        guard let a = qualifier1Id, let b = qualifier2Id, a != b else {
            return QualifierStrings.string("SomeNeededPreferenciesAreNotSeted", language: language)
        }
        return nil
    }

    /// Java OK: creates/updates the attribute, its property and adds it to both catalogs (only if
    /// missing — Java added it again in edit mode). One undo step. Returns the attribute.
    @discardableResult
    public func save() -> Attribute? {
        guard validate() == nil, let q1 = qualifier1Id, let q2 = qualifier2Id else { return nil }
        return performUserAction(engine) {
            let a = attributeId.flatMap { engine.attribute(withId: $0) }
                ?? engine.createAttribute(AttributeType(pluginName: "Core", typeName: "ElementList", isComparable: false))
            a.name = name
            let p = ElementListPropertyPersistent()
            p.attributeId = a.id
            p.qualifier1 = q1
            p.qualifier2 = q2
            p.connectionTypes = variantsText
            engine.setAttributeValue(element: nil, attribute: a, value: p)
            engine.updateAttribute(a)
            for qid in [q1, q2] {
                if let q = engine.qualifier(withId: qid), !q.attributes.contains(a) {
                    q.attributes.append(a)
                    engine.updateQualifier(q)
                }
            }
            return a
        }
    }
}

// MARK: - Matrix ("Open Projection in Table")

/// One header item of the matrix (a catalog element; trees are always fully expanded).
public struct ProjectionHeaderItem: Identifiable, Equatable {
    public let id: Int
    public let name: String
    public let code: String
    public let depth: Int
    public let hasChildren: Bool
    /// Custom icon (`HierarchicalPersistent.iconId`).
    public let iconId: Int?
}

/// One matrix cell.
public struct ProjectionCell: Equatable {
    public let isLinked: Bool
    /// The chosen variant (nil/empty = plain link).
    public let connectionType: String?
    public let isEditable: Bool
    /// Display: check box state (no variants) or the variant text.
    public var text: String { connectionType ?? "" }
}

/// View-model of the projection matrix (Java `ElistTableTabView` + `ElistTableModel`): rows are
/// the elements of "Catalog 1", columns the elements of "Catalog 2" (`isReverted` swaps them).
@Observable
public final class ElementListModel {
    public let engine: Engine
    public let accessRules: AccessRules
    public let language: QualifierLanguage
    public private(set) var attribute: Attribute
    public private(set) var info: ProjectionInfo
    /// Java revert toggle (not persisted for the matrix).
    public var isReverted = false {
        didSet { if isReverted != oldValue { reload() } }
    }
    public private(set) var rowItems: [ProjectionHeaderItem] = []
    public private(set) var columnItems: [ProjectionHeaderItem] = []
    /// True when the projection has no variants (cells are check boxes); else pickers with
    /// "" + the variants.
    public var showsCheckboxes: Bool { info.variants.isEmpty }
    /// Picker items (first is "" = no link).
    public var pickerItems: [String] { [""] + info.variants }
    public private(set) var isDeleted = false
    /// Java CELL_BORDER: cell size / row height (points).
    public static let cellSize: Double = 20

    @ObservationIgnored private var links: [Int: [ElementListPersistent]] = [:]
    @ObservationIgnored private var rs1: RowSet?
    @ObservationIgnored private var rs2: RowSet?
    @ObservationIgnored private var coalescer: EngineChangeCoalescer!
    @ObservationIgnored private var valueListener: ElementAttributeAdapter?
    @ObservationIgnored private var attributeListener: AttributeAdapter?
    @ObservationIgnored private var closed = false

    public init(engine: Engine, accessRules: AccessRules, attribute: Attribute, language: QualifierLanguage = .current) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        self.attribute = attribute
        info = ProjectionSupport.info(engine, attribute)
        coalescer = EngineChangeCoalescer(engine: engine) { [weak self] in self?.reload() }
        let vl = ElementAttributeAdapter { [weak self] e in
            guard let self = self else { return }
            if e.attribute?.id == self.attribute.id || e.attribute == StandardAttributesPlugin.hierarchicalAttribute(engine)
                || e.attribute.map({ a in [self.q1?.attributeForName, self.q2?.attributeForName].contains(a.id) }) == true {
                self.coalescer.markDirty()
            }
        }
        valueListener = vl
        engine.addElementAttributeListener(vl, qualifier: nil)
        let al = AttributeAdapter(attributeUpdated: { [weak self] e in
            guard let self = self, let a = e.newValue as? Attribute ?? e.attribute, a.id == self.attribute.id else { return }
            self.coalescer.markDirty()
        }, attributeDeleted: { [weak self] e in
            guard let self = self, (e.oldValue as? Attribute ?? e.attribute)?.id == self.attribute.id else { return }
            self.isDeleted = true
        })
        attributeListener = al
        engine.addAttributeListener(al)
        reload()
    }

    public func close() {
        guard !closed else { return }
        closed = true
        if let l = valueListener { engine.removeElementAttributeListener(l, qualifier: nil) }
        if let l = attributeListener { engine.removeAttributeListener(l) }
        coalescer.close()
    }

    deinit { close() }

    private var q1: Qualifier? { engine.qualifier(withId: info.qualifier1Id) }
    private var q2: Qualifier? { engine.qualifier(withId: info.qualifier2Id) }

    public var title: String { attribute.name }

    private static func headers(_ engine: Engine, _ q: Qualifier?) -> [ProjectionHeaderItem] {
        guard let q = q else { return [] }
        let nameAttr = q.attributes.first { $0.id == q.attributeForName } ?? q.attributes.first
        let rs = RowSet(engine: engine, qualifier: q, attributes: nameAttr.map { [$0] } ?? [], readOnly: true)
        defer { rs.close() }
        return rs.allRows().map { r in
            let name: String
            if let a = nameAttr, a.id != q.attributeForName { name = r.attribute(a).map { "\($0)" } ?? "" } else { name = r.name }
            var depth = 0
            var p = r.parent
            while let x = p, x.parent != nil { depth += 1; p = x.parent }
            return ProjectionHeaderItem(id: r.elementId, name: name, code: r.code, depth: depth, hasChildren: r.childCount > 0,
                                        iconId: r.hierarchicalPersistent?.iconId.flatMap { $0 >= 0 ? $0 : nil })
        }
    }

    /// Re-reads headers and links.
    public func reload() {
        guard !closed else { return }
        if let a = engine.attribute(withId: attribute.id) { attribute = a } else { isDeleted = true; return }
        info = ProjectionSupport.info(engine, attribute)
        let left = Self.headers(engine, q1)
        let top = Self.headers(engine, q2)
        rowItems = isReverted ? top : left
        columnItems = isReverted ? left : top
        links = [:]
        for h in left {
            if let e = engine.element(withId: h.id) {
                links[h.id] = (engine.attributeValue(element: e, attribute: attribute) as? [ElementListPersistent]) ?? []
            }
        }
    }

    /// (element1 of Catalog 1, element2 of Catalog 2) for a matrix position.
    private func pair(row: Int, column: Int) -> (Int, Int) { isReverted ? (column, row) : (row, column) }

    /// Java `getValueAt`: the link between the row and column elements.
    public func cell(rowElementId: Int, columnElementId: Int) -> ProjectionCell {
        let (e1, e2) = pair(row: rowElementId, column: columnElementId)
        let link = links[e1]?.first { $0.element2Id == e2 }
        return ProjectionCell(isLinked: link != nil, connectionType: link?.connectionType,
                              isEditable: isEditable(rowElementId: rowElementId, columnElementId: columnElementId))
    }

    /// Java `isCellEditable`.
    public func isEditable(rowElementId: Int, columnElementId: Int) -> Bool {
        accessRules.canUpdateElement(rowElementId, attributeId: attribute.id)
            && accessRules.canUpdateElement(columnElementId, attributeId: attribute.id)
    }

    /// Check box edit: adds or removes the plain link (one undo step).
    public func setLinked(rowElementId: Int, columnElementId: Int, _ linked: Bool) {
        setConnection(rowElementId: rowElementId, columnElementId: columnElementId, linked ? .some(nil) : nil)
    }

    /// Picker edit: "" / nil removes the link, a variant sets it (matched on the element pair;
    /// Java matched on pair + variant and so duplicated links when the variant changed).
    public func setVariant(rowElementId: Int, columnElementId: Int, _ variant: String?) {
        if let v = variant, !v.isEmpty {
            setConnection(rowElementId: rowElementId, columnElementId: columnElementId, .some(v))
        } else {
            setConnection(rowElementId: rowElementId, columnElementId: columnElementId, nil)
        }
    }

    /// `type == nil`: remove; `.some(x)`: link with connection type x (nil = plain).
    private func setConnection(rowElementId: Int, columnElementId: Int, _ type: String??) {
        guard isEditable(rowElementId: rowElementId, columnElementId: columnElementId) else { return }
        let (e1, e2) = pair(row: rowElementId, column: columnElementId)
        guard let element1 = engine.element(withId: e1) else { return }
        var list = (engine.attributeValue(element: element1, attribute: attribute) as? [ElementListPersistent]) ?? []
        let index = list.firstIndex { $0.element1Id == e1 && $0.element2Id == e2 }
        if let t = type {
            if let i = index {
                if list[i].connectionType == t { return }
                // Changing only the connection type of a stored link is not persisted by the
                // engine's update path (MANY_TO_MANY row keyed by its fields): delete + insert.
                list.remove(at: i)
                let removed = list
                let p = ElementListPersistent(element1Id: e1, element2Id: e2)
                p.connectionType = t
                list.append(p)
                performUserAction(engine) {
                    engine.setAttributeValue(element: element1, attribute: attribute, value: removed as [Persistent])
                    engine.setAttributeValue(element: element1, attribute: attribute, value: list as [Persistent])
                }
                return
            } else {
                let p = ElementListPersistent(element1Id: e1, element2Id: e2)
                p.connectionType = t
                list.append(p)
            }
        } else {
            guard let i = index else { return }
            list.remove(at: i)
        }
        performUserAction(engine) {
            engine.setAttributeValue(element: element1, attribute: attribute, value: list as [Persistent])
        }
    }

    /// Ids linked to an element (either side).
    public func linkedIds(of elementId: Int) -> [Int] {
        guard let e = engine.element(withId: elementId) else { return [] }
        return ElementListPlugin.elements(engine, attribute: attribute, element: e)
    }
}

// MARK: - Two trees ("Open Projection")

/// View-model of the two-tree projection view (Java `ElistTabView` + two `ElistPanel`s): the
/// Catalog 1 tree, a canvas with link lines, the Catalog 2 tree. Clicking (radio) an element in
/// one tree makes that side the master; the other tree shows check boxes of its links, toggling
/// them edits the master's links.
@Observable
public final class ElementListLinkModel {
    public enum Side: String, Sendable { case left, right }
    public enum LineColor: String, Sendable { case black, blue, red }
    /// A line of the canvas, from a left-tree element to a right-tree element. `lightened` when
    /// the end row is hidden in a collapsed branch (drawn to the visible ancestor, colour lightened).
    public struct Line: Equatable {
        public let leftElementId: Int
        public let rightElementId: Int
        public let color: LineColor
    }

    public static let settingsPathPrefix = "/user/gui/element-list/view/com.ramussoft.gui.elist.ElistTabView"

    public let engine: Engine
    public let accessRules: AccessRules
    public private(set) var attribute: Attribute
    public private(set) var info: ProjectionInfo
    /// Trees (columns = the catalog's attributes; the projection column hidden by default).
    public let left: ElementTableModel
    public let right: ElementTableModel
    /// Side whose radio-selected element is being edited (Java `unique`).
    public private(set) var master: Side?
    /// Java Revert toggle: Catalog 2 shown on the left (persisted as `REVERT`).
    public var isReverted: Bool {
        didSet { if isReverted != oldValue { storeSettings() } }
    }
    /// Java read-only rule (both selection types NONE).
    public let isReadOnly: Bool

    public init(engine: Engine, accessRules: AccessRules, attribute: Attribute, language: QualifierLanguage = .current) {
        self.engine = engine
        self.accessRules = accessRules
        self.attribute = attribute
        let info = ProjectionSupport.info(engine, attribute)
        self.info = info
        let ro = !(accessRules.canUpdateAttribute(qualifierId: info.qualifier1Id, attributeId: attribute.id)
            && accessRules.canUpdateAttribute(qualifierId: info.qualifier2Id, attributeId: attribute.id))
        isReadOnly = ro
        func side(_ qid: Int, _ prefix: String) -> ElementTableModel {
            let q = engine.qualifier(withId: qid) ?? Qualifier(id: qid)
            let m = ElementTableModel(engine: engine, accessRules: accessRules, qualifier: q,
                                      options: .init(settingsViewClassName: "com.ramussoft.gui.elist.ElistPanel",
                                                     settingsPrefix: prefix + String(attribute.id), isEditable: false,
                                                     selectType: ro ? .none : .radio, language: language))
            if m.settings.hiddenAttributeIds.isEmpty && m.settingsPath.map({ engine.properties(path: $0).isEmpty }) ?? true {
                m.setColumnHidden(attribute.id, true)
            }
            return m
        }
        left = side(info.qualifier1Id, "left")
        right = side(info.qualifier2Id, "right")
        isReverted = engine.properties(path: Self.settingsPathPrefix + String(attribute.id) + ".xml")["REVERT"] == "true"
    }

    public func close() {
        left.close()
        right.close()
    }

    public var title: String { attribute.name }

    private func storeSettings() {
        var p = engine.properties(path: Self.settingsPathPrefix + String(attribute.id) + ".xml")
        p["REVERT"] = isReverted ? "true" : "false"
        engine.setProperties(path: Self.settingsPathPrefix + String(attribute.id) + ".xml", p)
    }

    private func model(_ s: Side) -> ElementTableModel { s == .left ? left : right }
    private func other(_ s: Side) -> Side { s == .left ? .right : .left }

    private func links(of elementId: Int) -> [Int] {
        guard let e = engine.element(withId: elementId) else { return [] }
        return ElementListPlugin.elements(engine, attribute: attribute, element: e)
    }

    /// Java `changeSelection` for a click on the radio of `elementId` in `side` (nil = cleared).
    public func selectMaster(_ side: Side, elementId: Int?) {
        guard !isReadOnly else { return }
        let m = model(side)
        let o = model(other(side))
        if master == nil || master == side {
            if let id = elementId {
                master = side
                m.setChecked([id], true)
                setSelectType(o, .check)
                o.uncheckAll()
                o.setChecked(links(of: id), true)
            } else {
                master = nil
                m.uncheckAll()
                o.uncheckAll()
                setSelectType(o, .radio)
            }
        }
    }

    private func setSelectType(_ m: ElementTableModel, _ t: SelectType) { m.setSelectType(t) }

    /// Toggles the check of `elementId` in the non-master side: adds/removes the master's link
    /// (one undo step). Reverts when the master element may not be updated.
    public func toggleLink(elementId: Int) {
        guard let ms = master, let mid = model(ms).checkedElementIds.first, let me = engine.element(withId: mid) else { return }
        let o = model(other(ms))
        let linked = o.checkedElementIds.contains(elementId)
        guard accessRules.canUpdateElement(mid, attributeId: attribute.id) else { return }
        var list = (engine.attributeValue(element: me, attribute: attribute) as? [ElementListPersistent]) ?? []
        let (e1, e2) = ms == .left ? (mid, elementId) : (elementId, mid)
        if linked {
            list.removeAll { $0.element1Id == e1 && $0.element2Id == e2 }
        } else if !list.contains(where: { $0.element1Id == e1 && $0.element2Id == e2 }) {
            list.append(ElementListPersistent(element1Id: e1, element2Id: e2))
        }
        performUserAction(engine) { engine.setAttributeValue(element: me, attribute: attribute, value: list as [Persistent]) }
        o.uncheckAll()
        o.setChecked(links(of: mid), true)
    }

    /// Lines to draw between the trees (Java comp.paint): with a master, black lines from it to
    /// each linked element; otherwise the links of the left selection (blue) and of the right
    /// selection (red).
    public var lines: [Line] {
        func make(_ fromSide: Side, _ id: Int, _ color: LineColor) -> [Line] {
            links(of: id).map { fromSide == .left ? Line(leftElementId: id, rightElementId: $0, color: color)
                : Line(leftElementId: $0, rightElementId: id, color: color) }
        }
        if let ms = master, let mid = model(ms).checkedElementIds.first { return make(ms, mid, .black) }
        var res: [Line] = []
        for id in left.selectedElementIds { res += make(.left, id, .blue) }
        for id in right.selectedElementIds { res += make(.right, id, .red) }
        return res
    }

    /// Lightens a colour channel for lines to collapsed rows (Java `255-(255-c)/4`).
    public static func lighten(_ channel: Int) -> Int { 255 - (255 - channel) / 4 }
}
