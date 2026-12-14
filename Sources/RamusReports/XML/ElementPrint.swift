// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.xml.{ElementPrint, TextPrint, LabelPrint, ParagraphPrint,
// ColumnHeader, QueryPrint, ColumnBody, TableBodyQuery, TablePrint}: execution of the
// components of an XML report form ("Label" -> paragraph, "Table" -> HTML table).

import Foundation

/// Java `ElementPrint`.
class ElementPrint {
    let attributes: AttributeMap

    init(_ attributes: AttributeMap) { self.attributes = attributes }

    func print(_ out: Out, _ data: ReportData) throws {}

    /// Java `print(List<Object> buffer, Data)` (table cells).
    func print(buffer: inout [Any?], _ data: ReportData) throws {
        throw ReportError("Call void print(Out out, Data data) instead of this")
    }

    /// Java `getStyle()` of LabelPrint/ColumnBody. `isLiteralEmpty` reproduces Java's
    /// `style == ""` identity test (true only when nothing was set at all).
    static func style(_ attributes: AttributeMap) -> (style: String, isLiteralEmpty: Bool) {
        var literal = true
        var style = ""
        if let s = attributes["Style"] { style = s; literal = false }
        if let tmp = attributes["FontType"] {
            if tmp == "1" { style += "font-weight: bold;"; literal = false }
            else if tmp == "2" { style += "font-style: italic; "; literal = false }
            else if tmp == "3" { style += "font-style: italic;font-weight: bold;"; literal = false }
        }
        if let tmp = attributes["Font"] { style += " font-family: " + tmp + ";"; literal = false }
        if let tmp = attributes["FontSize"] { style += "font-size: " + tmp + ";"; literal = false }
        if let tmp = attributes["TextAlign"] { style += "text-align: " + tmp + ";"; literal = false }
        return (style, literal)
    }

    /// Splits a text with `[query]` parts (`\[` and `\]` escape brackets).
    static func parseText(_ text: String) -> [(isQuery: Bool, text: String)] {
        var result: [(Bool, String)] = []
        var sb = ""
        var inQuery = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "\\", i + 1 < chars.count, chars[i + 1] == "[" || chars[i + 1] == "]" {
                sb.append(chars[i + 1])
                // Java appended the escaped bracket without skipping it, so it is read again.
            } else if inQuery {
                if c == "]" {
                    inQuery = false
                    result.append((true, sb))
                    sb = ""
                } else {
                    sb.append(c)
                }
            } else if c == "[" {
                inQuery = true
                if !sb.isEmpty { result.append((false, sb)); sb = "" }
            } else {
                sb.append(c)
            }
            i += 1
        }
        if !sb.isEmpty { result.append((false, sb)) }
        return result
    }
}

/// Java `TextPrint`.
final class TextPrint: ElementPrint {
    let text: String
    init(_ text: String) {
        self.text = text
        super.init(AttributeMap())
    }
    override func print(_ out: Out, _ data: ReportData) throws { out.print(text) }
    override func print(buffer: inout [Any?], _ data: ReportData) throws { buffer.append(text) }
}

/// Java `QueryPrint`: prints the distinct values of "[Qualifier.Connection.Attribute]".
class QueryPrint: ElementPrint {
    let query: String
    let rows: Rows
    var onBeforePrint: ((Out, ReportData) -> Void)?

    init(query: String, data: ReportData) throws {
        self.query = query
        let begin = query.lastIndex(of: ".").map { query.distance(from: query.startIndex, to: $0) } ?? 0
        rows = try data.baseRows(byQuery: String(query.prefix(begin)))
        super.init(AttributeMap())
    }

    override func print(_ out: Out, _ data: ReportData) throws {
        var name = ""
        if let dot = query.lastIndex(of: ".") { name = String(query[query.index(after: dot)...]) }
        var first = true
        var list: [ReportRow] = []
        while let row = rows.next() {
            if list.contains(where: { $0 == row }) { continue }
            list.append(row)
            if !first {
                out.print("; ")
            } else {
                first = false
                onBeforePrint?(out, data)
            }
            out.print(try row.attribute(name, rows: rows))
        }
    }
}

/// Java `LabelPrint`: a text with embedded queries.
class LabelPrint: ElementPrint {
    private let text: String
    private var printed = false
    private var elements: [ElementPrint] = []

    init(attributes: AttributeMap, data: ReportData) throws {
        text = attributes["Text"] ?? ""
        super.init(attributes)
        elements = try build(data)
    }

    override func print(_ out: Out, _ data: ReportData) throws {
        printed = false
        for element in elements where element is TextPrint {
            printed = true
            beforePrint(out, data)
        }
        for element in elements { try element.print(out, data) }
        if printed { afterPrint(out, data) }
    }

    func beforePrint(_ out: Out, _ data: ReportData) {}
    func afterPrint(_ out: Out, _ data: ReportData) {}

    private func build(_ data: ReportData) throws -> [ElementPrint] {
        var result: [ElementPrint] = []
        for part in Self.parseText(text) {
            if part.isQuery {
                let q = try QueryPrint(query: part.text, data: data)
                q.onBeforePrint = { [unowned self] out, data in
                    if !self.printed {
                        self.beforePrint(out, data)
                        self.printed = true
                    }
                }
                result.append(q)
            } else {
                result.append(TextPrint(part.text))
            }
        }
        return result
    }

    var style: (style: String, isLiteralEmpty: Bool) { Self.style(attributes) }
}

/// Java `ParagraphPrint`: a "Label" of the form, printed as `<p>`.
final class ParagraphPrint: LabelPrint {
    override func print(_ out: Out, _ data: ReportData) throws {
        if data.isPrintFor(attributes["printFor"]) {
            try super.print(out, data)
        }
    }

    override func afterPrint(_ out: Out, _ data: ReportData) { out.print("</p>") }

    override func beforePrint(_ out: Out, _ data: ReportData) {
        let s = style
        if s.isLiteralEmpty { out.print("<p>") } else { out.print("<p style=\"" + s.style + "\">") }
    }
}

/// Java `ColumnHeader`: a "TitleElement" printed as `<th>`.
final class ColumnHeader: LabelPrint {
    override func print(_ out: Out, _ data: ReportData) throws {
        var style = self.style.style
        if !style.isEmpty { style = " style=\"" + style + "\"" }
        if let width = attributes["ColumntWidth"] {
            out.println("<th" + style + " width=\"" + width + "\">")
        } else {
            out.println("<th" + style + ">")
        }
        try super.print(out, data)
        out.println("</th>")
    }
}

/// Java `ColumnBody`: a "BodyElement" (table cell template).
final class ColumnBody: ElementPrint {
    private let text: String
    weak var tablePrint: TablePrint?

    override init(_ attributes: AttributeMap) {
        text = attributes["Text"] ?? ""
        super.init(attributes)
    }

    override func print(_ out: Out, _ data: ReportData) throws {
        throw ReportError("call void print(List<Object> buffer, Data data) instead of this")
    }

    override func print(buffer: inout [Any?], _ data: ReportData) throws {
        for part in Self.parseText(text) {
            if part.isQuery {
                guard let tablePrint else { continue }
                try TableBodyQuery(query: part.text, tablePrint: tablePrint).print(buffer: &buffer, data)
            } else {
                buffer.append(part.text)
            }
        }
    }

    var tdStartTag: String {
        var style = Self.style(attributes).style
        if !style.isEmpty { style = " style=\"" + style + "\"" }
        return "<td" + style + ">"
    }
}

/// Java `TableBodyQuery`: a query of a table cell, relative to the table's query.
final class TableBodyQuery: ElementPrint {
    let query: String
    let tablePrint: TablePrint

    init(query: String, tablePrint: TablePrint) {
        self.query = query
        self.tablePrint = tablePrint
        super.init(AttributeMap())
    }

    override func print(buffer: inout [Any?], _ data: ReportData) throws {
        let words = JavaSupport.split(query, separator: ".")
        let tableWords = JavaSupport.split(tablePrint.query, separator: ".")
        var i = 0
        while i < words.count, i < tableWords.count, words[i] == tableWords[i] {
            if i + 1 >= tableWords.count { i += 1; break }
            if i + 2 >= words.count { i += 1; break }
            i += 1
        }
        if i == 0 {
            throw DataException("Error.differentBaseQualifiers", "Report contains diffetents base qualifiers in queries",
                                tableWords.first ?? "Unknown", words.first ?? "Unknown")
        }
        var rows: Rows? = tablePrint.rows
        var diff = tableWords.count - i
        while diff > 0, rows != nil {
            diff -= 1
            rows = rows?.parent
        }
        guard let rows = rows ?? data.baseRows else { return }
        let last = words.last ?? ""
        if i + 1 < words.count {
            let sub = words[i..<(words.count - 1)].joined(separator: ".")
            let connected = try data.rows(byQuery: sub, current: rows.current)
            var first = true
            var list: [ReportRow] = []
            while let row = connected.next() {
                if list.contains(where: { $0 == row }) { continue }
                list.append(row)
                if first { first = false } else { buffer.append("; ") }
                buffer.append(try connected.attribute(last))
            }
        } else {
            buffer.append(try rows.attribute(last))
        }
    }
}

/// Java `TablePrint`: a "Table" of the form.
final class TablePrint: ElementPrint {
    let query: String
    let rows: Rows
    let columnHeaders: [ColumnHeader]
    let columnBodies: [ColumnBody]
    /// Java abstract `onNext()`: prints the labels connected to this table.
    var onNext: () throws -> Void = {}

    init(attributes: AttributeMap, columnHeaders: [ColumnHeader], columnBodies: [ColumnBody], data: ReportData) throws {
        guard let q = attributes["Quary"], !q.isEmpty else {
            throw DataException("Error.tableQueryEmpty", "Table's query is empty, please set the query first!!!")
        }
        self.columnHeaders = columnHeaders
        self.columnBodies = columnBodies
        if q.hasPrefix("[") && q.hasSuffix("]") && q.count >= 2 {
            query = String(q.dropFirst().dropLast())
        } else {
            query = q
        }
        rows = try data.baseRows(byQuery: query)
        super.init(attributes)
    }

    private struct TableRow: Hashable {
        let lists: [[Any?]]
        let value: String?

        static func == (l: TableRow, r: TableRow) -> Bool {
            if let v = l.value { return v == r.value }
            guard l.lists.count == r.lists.count else { return false }
            for i in 0..<l.lists.count {
                guard l.lists[i].count == r.lists[i].count else { return false }
                for j in 0..<l.lists[i].count where !JavaSupport.equals(l.lists[i][j], r.lists[i][j]) { return false }
            }
            return true
        }

        func hash(into hasher: inout Hasher) {
            if let value { hasher.combine(value); return }
            for l in lists { for o in l { JavaSupport.hash(o, into: &hasher) } }
        }
    }

    override func print(_ out: Out, _ data: ReportData) throws {
        if !data.isPrintFor(attributes["printFor"]) { return }
        guard rows.next() != nil else { return }
        try onNext()
        var style = attributes["Style"] ?? ""
        if !style.isEmpty { style = " style=\"" + style + "\"" }
        if let border = attributes["Border"] {
            out.println("<table width =\"100%\" border=\"" + border + "\"" + style + ">")
        } else {
            out.println("<table width =\"100%\"" + style + ">")
        }
        out.println("<tr>")
        for header in columnHeaders { try header.print(out, data) }
        out.println("</tr>")

        var orders: [(index: Int, number: Int)] = []
        for (index, header) in columnHeaders.enumerated() {
            if let order = header.attributes["ColumnOrderNumber"], !order.isEmpty {
                guard let n = Int(order) else {
                    throw DataException("Error.wrongNumberFormatForOrderNumber", "For input string: \"\(order)\"", order)
                }
                orders.append((index, n))
            }
        }
        orders = stableSort(orders) { $0.number < $1.number ? -1 : ($0.number > $1.number ? 1 : 0) }
        let indexes: [Int]? = orders.isEmpty ? nil : orders.map(\.index)

        var seen = Set<TableRow>()
        var tableRows: [TableRow] = []
        repeat {
            var lists: [[Any?]] = []
            for body in columnBodies {
                var list: [Any?] = []
                body.tablePrint = self
                try body.print(buffer: &list, data)
                lists.append(list)
            }
            var value: String?
            if let indexes {
                var sb = ""
                for i in indexes where i < lists.count {
                    for object in lists[i] where object != nil && !(object is SerialNumber) {
                        sb += JavaSupport.toString(object)
                        sb += "!"
                    }
                }
                value = sb
            }
            let holder = TableRow(lists: lists, value: value)
            if seen.insert(holder).inserted { tableRows.append(holder) }
        } while rows.next() != nil

        if indexes != nil {
            tableRows = stableSort(tableRows) { JavaSupport.collatorCompare($0.value ?? "", $1.value ?? "") }
        }

        var number = 1
        for tableRow in tableRows {
            out.println("<tr>")
            for (i, list) in tableRow.lists.enumerated() {
                out.print(columnBodies[i].tdStartTag)
                for object in list {
                    if let sn = object as? SerialNumber { sn.number = number }
                    out.print(object)
                }
                out.println("</td>")
            }
            out.println("</tr>")
            number += 1
        }
        out.println("</table>")
    }
}
