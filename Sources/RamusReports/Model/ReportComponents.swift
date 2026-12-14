// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.editor.xml.Attribute and
// com.ramussoft.report.editor.xml.components.{XMLComponent, Report, Label, Table, TableColumn,
// ColumnElement, TableColumnHeader, TableColumnBody}: the components of an XML report form
// and their editable properties, without the Swing painting.

import Foundation

/// Java `Attribute` type constants (`TEXT` ... `MODEL`): how a property is edited.
public enum ReportAttributeKind: Int, Sendable {
    /// Free text (texts with "[queries]", HTML style, widths, order numbers).
    case text = 0
    /// Font family (Java offered the system font families).
    case font = 1
    /// Integer (font size).
    case integer = 2
    /// 0 simple, 1 bold, 2 italic, 3 bold italic.
    case fontType = 3
    /// left / center / right / justify.
    case textAlignment = 4
    /// true / false.
    case boolean = 5
    /// forAll / haveChilds / haveNoChilds.
    case printFor = 6
    /// Table border size (free text in Java).
    case borderSize = 7
    /// Base qualifier: a qualifier id (Java offered the non-system qualifiers sorted by name).
    case baseQualifier = 8
    /// IDEF0 model(s): model names separated by "|" or "[ALL MODELS]" (Java offered a
    /// multi-select list of the model tree).
    case model = 9
}

/// A fixed choice of a property (`value` is what is stored in the XML form).
public struct ReportAttributeChoice: Hashable, Sendable {
    /// Stored value; nil = unset (the empty first entry of Java's combo boxes).
    public let value: String?
    /// `ReportResources` key of the display name.
    public let titleKey: String?
}

/// Java `editor.xml.Attribute`: one property of a form component. Values are kept as the
/// strings stored in the XML form (Java kept localised display objects and converted).
public final class ReportAttribute: Hashable {
    public let kind: ReportAttributeKind
    /// XML name (`<attribute name="...">`), e.g. "Text", "FontSize", "Quary".
    public let name: String
    /// `ReportResources` key of the title.
    public let titleKey: String
    /// Suffix key added to titles shared by a table column's header and body
    /// ("ReportAttribute.HeadAdd" / "ReportAttribute.BodyAdd").
    public internal(set) var titleSuffixKey: String?
    /// Stored value (nil = not set; empty values are not saved, as in Java).
    public var value: String?

    init(_ kind: ReportAttributeKind, _ name: String, _ titleKey: String) {
        self.kind = kind
        self.name = name
        self.titleKey = titleKey
    }

    /// Localised title.
    public func title(language: String? = nil) -> String {
        ReportResources.string(titleKey, language: language)
            + (titleSuffixKey.map { ReportResources.string($0, language: language) } ?? "")
    }

    /// Choices offered by Java's property editor (nil = free text / chooser).
    public var choices: [ReportAttributeChoice]? {
        switch kind {
        case .fontType:
            return [.init(value: nil, titleKey: nil), .init(value: "1", titleKey: "Bold"),
                    .init(value: "2", titleKey: "Italic"), .init(value: "3", titleKey: "BoldItalic")]
        case .textAlignment:
            return [.init(value: nil, titleKey: nil), .init(value: "left", titleKey: "Left"),
                    .init(value: "center", titleKey: "Center"), .init(value: "right", titleKey: "Right"),
                    .init(value: "justify", titleKey: "Justify")]
        case .boolean:
            return [.init(value: nil, titleKey: nil), .init(value: "true", titleKey: "Yes"), .init(value: "false", titleKey: "No")]
        case .printFor:
            return [.init(value: nil, titleKey: nil), .init(value: "forAll", titleKey: "printFor.allElements"),
                    .init(value: "haveChilds", titleKey: "printFor.haveChilds"),
                    .init(value: "haveNoChilds", titleKey: "printFor.haveNoChilds")]
        default:
            return nil
        }
    }

    /// Localised display text of the current value (Java's table cell value).
    public func displayValue(language: String? = nil) -> String? {
        guard let value else { return nil }
        if kind == .fontType, value == "0" { return ReportResources.string("Simple", language: language) }
        if kind == .fontType, value == "3" {
            return ReportResources.string("Bold", language: language) + " " + ReportResources.string("Italic", language: language)
        }
        if let c = choices?.first(where: { $0.value == value }), let key = c.titleKey {
            return ReportResources.string(key, language: language)
        }
        if kind == .model, value == "[ALL MODELS]" { return ReportResources.string("AllModels", language: language) }
        return value
    }

    /// Java `equals`: same name, title and type.
    public static func == (l: ReportAttribute, r: ReportAttribute) -> Bool {
        l.name == r.name && l.titleKey == r.titleKey && l.titleSuffixKey == r.titleSuffixKey && l.kind == r.kind
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name); hasher.combine(titleKey); hasher.combine(titleSuffixKey); hasher.combine(kind)
    }

    /// Java `storeToXML`: `<attribute name="...">value</attribute>`, nothing for empty values.
    func xml() -> String {
        guard let value, !value.isEmpty else { return "" }
        return "<attribute name=\"" + ReportXML.escapeAttribute(name) + "\">" + ReportXML.escapeText(value) + "</attribute>"
    }
}

/// Java `XMLComponent`: a component of the report form.
open class ReportComponent {
    /// Java `width`/`height` (canvas units; the form is 800 wide).
    public internal(set) var width: Double = 20
    public internal(set) var height: Double = 20
    /// Java `getXMLAttributes()`, in display order.
    public internal(set) var attributes: [ReportAttribute] = []
    /// Attributes found in the XML form that this component does not know (Java dropped
    /// them when re-saving; kept and re-written here).
    public internal(set) var unknownAttributes: [(name: String, value: String)] = []

    init() { attributes = createAttributes() }

    func createAttributes() -> [ReportAttribute] { [] }

    /// Java `getXMLName()`.
    open var xmlName: String? { nil }
    /// Java `getTypeName()` (component factory type).
    open var typeName: String { "" }
    /// Java `isY()`: stacked vertically on the form (labels, tables) vs. a table column.
    open var isVertical: Bool { false }

    /// The attribute with an XML name (first match).
    public func attribute(named name: String) -> ReportAttribute? { attributes.first { $0.name == name } }

    /// Value of an attribute by XML name.
    public func value(_ name: String) -> String? { attribute(named: name)?.value }

    /// Java `setXMLAttribute(attribute, value)`.
    open func setValue(_ value: String?, for attribute: ReportAttribute) {
        attributes.first { $0 == attribute }?.value = value
    }

    /// Sets an attribute by XML name.
    public func setValue(_ value: String?, forName name: String) {
        if let a = attribute(named: name) { setValue(value, for: a) }
    }

    /// Java `storeToXML`.
    func xml() -> String {
        guard let xmlName else { return "" }
        return "<" + xmlName + ">" + attributesXML() + "</" + xmlName + ">"
    }

    func attributesXML() -> String {
        attributes.map { $0.xml() }.joined()
            + unknownAttributes.map { "<attribute name=\"" + ReportXML.escapeAttribute($0.name) + "\">" + ReportXML.escapeText($0.value) + "</attribute>" }.joined()
    }
}

/// Java `Report`: the form's own properties (not drawn).
public final class ReportSettings: ReportComponent {
    override func createAttributes() -> [ReportAttribute] {
        [ReportAttribute(.baseQualifier, "BaseRow", "ReportAttribute.qualifier"),
         ReportAttribute(.model, "ReportFunction", "ReportAttribute.model"),
         ReportAttribute(.boolean, "SameBaseQualifier", "ReportAttribute.sameBaseQualifier")]
    }
    public override var xmlName: String? { "Report" }
    public override var typeName: String { "Report" }
}

/// Java `Label`: a paragraph of text with "[Qualifier.Connection.Attribute]" queries.
public class ReportLabel: ReportComponent {
    override init() {
        super.init()
        height = 30
    }
    override func createAttributes() -> [ReportAttribute] {
        [ReportAttribute(.text, "Text", "ReportAttribute.text"),
         ReportAttribute(.font, "Font", "ReportAttribute.font"),
         ReportAttribute(.integer, "FontSize", "ReportAttribute.size"),
         ReportAttribute(.fontType, "FontType", "ReportAttribute.fontType"),
         ReportAttribute(.textAlignment, "TextAlign", "ReportAttribute.textAlign"),
         ReportAttribute(.boolean, "ConnectWithNextTable", "ReportAttribute.connectoToNextTable"),
         ReportAttribute(.printFor, "printFor", "ReportAttribute.printFor"),
         ReportAttribute(.text, "Style", "ReportAttribute.style")]
    }
    public override var xmlName: String? { "Label" }
    public override var typeName: String { "Label" }
    public override var isVertical: Bool { true }
    /// Text shown on the canvas.
    public var text: String { value("Text") ?? "" }
}

/// Java `Table`: a table whose rows are the result of a query ("Quary").
public final class ReportTableComponent: ReportComponent {
    /// Java `getColumns()`.
    public internal(set) var columns: [ReportTableColumn] = []

    override init() {
        super.init()
        height = 90
    }
    override func createAttributes() -> [ReportAttribute] {
        [ReportAttribute(.text, "Quary", "ReportAttribute.query"),
         ReportAttribute(.borderSize, "Border", "ReportAttribute.borderSize"),
         ReportAttribute(.printFor, "printFor", "ReportAttribute.printFor"),
         ReportAttribute(.text, "Style", "ReportAttribute.style")]
    }
    public override var xmlName: String? { "Table" }
    public override var typeName: String { "Table" }
    public override var isVertical: Bool { true }
    /// The query shown on the canvas ("Query: ...").
    public var query: String { value("Quary") ?? "" }

    /// Java `getIndexOfColumn`.
    public func index(of column: ReportTableColumn) -> Int { columns.firstIndex { $0 === column } ?? -1 }

    /// Java `storeToXML`: table attributes, all headers, then all bodies.
    override func xml() -> String {
        "<Table>" + attributesXML() + columns.map { $0.header.xml() }.joined() + columns.map { $0.body.xml() }.joined() + "</Table>"
    }
}

/// Java `ColumnElement` (`TableColumnHeader` / `TableColumnBody`).
public final class ReportColumnElement: ReportLabel {
    public let isHeader: Bool
    public internal(set) weak var column: ReportTableColumn?

    init(isHeader: Bool) {
        self.isHeader = isHeader
        super.init()
    }

    override func createAttributes() -> [ReportAttribute] {
        var list = [ReportAttribute(.text, "Text", "ReportAttribute.text"),
                    ReportAttribute(.font, "Font", "ReportAttribute.font"),
                    ReportAttribute(.integer, "FontSize", "ReportAttribute.size"),
                    ReportAttribute(.fontType, "FontType", "ReportAttribute.fontType"),
                    ReportAttribute(.textAlignment, "TextAlign", "ReportAttribute.textAlign"),
                    ReportAttribute(.text, "Style", "ReportAttribute.style")]
        if isHeader {
            list.append(ReportAttribute(.text, "ColumntWidth", "ReportAttribute.columnWidth"))
            list.append(ReportAttribute(.text, "ColumnOrderNumber", "ReportAttribute.orderNumber"))
        }
        return list
    }

    public override var xmlName: String? { isHeader ? "TitleElement" : "BodyElement" }
    public override var typeName: String { isHeader ? "TableColumnHeader" : "TableColumnBody" }
    public override var isVertical: Bool { false }
}

/// Java `TableColumn`: a column of a table = a header ("TitleElement") and a cell template
/// ("BodyElement"). Its property list is the header's then the body's properties; titles
/// present in both get " (head)" / " (body)" suffixes.
public final class ReportTableColumn: ReportComponent {
    public let header: ReportColumnElement
    public let body: ReportColumnElement
    public internal(set) weak var table: ReportTableComponent?

    override init() {
        header = ReportColumnElement(isHeader: true)
        body = ReportColumnElement(isHeader: false)
        super.init()
        height = 65
        header.column = self
        body.column = self
        let head = header.attributes, bodyAttrs = body.attributes
        let shared = Set(head.map(\.name)).intersection(bodyAttrs.map(\.name))
        for a in head where shared.contains(a.name) { a.titleSuffixKey = "ReportAttribute.HeadAdd" }
        for a in bodyAttrs where shared.contains(a.name) { a.titleSuffixKey = "ReportAttribute.BodyAdd" }
        attributes = head + bodyAttrs
    }

    public override var typeName: String { "TableColumn" }

    /// Java `setXMLAttribute`: routes to the header or body.
    public override func setValue(_ value: String?, for attribute: ReportAttribute) {
        if body.attributes.contains(attribute) { body.setValue(value, for: attribute) }
        if header.attributes.contains(attribute) { header.setValue(value, for: attribute) }
    }

    override func xml() -> String { "" }
}

/// XML escaping as done by the JAXP identity transformer that saved Java forms.
enum ReportXML {
    static func escapeText(_ s: String) -> String {
        var r = ""
        for c in s.unicodeScalars {
            switch c {
            case "&": r += "&amp;"
            case "<": r += "&lt;"
            case ">": r += "&gt;"
            case "\r": r += "&#13;"
            default: r.unicodeScalars.append(c)
            }
        }
        return r
    }

    static func escapeAttribute(_ s: String) -> String {
        var r = ""
        for c in s.unicodeScalars {
            switch c {
            case "&": r += "&amp;"
            case "<": r += "&lt;"
            case ">": r += "&gt;"
            case "\"": r += "&quot;"
            case "\n": r += "&#10;"
            case "\r": r += "&#13;"
            case "\t": r += "&#9;"
            default: r.unicodeScalars.append(c)
            }
        }
        return r
    }
}
