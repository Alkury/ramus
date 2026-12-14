// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.attribute.AttributePullView (the
// "Attributes" view: tree table of the attributes qualifier with name and type columns).

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// One row of the Attributes view.
public struct AttributeListRow: Equatable, Sendable, Identifiable {
    /// Element of the attributes qualifier.
    public var elementId: Int
    public var attributeId: Int?
    public var name: String
    public var typeKey: String
    /// Localised type ("AttributeType.<type>"; Java showed "Anknown attribute type" for none).
    public var typeName: String
    /// Hierarchical code ("1", "1.2").
    public var code: String
    public var depth: Int
    public var hasChildren: Bool
    public var id: Int { elementId }
}

/// Model of the "Attributes" unique view (id `AttributePullView`, workspace
/// `Workspace.Qualifiers`, default position WEST). Columns "AttributeName" (editable) and
/// "AttributeTypeName" (read only). Actions in toolbar and popup order:
/// `CreateAttribute` (Cmd+NumPad+, table/add.png), `Action.SortByName` (table/sort-incr.png),
/// `DeleteAttribute` (Delete, table/delete.png, asks `DeleteActiveElementsDialog.Warning`),
/// separator, `AttributePreferencies` (preferencies.png; also on double click).
@Observable
public final class AttributeListModel {
    public let engine: Engine
    public let accessRules: AccessRules?
    public let language: WorkspaceLanguage

    public private(set) var rows: [AttributeListRow] = []
    /// Selected element ids (rows).
    public var selection: Set<Int> = []

    @ObservationIgnored private var rowSet: RowSet?
    @ObservationIgnored private var listeners: EngineListenerBag
    @ObservationIgnored private let attributesQualifier: Qualifier

    public init(engine: Engine, accessRules: AccessRules? = nil, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        attributesQualifier = StandardAttributesPlugin.attributesQualifier(engine)
        listeners = EngineListenerBag(engine: engine)
        rowSet = RowSet(engine: engine, qualifier: attributesQualifier,
                        attributes: [StandardAttributesPlugin.attributeNameAttribute(engine),
                                     StandardAttributesPlugin.attributeTypeNameAttribute(engine)])
        // Registered after the RowSet's own listeners, so the rows are already updated.
        listeners.onElement(qualifier: attributesQualifier, created: { [weak self] _ in self?.reload() },
                            deleted: { [weak self] _ in self?.reload() })
        listeners.onElementAttributeChanged(qualifier: attributesQualifier) { [weak self] _ in self?.reload() }
        listeners.onAttribute(created: { [weak self] _ in self?.reload() }, updated: { [weak self] _ in self?.reload() },
                              deleted: { [weak self] _ in self?.reload() })
        reload()
    }

    /// Java `FULL_REFRESH`.
    public func reload() {
        guard let rs = rowSet else { rows = []; return }
        var res: [AttributeListRow] = []
        func add(_ row: Row, depth: Int) {
            let attribute = row.element.flatMap { StandardAttributesPlugin.attribute(engine, element: $0) }
            let typeKey = attribute?.attributeType.description ?? (row.attribute(at: 1).map { String(describing: $0) } ?? "")
            let typeName = typeKey.isEmpty ? "Anknown attribute type"
                : WorkspaceStrings.attributeTypeName(typeKey, language: language)
            res.append(AttributeListRow(elementId: row.elementId, attributeId: attribute?.id,
                                        name: (row.attribute(at: 0) as? String) ?? attribute?.name ?? row.name,
                                        typeKey: typeKey, typeName: typeName, code: row.code, depth: depth,
                                        hasChildren: row.childCount > 0))
            for c in row.children { add(c, depth: depth + 1) }
        }
        for r in rs.root?.children ?? [] { add(r, depth: 0) }
        rows = res
        selection = selection.filter { id in res.contains { $0.elementId == id } }
    }

    private var selectedRows: [AttributeListRow] { rows.filter { selection.contains($0.elementId) } }

    // MARK: Enablement (Java refreshActions)

    public var canCreate: Bool { accessRules?.canCreateAttribute() ?? true }

    public var canDelete: Bool {
        let sel = selectedRows
        if sel.isEmpty { return false }
        for r in sel {
            if r.hasChildren { return false }
            guard let id = r.attributeId else { continue }
            if !(accessRules?.canDeleteAttribute(id) ?? true) { return false }
        }
        return true
    }

    public var canEditPreferences: Bool {
        let sel = selectedRows
        if sel.isEmpty { return false }
        for r in sel {
            guard let id = r.attributeId else { continue }
            if !(accessRules?.canUpdateAttribute(id) ?? true) { return false }
        }
        return true
    }

    // MARK: Actions

    /// `CreateAttribute`: model for the dialog (with qualifier set panel).
    public func makeCreateAttributeModel() -> AttributePreferencesModel {
        AttributePreferencesModel(engine: engine, accessRules: accessRules, attribute: nil, showsQualifierSelection: true, language: language)
    }

    /// `AttributePreferencies` / double click: model for the first selected row.
    public func makePreferencesModel(forRow elementId: Int? = nil) -> AttributePreferencesModel? {
        let id = elementId ?? selectedRows.first?.elementId
        guard let row = rows.first(where: { $0.elementId == id }), let aid = row.attributeId,
              let attribute = engine.attribute(withId: aid) else { return nil }
        return AttributePreferencesModel(engine: engine, accessRules: accessRules, attribute: attribute,
                                         showsQualifierSelection: true, language: language)
    }

    /// Confirmation text shown before `deleteSelected()`.
    public var deleteConfirmationMessage: String {
        WorkspaceStrings.string("DeleteActiveElementsDialog.Warning", language: language)
    }

    /// `DeleteAttribute`: one user transaction per attribute (as Java).
    public func deleteSelected() {
        for r in selectedRows {
            guard let id = r.attributeId else { continue }
            withAttributeTransaction(engine) { engine.deleteAttribute(id: id) }
        }
        selection = []
        reload()
    }

    /// `Action.SortByName`: one undo step.
    public func sortByName() {
        guard let rs = rowSet else { return }
        rs.startUserTransaction()
        rs.sortByName()
        rs.commitUserTransaction()
        reload()
    }

    /// Inline rename (column 0).
    public func rename(elementId: Int, to name: String) {
        guard let row = rows.first(where: { $0.elementId == elementId }), let aid = row.attributeId,
              let attribute = engine.attribute(withId: aid) else { return }
        guard accessRules?.canUpdateAttribute(aid) ?? true else { return }
        withAttributeTransaction(engine) {
            attribute.name = name
            engine.updateAttribute(attribute)
        }
        reload()
    }

    public func close() {
        listeners.removeAll()
        rowSet?.close()
        rowSet = nil
    }
}
