// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.editor.xml.{ComponentLoader, ReportSaveXMLReader, XMLDiagram
// (layout and editing operations), ReportEditor (non-GUI actions), AttributesEditorModel,
// XMLComponentFramefork}: the XML report form as an editable document.

import Foundation
import RamusCore

/// Placement of a component on the form canvas (Java `XMLDiagram` bounds).
public struct ReportComponentLayout {
    public let component: ReportComponent
    public let frame: ReportRect
}

/// An XML report form ("report.1.xml"): report settings, then labels and tables stacked
/// vertically; tables own their columns.
public final class ReportDocument {
    /// Java `XMLDiagram` constants: form width and margins.
    public static let formWidth: Double = 800
    public static let top: Double = 20
    public static let left: Double = 20
    /// Java enabled "Add table column" while a table had fewer than 20 columns.
    public static let maxColumns = 20

    /// Java `Report` component.
    public private(set) var settings = ReportSettings()
    /// Java `yBounds` order: labels and tables, top to bottom.
    public private(set) var components: [ReportComponent] = []

    public init() {}

    /// Java `ComponentLoader.parse` (`ignoreBaseQualifier` skips "BaseRow", used when
    /// importing a form from another model).
    public convenience init(xml data: Data, engine: Engine? = nil, ignoreBaseQualifier: Bool = false) throws {
        self.init()
        let loader = Loader(document: self, ignoreBaseQualifier: ignoreBaseQualifier)
        let parser = XMLParser(data: data)
        parser.delegate = loader
        if !parser.parse() {
            throw DataException(wrapping: parser.parserError ?? ReportError("Malformed report form"))
        }
        for c in components {
            c.width = Self.formWidth
            if let t = c as? ReportTableComponent { for col in t.columns { col.width = Self.formWidth } }
        }
    }

    // MARK: Serialisation

    /// Java `ReportEditor.saveToStream`: the form as stored in the model.
    public func xmlString() -> String {
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?><Report>" + settings.attributesXML()
            + components.map { $0.xml() }.joined() + "</Report>"
    }

    public func xmlData() -> Data { Data(xmlString().utf8) }

    /// The top-level `<attribute>` values of a stored form (Java
    /// `ReportQueryImpl.getXMLReportAttribute` — every attribute element, last wins).
    public static func formAttributes(_ data: Data) -> [String: String] {
        final class Collector: NSObject, XMLParserDelegate {
            var attrs: [String: String] = [:]
            var name: String?
            var text = ""
            func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?,
                        attributes: [String: String] = [:]) {
                if e == "attribute" { name = attributes["name"] }
                text = ""
            }
            func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
                if e == "attribute", let name { attrs[name] = text }
            }
            func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
        }
        let c = Collector()
        let p = XMLParser(data: data)
        p.delegate = c
        _ = p.parse()
        return c.attrs
    }

    private final class Loader: NSObject, XMLParserDelegate {
        let document: ReportDocument
        let ignoreBaseQualifier: Bool
        var current: ReportComponent
        var currentTable: ReportTableComponent?
        var headColumn = 0
        var bodyColumn = 0
        var attributeName: String?
        var text = ""

        init(document: ReportDocument, ignoreBaseQualifier: Bool) {
            self.document = document
            self.ignoreBaseQualifier = ignoreBaseQualifier
            self.current = document.settings
        }

        private func column(_ table: ReportTableComponent, _ index: Int) -> ReportTableColumn {
            if table.columns.count <= index {
                let c = ReportTableColumn()
                c.table = table
                table.columns.append(c)
            }
            return table.columns[index]
        }

        func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            text = ""
            switch e {
            case "attribute":
                attributeName = attributes["name"]
            case "Table":
                let t = ReportTableComponent()
                currentTable = t
                current = t
                document.components.append(t)
                headColumn = 0
                bodyColumn = 0
            case "Label":
                let l = ReportLabel()
                current = l
                document.components.append(l)
            case "TitleElement":
                guard let t = currentTable else { return }
                current = column(t, headColumn).header
                headColumn += 1
            case "BodyElement":
                guard let t = currentTable else { return }
                current = column(t, bodyColumn).body
                bodyColumn += 1
            default:
                break
            }
        }

        func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
            guard e == "attribute", let name = attributeName else { return }
            if name == "BaseRow" && ignoreBaseQualifier { return }
            if let a = current.attributes.first(where: { $0.name == name }) {
                current.setValue(text, for: a)
            } else {
                current.unknownAttributes.append((name, text))
            }
        }

        func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
    }

    // MARK: Layout (Java XMLDiagram)

    /// Frames of every component (vertical components, then the columns of each table after
    /// it), as laid out by Java's `XMLDiagram.loadFromYComponents` / `applyComlumnsSize`.
    public func layout() -> [ReportComponentLayout] {
        var result: [ReportComponentLayout] = []
        var y = Self.top
        for c in components {
            let frame = ReportRect(x: Self.left, y: y, width: Self.formWidth, height: c.height)
            result.append(ReportComponentLayout(component: c, frame: frame))
            if let t = c as? ReportTableComponent, !t.columns.isEmpty {
                let w = Self.formWidth / Double(t.columns.count)
                for (i, col) in t.columns.enumerated() {
                    let colFrame = ReportRect(x: frame.x + w * Double(i), y: frame.y + t.height - col.height - 5,
                                              width: w, height: col.height)
                    result.append(ReportComponentLayout(component: col, frame: colFrame))
                }
            }
            y += c.height
        }
        return result
    }

    /// Java `XMLDiagram.getSize()`.
    public var canvasSize: ReportSize {
        ReportSize(width: Self.formWidth + Self.left * 2, height: Self.top * 2 + components.reduce(0) { $0 + $1.height })
    }

    /// The topmost component at a canvas point (Java `GEFComponent.getSelected`: the last
    /// bounds containing the point — columns are above their table).
    public func component(at point: ReportPoint) -> ReportComponent? {
        layout().last { $0.frame.contains(point) }?.component
    }

    /// Java `getYNumber(y)`: the insertion index for a vertical drop at canvas y.
    public func insertionIndex(forY yPos: Double) -> Int {
        if yPos < 0 { return 0 }
        var y = Self.top
        for (i, c) in components.enumerated() {
            y += c.height
            if y - c.height / 2 > yPos { return i }
        }
        return components.count
    }

    /// Java `Table.getNewIndex`: insertion index for dropping `column` at canvas x
    /// (nil when the drop would not move it).
    public func columnInsertionIndex(_ column: ReportTableColumn, x canvasX: Double) -> Int? {
        guard let t = column.table, !t.columns.isEmpty else { return nil }
        let w = Self.formWidth / Double(t.columns.count)
        let x = canvasX - Self.left
        var index = 0
        while index < t.columns.count {
            if w * Double(index) > x { break }
            index += 1
        }
        if index < t.columns.count, t.columns[index] === column { return nil }
        if index > 0, t.columns[index - 1] === column { return nil }
        return index
    }

    // MARK: Editing (Java ReportEditor actions)

    /// "Add label" (Java `createNewLabal`): appended at the bottom.
    @discardableResult
    public func addLabel() -> ReportLabel {
        let l = ReportLabel()
        l.width = Self.formWidth
        components.append(l)
        return l
    }

    /// "Add table".
    @discardableResult
    public func addTable() -> ReportTableComponent {
        let t = ReportTableComponent()
        t.width = Self.formWidth
        components.append(t)
        return t
    }

    /// "Add table column" (enabled for a selected table with fewer than 20 columns).
    @discardableResult
    public func addColumn(to table: ReportTableComponent) -> ReportTableColumn? {
        guard table.columns.count < Self.maxColumns else { return nil }
        let c = ReportTableColumn()
        c.width = Self.formWidth
        c.table = table
        table.columns.append(c)
        return c
    }

    /// "Delete" (Java `removeSelectedComponents`): removes labels/tables (a table with its
    /// columns) and table columns.
    public func remove(_ selection: [ReportComponent]) {
        components.removeAll { c in selection.contains { $0 === c } }
        for case let t as ReportTableComponent in components {
            t.columns.removeAll { col in selection.contains { $0 === col } }
        }
    }

    /// Java `applyTransformForGroup` for vertical components: moves the selected labels/tables
    /// so they start at insertion index `number` (as computed by `insertionIndex(forY:)`).
    public func move(_ selection: [ReportComponent], toIndex number: Int) {
        // Java: the dragged component is the first selected bounds; dropping it just above or
        // below itself does nothing.
        guard let dragged = selection.first(where: { s in components.contains { $0 === s } }),
              let cNumber = components.firstIndex(where: { $0 === dragged }) else { return }
        if number == cNumber || number == cNumber + 1 { return }
        let selected = selection.filter { s in components.contains { $0 === s } }
        var list: [ReportComponent] = []
        var newPos = -1
        for (i, q) in components.enumerated() {
            if !selected.contains(where: { $0 === q }) {
                if i == number { newPos = list.count }
                list.append(q)
            }
        }
        if newPos < 0 { newPos = list.count }
        list.insert(contentsOf: selected, at: newPos)
        components = list
    }

    /// Java `Table.applyTransformForGroup`: moves columns of a table to an insertion index.
    public func moveColumns(_ columns: [ReportTableColumn], of table: ReportTableComponent, toIndex index: Int) {
        let moving = table.columns.filter { c in columns.contains { $0 === c } }
        guard !moving.isEmpty else { return }
        var list: [ReportTableColumn] = []
        var realIndex = -1
        for (i, c) in table.columns.enumerated() where !moving.contains(where: { $0 === c }) {
            if i == index { realIndex = list.count }
            list.append(c)
        }
        if realIndex < 0 { realIndex = list.count }
        list.insert(contentsOf: moving, at: realIndex)
        table.columns = list
    }

    /// Java `ReportEditor.clear()`.
    public func clear() {
        components = []
    }
}

/// Java `AttributesEditorModel`: the property sheet of the selected components — the union
/// of their properties (first occurrence order); setting a value sets it on every selected
/// component that has the property.
public final class ReportPropertySheet {
    public let components: [ReportComponent]
    public let attributes: [ReportAttribute]

    public init(components: [ReportComponent]) {
        self.components = components
        var list: [ReportAttribute] = []
        for c in components {
            for a in c.attributes where !list.contains(a) { list.append(a) }
        }
        attributes = list
    }

    /// Java `getValueAt(row, 1)`.
    public func value(at row: Int) -> String? { attributes[row].value }

    /// Java `setValueAt`: returns true if any component changed (Java then saved the form).
    @discardableResult
    public func setValue(_ value: String?, at row: Int) -> Bool {
        let attribute = attributes[row]
        var set = false
        for c in components where c.attributes.contains(attribute) {
            c.setValue(value, for: attribute)
            set = true
        }
        return set
    }
}
