// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the AttributePreferenciesEditor implementations of
// com.ramussoft.gui.attribute: CurrencyAttributePlugin, VariantAttributePlugin +
// AttributeVariantPanel, OtherElementPlugin, ElementListPreferenciesEditor, TablePlugin +
// com.ramussoft.gui.qualifier.AttributeOrderEditPanel.

import Foundation
import Observation
import RamusCore
import RamusAttributes

// MARK: - Currency

/// Currency attribute preferences: "Attribute.CurrencyCode" combo — `ByDefault` then ISO codes.
@Observable
public final class CurrencyPreferencesEditor: AttributeTypePreferencesEditor {
    /// Codes offered after "ByDefault".
    public let currencyCodes: [String] = RamusCurrencyFormat.currencyCodes
    /// Selected code; nil = "ByDefault" (no property stored).
    public var selectedCode: String?

    public init() {}

    public func load(attribute: Attribute?, engine: Engine, accessRules: AccessRules?) {
        selectedCode = attribute.flatMap { CurrencyAttributeEditor.currencyCode(engine: engine, attribute: $0) }
        if let c = selectedCode, !currencyCodes.contains(c) { selectedCode = nil }
    }

    public var canApply: Bool { true }

    public func apply(attribute: Attribute, engine: Engine, accessRules: AccessRules?) {
        if let code = selectedCode {
            let p = CurrencyPropertyPersistent()
            p.attribute = attribute.id
            p.code = code
            engine.setAttributeValue(element: nil, attribute: attribute, value: p)
        } else {
            engine.setAttributeValue(element: nil, attribute: attribute, value: nil)
        }
    }
}

// MARK: - Variant

/// One editable variant (Java `VariantPropertyPersistent`).
public struct VariantOption: Equatable, Sendable, Identifiable {
    public var variantId: Int
    public var value: String
    public var id: Int { variantId }
    public init(variantId: Int, value: String) {
        self.variantId = variantId
        self.value = value
    }
}

/// Variant list preferences (`AttributeVariantPanel`): one-column table "AttributeVariant" with
/// buttons Add (`Action.AddVariant`), Remove (`Action.RemoveVariant`, asks
/// `DeleteActiveElementsDialog.Warning`), Move up/down (`Action.MoveVariantUp/Down`).
@Observable
public final class VariantPreferencesEditor: AttributeTypePreferencesEditor {
    public var variants: [VariantOption] = []
    /// Confirmation text the view must show before `remove(at:)`.
    public let removeConfirmationKey = "DeleteActiveElementsDialog.Warning"

    public init() {}

    public func load(attribute: Attribute?, engine: Engine, accessRules: AccessRules?) {
        guard let attribute = attribute else { variants = []; return }
        variants = VariantAttributeEditor.variants(engine: engine, attribute: attribute)
            .map { VariantOption(variantId: $0.variantId, value: $0.value ?? "") }
    }

    /// Adds an empty variant with id max+1; returns its index (start editing it).
    @discardableResult
    public func add() -> Int {
        let maxId = variants.map(\.variantId).max() ?? -1
        variants.append(VariantOption(variantId: maxId + 1, value: ""))
        return variants.count - 1
    }

    public func remove(at indices: IndexSet) {
        variants = variants.enumerated().filter { !indices.contains($0.offset) }.map(\.element)
    }

    public func rename(at index: Int, to value: String) {
        guard variants.indices.contains(index) else { return }
        variants[index].value = value
    }

    /// Java `moveUp(selectedRows)`; returns the new selection.
    @discardableResult
    public func moveUp(_ indices: [Int]) -> [Int] {
        let ids = indices.compactMap { variants.indices.contains($0) ? variants[$0].variantId : nil }
        for r in indices.sorted() where r > 0 && r < variants.count { variants.swapAt(r, r - 1) }
        return variants.indices.filter { ids.contains(variants[$0].variantId) }
    }

    /// Java `moveDown(selectedRows)`; returns the new selection.
    @discardableResult
    public func moveDown(_ indices: [Int]) -> [Int] {
        let ids = indices.compactMap { variants.indices.contains($0) ? variants[$0].variantId : nil }
        for r in indices.sorted().reversed() where r >= 0 && r < variants.count - 1 { variants.swapAt(r, r + 1) }
        return variants.indices.filter { ids.contains(variants[$0].variantId) }
    }

    public var canApply: Bool { true }

    public func apply(attribute: Attribute, engine: Engine, accessRules: AccessRules?) {
        let list: [Persistent] = variants.enumerated().map { i, v in
            let p = VariantPropertyPersistent()
            p.attribute = attribute.id
            p.variantId = v.variantId
            p.value = v.value
            p.position = i
            return p
        }
        engine.setAttributeValue(element: nil, attribute: attribute, value: list)
    }
}

// MARK: - OtherElement

/// Catalog item preferences: two combos side by side, "OtherElement.Qualifier" (all qualifiers;
/// locked when editing) and "OtherElement.Attribute" (attributes of the chosen qualifier).
@Observable
public final class OtherElementPreferencesEditor: AttributeTypePreferencesEditor {
    public private(set) var qualifiers: [Qualifier] = []
    public private(set) var attributes: [Attribute] = []
    public var selectedQualifierId: Int? {
        didSet { if oldValue != selectedQualifierId { reloadAttributes(keepSelection: false) } }
    }
    public var selectedAttributeId: Int?
    /// Java disabled the qualifier combo for an existing attribute.
    public private(set) var isQualifierLocked = false
    @ObservationIgnored private var engine: Engine?

    public init() {}

    public func load(attribute: Attribute?, engine: Engine, accessRules: AccessRules?) {
        self.engine = engine
        qualifiers = engine.qualifiers()
        isQualifierLocked = attribute != nil
        if let attribute = attribute,
           let p = engine.attributeValue(element: nil, attribute: attribute) as? OtherElementPropertyPersistent {
            selectedQualifierId = engine.qualifier(withId: p.qualifier)?.id
            reloadAttributes(keepSelection: false)
            // Java reloaded the combo after selecting, losing the stored attribute; kept here.
            if p.qualifierAttribute >= 0, attributes.contains(where: { $0.id == p.qualifierAttribute }) {
                selectedAttributeId = p.qualifierAttribute
            }
        } else {
            selectedQualifierId = qualifiers.first?.id
            reloadAttributes(keepSelection: false)
        }
    }

    private func reloadAttributes(keepSelection: Bool) {
        guard let engine = engine, let id = selectedQualifierId, let q = engine.qualifier(withId: id) else {
            attributes = []; selectedAttributeId = nil; return
        }
        attributes = q.attributes
        if !keepSelection || !attributes.contains(where: { $0.id == selectedAttributeId }) {
            selectedAttributeId = attributes.first?.id
        }
    }

    public var canApply: Bool { selectedQualifierId != nil && selectedAttributeId != nil }

    public func apply(attribute: Attribute, engine: Engine, accessRules: AccessRules?) {
        guard let q = selectedQualifierId, let a = selectedAttributeId else { return }
        let p = OtherElementPropertyPersistent()
        p.attribute = attribute.id
        p.qualifier = q
        p.qualifierAttribute = a
        engine.setAttributeValue(element: nil, attribute: attribute, value: p)
    }
}

// MARK: - ElementList

/// Projection preferences: "ElementList.Qualifier1" combo, "ElementList.Qualifier2" combo (both
/// locked when editing), "ElementList.Variants" text area (connection types, one per line).
@Observable
public final class ElementListPreferencesEditor: AttributeTypePreferencesEditor {
    /// Qualifiers the user may update (Java `canUpdateQualifier`).
    public private(set) var qualifiers: [Qualifier] = []
    public var qualifier1Id: Int?
    public var qualifier2Id: Int?
    public var connectionTypes: String = ""
    public private(set) var isLocked = false

    public init() {}

    public func load(attribute: Attribute?, engine: Engine, accessRules: AccessRules?) {
        qualifiers = engine.qualifiers().filter { accessRules?.canUpdateQualifier($0.id) ?? true }
        isLocked = attribute != nil
        if let attribute = attribute {
            let p = (engine.attributeValue(element: nil, attribute: attribute) as? ElementListPropertyPersistent) ?? ElementListPropertyPersistent()
            qualifier1Id = engine.qualifier(withId: p.qualifier1)?.id
            qualifier2Id = engine.qualifier(withId: p.qualifier2)?.id
            connectionTypes = p.connectionTypes ?? ""
        } else {
            qualifier1Id = qualifiers.first?.id
            qualifier2Id = qualifiers.first?.id
            connectionTypes = ""
        }
    }

    /// Both qualifiers set and different.
    public var canApply: Bool {
        guard let a = qualifier1Id, let b = qualifier2Id else { return false }
        return a != b
    }

    public func apply(attribute: Attribute, engine: Engine, accessRules: AccessRules?) {
        guard let a = qualifier1Id, let b = qualifier2Id else { return }
        let p = ElementListPropertyPersistent()
        p.attributeId = attribute.id
        p.qualifier1 = a
        p.qualifier2 = b
        p.connectionTypes = connectionTypes
        engine.setAttributeValue(element: nil, attribute: attribute, value: p)
    }
}

// MARK: - Table

/// One column of a Table attribute (Java `AttributeOrderEditPanel` row).
public struct TableColumnSetting: Equatable, Sendable, Identifiable {
    public var attributeId: Int
    public var name: String
    /// Column group header (nil = none).
    public var group: String?
    public var id: Int { attributeId }
}

/// Selectable attribute in the Table preferences "attributes" tab.
public struct TableAttributeCandidate: Equatable, Sendable, Identifiable {
    public var attributeId: Int
    public var name: String
    public var typeName: String
    public var isSelected: Bool
    public var id: Int { attributeId }
}

/// Table preferences: tab "attributes" (check the attributes that become columns; popup actions
/// CreateAttribute Cmd+NumPad+, Action.SortByName, DeleteAttribute Delete) and tab
/// "AttributesOrder" (Attribute | Group grid with MoveAttributeUp/Down).
@Observable
public final class TablePreferencesEditor: AttributeTypePreferencesEditor {
    public private(set) var candidates: [TableAttributeCandidate] = []
    /// Ordered columns (selected attributes).
    public private(set) var columns: [TableColumnSetting] = []
    @ObservationIgnored private var engine: Engine?
    @ObservationIgnored private var accessRules: AccessRules?
    @ObservationIgnored private var editedAttributeId: Int?
    public var language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage

    public init() {}

    public func load(attribute: Attribute?, engine: Engine, accessRules: AccessRules?) {
        self.engine = engine
        self.accessRules = accessRules
        editedAttributeId = attribute?.id
        var selectedIds: [Int] = []
        var groups: [Int: String] = [:]
        if let attribute = attribute, let q = StandardAttributesPlugin.tableQualifier(engine, forAttribute: attribute) {
            selectedIds = q.attributes.map(\.id)
            let list = (engine.attributeValue(element: nil, attribute: attribute) as? [TableGroupablePropertyPersistent]) ?? []
            for p in list where p.name != nil { groups[p.otherAttribute] = p.name }
        }
        refreshCandidates(selected: Set(selectedIds))
        columns = selectedIds.compactMap { id in
            candidates.first { $0.attributeId == id }.map { TableColumnSetting(attributeId: id, name: $0.name, group: groups[id]) }
        }
    }

    /// Re-reads the attribute list (after creating/deleting attributes), keeping the selection.
    public func refreshCandidates(selected: Set<Int>? = nil) {
        guard let engine = engine else { return }
        let sel = selected ?? Set(candidates.filter(\.isSelected).map(\.attributeId))
        let rs = RowSet(engine: engine, qualifier: StandardAttributesPlugin.attributesQualifier(engine), attributes: [], readOnly: true)
        defer { rs.close() }
        var res: [TableAttributeCandidate] = []
        for row in rs.allRows() {
            guard let e = row.element, let a = StandardAttributesPlugin.attribute(engine, element: e) else { continue }
            if a.id == editedAttributeId { continue }
            res.append(TableAttributeCandidate(attributeId: a.id, name: a.name,
                                               typeName: WorkspaceStrings.attributeTypeName(a.attributeType.description, language: language),
                                               isSelected: sel.contains(a.id)))
        }
        candidates = res
        syncColumns()
    }

    public func setSelected(_ attributeId: Int, _ selected: Bool) {
        guard let i = candidates.firstIndex(where: { $0.attributeId == attributeId }) else { return }
        candidates[i].isSelected = selected
        syncColumns()
    }

    /// Java `fillAttributes`: keeps order, appends new selections, drops deselected.
    private func syncColumns() {
        let selected = candidates.filter(\.isSelected)
        var res = columns.filter { c in selected.contains { $0.attributeId == c.attributeId } }
        for c in selected where !res.contains(where: { $0.attributeId == c.attributeId }) {
            res.append(TableColumnSetting(attributeId: c.attributeId, name: c.name, group: nil))
        }
        for i in res.indices { if let c = candidates.first(where: { $0.attributeId == res[i].attributeId }) { res[i].name = c.name } }
        columns = res
    }

    public func setGroup(_ group: String?, forColumn index: Int) {
        guard columns.indices.contains(index) else { return }
        let g = group?.trimmingCharacters(in: .whitespaces)
        columns[index].group = (g?.isEmpty ?? true) ? nil : group
    }

    /// Distinct existing group names (editable combo items).
    public var groupSuggestions: [String] {
        var res: [String] = []
        for c in columns { if let g = c.group, !g.isEmpty, !res.contains(g) { res.append(g) } }
        return res
    }

    @discardableResult
    public func moveUp(_ indices: [Int]) -> [Int] {
        var sel: [Int] = []
        for i in indices.sorted() where i > 0 && i < columns.count { columns.swapAt(i, i - 1); sel.append(i - 1) }
        return sel
    }

    @discardableResult
    public func moveDown(_ indices: [Int]) -> [Int] {
        var sel: [Int] = []
        for i in indices.sorted().reversed() where i + 1 < columns.count { columns.swapAt(i, i + 1); sel.append(i + 1) }
        return sel.sorted()
    }

    /// Popup action Action.SortByName: sorts the attributes qualifier (one undo step).
    public func sortAttributesByName() {
        guard let engine = engine else { return }
        let rs = RowSet(engine: engine, qualifier: StandardAttributesPlugin.attributesQualifier(engine), attributes: [])
        rs.startUserTransaction()
        rs.sortByName()
        rs.commitUserTransaction()
        rs.close()
        refreshCandidates()
    }

    /// Popup action DeleteAttribute (after `DeleteActiveElementsDialog.Warning` confirmation):
    /// one user transaction per attribute, as in Java.
    public func deleteAttributes(_ attributeIds: [Int]) {
        guard let engine = engine else { return }
        for id in attributeIds {
            withAttributeTransaction(engine) { engine.deleteAttribute(id: id) }
        }
        refreshCandidates()
    }

    public var canApply: Bool { !columns.isEmpty }

    public func apply(attribute: Attribute, engine: Engine, accessRules: AccessRules?) {
        let name = StandardAttributesPlugin.tableQualifierName(attribute)
        let qualifier: Qualifier
        if let q = engine.systemQualifier(named: name) { qualifier = q } else {
            qualifier = engine.createSystemQualifier()
            qualifier.name = name
        }
        let attributes = columns.compactMap { engine.attribute(withId: $0.attributeId) }
        qualifier.attributes = attributes
        qualifier.systemAttributes = [StandardAttributesPlugin.tableElementIdAttribute(engine)]
        engine.updateQualifier(qualifier)
        var list: [Persistent] = []
        for c in columns {
            guard let g = c.group else { continue }
            let p = TableGroupablePropertyPersistent()
            p.attribute = attribute.id
            p.name = g
            p.otherAttribute = c.attributeId
            list.append(p)
        }
        engine.setAttributeValue(element: nil, attribute: attribute, value: list)
    }
}
