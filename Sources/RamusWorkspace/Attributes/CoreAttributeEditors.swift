// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.attribute.{TextAttributePlugin,
// TextPanelWithLinksDetector, DoubleAttributePlugin, DoubleCellRendererWithFix, LongAttributePlugin,
// DateAttributePlugin, DateChooserCellEditor, BooleanAttributePlugin, BooleanEditor, BooleanRenderer,
// CurrencyAttributePlugin, PriceAttributePlugin, PriceEditComponent, VariantAttributePlugin,
// OtherElementPlugin, OtherElementEditor, OtherElementTableCellEditor, ElementListPlugin,
// ElementListAttributeEditor, FileAttributePlugin, HTMLTextAttributePlugin, HTMLEditPanel, TablePlugin}.

import Foundation
import RamusCore
import RamusAttributes

/// Registers the editors of the attribute types of RamusAttributes.
public enum CoreAttributeEditors {
    public static func register(into registry: AttributeEditorRegistry) {
        registry.register("Core.Text") { TextAttributeEditor() }
        registry.register("Core.HTMLText") { HTMLTextAttributeEditor() }
        registry.register("Core.Double") { DoubleAttributeEditor() }
        registry.register("Core.Long") { LongAttributeEditor() }
        registry.register("Core.Date") { DateAttributeEditor() }
        registry.register("Core.Boolean") { BooleanAttributeEditor() }
        registry.register("Core.Currency") { CurrencyAttributeEditor() }
        registry.register("Core.Price") { PriceAttributeEditor() }
        registry.register("Core.Variant") { VariantAttributeEditor() }
        registry.register("Core.OtherElement") { OtherElementAttributeEditor() }
        registry.register("Core.ElementList") { ElementListAttributeEditor() }
        registry.register("Core.File") { FileAttributeEditor() }
        registry.register("Core.Table") { TableAttributeEditor() }
        registry.register("Core.Icon") { IconAttributeEditor() }
        registry.register("Core.Hierarchical") { HierarchicalAttributeEditor() }
        registry.register("Eval.Function") { FunctionAttributeEditor() }
    }
}

// MARK: - Text

/// Core.Text: one-line text cell editor, multi-line text area in the editor panel (with spell
/// check popup: `Editor.SpellCheck`, `Editor.Language`), URLs rendered as links.
public final class TextAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Text" }

    /// Java `TextAttributePlugin.urlPattern`.
    public static let urlPattern = try! NSRegularExpression(
        pattern: "(?:^|[\\W])((ht|f)tp(s?):\\/\\/|www\\.)(([\\w\\-]+\\.){1,}?([\\w\\-.~]+\\/?)*[\\p{Alnum}.,%_=?&#\\-+()\\[\\]\\*$~@!:/{};']*)",
        options: [.caseInsensitive, .anchorsMatchLines, .dotMatchesLineSeparators])

    /// URL ranges found in `text` (Java `transformURLIntoLinks` / `TextPanelWithLinksDetector`).
    /// Each entry is the matched link text (without the leading non-word character).
    public static func links(in text: String) -> [(range: Range<String.Index>, url: String)] {
        let ns = text as NSString
        var res: [(Range<String.Index>, String)] = []
        for m in urlPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var r = m.range
            // Group 0 may start with the separating non-word char.
            let first = ns.substring(with: NSRange(location: r.location, length: min(1, r.length)))
            if let c = first.unicodeScalars.first, !CharacterSet.alphanumerics.contains(c), c != "_" {
                r = NSRange(location: r.location + 1, length: r.length - 1)
            }
            guard let range = Range(r, in: text) else { continue }
            var url = String(text[range])
            if url.lowercased().hasPrefix("www.") { url = "http://" + url }
            res.append((range, url))
        }
        return res
    }

    /// Java `transformURLIntoLinks`: HTML with `<a href>` for every URL, or nil when there is none.
    public static func htmlWithLinks(_ text: String) -> String? {
        let ns = text as NSString
        let matches = urlPattern.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return nil }
        var sb = "<html><body>"
        var last = 0
        for m in matches {
            sb += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let found = ns.substring(with: m.range)
            sb += "<a href='" + found + "'>" + found + "</a>"
            last = m.range.location + m.range.length
        }
        sb += ns.substring(from: last)
        return sb + "</body></html>"
    }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let value = value else { return .empty }
        return .text((value as? String) ?? String(describing: value))
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        switch field {
        case .text(let s), .variant(let s), .html(let s): return s
        default: return nil
        }
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let value = value else { return "" }
        return (value as? String) ?? String(describing: value)
    }

    /// Java editor `getValue`: `""` stays empty only when the original value was null.
    public override func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        if text.isEmpty && original.isEmpty { return .value(.empty) }
        return .value(.text(text))
    }
}

// MARK: - Double

/// Core.Double: right-aligned, `DecimalFormatWithFix` display, NaN/Infinity shown as `WrongData`;
/// input may be an expression (`=2*3` or `2*3`, Java parsed it with Eval); empty clears.
open class DoubleAttributeEditor: AttributeEditorModel {
    open override var typeKey: String { "Core.Double" }
    open override var alignment: AttributeValueAlignment { .trailing }

    open override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let d = JavaValue.double(value) else { return .empty }
        return .number(d)
    }

    open override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        switch field {
        case .number(let d): return d
        case .integer(let i): return Double(i)
        default: return nil
        }
    }

    open override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let d = JavaValue.double(value) else { return value.map { String(describing: $0) } ?? "" }
        if d.isNaN || d.isInfinite { return context.string("WrongData") }
        return RamusNumberFormat(language: context.language).format(d)
    }

    open override func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        let s = text.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return .value(.empty) }
        if let d = DoubleAttributeEditor.parseNumber(s, context: context) { return .value(.number(d)) }
        return .invalid(message: context.string("WrongData"))
    }

    /// Java `DecimalFormatWithFix.parse`: strips a leading `=`, then evaluates. A plain number in
    /// the UI language's format is accepted first; expressions go through the formula service.
    public static func parseNumber(_ text: String, context: AttributeEditingContext) -> Double? {
        var s = text.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("=") { s.removeFirst() }
        if let d = RamusNumberFormat(language: context.language).base.parse(s) { return d }
        if let d = JavaDecimalFormat(symbols: .javaDefault(.en)).parse(s) { return d }
        if let service = context.formulaService, let d = try? service.evaluateNumber(s) { return d }
        return nil
    }
}

// MARK: - Long

/// Core.Long: right-aligned; `Long.parseLong` input; empty clears.
public final class LongAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Long" }
    public override var alignment: AttributeValueAlignment { .trailing }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let v = JavaValue.long(value) else { return .empty }
        return .integer(v)
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        switch field {
        case .integer(let i): return i
        case .number(let d): return Int(d)
        default: return nil
        }
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let v = value else { return "" }
        return JavaValue.long(v).map { String($0) } ?? String(describing: v)
    }

    public override func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        if text.isEmpty { return .value(.empty) }
        // Java `new Long(s)`: optional sign, decimal digits only, no blanks.
        var digits = Substring(text)
        if digits.first == "-" || digits.first == "+" { digits = digits.dropFirst() }
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let v = Int(text.hasPrefix("+") ? String(text.dropFirst()) : text) else {
            return .invalid(message: context.string("WrongData"))
        }
        return .value(.integer(v))
    }
}

// MARK: - Date

/// Core.Date: `dd.MM.yyyy` display, date chooser editor.
public final class DateAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Date" }
    public override var cellEditorKind: AttributeCellEditorKind { .datePicker }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let d = value as? Date else { return .empty }
        return .date(d)
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        if case .date(let d) = field { return d }
        return nil
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let d = value as? Date else { return "" }
        return RamusDateFormat.dateFormatter(language: context.language).string(from: d)
    }

    public override func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return .value(.empty) }
        guard let d = RamusDateFormat.parse(text, language: context.language) else {
            return .invalid(message: context.string("WrongData"))
        }
        return .value(.date(d))
    }
}

// MARK: - Boolean

/// Core.Boolean: combo `"", Option.Yes, Option.No`; renderer shows Yes/No/empty.
public final class BooleanAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Boolean" }
    public override var cellEditorKind: AttributeCellEditorKind { .comboBox }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let b = JavaValue.bool(value) else { return .empty }
        return .boolean(b)
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        if case .boolean(let b) = field { return b }
        return nil
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let b = JavaValue.bool(value) else { return "" }
        return context.string(b ? "Option.Yes" : "Option.No")
    }

    public override func choices(context: AttributeEditingContext) -> [AttributeChoice] {
        [AttributeChoice(id: 0, title: "", value: .empty),
         AttributeChoice(id: 1, title: context.string("Option.Yes"), value: .boolean(true)),
         AttributeChoice(id: 2, title: context.string("Option.No"), value: .boolean(false))]
    }

    public override func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        let s = text.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return .value(.empty) }
        if s.caseInsensitiveCompare(context.string("Option.Yes")) == .orderedSame || s.lowercased() == "true" { return .value(.boolean(true)) }
        if s.caseInsensitiveCompare(context.string("Option.No")) == .orderedSame || s.lowercased() == "false" { return .value(.boolean(false)) }
        return .invalid(message: context.string("WrongData"))
    }
}

// MARK: - Currency

/// Core.Currency: a Double editor whose renderer uses the attribute's currency (property
/// `CurrencyPropertyPersistent.code`; none = number format). Preferences: currency code.
public final class CurrencyAttributeEditor: DoubleAttributeEditor {
    public override var typeKey: String { "Core.Currency" }

    /// Currency code of the attribute (nil = "ByDefault").
    public static func currencyCode(engine: Engine, attribute: Attribute) -> String? {
        guard attribute.id >= 0 else { return nil }
        return (engine.attributeValue(element: nil, attribute: attribute) as? CurrencyPropertyPersistent)?.code
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let code = CurrencyAttributeEditor.currencyCode(engine: context.engine, attribute: context.attribute) else {
            return super.displayText(value, context: context)
        }
        guard let d = JavaValue.double(value) else { return "" }
        return RamusCurrencyFormat.format(code: code, language: context.language).format(d)
    }

    public override func makePreferencesEditor() -> AttributeTypePreferencesEditor? { CurrencyPreferencesEditor() }
}

// MARK: - Price

/// Core.Price: dialog editor with a table (Date | Price) and Add/Remove rows; renderer shows the
/// last non-empty price in the default currency format; an empty table stores nothing.
public final class PriceAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Price" }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }
    public override var alignment: AttributeValueAlignment { .trailing }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let p = value as? Price, !p.data.isEmpty else { return .empty }
        return .prices(p.data.map { PriceRow(startDate: $0.startDate, value: $0.value) })
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        guard case .prices(let rows) = field, !rows.isEmpty else { return nil }
        return Price(data: rows.map { row in
            let p = PricePersistent()
            p.startDate = row.startDate
            p.value = row.value
            return p
        })
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let p = value as? Price else { return "" }
        var res: Double?
        for row in p.data where row.value != nil { res = row.value }
        guard let r = res else { return "" }
        return RamusCurrencyFormat.defaultFormat(language: context.language).format(r)
    }

    /// Price table column titles: `AttributeType.Core.Date`, `AttributeType.Core.Price`.
    public static func columnTitles(language: WorkspaceLanguage) -> [String] {
        [WorkspaceStrings.string("AttributeType.Core.Date", language: language),
         WorkspaceStrings.string("AttributeType.Core.Price", language: language)]
    }
}

// MARK: - Variant

/// Core.Variant: editable combo (empty + variants); typing a new text adds a variant (engine
/// converter). Preferences: the list of variants.
public final class VariantAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Variant" }
    public override var cellEditorKind: AttributeCellEditorKind { .editableComboBox }

    public static func variants(engine: Engine, attribute: Attribute) -> [VariantPropertyPersistent] {
        (engine.attributeValue(element: nil, attribute: attribute) as? [VariantPropertyPersistent]) ?? []
    }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let value = value else { return .empty }
        return .variant((value as? String) ?? String(describing: value))
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        switch field {
        case .variant(let s), .text(let s): return s.isEmpty ? nil : s
        default: return nil
        }
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let value = value else { return "" }
        return (value as? String) ?? String(describing: value)
    }

    public override func choices(context: AttributeEditingContext) -> [AttributeChoice] {
        var res = [AttributeChoice(id: -1, title: "", value: .empty)]
        for p in VariantAttributeEditor.variants(engine: context.engine, attribute: context.attribute) {
            res.append(AttributeChoice(id: p.variantId, title: p.value ?? "", value: .variant(p.value ?? "")))
        }
        return res
    }

    public override func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        text.isEmpty ? .value(.empty) : .value(.variant(text))
    }

    public override func makePreferencesEditor() -> AttributeTypePreferencesEditor? { VariantPreferencesEditor() }
}

// MARK: - OtherElement

/// Core.OtherElement: a reference to an element of another qualifier. Renderer: the value of the
/// configured display attribute; cell editor: code/value fields with a popup list (first entry
/// `EmptyValue`); editor panel: radio-selectable element table.
public final class OtherElementAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.OtherElement" }
    public override var cellEditorKind: AttributeCellEditorKind { .elementPicker }

    /// The configured qualifier and display attribute (nil when not found).
    public static func target(engine: Engine, attribute: Attribute) -> (qualifier: Qualifier?, attribute: Attribute?) {
        guard let p = engine.attributeValue(element: nil, attribute: attribute) as? OtherElementPropertyPersistent else { return (nil, nil) }
        return (engine.qualifier(withId: p.qualifier), engine.attribute(withId: p.qualifierAttribute))
    }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let id = JavaValue.long(value), id > -1 else { return .empty }
        return .element(id)
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        if case .element(let id) = field { return id }
        return nil
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        let t = OtherElementAttributeEditor.target(engine: context.engine, attribute: context.attribute)
        guard let q = t.qualifier, let a = t.attribute else { return context.string("AttributeOrQualifierNotFound") }
        guard let id = JavaValue.long(value), let e = context.engine.element(withId: id), e.qualifierId == q.id else { return "" }
        let v = context.engine.attributeValue(element: e, attribute: a)
        let nested = AttributeEditingContext(engine: context.engine, attribute: a, element: e, language: context.language,
                                             formulaService: context.formulaService)
        return AttributeEditorRegistry.shared.editor(for: a.attributeType).displayText(v, context: nested)
    }

    /// Popup list: `EmptyValue` then every element of the qualifier in tree order with its code.
    public override func choices(context: AttributeEditingContext) -> [AttributeChoice] {
        var res = [AttributeChoice(id: -1, title: context.string("EmptyValue"), value: .empty)]
        let t = OtherElementAttributeEditor.target(engine: context.engine, attribute: context.attribute)
        guard let q = t.qualifier, let a = t.attribute else { return res }
        let rs = RowSet(engine: context.engine, qualifier: q, attributes: [a], readOnly: true)
        defer { rs.close() }
        for row in rs.allRows() {
            let v = row.attribute(a)
            res.append(AttributeChoice(id: row.elementId, code: row.code, title: v.map { String(describing: $0) } ?? "",
                                       value: .element(row.elementId)))
        }
        return res
    }

    /// Java `searchByCode`: first choice whose code starts with `code` (index into `choices`).
    public static func indexOfChoice(byCode code: String, in choices: [AttributeChoice]) -> Int? {
        if code.isEmpty { return 0 }
        return choices.indices.first { $0 > 0 && choices[$0].code.hasPrefix(code) }
    }

    /// Java `searchByValue`: first choice whose text contains `value` (case-insensitive).
    public static func indexOfChoice(byValue value: String, in choices: [AttributeChoice]) -> Int? {
        if value.isEmpty { return 0 }
        let v = value.lowercased()
        return choices.indices.first { $0 > 0 && choices[$0].title.lowercased().contains(v) }
    }

    public override func editingText(_ field: AttributeFieldValue, context: AttributeEditingContext) -> String {
        guard case .element(let id) = field else { return "" }
        return choices(context: context).first { $0.id == id }?.title ?? ""
    }

    /// Typed text: exact title, then code prefix, then title contains.
    public override func parse(_ text: String, original: AttributeFieldValue, context: AttributeEditingContext) -> AttributeParseResult {
        if text.isEmpty { return .value(.empty) }
        let cs = choices(context: context)
        if let c = cs.dropFirst().first(where: { $0.title == text }) { return .value(c.value) }
        if let i = OtherElementAttributeEditor.indexOfChoice(byCode: text, in: cs) { return .value(cs[i].value) }
        if let i = OtherElementAttributeEditor.indexOfChoice(byValue: text, in: cs) { return .value(cs[i].value) }
        return .invalid(message: context.string("WrongData"))
    }

    public override func makePreferencesEditor() -> AttributeTypePreferencesEditor? { OtherElementPreferencesEditor() }
}

// MARK: - ElementList

/// Core.ElementList ("Projection"): links elements of two qualifiers. The editor panel shows the
/// elements of the *other* qualifier with check boxes; the cell shows the type name.
public final class ElementListAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.ElementList" }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }

    /// The qualifier whose elements are offered and whether `element` is on the right side
    /// (Java `left == true` means the offered elements are `element1`).
    public static func otherSide(engine: Engine, attribute: Attribute, element: Element) -> (qualifier: Qualifier?, left: Bool) {
        let p = (engine.attributeValue(element: nil, attribute: attribute) as? ElementListPropertyPersistent) ?? ElementListPropertyPersistent()
        if p.qualifier1 == element.qualifierId { return (engine.qualifier(withId: p.qualifier2), false) }
        return (engine.qualifier(withId: p.qualifier1), true)
    }

    /// Connection type names (property `connectionTypes`, one per line).
    public static func connectionTypes(engine: Engine, attribute: Attribute) -> [String] {
        let p = engine.attributeValue(element: nil, attribute: attribute) as? ElementListPropertyPersistent
        return (p?.connectionTypes ?? "").split(whereSeparator: \.isNewline).map(String.init).filter { !$0.isEmpty }
    }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let element = context.element else { return .empty }
        let list = (value as? [ElementListPersistent]) ?? []
        let left = ElementListAttributeEditor.otherSide(engine: context.engine, attribute: context.attribute, element: element).left
        return .elements(list.map { left ? $0.element1Id : $0.element2Id })
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        guard let element = context.element else { return nil }
        guard case .elements(let ids) = field else { return [ElementListPersistent]() }
        let left = ElementListAttributeEditor.otherSide(engine: context.engine, attribute: context.attribute, element: element).left
        let list = ids.map { left ? ElementListPersistent(element1Id: $0, element2Id: element.id)
                                  : ElementListPersistent(element1Id: element.id, element2Id: $0) }
        return list.sorted { $0 < $1 }
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        context.string("AttributeType.Core.ElementList")
    }

    /// The elements of the other qualifier (tree order). For the attributes qualifier the title is
    /// "name (type)" as Java showed name + type columns.
    public override func choices(context: AttributeEditingContext) -> [AttributeChoice] {
        guard let element = context.element,
              let q = ElementListAttributeEditor.otherSide(engine: context.engine, attribute: context.attribute, element: element).qualifier
        else { return [] }
        let rs = RowSet(engine: context.engine, qualifier: q, attributes: [], readOnly: true)
        defer { rs.close() }
        return rs.allRows().map { AttributeChoice(id: $0.elementId, code: $0.code, title: $0.name, value: .element($0.elementId)) }
    }

    public override func makePreferencesEditor() -> AttributeTypePreferencesEditor? { ElementListPreferencesEditor() }
}

// MARK: - File

/// Core.File: attached file (Load / Clear / Open / Save as; name, path, modified and upload times).
public final class FileAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.File" }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let p = value as? FilePersistent else { return .empty }
        return .file(FileAttachment(name: p.name ?? "", path: p.path ?? "", data: p.data ?? Data(),
                                    lastModified: p.lastModifiedTime, uploaded: p.uploadTime))
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        guard case .file(let f) = field else { return nil }
        let p = FilePersistent()
        p.name = f.name
        p.path = f.path
        p.data = f.data
        p.lastModifiedTime = f.lastModified
        p.uploadTime = f.uploaded
        return p
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        context.string("AttributeType.Core.File")
    }

    /// Like HTMLText: the file bytes go through the journal first (undoable).
    public override func apply(_ field: AttributeFieldValue, context: AttributeEditingContext) {
        guard let element = context.element else { return }
        let p = engineValue(from: field, context: context) as? FilePersistent
        context.engine.setUndoableStream(path: StreamBackedAttribute.path(element: element, attribute: context.attribute, file: "file"),
                                         data: p?.data)
        context.engine.setAttributeValue(element: element, attribute: context.attribute, value: p)
    }

    /// Java "Load": reads a file into an attachment (upload time = now). Remember the path under
    /// the app option `FILE_PLUGIN_LAST_FILE`.
    public static func load(contentsOf url: URL, now: Date = Date()) throws -> FileAttachment {
        let data = try Data(contentsOf: url)
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        return FileAttachment(name: url.lastPathComponent, path: url.path, data: data,
                              lastModified: attrs?[.modificationDate] as? Date, uploaded: now)
    }

    /// Java "Open": temp file name, `name(n).ext` when the name is taken (Java dropped the dot).
    public static func temporaryURL(for attachment: FileAttachment, directory: URL = FileManager.default.temporaryDirectory) -> URL {
        var url = directory.appendingPathComponent(attachment.name)
        var n = 0
        while FileManager.default.fileExists(atPath: url.path) {
            n += 1
            let ext = (attachment.name as NSString).pathExtension
            let base = (attachment.name as NSString).deletingPathExtension
            url = directory.appendingPathComponent(ext.isEmpty ? "\(base)(\(n))" : "\(base)(\(n)).\(ext)")
        }
        return url
    }

    /// Labels of the info rows: `FileEditor.FileName`, `.FilePath`, `.LastModifiedTime`, `.UploadTime`.
    public static func infoRows(_ f: FileAttachment?, language: WorkspaceLanguage) -> [(title: String, value: String)] {
        let df = RamusDateFormat.dateTimeFormatter(language: language)
        func s(_ k: String) -> String { WorkspaceStrings.string(k, language: language) }
        return [(s("FileEditor.FileName"), f?.name ?? ""), (s("FileEditor.FilePath"), f?.path ?? ""),
                (s("FileEditor.LastModifiedTime"), f?.lastModified.map(df.string(from:)) ?? ""),
                (s("FileEditor.UploadTime"), f?.uploaded.map(df.string(from:)) ?? "")]
    }
}

// MARK: - HTMLText

/// Core.HTMLText ("Description"): rich text editor; empty text stores nothing. The cell shows
/// the type name. Actions: `HTMLEditor.Options` (external editor path, app option `HTML_EDITOR`),
/// `HTMLEditor.OpenInEditor`.
public final class HTMLTextAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.HTMLText" }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let page = value as? HTMLPage, let data = page.data else { return .empty }
        return .html(String(decoding: data, as: UTF8.self))
    }

    /// True for text that only holds an empty HTML skeleton (Java compared with the editor's
    /// initial `emptyValue`).
    public static func isBlankHTML(_ html: String) -> Bool {
        var s = html
        if let r = try? NSRegularExpression(pattern: "<[^>]*>", options: []) {
            s = r.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: "")
        }
        s = s.replacingOccurrences(of: "&nbsp;", with: " ")
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !html.lowercased().contains("<img")
    }

    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        switch field {
        case .html(let s), .text(let s):
            if HTMLTextAttributeEditor.isBlankHTML(s) { return nil }
            let path = context.element.map { "/elements/\($0.id)/\(context.attribute.id)/Core/index.html" }
            return HTMLPage(data: Data(s.utf8), path: path)
        default: return nil
        }
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        context.string("AttributeType.Core.HTMLText")
    }

    /// Writes the page; the stream is first written through the journal so the edit is undoable
    /// (the converter itself writes streams outside the journal).
    public override func apply(_ field: AttributeFieldValue, context: AttributeEditingContext) {
        guard let element = context.element else { return }
        let page = engineValue(from: field, context: context) as? HTMLPage
        context.engine.setUndoableStream(path: StreamBackedAttribute.path(element: element, attribute: context.attribute, file: "index.html"),
                                         data: page?.data)
        context.engine.setAttributeValue(element: element, attribute: context.attribute, value: page)
    }
}

/// Stream paths of the file-like attribute types (`AbstractFilePlugin.getFilePath`).
public enum StreamBackedAttribute {
    public static func path(element: Element, attribute: Attribute, file: String) -> String {
        "/elements/\(element.id)/\(attribute.id)/Core/" + file
    }

    /// Prefix of every stream of a value (used to follow undo/redo of stream writes).
    public static func prefix(element: Element, attribute: Attribute) -> String {
        "/elements/\(element.id)/\(attribute.id)/"
    }
}

// MARK: - Table

/// Core.Table: rows are elements of `TableQualifier_<id>`; edited with `TableAttributeEditorModel`
/// (changes are saved at once, so the editor panel only offers "Close").
public final class TableAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Table" }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }
    public override var isAcceptable: Bool { false }

    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let e = context.element else { return .table(rowCount: 0) }
        return .table(rowCount: StandardAttributesPlugin.tableElements(context.engine, attribute: context.attribute, element: e).count)
    }

    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        context.string("AttributeType.Core.Table")
    }

    public override func apply(_ field: AttributeFieldValue, context: AttributeEditingContext) {}

    public override func makePreferencesEditor() -> AttributeTypePreferencesEditor? { TablePreferencesEditor() }
}

// MARK: - System types

/// Core.Icon (system): icon of the icons qualifier.
public final class IconAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Icon" }
    public override var isCellEditable: Bool { false }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }
    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        guard let p = value as? IconPersistent, let d = p.icon else { return .empty }
        return .icon(IconImage(name: p.name ?? "", data: d))
    }
    public override func engineValue(from field: AttributeFieldValue, context: AttributeEditingContext) -> Any? {
        guard case .icon(let i) = field else { return nil }
        let p = IconPersistent()
        p.name = i.name
        p.icon = i.data
        return p
    }
    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        (value as? IconPersistent)?.name ?? ""
    }
}

/// Core.Hierarchical (system): tree position, never shown.
public final class HierarchicalAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Core.Hierarchical" }
    public override var isCellEditable: Bool { false }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }
    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue { .opaque("") }
    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String { "" }
    public override func apply(_ field: AttributeFieldValue, context: AttributeEditingContext) {}
}

/// Eval.Function (system): qualifier formulas (edited with `QualifierFormulasModel`).
public final class FunctionAttributeEditor: AttributeEditorModel {
    public override var typeKey: String { "Eval.Function" }
    public override var isCellEditable: Bool { false }
    public override var cellEditorKind: AttributeCellEditorKind { .dialog }
    public override func fieldValue(from value: Any?, context: AttributeEditingContext) -> AttributeFieldValue {
        .opaque(displayText(value, context: context))
    }
    public override func displayText(_ value: Any?, context: AttributeEditingContext) -> String {
        guard let list = value as? [Any], !list.isEmpty else { return "" }
        return context.string("Qualifier.Formulas") + " (\(list.count))"
    }
    public override func apply(_ field: AttributeFieldValue, context: AttributeEditingContext) {}
}
