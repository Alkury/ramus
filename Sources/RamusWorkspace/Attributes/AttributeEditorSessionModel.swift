// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.attribute.{AttributeEditorPanel,
// AttributeEditorView, AttributeEditorDialog} and the editors' state (PriceEditComponent,
// ElementListAttributeEditor/OtherElementEditor selection, FileAttributePlugin.FileEditor,
// HTMLEditPanel, TextAttributePlugin editor).

import Foundation
import Observation
import RamusCore
import RamusAttributes

/// A toolbar action of an attribute editor (Java `AttributeEditor.getActions()`).
public struct AttributeEditorAction: Equatable, Sendable, Identifiable {
    /// Java ACTION_COMMAND_KEY (also the localisation key of the tooltip).
    public var command: String
    /// Legacy icon resource.
    public var icon: String?
    /// Shortcut in AppActionCatalog notation, e.g. "Cmd+NumPad+".
    public var shortcut: String?
    public var isEnabled: Bool
    public var id: String { command }
}

/// Editing session of one attribute value of one element: the state behind the attribute editor
/// panel and the attribute editor dialog. `value` is the typed edit state; `apply()` writes it in
/// one user transaction; `cancel()` restores the last saved value. While not dirty the session
/// follows engine changes (other views, undo/redo).
@Observable
public final class AttributeEditorSessionModel {
    public let engine: Engine
    public let element: Element
    public let attribute: Attribute
    public let editor: AttributeEditorModel
    public let context: AttributeEditingContext

    /// Current (edited) value.
    public var value: AttributeFieldValue {
        didSet { if value != oldValue { lastError = nil } }
    }
    /// Value at load / last apply (Java `savedValue`).
    public private(set) var savedValue: AttributeFieldValue
    /// Message of the last failed parse/apply (red border / error dialog in Java).
    public private(set) var lastError: String?
    /// Options of combo/picker editors (Boolean, Variant, OtherElement, ElementList).
    public private(set) var choices: [AttributeChoice] = []
    /// Table editor (Core.Table only).
    public private(set) var tableModel: TableAttributeEditorModel?

    @ObservationIgnored private var listeners: EngineListenerBag

    public init(engine: Engine, element: Element, attribute: Attribute, accessRules: AccessRules? = nil,
                language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage,
                initialValue: Any?? = nil, registry: AttributeEditorRegistry = .shared) {
        self.engine = engine
        self.element = element
        self.attribute = attribute
        self.editor = registry.editor(for: attribute.attributeType)
        self.context = AttributeEditingContext(engine: engine, attribute: attribute, element: element,
                                               accessRules: accessRules, language: language)
        let raw: Any? = initialValue ?? engine.attributeValue(element: element, attribute: attribute)
        let v = editor.fieldValue(from: raw, context: context)
        value = v
        savedValue = v
        listeners = EngineListenerBag(engine: engine)
        choices = editor.choices(context: context)
        if attribute.attributeType.description == "Core.Table" {
            tableModel = TableAttributeEditorModel(engine: engine, element: element, attribute: attribute,
                                                   accessRules: accessRules, language: language)
        }
        listeners.onElementAttributeChanged { [weak self] event in
            guard let self = self, event.element?.id == self.element.id, event.attribute?.id == self.attribute.id else { return }
            self.reloadFromEngine()
        }
        let prefix = StreamBackedAttribute.prefix(element: element, attribute: attribute)
        listeners.onStream { [weak self] event in
            guard let self = self, event.isJournaled, event.path.hasPrefix(prefix) else { return }
            self.reloadFromEngine()
        }
    }

    // MARK: State

    public var isDirty: Bool { value != savedValue }
    /// Java `rules.canUpdateElement(element, attribute)`: Apply/OK enabled.
    public var canUpdate: Bool { context.canUpdate && editor.isCellEditable }
    /// False for editors that save immediately (Table): the panel shows only "Close".
    public var isAcceptable: Bool { editor.isAcceptable }
    /// Java `isSaveAnyway()`.
    public var isSaveAnyway: Bool { editor.isSaveAnyway }

    /// Dialog title `AttributeEditorDialog.Title - <element> | <attribute>`.
    public var title: String {
        WorkspaceStrings.string("AttributeEditorDialog.Title", language: context.language) + " - " + element.name + " | " + attribute.name
    }

    /// Text for a single-line field (inline editor).
    public var text: String { editor.editingText(value, context: context) }

    /// Parses `text` into `value`; false (and `lastError`) when invalid.
    @discardableResult
    public func setText(_ text: String) -> Bool {
        switch editor.parse(text, original: savedValue, context: context) {
        case .value(let v): value = v; lastError = nil; return true
        case .invalid(let m): lastError = m; return false
        }
    }

    /// Reloads options (Variant popup did that each time it opened).
    public func refreshChoices() { choices = editor.choices(context: context) }

    private func reloadFromEngine() {
        let v = editor.fieldValue(from: engine.attributeValue(element: element, attribute: attribute), context: context)
        if !isDirty { value = v }
        savedValue = v
        refreshChoices()
    }

    // MARK: Apply / cancel

    /// Java `AttributeEditorPanel.apply()`: validation, then one user transaction.
    @discardableResult
    public func apply() -> Bool {
        guard canUpdate else { return false }
        if let m = editor.validationMessage(value, context: context) {
            lastError = m
            return false
        }
        if !editor.isAcceptable { return true }
        withAttributeTransaction(engine) {
            editor.apply(value, context: context)
        }
        savedValue = editor.fieldValue(from: engine.attributeValue(element: element, attribute: attribute), context: context)
        value = savedValue
        lastError = nil
        return true
    }

    /// Java `cancel()` of the editor view: back to the saved value.
    public func cancel() {
        value = savedValue
        lastError = nil
    }

    public func close() {
        listeners.removeAll()
        tableModel?.close()
    }

    // MARK: Type specific helpers

    /// Price table: Add (`Record.Add`).
    public func addPriceRow() {
        var rows = priceRows
        rows.append(PriceRow())
        value = .prices(rows)
    }

    /// Price table: Remove (`Record.Remove`) of the selected rows.
    public func removePriceRows(_ indices: IndexSet) {
        value = .prices(priceRows.enumerated().filter { !indices.contains($0.offset) }.map(\.element))
    }

    public func setPriceRow(_ index: Int, _ row: PriceRow) {
        var rows = priceRows
        guard rows.indices.contains(index) else { return }
        rows[index] = row
        value = .prices(rows)
    }

    /// Price value cell: parsed like a Double cell; false when invalid.
    @discardableResult
    public func setPriceValueText(_ index: Int, _ text: String) -> Bool {
        var rows = priceRows
        guard rows.indices.contains(index) else { return false }
        if text.trimmingCharacters(in: .whitespaces).isEmpty { rows[index].value = nil } else {
            guard let d = DoubleAttributeEditor.parseNumber(text, context: context) else {
                lastError = context.string("WrongData"); return false
            }
            rows[index].value = d
        }
        value = .prices(rows)
        return true
    }

    public var priceRows: [PriceRow] {
        if case .prices(let r) = value { return r }
        return []
    }

    /// Element list: check box state of an offered element.
    public func isElementSelected(_ elementId: Int) -> Bool {
        switch value {
        case .elements(let ids): return ids.contains(elementId)
        case .element(let id): return id == elementId
        default: return false
        }
    }

    /// Element list: toggles a check box. OtherElement: radio selection (re-selecting clears).
    public func toggleElement(_ elementId: Int) {
        if editor is OtherElementAttributeEditor {
            value = isElementSelected(elementId) ? .empty : .element(elementId)
            return
        }
        var ids: [Int] = []
        if case .elements(let cur) = value { ids = cur }
        if let i = ids.firstIndex(of: elementId) { ids.remove(at: i) } else { ids.append(elementId) }
        value = .elements(ids)
    }

    /// File: `FileEditor.Load`.
    public func loadFile(from url: URL) throws {
        value = .file(try FileAttributeEditor.load(contentsOf: url))
    }

    /// File: `FileEditor.Clear`.
    public func clearFile() { value = .empty }

    /// File: `FileEditor.SaveAs` (the view asks `File.Exists` before overwriting).
    public func saveFile(to url: URL) throws {
        guard case .file(let f) = value else { return }
        try f.data.write(to: url)
    }

    /// File: `FileEditor.Open` — writes a temporary copy to hand to the system.
    public func temporaryFileCopy() throws -> URL? {
        guard case .file(let f) = value else { return nil }
        let url = FileAttributeEditor.temporaryURL(for: f)
        try f.data.write(to: url)
        return url
    }

    // MARK: Spell checking (Text / HTMLText popup menu)

    /// Whether the text editors offer the spell-check popup (`Editor.SpellCheck`, `Editor.Language`).
    public var supportsSpellChecking: Bool { editor is TextAttributeEditor || editor is HTMLTextAttributeEditor }

    /// Project setting `SPELL_CHECK` (default on).
    public var isSpellCheckEnabled: Bool { SpellSettings.isSpellCheck(engine: engine) }

    /// Dictionary id used for checking (`en_GB`, `ru`, `uk_UA`) — map to `NSSpellChecker` languages.
    public var spellDictionaryId: String { SpellSettings.dictionary(engine: engine, language: context.language) }

    /// Popup check box `Editor.SpellCheck` (one undo step, stored in the project).
    public func setSpellCheckEnabled(_ on: Bool) {
        withAttributeTransaction(engine) {
            SpellSettings.save(engine: engine, spellCheck: on, dictionaryId: spellDictionaryId, language: context.language)
        }
    }

    /// Popup radio items of `Editor.Language`.
    public func setSpellDictionary(_ id: String) {
        withAttributeTransaction(engine) {
            SpellSettings.save(engine: engine, spellCheck: isSpellCheckEnabled, dictionaryId: id, language: context.language)
        }
    }

    /// Toolbar actions of the editor (Java `getActions()`).
    public var actions: [AttributeEditorAction] {
        if let t = tableModel { return t.actions }
        if editor is HTMLTextAttributeEditor {
            return [AttributeEditorAction(command: "HTMLEditor.Options", icon: "/com/ramussoft/gui/preferencies.png", shortcut: nil, isEnabled: true),
                    AttributeEditorAction(command: "HTMLEditor.OpenInEditor", icon: "/com/ramussoft/gui/open.png", shortcut: nil,
                                          isEnabled: canUpdate)]
        }
        return []
    }
}

/// The big "Attribute editor" panel (Java `AttributeEditorView`, id `AttributeEditorView`,
/// workspace `Workspace.Qualifiers`, position EAST). Shows `AttributeEditor.Empty` when nothing is
/// active; buttons Apply and Cancel (no OK). Activating another attribute first applies pending
/// changes of the current one (Java did `panel.ok()` silently).
@Observable
public final class AttributeEditorViewModel {
    public let engine: Engine
    public let accessRules: AccessRules?
    public let language: WorkspaceLanguage
    public private(set) var session: AttributeEditorSessionModel?

    @ObservationIgnored private var listeners: EngineListenerBag

    public init(engine: Engine, accessRules: AccessRules? = nil, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) {
        self.engine = engine
        self.accessRules = accessRules
        self.language = language
        listeners = EngineListenerBag(engine: engine)
        listeners.onElement(deleted: { [weak self] event in
            guard let self = self, let s = self.session, event.oldElement?.id == s.element.id else { return }
            s.close()
            self.session = nil
        })
    }

    /// Placeholder text while no attribute is active.
    public var emptyText: String { WorkspaceStrings.string("AttributeEditor.Empty", language: language) }

    /// Java `ACTIVATE_ATTRIBUTE`. `metadata` overrides the engine value (Java event metadata).
    public func activate(element: Element?, attribute: Attribute?, metadata: Any? = nil) {
        if let s = session {
            if s.canUpdate && (s.isDirty || s.isSaveAnyway) { s.apply() }
            s.close()
        }
        guard let element = element, let attribute = attribute else { session = nil; return }
        session = AttributeEditorSessionModel(engine: engine, element: element, attribute: attribute, accessRules: accessRules,
                                              language: language, initialValue: metadata.map { Optional($0) })
    }

    public func apply() { session?.apply() }
    public func cancel() { session?.cancel() }

    public func close() {
        session?.close()
        session = nil
        listeners.removeAll()
    }
}
