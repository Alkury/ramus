// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.qualifier.{QualifierView, QualifierPlugin
// ("OpenQualifier"/"CloseQualifier" handling)}.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// View-model of the "Catalogs" tree (Java `QualifierView`): the elements of the system
/// `QualifiersQualifier`; every leaf is a user qualifier (catalog), rows with children are folders.
///
/// Creating a row creates a catalog (StandardAttributesPlugin), deleting a leaf deletes the
/// catalog, renaming renames it. All element-table intents are available through `table`.
@Observable
public final class QualifierTreeModel {
    /// The underlying tree-table over `QualifiersQualifier` (columns: Name + the extra attributes
    /// configured in Tools > "Additional attributes for catalog").
    public let table: ElementTableModel
    public let engine: Engine
    public let accessRules: AccessRules
    public let language: QualifierLanguage

    /// Java "CloseQualifier": a catalog's open tab must close (it became a folder or was converted).
    @ObservationIgnored public var onCloseQualifier: ((Int) -> Void)?

    public init(engine: Engine, accessRules: AccessRules, language: QualifierLanguage = .current) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
        let name = StandardAttributesPlugin.attributeNameAttribute(engine)
        let attrs = [name] + qq.attributes.filter { $0 != name }
        table = ElementTableModel(engine: engine, accessRules: accessRules, qualifier: qq,
                                  options: .init(settingsViewClassName: TableViewSettings.qualifierViewClassName,
                                                 language: language, attributes: attrs, isCatalogTab: false))
        // Java QualifierView row creater: a catalog may receive children only if it already has
        // children or its catalog has no elements.
        table.canAddChild = { [unowned engine] row in
            if row.childCount > 0 { return true }
            guard let e = row.element, let id = StandardAttributesPlugin.qualifierId(engine, element: e) else { return true }
            return engine.elementCount(qualifierId: id) == 0
        }
        table.onRowBecameParent = { [weak self] parent in
            guard let self = self, let e = parent.element,
                  let id = StandardAttributesPlugin.qualifierId(self.engine, element: e) else { return }
            self.onCloseQualifier?(id)
        }
    }

    public convenience init(document: RamusDocument, language: QualifierLanguage = .current) {
        self.init(engine: document.engine, accessRules: document.accessRules, language: language)
    }

    public func close() { table.close() }

    // MARK: Queries

    public var rows: [ElementTableRow] { table.rows }

    /// The catalog an element of the tree stands for.
    public func qualifier(forElement id: Int) -> Qualifier? {
        guard let e = engine.element(withId: id) else { return nil }
        return StandardAttributesPlugin.qualifier(engine, element: e)
    }

    /// The tree element of a catalog.
    public func elementId(forQualifier id: Int) -> Int? { StandardAttributesPlugin.element(engine, qualifierId: id)?.id }

    /// Leaf rows are catalogs that can be opened.
    public func isCatalog(elementId: Int) -> Bool { (table.row(forElement: elementId)?.childCount ?? 1) == 0 }

    /// Java OpenQualifierAction / double-click: the selected leaf catalogs (folders are ignored).
    public func catalogsToOpen() -> [Qualifier] {
        table.selectedElementIds.filter { isCatalog(elementId: $0) }.compactMap { qualifier(forElement: $0) }
    }

    // MARK: Enablement (Java QualifierView.refreshActions)

    public var toolbar: [QualifierAction?] { QualifierActions.catalogTree }

    public func isEnabled(_ action: QualifierAction) -> Bool {
        let ids = table.selectedElementIds
        switch action {
        case .openQualifier:
            guard let lead = table.leadSelection.flatMap({ id in table.rows.first { $0.id == id }?.elementId }) ?? ids.first
            else { return false }
            return isCatalog(elementId: lead)
        case .qualifierPreferences:
            return !ids.isEmpty
        case .convertQualifierToElements:
            guard ids.count == 1, let row = table.row(forElement: ids[0]), row.childCount > 0 else { return false }
            return leafCatalogs(row).allSatisfy { accessRules.canUpdateQualifier($0.id) }
        case .deleteElement:
            guard table.isEnabled(.deleteElement) else { return false }
            return ids.allSatisfy { id in
                guard let q = qualifier(forElement: id) else { return engine.element(withId: id) != nil }
                return accessRules.canDeleteQualifier(q.id)
            }
        case .joinElements, .setElementQualifier, .tablePreferences, .elementsToQualifier:
            return false
        default:
            return table.isEnabled(action)
        }
    }

    private func leafCatalogs(_ row: Row) -> [Qualifier] {
        var res: [Qualifier] = []
        func walk(_ r: Row) {
            if r.childCount == 0, let e = r.element, let q = StandardAttributesPlugin.qualifier(engine, element: e) { res.append(q) }
            r.children.forEach(walk)
        }
        walk(row)
        return res
    }

    // MARK: Intents

    /// Creates a catalog (a new row after the selected one's siblings) and returns it.
    @discardableResult
    public func createCatalog(name: String? = nil) -> Qualifier? {
        guard let id = table.addElement() else { return nil }
        if let n = name { table.rename(elementId: id, to: n, allowDuplicateName: true) }
        return qualifier(forElement: id)
    }

    /// Prepares deleting the selected catalogs (delete is leaf-only and needs canDeleteQualifier).
    public func delete(ids: [Int]? = nil) -> DeleteConfirmation {
        let c = table.delete(ids: ids)
        if c.isAllowed, !c.elementIds.allSatisfy({ id in qualifier(forElement: id).map { accessRules.canDeleteQualifier($0.id) } ?? true }) {
            return DeleteConfirmation(elementIds: c.elementIds, statuses: c.statuses, problem: .notAllowed,
                                      detailsHTML: c.detailsHTML, question: c.question, title: c.title)
        }
        return c
    }

    @discardableResult
    public func confirmDelete(_ c: DeleteConfirmation) -> Bool { table.confirmDelete(c) }

    /// Catalog preferences dialog model for a tree row.
    public func preferences(forElement id: Int) -> QualifierPreferencesModel? {
        guard let q = qualifier(forElement: id) else { return nil }
        return QualifierPreferencesModel(engine: engine, accessRules: accessRules, qualifier: q, language: language)
    }

    /// Rows listed in the "convert catalog group to catalog" confirmation (code, name of every
    /// descendant) — Java `getChildTable`.
    public func groupConversionPreview(elementId: Int) -> [(code: String, name: String)] {
        guard let row = table.row(forElement: elementId) else { return [] }
        var res: [(String, String)] = []
        func walk(_ r: Row) { for c in r.children { res.append((c.code, c.name)); walk(c) } }
        walk(row)
        return res
    }

    /// Java ConvertQualifierToElementsAction / `convertToElements(Row)`: the folder's own catalog
    /// receives every attribute of the catalogs below it and all their items; the catalog rows
    /// become hierarchical parent items. One undo step.
    public func convertGroupToCatalog(elementId: Int) {
        guard let sRow = table.row(forElement: elementId), sRow.childCount > 0, let se = sRow.element,
              let dest = StandardAttributesPlugin.qualifier(engine, element: se) else { return }
        performUserAction(engine) {
            var nameAttribute: Attribute?
            for row in sRow.children {
                nameAttribute = addAttributes(&dest.attributes, row, nameAttribute)
            }
            if nameAttribute == nil {
                for a in dest.attributes where a.attributeType.description == "Core.Text" { nameAttribute = a }
            }
            if let n = nameAttribute { dest.attributeForName = n.id }
            engine.updateQualifier(dest)
            var prevId = -1
            for row in sRow.children {
                moveElements(row, parentElementId: -1, prevParentId: prevId, dest: dest)
                prevId = row.elementId
            }
        }
        table.refresh()
    }

    /// Java `addArrributes` (the recursive result was ignored in Java; kept).
    private func addAttributes(_ attributes: inout [Attribute], _ row: Row, _ nameAttribute: Attribute?) -> Attribute? {
        var nameAttribute = nameAttribute
        guard let e = row.element, let q = StandardAttributesPlugin.qualifier(engine, element: e) else { return nameAttribute }
        for a in q.attributes {
            if !attributes.contains(a) { attributes.append(a) }
            if nameAttribute == nil && a.id == q.attributeForName { nameAttribute = a }
        }
        for r in row.children { _ = addAttributes(&attributes, r, nameAttribute) }
        return nameAttribute
    }

    /// Java `moveElements(Row, long, long, Qualifier)`.
    private func moveElements(_ row: Row, parentElementId: Int, prevParentId: Int, dest: Qualifier) {
        guard let re = row.element else { return }
        let h = StandardAttributesPlugin.hierarchicalAttribute(engine)
        if let qid = StandardAttributesPlugin.qualifierId(engine, element: re) {
            onCloseQualifier?(qid)
            for element in engine.elements(qualifierId: qid) {
                engine.setElementQualifier(elementId: element.id, qualifierId: dest.id)
                element.qualifierId = dest.id
                if let hp = engine.attributeValue(element: element, attribute: h) as? HierarchicalPersistent,
                   hp.parentElementId == -1 {
                    let hp2 = HierarchicalPersistent(hp)
                    hp2.parentElementId = row.elementId
                    engine.setAttributeValue(element: element, attribute: h, value: hp2)
                }
            }
        }
        var prevId = -1
        for row2 in row.children {
            moveElements(row2, parentElementId: row.elementId, prevParentId: prevId, dest: dest)
            prevId = row2.elementId // Java used row2.getId() (the 1-based index) here: a bug
        }
        let name = row.name
        engine.setElementQualifier(elementId: re.id, qualifierId: dest.id)
        re.qualifierId = dest.id
        let hp = HierarchicalPersistent()
        hp.previousElementId = prevParentId
        hp.parentElementId = parentElementId
        engine.setAttributeValue(element: re, attribute: h, value: hp)
        if let nameAttribute = engine.attribute(withId: dest.attributeForName) {
            engine.setAttributeValue(element: re, attribute: nameAttribute, value: name)
        }
    }
}
