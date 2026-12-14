// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.attribute.ElementAttributesEditor (the
// "Item attributes editor" side panel: Attribute | Value grid of the active element).

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// One row (field) of the element inspector.
@Observable
public final class InspectorField: Identifiable {
    public let attribute: Attribute
    /// Row title: system name if any (e.g. "AttributeName"), else the attribute name.
    public private(set) var title: String
    /// True for rows shown under a system name (title not editable).
    public let isSystemRow: Bool
    /// The editor model of the attribute type.
    public let editor: AttributeEditorModel
    @ObservationIgnored let context: AttributeEditingContext

    /// Edited value.
    public var value: AttributeFieldValue {
        didSet { if value != oldValue { error = nil } }
    }
    /// Value in the engine.
    public private(set) var original: AttributeFieldValue
    /// Renderer text of the *stored* value.
    public private(set) var displayText: String
    /// Last parse error (red border).
    public private(set) var error: String?

    public var id: Int { attribute.id }

    init(attribute: Attribute, title: String, isSystemRow: Bool, editor: AttributeEditorModel, context: AttributeEditingContext, raw: Any?) {
        self.attribute = attribute
        self.title = title
        self.isSystemRow = isSystemRow
        self.editor = editor
        self.context = context
        let v = editor.fieldValue(from: raw, context: context)
        value = v
        original = v
        displayText = editor.displayText(raw, context: context)
    }

    public var isDirty: Bool { value != original }
    /// Java `isCellEditable(row, 1)`.
    public var isEditable: Bool { context.canUpdate && editor.isCellEditable }
    /// The inline editor kind; `.dialog` means: open an `AttributeEditorSessionModel` instead.
    public var cellEditorKind: AttributeCellEditorKind { editor.cellEditorKind }
    public var alignment: AttributeValueAlignment { editor.alignment }
    /// Text for the inline editor.
    public var editingText: String { editor.editingText(value, context: context) }
    /// Combo options (Boolean, Variant, OtherElement).
    public func choices() -> [AttributeChoice] { editor.choices(context: context) }

    /// Parses typed text into `value`; false when invalid (Java refused to stop editing).
    @discardableResult
    public func setText(_ text: String) -> Bool {
        switch editor.parse(text, original: original, context: context) {
        case .value(let v): value = v; error = nil; return true
        case .invalid(let m): error = m; return false
        }
    }

    public func revert() {
        value = original
        error = nil
    }

    func reload(raw: Any?, keepEdits: Bool) {
        let v = editor.fieldValue(from: raw, context: context)
        if !keepEdits || !isDirty { value = v }
        original = v
        displayText = editor.displayText(raw, context: context)
    }

    func rename(_ title: String) { self.title = title }
}

/// Outcome of `ElementInspectorModel.apply`.
public enum InspectorApplyResult: Equatable {
    case applied
    case nothingToApply
    /// A field has an invalid value.
    case invalid(attributeId: Int, message: String)
    /// Java asked `Warning.ElementsExists` (another element already has this name); call
    /// `apply(confirmed: true)` after the user agreed.
    case needsConfirmation(message: String)
}

/// Model of the "Item attributes editor" panel (Java `ElementAttributesEditor`, id
/// `ElementAttributesEditor`, workspace `Workspace.Qualifiers`, position EAST): a two-column grid
/// "OtherElement.Attribute" | "Attribute.Value" for the active element, rows = qualifier
/// attributes followed by system attributes that have a display name. Values edit inline
/// (types without inline editor open the attribute editor dialog); Apply writes every changed
/// field in one undo step, Cancel reverts. Selecting a row activates the big attribute editor
/// (`selectedAttribute`).
@Observable
public final class ElementInspectorModel {
    public let engine: Engine
    public let accessRules: AccessRules?
    public let language: WorkspaceLanguage
    public let registry: AttributeEditorRegistry
    /// Names of system attributes (Java `framework.getSystemAttributeName`), by attribute id.
    public var systemAttributeNames: [Int: String]

    public private(set) var element: Element?
    public private(set) var qualifier: Qualifier?
    public private(set) var fields: [InspectorField] = []
    /// Row selection; the view forwards it to `AttributeEditorViewModel.activate`.
    public var selectedAttributeId: Int?

    @ObservationIgnored private var listeners: EngineListenerBag
    @ObservationIgnored private var qualifierListeners: EngineListenerBag

    public init(engine: Engine, accessRules: AccessRules? = nil, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage,
                registry: AttributeEditorRegistry = .shared) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        self.registry = registry
        systemAttributeNames = ElementInspectorModel.defaultSystemAttributeNames(engine: engine, language: language)
        listeners = EngineListenerBag(engine: engine)
        qualifierListeners = EngineListenerBag(engine: engine)
        listeners.onAttribute(updated: { [weak self] e in self?.attributeUpdated(e) })
        listeners.onQualifier(updated: { [weak self] e in
            guard let self = self, let q = e.newQualifier, q.id == self.qualifier?.id else { return }
            self.qualifier = q
            self.rebuild()
        })
    }

    /// Java `QualifierPlugin.setFramework`: system names of AttributeName/AttributeTypeName.
    public static func defaultSystemAttributeNames(engine: Engine, language: WorkspaceLanguage) -> [Int: String] {
        guard StandardAttributesPlugin.standardPluginIfPresent(engine) != nil else { return [:] }
        return [StandardAttributesPlugin.attributeNameAttribute(engine).id: WorkspaceStrings.string("AttributeName", language: language),
                StandardAttributesPlugin.attributeTypeNameAttribute(engine).id: WorkspaceStrings.string("AttributeTypeName", language: language)]
    }

    public var columnTitles: [String] {
        [WorkspaceStrings.string("OtherElement.Attribute", language: language),
         WorkspaceStrings.string("Attribute.Value", language: language)]
    }

    /// Java `ACTIVATE_ELEMENT` (nil clears the panel). Pending edits of the previous element are
    /// discarded (Java applied cell edits immediately; use `apply()` before switching).
    public func select(element: Element?) {
        guard let element = element else { clear(); return }
        if element.qualifierId != qualifier?.id {
            qualifierListeners.removeAll()
            qualifier = engine.qualifier(withId: element.qualifierId)
                ?? engine.systemQualifiers().first { $0.id == element.qualifierId }
            self.element = element
            if let q = qualifier {
                qualifierListeners.onElementAttributeChanged(qualifier: q) { [weak self] e in self?.valueChanged(e) }
                qualifierListeners.onStream { [weak self] e in
                    guard let self = self, e.isJournaled, let el = self.element, e.path.hasPrefix("/elements/\(el.id)/") else { return }
                    for f in self.fields where e.path.hasPrefix(StreamBackedAttribute.prefix(element: el, attribute: f.attribute)) {
                        f.reload(raw: self.engine.attributeValue(element: el, attribute: f.attribute), keepEdits: false)
                    }
                }
                qualifierListeners.onElement(qualifier: q, deleted: { [weak self] e in
                    guard let self = self, e.oldElement?.id == self.element?.id else { return }
                    self.clear()
                })
            }
        } else {
            self.element = element
        }
        rebuild()
    }

    private func clear() {
        qualifierListeners.removeAll()
        element = nil
        qualifier = nil
        fields = []
        selectedAttributeId = nil
    }

    private func rebuild() {
        guard let element = element, let qualifier = qualifier else { fields = []; return }
        var list: [InspectorField] = []
        func add(_ a: Attribute, title: String, system: Bool) {
            let ctx = AttributeEditingContext(engine: engine, attribute: a, element: element, accessRules: accessRules, language: language)
            list.append(InspectorField(attribute: a, title: title, isSystemRow: system, editor: registry.editor(for: a.attributeType),
                                       context: ctx, raw: engine.attributeValue(element: element, attribute: a)))
        }
        for a in qualifier.attributes {
            if let n = systemAttributeNames[a.id] { add(a, title: n, system: true) } else { add(a, title: a.name, system: false) }
        }
        for a in qualifier.systemAttributes {
            if let n = systemAttributeNames[a.id] { add(a, title: n, system: true) }
        }
        fields = list
        if let s = selectedAttributeId, !list.contains(where: { $0.attribute.id == s }) { selectedAttributeId = nil }
    }

    private func valueChanged(_ e: AttributeEvent) {
        guard let element = element, e.element?.id == element.id, let a = e.attribute,
              let f = fields.first(where: { $0.attribute.id == a.id }) else { return }
        f.reload(raw: engine.attributeValue(element: element, attribute: a), keepEdits: !e.isJournaled)
    }

    private func attributeUpdated(_ e: AttributeEvent) {
        guard let a = (e.newValue as? Attribute) ?? e.attribute, let f = fields.first(where: { $0.attribute.id == a.id }) else { return }
        if !f.isSystemRow { f.rename(a.name) }
        if let element = element { f.reload(raw: engine.attributeValue(element: element, attribute: f.attribute), keepEdits: true) }
    }

    public func field(for attributeId: Int) -> InspectorField? { fields.first { $0.attribute.id == attributeId } }

    public var isDirty: Bool { fields.contains { $0.isDirty } }

    /// Java column 0 edit: renames the attribute (one undo step).
    public func renameAttribute(_ attributeId: Int, to name: String) {
        guard let f = field(for: attributeId), !f.isSystemRow, accessRules?.canUpdateAttribute(attributeId) ?? true else { return }
        withAttributeTransaction(engine) {
            f.attribute.name = name
            engine.updateAttribute(f.attribute)
        }
        f.rename(name)
    }

    /// Writes all changed fields in one user transaction. When the name attribute
    /// (`attributeForName`) would duplicate another element's name, Java asked
    /// `Warning.ElementsExists` first.
    @discardableResult
    public func apply(confirmed: Bool = false) -> InspectorApplyResult {
        guard let element = element, let qualifier = qualifier else { return .nothingToApply }
        let dirty = fields.filter { $0.isDirty && $0.isEditable }
        if dirty.isEmpty { return .nothingToApply }
        for f in dirty {
            if let e = f.error { return .invalid(attributeId: f.attribute.id, message: e) }
            if let m = f.editor.validationMessage(f.value, context: f.context) { return .invalid(attributeId: f.attribute.id, message: m) }
        }
        if !confirmed, let f = dirty.first(where: { $0.attribute.id == qualifier.attributeForName }), case .text(let name) = f.value {
            let others = engine.findElements(qualifierId: qualifier.id, attribute: f.attribute, value: name).filter { $0.id != element.id }
            if !others.isEmpty {
                return .needsConfirmation(message: WorkspaceStrings.string("Warning.ElementsExists", language: language))
            }
        }
        withAttributeTransaction(engine) {
            for f in dirty { f.editor.apply(f.value, context: f.context) }
        }
        for f in dirty { f.reload(raw: engine.attributeValue(element: element, attribute: f.attribute), keepEdits: false) }
        return .applied
    }

    /// Discards all edits.
    public func cancel() {
        for f in fields { f.revert() }
    }

    /// Editing session for a row whose type uses the dialog editor.
    public func makeSession(attributeId: Int) -> AttributeEditorSessionModel? {
        guard let element = element, let f = field(for: attributeId) else { return nil }
        return AttributeEditorSessionModel(engine: engine, element: element, attribute: f.attribute, accessRules: accessRules,
                                           language: language, registry: registry)
    }

    public func close() {
        listeners.removeAll()
        qualifierListeners.removeAll()
    }
}
