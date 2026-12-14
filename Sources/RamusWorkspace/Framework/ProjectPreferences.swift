// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.core.PreferenciesPlugin (ProjectPreferences),
// com.ramussoft.gui.qualifier.QualifierPlugin.getProjectPreferences (spelling, auto-add attributes),
// com.ramussoft.gui.spell.SpellFactory, idef0-common OwnerClasificators (IDEF0ViewPlugin project page),
// com.ramussoft.gui.attribute.TextAttributePlugin spell constants.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// Spell-check settings stored *inside the project* (engine properties stream
/// `/user/gui/spell.xml`, Java XML properties): `SPELL_CHECK` ("1"/"0", default on) and
/// `LANGUAGE` (the dictionary's display name; empty = language of the UI).
public enum SpellSettings {
    public static let path = "/user/gui/spell.xml"
    public static let spellCheckKey = "SPELL_CHECK"
    public static let languageKey = "LANGUAGE"
    /// Dictionary ids shipped with Ramus (`com/ramussoft/gui/spell/<id>.zip`).
    public static let dictionaryIds = ["en_GB", "ru", "uk_UA"]

    /// Display name of a dictionary in `language` (`languages*.properties`).
    public static func displayName(_ id: String, language: WorkspaceLanguage) -> String {
        WorkspaceStrings.lookup(id, language: language, table: .languages) ?? id
    }

    /// Maps a stored `LANGUAGE` value (a display name in any UI language) back to its id.
    public static func dictionaryId(forStoredName name: String) -> String? {
        if dictionaryIds.contains(name) { return name }
        for id in dictionaryIds {
            for l in WorkspaceLanguage.allCases where displayName(id, language: l) == name { return id }
        }
        return nil
    }

    /// Java `SpellFactory.getDefaultLanguage()`: the dictionary of the UI language.
    public static func defaultDictionaryId(language: WorkspaceLanguage) -> String {
        switch language {
        case .en: return "en_GB"
        case .ru: return "ru"
        case .uk: return "uk_UA"
        }
    }

    public static func isSpellCheck(engine: Engine) -> Bool {
        let v = engine.properties(path: path)[spellCheckKey]
        return v.flatMap { Int($0) }.map { $0 != 0 } ?? true
    }

    /// Effective dictionary id.
    public static func dictionary(engine: Engine, language: WorkspaceLanguage) -> String {
        let v = engine.properties(path: path)[languageKey] ?? ""
        return v.isEmpty ? defaultDictionaryId(language: language) : (dictionaryId(forStoredName: v) ?? defaultDictionaryId(language: language))
    }

    /// Writes both settings (callers wrap it in a user transaction). `dictionaryId == nil` stores "".
    public static func save(engine: Engine, spellCheck: Bool, dictionaryId: String?, language: WorkspaceLanguage) {
        var ps = engine.properties(path: path)
        ps[spellCheckKey] = spellCheck ? "1" : "0"
        ps[languageKey] = dictionaryId.map { displayName($0, language: language) } ?? ""
        UndoableProperties.set(engine: engine, path: path, ps)
    }
}

/// Writes an engine properties stream so that it is journaled (undoable): Java's
/// `Engine.setProperties` was not undoable; the Swift preferences are, so a preferences OK is
/// one undo step like every other user action.
public enum UndoableProperties {
    public static func set(engine: Engine, path: String, _ properties: [String: String]) {
        guard let data = try? PropertiesXml.store(properties, comment: "Path: " + path) else { return }
        engine.setUndoableStream(path: path, data: data)
    }
}

/// A selectable attribute of the "Preferences.AutoaddAttributes" page.
public struct AutoAddAttributeRow: Equatable, Sendable, Identifiable {
    public var attributeId: Int
    public var name: String
    public var typeName: String
    public var isSelected: Bool
    /// Text-like types may be the attribute for name.
    public var canBeName: Bool
    public var id: Int { attributeId }
}

/// A qualifier row of the IDEF0 "Owners.Clasificators" page.
public struct OwnerQualifierRow: Equatable, Sendable, Identifiable {
    public var qualifierId: Int
    public var name: String
    public var isOwner: Bool
    public var id: Int { qualifierId }
}

/// Model of the "ProjectPreferences" dialog (Tools menu). Every setting lives in the .rsf
/// (engine property streams), so Java and Swift share them. Tabs:
/// 1. `Preferences.SpellChecking`: check box `Editor.SpellCheck`, radio list of dictionaries.
/// 2. `Preferences.AutoaddAttributes`: attributes table (name, type) with check boxes, below it
///    `Qualifier.AttributeForName` combo (empty + checked text attributes). Stored in
///    `/user/qualifier/auto-add-attributes.xml`: `AUTO_ADD_ATTRIBUTE_IDS` ("id id "),
///    `ATTRIBUTE_FOR_NAME` (id).
/// 3. `Owners.Clasificators` (only when IDEF0 models exist): Catalog | Owner check box grid,
///    stored as `OUNERS_IDS` ("id id ") in `/properties/idef0.xml`.
/// `save()` writes everything in one user transaction (one undo step).
@Observable
public final class ProjectPreferencesModel {
    public let engine: Engine
    public let language: WorkspaceLanguage

    public var spellCheck: Bool
    /// Dictionary id (`en_GB`, `ru`, `uk_UA`).
    public var dictionaryId: String
    public var autoAddAttributes: [AutoAddAttributeRow] = []
    /// `ATTRIBUTE_FOR_NAME`; nil = none.
    public var attributeForNameId: Int?
    public var owners: [OwnerQualifierRow] = []
    /// Whether the IDEF0 owners page is shown.
    public private(set) var showsOwnersPage = false

    public static let autoAddPath = AutochangePlugin.AUTO_ADD_ATTRIBUTES
    public static let idef0PropertiesPath = "/properties/idef0.xml"
    public static let ownersKey = "OUNERS_IDS"

    public init(engine: Engine, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) {
        self.engine = engine
        self.language = language
        spellCheck = SpellSettings.isSpellCheck(engine: engine)
        dictionaryId = SpellSettings.dictionary(engine: engine, language: language)
        loadAutoAdd()
        loadOwners()
    }

    public var title: String { WorkspaceStrings.string("ProjectPreferences", language: language) }

    public var dictionaries: [(id: String, title: String)] {
        SpellSettings.dictionaryIds.map { ($0, SpellSettings.displayName($0, language: language)) }
    }

    private func loadAutoAdd() {
        let ps = engine.properties(path: ProjectPreferencesModel.autoAddPath)
        let ids = (ps[AutochangePlugin.AUTO_ADD_ATTRIBUTE_IDS] ?? "").split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Int($0) }
        attributeForNameId = ps[AutochangePlugin.ATTRIBUTE_FOR_NAME].flatMap { Int($0) }
        var rows: [AutoAddAttributeRow] = []
        if StandardAttributesPlugin.standardPluginIfPresent(engine) != nil {
            let rs = RowSet(engine: engine, qualifier: StandardAttributesPlugin.attributesQualifier(engine), attributes: [], readOnly: true)
            for row in rs.allRows() {
                guard let e = row.element, let a = StandardAttributesPlugin.attribute(engine, element: e) else { continue }
                rows.append(AutoAddAttributeRow(attributeId: a.id, name: a.name,
                                                typeName: WorkspaceStrings.attributeTypeName(a.attributeType.description, language: language),
                                                isSelected: ids.contains(a.id), canBeName: StandardAttributesPlugin.isNameType(a.attributeType)))
            }
            rs.close()
        }
        autoAddAttributes = rows
        if let n = attributeForNameId, !rows.contains(where: { $0.attributeId == n && $0.isSelected }) { attributeForNameId = nil }
    }

    /// Options of the "attribute for name" combo (Java rebuilt them when the popup opened).
    public var attributeForNameOptions: [AutoAddAttributeRow] { autoAddAttributes.filter { $0.isSelected && $0.canBeName } }

    public func setAutoAdd(_ attributeId: Int, selected: Bool) {
        guard let i = autoAddAttributes.firstIndex(where: { $0.attributeId == attributeId }) else { return }
        autoAddAttributes[i].isSelected = selected
        if !selected && attributeForNameId == attributeId { attributeForNameId = nil }
    }

    /// Java `IDEF0Plugin.isFunction`: qualifier with a "VisualData" system attribute.
    public static func isFunctionQualifier(_ q: Qualifier) -> Bool {
        q.systemAttributes.contains { $0.attributeType.typeName == "VisualData" }
    }

    private func loadOwners() {
        let all = engine.qualifiers()
        showsOwnersPage = all.contains(where: ProjectPreferencesModel.isFunctionQualifier)
        let ids = Set((engine.properties(path: ProjectPreferencesModel.idef0PropertiesPath)[ProjectPreferencesModel.ownersKey] ?? "")
            .split(separator: " ").compactMap { Int($0) })
        owners = all.filter { !ProjectPreferencesModel.isFunctionQualifier($0) }
            .sorted { $0.name.compare($1.name, locale: language.locale) == .orderedAscending }
            .map { OwnerQualifierRow(qualifierId: $0.id, name: $0.name, isOwner: ids.contains($0.id)) }
    }

    public func setOwner(_ qualifierId: Int, _ isOwner: Bool) {
        guard let i = owners.firstIndex(where: { $0.qualifierId == qualifierId }) else { return }
        owners[i].isOwner = isOwner
    }

    /// OK: one user transaction.
    public func save() {
        withAttributeTransaction(engine) {
            SpellSettings.save(engine: engine, spellCheck: spellCheck, dictionaryId: dictionaryId, language: language)
            var ps = engine.properties(path: ProjectPreferencesModel.autoAddPath)
            ps[AutochangePlugin.AUTO_ADD_ATTRIBUTE_IDS] = autoAddAttributes.filter(\.isSelected).map { "\($0.attributeId) " }.joined()
            if let n = attributeForNameId { ps[AutochangePlugin.ATTRIBUTE_FOR_NAME] = String(n) }
            UndoableProperties.set(engine: engine, path: ProjectPreferencesModel.autoAddPath, ps)
            if showsOwnersPage {
                var ips = engine.properties(path: ProjectPreferencesModel.idef0PropertiesPath)
                ips[ProjectPreferencesModel.ownersKey] = owners.filter(\.isOwner).map { "\($0.qualifierId) " }.joined()
                UndoableProperties.set(engine: engine, path: ProjectPreferencesModel.idef0PropertiesPath, ips)
            }
        }
    }
}
