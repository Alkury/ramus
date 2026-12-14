// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.common.{AttributePlugin,
// AbstractAttributePlugin, AttributeEditor, AbstractAttributeEditor, AttributePreferenciesEditor}
// and the per-type plugins of com.ramussoft.gui.attribute (renderers, cell editors, editors).

import Foundation
import RamusCore
import RamusAttributes

// MARK: - Field values

/// One row of a Price value (Java `PricePersistent`: start date + value).
public struct PriceRow: Equatable, Sendable {
    public var startDate: Date?
    public var value: Double?
    public init(startDate: Date? = nil, value: Double? = nil) {
        self.startDate = startDate
        self.value = value
    }
}

/// A File attribute value (Java `FilePersistent`).
public struct FileAttachment: Equatable, Sendable {
    public var name: String
    /// Original absolute path of the loaded file (informational, as in Java).
    public var path: String
    public var data: Data
    public var lastModified: Date?
    public var uploaded: Date?
    public init(name: String, path: String, data: Data, lastModified: Date? = nil, uploaded: Date? = nil) {
        self.name = name
        self.path = path
        self.data = data
        self.lastModified = lastModified
        self.uploaded = uploaded
    }
}

/// An icon (Java `IconPersistent`: PNG/GIF bytes + name).
public struct IconImage: Equatable, Hashable, Sendable {
    public var name: String
    public var data: Data
    public init(name: String, data: Data) {
        self.name = name
        self.data = data
    }
}

/// Typed editing state of one attribute value (UI independent).
public enum AttributeFieldValue: Equatable, Sendable {
    /// No value (`null` in Java).
    case empty
    /// Core.Text.
    case text(String)
    /// Core.HTMLText (HTML source).
    case html(String)
    /// Core.Double and Core.Currency.
    case number(Double)
    /// Core.Long.
    case integer(Int)
    /// Core.Date.
    case date(Date)
    /// Core.Boolean.
    case boolean(Bool)
    /// Core.Price (rows in stored order).
    case prices([PriceRow])
    /// Core.Variant (the chosen or typed text).
    case variant(String)
    /// Core.OtherElement (id of the referenced element).
    case element(Int)
    /// Core.ElementList (ids of the linked elements of the other qualifier).
    case elements([Int])
    /// Core.File.
    case file(FileAttachment)
    /// Core.Icon.
    case icon(IconImage)
    /// Core.Table (edited through `TableAttributeEditorModel`; carries the row count).
    case table(rowCount: Int)
    /// A value of a type without editor (read only); the text is its display form.
    case opaque(String)

    public var isEmpty: Bool { if case .empty = self { return true }; return false }
}

/// Result of parsing typed text (Java cell editor `stopCellEditing`).
public enum AttributeParseResult: Equatable, Sendable {
    case value(AttributeFieldValue)
    /// Invalid input: the Java editor painted a red border and refused to stop editing.
    case invalid(message: String)
}

/// Horizontal alignment of an attribute value (Java renderer alignment).
public enum AttributeValueAlignment: String, Sendable {
    case leading, trailing, center
}

/// What kind of in-place cell editor the Java plugin provided (`getTableCellEditor`).
public enum AttributeCellEditorKind: Equatable, Sendable {
    /// `JTextField` (Text, Double, Long, Currency).
    case textField
    /// Editable combo: free text plus the listed options (Variant: first option is empty).
    case editableComboBox
    /// Non-editable combo with the listed options (Boolean: "", Yes, No).
    case comboBox
    /// Date chooser (`DateChooserCellEditor`).
    case datePicker
    /// Code + value fields with a popup list of elements and an "edit" button (OtherElement).
    case elementPicker
    /// No inline editor: the cell opens the attribute editor dialog (`DialogedTableCellEditor`).
    case dialog
}

/// Everything an attribute editor needs to know.
public struct AttributeEditingContext {
    public let engine: Engine
    public let attribute: Attribute
    public let element: Element?
    public var accessRules: AccessRules?
    public var language: WorkspaceLanguage
    public var formulaService: WorkspaceFormulaService?

    public init(engine: Engine, attribute: Attribute, element: Element?, accessRules: AccessRules? = nil,
                language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage,
                formulaService: WorkspaceFormulaService? = nil) {
        self.engine = engine
        self.attribute = attribute
        self.element = element
        self.accessRules = accessRules
        self.language = language
        self.formulaService = formulaService ?? WorkspaceFormulaServices.service(for: engine)
    }

    /// Java `rules.canUpdateElement(element.getId(), attribute.getId())`.
    public var canUpdate: Bool {
        guard let element = element else { return accessRules?.canUpdateAttribute(attribute.id) ?? true }
        return accessRules?.canUpdateElement(element.id, attributeId: attribute.id) ?? true
    }

    public func string(_ key: String) -> String { WorkspaceStrings.string(key, language: language) }
}

/// A selectable option of a combo-style editor.
public struct AttributeChoice: Equatable, Hashable, Sendable, Identifiable {
    /// Element id for element choices, a stable index otherwise.
    public var id: Int
    /// Hierarchical code (`Row.getCode()`, e.g. "1.2"), empty when not applicable.
    public var code: String
    public var title: String
    public var value: AttributeFieldValue
    public init(id: Int, code: String = "", title: String, value: AttributeFieldValue) {
        self.id = id
        self.code = code
        self.title = title
        self.value = value
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(title)
    }
}

// MARK: - Editor model

/// Behaviour of one attribute type: conversion between engine values and `AttributeFieldValue`,
/// renderer text, cell editor parsing, preferences editor. Port of the Java GUI `AttributePlugin`
/// (renderer + cell editor + `AttributeEditor` + `AttributePreferenciesEditor`).
///
/// Subclass and register with `AttributeEditorRegistry` for new types (IDEF0, Charts...).
open class AttributeEditorModel {
    public init() {}

    /// `AttributeType.description` handled by this model, e.g. `"Core.Text"`.
    open var typeKey: String { "" }

    /// Java `getTableCellEditor(...) != null`: what the inline editor looks like.
    open var cellEditorKind: AttributeCellEditorKind { .textField }

    /// Java `AttributePlugin.isCellEditable()`.
    open var isCellEditable: Bool { true }

    /// Java `AttributeEditor.isAcceptable()`: false = the editor panel shows only "Close"
    /// (Table editor, which saves immediately).
    open var isAcceptable: Bool { true }

    /// Renderer alignment.
    open var alignment: AttributeValueAlignment { .leading }

    /// Engine value -> field.
    open func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let value = value else { return .empty }
        return .opaque(String(describing: value))
    }

    /// Field -> engine value handed to `Engine.setAttributeValue`.
    open func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        nil
    }

    /// Renderer text of an engine value (Java `TableCellRenderer` / `ValueGetter`).
    open func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let value = value else { return "" }
        return String(describing: value)
    }

    /// Text shown when an inline editor starts editing `field`.
    open func editingText(_ field: AttributeFieldValue, context: AttributeEditingContext) -> String {
        switch field {
        case .empty: return ""
        case .text(let s), .html(let s), .variant(let s), .opaque(let s): return s
        case .number(let d): return RamusNumberFormat(language: context.language).format(d)
        case .integer(let i): return String(i)
        case .date(let d): return RamusDateFormat.dateFormatter(language: context.language).string(from: d)
        case .boolean(let b): return context.string(b ? "Option.Yes" : "Option.No")
        default: return ""
        }
    }

    /// Parses typed text (Java `stopCellEditing`). `original` is the value before editing.
    open func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        .invalid(message: context.string("WrongData"))
    }

    /// Options of combo editors (Boolean, Variant) or element pickers.
    open func choices(context: AttributeEditingContext) -> [AttributeChoice] { [] }

    /// Java `AttributeEditor.canApply()` + `showErrorMessage()`: nil when the field can be applied.
    open func validationMessage(_ field: AttributeFieldValue, context: AttributeEditingContext) -> String? { nil }

    /// Java `AttributeEditor.isSaveAnyway()`.
    open var isSaveAnyway: Bool { false }

    /// Java `AbstractAttributeEditor.apply`: writes the value (callers wrap it in a user transaction).
    open func apply(_ field: AttributeFieldValue, context: AttributeEditingContext) {
        guard let element = context.element else { return }
        context.engine.setAttributeValue(element: element, attribute: context.attribute,
                                         value: engineValue(from: field, context: context))
    }

    /// Java `getAttributePreferenciesEditor()`; nil when the type has no extra preferences.
    open func makePreferencesEditor() -> AttributeTypePreferencesEditor? { nil }
}

/// Java `AttributePreferenciesEditor`: the type specific part of the attribute preferences dialog.
public protocol AttributeTypePreferencesEditor: AnyObject {
    /// Java `createComponent(attribute, engine, rules)`: loads the state (`attribute == nil` for a new one).
    func load(attribute: Attribute?, engine: Engine, accessRules: AccessRules?)
    /// Java `canApply()`.
    var canApply: Bool { get }
    /// Java `apply(attribute, engine, rules)` (called inside the dialog's user transaction, after
    /// the attribute was created/renamed).
    func apply(attribute: Attribute, engine: Engine, accessRules: AccessRules?)
}

// MARK: - Registry

/// Registry of attribute editor models keyed by attribute type (`"Core.Text"`). The Core types
/// are registered on first use; other modules register theirs with `register(_:factory:)`.
public final class AttributeEditorRegistry {
    public static let shared = AttributeEditorRegistry()

    private let lock = NSLock()
    private var factories: [String: () -> AttributeEditorModel] = [:]
    private var cache: [String: AttributeEditorModel] = [:]

    public init(registerCoreTypes: Bool = true) {
        if registerCoreTypes { CoreAttributeEditors.register(into: self) }
    }

    /// Registers (or replaces) the editor of a type, e.g. `register("IDEF0.Stream") { StreamEditor() }`.
    public func register(_ typeKey: String, factory: @escaping () -> AttributeEditorModel) {
        lock.lock(); defer { lock.unlock() }
        factories[typeKey] = factory
        cache[typeKey] = nil
    }

    public func unregister(_ typeKey: String) {
        lock.lock(); defer { lock.unlock() }
        factories[typeKey] = nil
        cache[typeKey] = nil
    }

    public var registeredTypeKeys: [String] {
        lock.lock(); defer { lock.unlock() }
        return factories.keys.sorted()
    }

    /// True when a dedicated editor is registered (Java `findAttributePlugin(type) != null`).
    public func hasEditor(for type: AttributeType) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return factories[type.description] != nil
    }

    /// The editor of `type` (a read-only generic editor when none is registered).
    public func editor(for type: AttributeType) -> AttributeEditorModel {
        editor(forKey: type.description)
    }

    public func editor(forKey key: String) -> AttributeEditorModel {
        lock.lock(); defer { lock.unlock() }
        if let e = cache[key] { return e }
        let e = factories[key]?() ?? GenericAttributeEditorModel(typeKey: key)
        cache[key] = e
        return e
    }
}

/// Fallback for types without editor: read-only, `toString()` display.
public final class GenericAttributeEditorModel: AttributeEditorModel {
    private let key: String
    public init(typeKey: String) { key = typeKey }
    public override var typeKey: String { key }
    public override var isCellEditable: Bool { false }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }
    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        context.element.flatMap { context.engine.attributeValue(element: $0, attribute: context.attribute) }
    }
    public override func apply(_ field: AttributeFieldValue, context: AttributeEditingContext) {}
}

// MARK: - Formatters

/// Display formatting of attribute values, per type (Java renderers / value getters).
public enum AttributeFormatters {
    /// Renderer text of `value` of `attribute` (`element` gives context for OtherElement etc.).
    public static func displayText(engine: Engine, attribute: Attribute, value: Any?, element: Element? = nil,
                                   language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) -> String {
        let context = AttributeEditingContext(engine: engine, attribute: attribute, element: element, language: language)
        return AttributeEditorRegistry.shared.editor(for: attribute.attributeType).displayText(value, context: context)
    }

    /// Renderer alignment of the attribute's type.
    public static func alignment(for attribute: Attribute) -> AttributeValueAlignment {
        AttributeEditorRegistry.shared.editor(for: attribute.attributeType).alignment
    }
}

// MARK: - Transactions

/// Runs `body` as one user transaction (one undo step); joins an already open transaction.
@discardableResult
public func withAttributeTransaction<T>(_ engine: Engine, _ body: () throws -> T) rethrows -> T {
    guard let j = engine.journaled, !j.isUserTransactionStarted() else { return try body() }
    j.startUserTransaction()
    do {
        let r = try body()
        j.commitUserTransaction()
        return r
    } catch {
        j.rollbackUserTransaction()
        throw error
    }
}
