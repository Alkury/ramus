// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.qualifier.{QualifierPreferencesPanel,
// AttributeOrderEditPanel, QualifierHistorySetupEditor, QualifiersQualifierAttributesDialog,
// QualifierPlugin (project preference page "Auto add attributes")},
// com.ramussoft.gui.attribute.ElementListAttributeEditor (attribute check list).

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// One attribute offered in a check list (an element of the system AttributesQualifier).
public struct AttributeChoiceItem: Identifiable, Equatable {
    public let id: Int
    public let name: String
    /// `AttributeType.description`.
    public let typeName: String
    /// Localised type ("AttributeType.Core.Text" -> "String").
    public let typeTitle: String
    public let isNameType: Bool
    public let supportsHistory: Bool
}

/// View-model of the "Catalog preferences" dialog (Java `QualifierPreferencesPanel`).
///
/// Tab "Attributes": check list of all attributes (+ create/delete/sort/preferences actions) and
/// the "Item name" combo. Tab "Attributes order": ordered checked attributes (up/down, group
/// names). Tabs "History Saving": checkboxes. Icons tabs belong to the icon editor
/// (`onSaveIcons` hook). `save()` writes everything in one user transaction.
@Observable
public final class QualifierPreferencesModel {
    public let engine: Engine
    public let accessRules: AccessRules
    public private(set) var qualifier: Qualifier
    public let language: QualifierLanguage

    /// All user attributes (Java: rows of the AttributesQualifier table), sorted by name.
    public private(set) var allAttributes: [AttributeChoiceItem] = []
    /// Checked attribute ids (attributes of the catalog).
    public private(set) var checked: Set<Int> = []
    /// Tab "Attributes order": checked attribute ids in column order.
    public private(set) var order: [Int] = []
    /// "Item name" (Java `box`); nil = none chosen.
    public var attributeForName: Int?
    /// "History Saving" tab: attributes whose values are recorded.
    public private(set) var historyAttributes: Set<Int> = []
    /// Highlighted rows of the attribute list (for delete / preferences actions).
    public var selectedAttributeIds: Set<Int> = []

    /// Extra save step for the icon tabs ("Open folder icons", "Closed folder icons", "Leaf icons").
    @ObservationIgnored public var onSaveIcons: ((Engine, Qualifier) -> Void)?

    public init(engine: Engine, accessRules: AccessRules, qualifier: Qualifier, language: QualifierLanguage = .current) {
        self.engine = engine
        self.accessRules = accessRules
        self.qualifier = qualifier
        self.language = language
        reloadAttributes()
        checked = Set(qualifier.attributes.map(\.id))
        order = qualifier.attributes.map(\.id)
        attributeForName = qualifier.attributes.contains { $0.id == qualifier.attributeForName } ? qualifier.attributeForName : nil
        let map = StandardAttributesPlugin.standardPluginIfPresent(engine).map { _ in StandardAttributesPlugin.historyQualifiers(engine) }
        historyAttributes = Set(map?[qualifier.id] ?? [])
    }

    /// Java OK enabled only when `canUpdateQualifier`.
    public var canSave: Bool { accessRules.canUpdateQualifier(qualifier.id) }

    /// Java `QialifierPreferenciesDialog.Title`.
    public var title: String { QualifierStrings.string("QialifierPreferenciesDialog.Title", language: language) }

    public func reloadAttributes() {
        allAttributes = engine.attributes().filter { !$0.isSystem }.sorted().map(Self.item(language))
    }

    static func item(_ language: QualifierLanguage) -> (Attribute) -> AttributeChoiceItem {
        { a in
            AttributeChoiceItem(id: a.id, name: a.name, typeName: a.attributeType.description,
                                typeTitle: QualifierStrings.string("AttributeType." + a.attributeType.description, language: language),
                                isNameType: StandardAttributesPlugin.isNameType(a.attributeType),
                                supportsHistory: a.attributeType.isHistorySupport)
        }
    }

    // MARK: Attributes tab

    /// Checks/unchecks an attribute; the order list follows (Java `updateAttributesInOrder`).
    public func setChecked(_ id: Int, _ value: Bool) {
        if value {
            checked.insert(id)
            if !order.contains(id) { order.append(id) }
        } else {
            checked.remove(id)
            order.removeAll { $0 == id }
            historyAttributes.remove(id)
            if attributeForName == id { attributeForName = nil }
        }
    }

    /// Java "Item name" combo: checked attributes of a name type (Text / DFDSName), in order.
    public var nameCandidates: [AttributeChoiceItem] {
        order.compactMap { id in allAttributes.first { $0.id == id } }.filter(\.isNameType)
    }

    /// History tab: checked attributes whose type supports history.
    public var historyCandidates: [AttributeChoiceItem] {
        order.compactMap { id in allAttributes.first { $0.id == id } }.filter(\.supportsHistory)
    }

    public func setHistory(_ id: Int, _ value: Bool) {
        if value { historyAttributes.insert(id) } else { historyAttributes.remove(id) }
    }

    /// Types offered when creating an attribute (non-system plugin types).
    public var attributeTypes: [AttributeType] { engine.attributeTypes() }

    public func isEnabled(_ action: QualifierAction) -> Bool {
        switch action {
        case .createAttribute: return accessRules.canCreateAttribute()
        case .sortAttributesByName: return true
        case .deleteAttribute:
            return !selectedAttributeIds.isEmpty && selectedAttributeIds.allSatisfy { accessRules.canDeleteAttribute($0) }
        case .attributePreferences: return selectedAttributeIds.count == 1
        default: return false
        }
    }

    /// Java CreateAttributeAction (+ AttributePreferenciesDialog OK): creates a global attribute in
    /// one undo step and checks it. Returns it.
    @discardableResult
    public func createAttribute(name: String, type: AttributeType) -> Attribute? {
        guard accessRules.canCreateAttribute() else { return nil }
        let a: Attribute = performUserAction(engine) {
            let a = engine.createAttribute(type)
            a.name = name
            engine.updateAttribute(a)
            return a
        }
        reloadAttributes()
        setChecked(a.id, true)
        return a
    }

    /// Renames an attribute (one undo step).
    public func renameAttribute(_ id: Int, to name: String) {
        guard let a = engine.attribute(withId: id), accessRules.canUpdateAttribute(id) else { return }
        performUserAction(engine) {
            a.name = name
            engine.updateAttribute(a)
        }
        reloadAttributes()
    }

    /// Java DeleteAttributeAction: deletes the attributes globally (one undo step) after the
    /// "DeleteActiveElementsDialog.Warning" confirmation.
    public func deleteAttributes(_ ids: [Int]) {
        let ids = ids.filter { accessRules.canDeleteAttribute($0) }
        guard !ids.isEmpty else { return }
        performUserAction(engine) { for id in ids { engine.deleteAttribute(id: id) } }
        reloadAttributes()
        for id in ids { setChecked(id, false) }
        selectedAttributeIds.subtract(ids)
    }

    /// Java "Sort by name" of the attribute list (re-chains the AttributesQualifier rows).
    public func sortAttributesByName() {
        let aq = StandardAttributesPlugin.attributesQualifier(engine)
        let rs = RowSet(engine: engine, qualifier: aq, attributes: [StandardAttributesPlugin.attributeNameAttribute(engine)])
        defer { rs.close() }
        performUserAction(engine) { rs.sortByName() }
    }

    // MARK: Order tab (AttributeOrderEditPanel)

    /// Moves the given rows (indexes into `order`) one step up, keeping their selection.
    @discardableResult
    public func moveOrderUp(_ indexes: [Int]) -> [Int] {
        var res: [Int] = []
        for i in indexes.sorted() {
            if i > 0 && !res.contains(i - 1) { order.swapAt(i, i - 1); res.append(i - 1) } else { res.append(i) }
        }
        return res
    }

    @discardableResult
    public func moveOrderDown(_ indexes: [Int]) -> [Int] {
        var res: [Int] = []
        for i in indexes.sorted().reversed() {
            if i < order.count - 1 && !res.contains(i + 1) { order.swapAt(i, i + 1); res.append(i + 1) } else { res.append(i) }
        }
        return res.sorted()
    }

    // MARK: OK

    /// Java `ok()` validation: messages to show (empty = valid).
    public func validate() -> [String] {
        if attributeForName == nil || !checked.contains(attributeForName!) {
            return [QualifierStrings.string("Error.SetAttributeForName", language: language)]
        }
        return []
    }

    /// Java `ok()`: stores attribute list (QUALIFIER_ATTRIBUTES), order, name attribute, history
    /// set and icons in one user transaction. Returns false when `validate()` fails.
    @discardableResult
    public func save() -> Bool {
        guard canSave, validate().isEmpty else { return false }
        performUserAction(engine) {
            let attrs = order.compactMap { engine.attribute(withId: $0) }
            if let element = StandardAttributesPlugin.element(engine, qualifierId: qualifier.id) {
                let list: [ElementListPersistent] = attrs.compactMap { a in
                    StandardAttributesPlugin.element(engine, forAttribute: a).map {
                        ElementListPersistent(element1Id: element.id, element2Id: $0.id)
                    }
                }
                engine.setAttributeValue(element: element, attribute: StandardAttributesPlugin.qualifierAttributesAttribute(engine),
                                         value: list)
            }
            let q = engine.qualifier(withId: qualifier.id) ?? qualifier
            q.attributes = attrs
            q.attributeForName = attributeForName ?? -1
            engine.updateQualifier(q)
            onSaveIcons?(engine, q)
            saveHistory(q)
            qualifier = q
        }
        return true
    }

    /// Java QualifierHistorySetupEditor.save.
    private func saveHistory(_ q: Qualifier) {
        var ps = engine.stream(path: StandardAttributesPlugin.PROPERTIES).map(PropertiesXml.load) ?? [:]
        let key = StandardAttributesPlugin.HISTORY_QUALIFIER_KEY + String(q.id)
        let ids = order.filter { historyAttributes.contains($0) }
        let old = ps[key]
        if ids.isEmpty { ps[key] = nil } else { ps[key] = ids.map { "\($0) " }.joined() }
        if old == ps[key] { return }
        if let data = try? PropertiesXml.store(ps, comment: "Attributes with history, etc...") {
            engine.setUndoableStream(path: StandardAttributesPlugin.PROPERTIES, data: data)
        }
    }
}

/// Tools > "Additional attributes for catalog" (Java `QualifiersQualifierAttributesDialog`):
/// the attributes of the Catalogs qualifier (extra columns of the Catalogs tree).
@Observable
public final class CatalogAttributesModel {
    public let engine: Engine
    public let language: QualifierLanguage
    public private(set) var allAttributes: [AttributeChoiceItem] = []
    public var checked: Set<Int>

    public init(engine: Engine, language: QualifierLanguage = .current) {
        self.engine = engine
        self.language = language
        allAttributes = engine.attributes().filter { !$0.isSystem }.sorted().map(QualifierPreferencesModel.item(language))
        checked = Set(StandardAttributesPlugin.qualifiersQualifier(engine).attributes.map(\.id))
    }

    public var title: String { QualifierStrings.string("Action.QualifiersQualifierAttributes", language: language) }

    /// Java OK: replaces the Catalogs qualifier's attribute list (one undo step).
    public func save() {
        let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
        let q = engine.qualifier(withId: qq.id) ?? qq
        let keep = q.attributes.filter { checked.contains($0.id) }
        let added = allAttributes.filter { checked.contains($0.id) && !keep.map(\.id).contains($0.id) }
            .compactMap { engine.attribute(withId: $0.id) }
        performUserAction(engine) {
            q.attributes = keep + added
            engine.updateQualifier(q)
        }
    }
}

/// Project preference page "Auto add attributes" (Java QualifierPlugin): attributes added to every
/// new catalog, stored in `/user/qualifier/auto-add-attributes.xml`
/// (`AUTO_ADD_ATTRIBUTE_IDS` = "id id ", `ATTRIBUTE_FOR_NAME`).
@Observable
public final class AutoAddAttributesModel {
    public static let path = "/user/qualifier/auto-add-attributes.xml"
    public let engine: Engine
    public private(set) var allAttributes: [AttributeChoiceItem] = []
    public var checked: Set<Int> = []
    /// Optional name attribute (first combo item is blank).
    public var attributeForName: Int?

    public init(engine: Engine, language: QualifierLanguage = .current) {
        self.engine = engine
        allAttributes = engine.attributes().filter { !$0.isSystem }.sorted().map(QualifierPreferencesModel.item(language))
        let p = engine.properties(path: Self.path)
        checked = Set((p["AUTO_ADD_ATTRIBUTE_IDS"] ?? "").split(separator: " ").compactMap { Int($0) })
        attributeForName = p["ATTRIBUTE_FOR_NAME"].flatMap { Int($0) }
    }

    public var nameCandidates: [AttributeChoiceItem] { allAttributes.filter { checked.contains($0.id) && $0.isNameType } }

    public func save() {
        var p = engine.properties(path: Self.path)
        p["AUTO_ADD_ATTRIBUTE_IDS"] = allAttributes.filter { checked.contains($0.id) }.map { "\($0.id) " }.joined()
        p["ATTRIBUTE_FOR_NAME"] = attributeForName.map(String.init)
        engine.setProperties(path: Self.path, p)
    }
}
