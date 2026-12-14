// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.attribute.{AttributePreferenciesDialog,
// AttributePreferenciesDialogWithQualifierSet}, com.ramussoft.gui.qualifier.QualifierSelectComponent.

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// An attribute type offered by the type combo (localised name + type).
public struct AttributeTypeOption: Equatable, Hashable, Identifiable {
    public var type: AttributeType
    public var title: String
    public var id: String { type.description }
    public init(type: AttributeType, title: String) {
        self.type = type
        self.title = title
    }
}

/// A qualifier check box of the "QualifierView" side panel.
public struct QualifierSelection: Equatable, Sendable, Identifiable {
    public var qualifierId: Int
    public var name: String
    public var isSelected: Bool
    public var id: Int { qualifierId }
}

public enum AttributePreferencesError: Error, Equatable {
    /// `SomeNeededPreferenciesAreNotSeted`.
    case missingPreferences(String)
    /// Access rules forbid creating/updating.
    case notAllowed
}

/// Model of the "Create attribute" / "Edit attribute" dialog.
///
/// Layout (Java): rows "AttributeName" [text field] and "AttributeTypeName" [type combo, locked when
/// editing], below them the type-specific preferences (`typeEditor`), on the right (variant
/// "with qualifier set", used by the Attributes view) a titled list "QualifierView" with a check
/// box per qualifier; OK/Cancel. Title `CreateAttributeDialog.Title` or `EditAttribute`.
@Observable
public final class AttributePreferencesModel {
    public let engine: Engine
    public let accessRules: AccessRules?
    public let language: WorkspaceLanguage
    public let registry: AttributeEditorRegistry
    /// The edited attribute (nil while creating; set after a successful `apply`).
    public private(set) var attribute: Attribute?

    public var name: String = ""
    public private(set) var typeOptions: [AttributeTypeOption] = []
    public var selectedType: AttributeType? {
        didSet { if oldValue != selectedType { rebuildTypeEditor() } }
    }
    public private(set) var isTypeLocked = false
    /// The type specific editor (CurrencyPreferencesEditor, VariantPreferencesEditor, ...), nil if none.
    public private(set) var typeEditor: AttributeTypePreferencesEditor?
    /// Qualifier check boxes (only when `showsQualifierSelection`).
    public var qualifierSelection: [QualifierSelection] = []
    public let showsQualifierSelection: Bool

    public init(engine: Engine, accessRules: AccessRules? = nil, attribute: Attribute? = nil,
                showsQualifierSelection: Bool = true, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage,
                registry: AttributeEditorRegistry = .shared) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        self.registry = registry
        self.showsQualifierSelection = showsQualifierSelection
        self.attribute = attribute
        typeOptions = AttributePreferencesModel.typeOptions(engine: engine, language: language)
        if showsQualifierSelection {
            qualifierSelection = engine.qualifiers()
                .sorted { $0.name.compare($1.name, locale: language.locale) == .orderedAscending }
                .map { q in QualifierSelection(qualifierId: q.id, name: q.name,
                                               isSelected: attribute.map { a in q.attributes.contains { $0.id == a.id } } ?? false) }
        }
        if let attribute = attribute {
            name = attribute.name
            isTypeLocked = true
            selectedType = attribute.attributeType
        } else {
            selectedType = typeOptions.first?.type
        }
        rebuildTypeEditor()
    }

    /// Java: `engine.getAttributeTypes()` localised (`AttributeType.<type>`), collator sorted,
    /// types with an empty name skipped.
    public static func typeOptions(engine: Engine, language: WorkspaceLanguage) -> [AttributeTypeOption] {
        engine.attributeTypes()
            .map { AttributeTypeOption(type: $0, title: WorkspaceStrings.attributeTypeName($0.description, language: language)) }
            .filter { !$0.title.isEmpty }
            .sorted { $0.title.compare($1.title, locale: language.locale) == .orderedAscending }
    }

    public var title: String {
        WorkspaceStrings.string(attribute == nil ? "CreateAttributeDialog.Title" : "EditAttribute", language: language)
    }

    /// OK enabled (Java: `canCreateAttribute` / `canUpdateAttribute(id)`).
    public var isOKEnabled: Bool {
        guard let rules = accessRules else { return true }
        if let a = attribute { return rules.canUpdateAttribute(a.id) }
        return rules.canCreateAttribute()
    }

    private func rebuildTypeEditor() {
        guard let type = selectedType else { typeEditor = nil; return }
        let editor = registry.editor(for: type).makePreferencesEditor()
        if let t = editor as? TablePreferencesEditor { t.language = language }
        editor?.load(attribute: attribute, engine: engine, accessRules: accessRules)
        typeEditor = editor
    }

    public func setQualifier(_ qualifierId: Int, selected: Bool) {
        guard let i = qualifierSelection.firstIndex(where: { $0.qualifierId == qualifierId }) else { return }
        qualifierSelection[i].isSelected = selected
    }

    /// Java `onOk`: validates, then in one user transaction creates the attribute (if new), sets
    /// the name, applies the type preferences, updates the attribute and the qualifier membership.
    @discardableResult
    public func apply() throws -> Attribute {
        guard isOKEnabled else { throw AttributePreferencesError.notAllowed }
        if let e = typeEditor, !e.canApply {
            throw AttributePreferencesError.missingPreferences(WorkspaceStrings.string("SomeNeededPreferenciesAreNotSeted", language: language))
        }
        guard let type = selectedType else {
            throw AttributePreferencesError.missingPreferences(WorkspaceStrings.string("SomeNeededPreferenciesAreNotSeted", language: language))
        }
        return withAttributeTransaction(engine) {
            let a = attribute ?? engine.createAttribute(type)
            a.name = name
            typeEditor?.apply(attribute: a, engine: engine, accessRules: accessRules)
            engine.updateAttribute(a)
            if showsQualifierSelection {
                for sel in qualifierSelection {
                    guard let q = engine.qualifier(withId: sel.qualifierId) else { continue }
                    let contains = q.attributes.contains { $0.id == a.id }
                    if sel.isSelected && !contains {
                        q.attributes.append(a)
                        engine.updateQualifier(q)
                    } else if !sel.isSelected && contains {
                        q.attributes.removeAll { $0.id == a.id }
                        engine.updateQualifier(q)
                    }
                }
            }
            attribute = a
            return a
        }
    }
}
