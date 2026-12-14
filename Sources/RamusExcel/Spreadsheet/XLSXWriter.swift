// Part of Ramus for macOS, GPL-3.0.
//
// Office Open XML (.xlsx) writer: shared strings, numbers, booleans, dates,
// formulas, a style table (fonts, fills, borders, alignment, number formats),
// column widths, row heights, frozen rows and basic page setup.

import Foundation
import ZIPFoundation

public struct XLSXWriter {
    public var timeZone: TimeZone
    public var compress: Bool

    public init(timeZone: TimeZone = .current, compress: Bool = true) {
        self.timeZone = timeZone
        self.compress = compress
    }

    public func write(_ workbook: Workbook, to url: URL) throws {
        let data = try self.data(for: workbook)
        try data.write(to: url, options: .atomic)
    }

    public func data(for workbook: Workbook) throws -> Data {
        var wb = workbook
        if wb.sheets.isEmpty { wb.sheets = [Sheet(name: "Sheet1")] }
        // Guarantee valid unique names.
        var names: [String] = []
        for i in wb.sheets.indices {
            let n = Workbook.validSheetName(wb.sheets[i].name, existing: names)
            wb.sheets[i].name = n
            names.append(n)
        }

        var strings = SharedStrings()
        var styles = StyleTable()
        var sheetXML: [Data] = []
        for sheet in wb.sheets {
            sheetXML.append(Data(sheetDocument(sheet, date1904: wb.date1904, strings: &strings, styles: &styles).utf8))
        }

        let archive = try Archive(data: Data(), accessMode: .create)
        func add(_ path: String, _ data: Data) throws {
            try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count),
                                 compressionMethod: compress ? .deflate : .none) { position, size in
                data.subdata(in: Int(position)..<Int(position) + size)
            }
        }
        try add("[Content_Types].xml", Data(contentTypes(sheetCount: wb.sheets.count).utf8))
        try add("_rels/.rels", Data(rootRels.utf8))
        try add("docProps/app.xml", Data(appXML.utf8))
        try add("docProps/core.xml", Data(coreXML().utf8))
        try add("xl/workbook.xml", Data(workbookXML(wb).utf8))
        try add("xl/_rels/workbook.xml.rels", Data(workbookRels(sheetCount: wb.sheets.count).utf8))
        try add("xl/styles.xml", Data(styles.xml().utf8))
        try add("xl/sharedStrings.xml", Data(strings.xml().utf8))
        for (i, d) in sheetXML.enumerated() {
            try add("xl/worksheets/sheet\(i + 1).xml", d)
        }
        guard let out = archive.data else { throw SpreadsheetError.corrupt("could not finalize zip") }
        return out
    }

    // MARK: Package parts

    private static let header = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let mainNS = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let relNS = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    private func contentTypes(sheetCount: Int) -> String {
        var s = XLSXWriter.header
        s += "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
        s += "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
        s += "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
        s += "<Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/>"
        for i in 1...sheetCount {
            s += "<Override PartName=\"/xl/worksheets/sheet\(i).xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>"
        }
        s += "<Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>"
        s += "<Override PartName=\"/xl/sharedStrings.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml\"/>"
        s += "<Override PartName=\"/docProps/core.xml\" ContentType=\"application/vnd.openxmlformats-package.core-properties+xml\"/>"
        s += "<Override PartName=\"/docProps/app.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.extended-properties+xml\"/>"
        s += "</Types>"
        return s
    }

    private var rootRels: String {
        XLSXWriter.header +
        "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">" +
        "<Relationship Id=\"rId1\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument\" Target=\"xl/workbook.xml\"/>" +
        "<Relationship Id=\"rId2\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties\" Target=\"docProps/core.xml\"/>" +
        "<Relationship Id=\"rId3\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties\" Target=\"docProps/app.xml\"/>" +
        "</Relationships>"
    }

    private var appXML: String {
        XLSXWriter.header +
        "<Properties xmlns=\"http://schemas.openxmlformats.org/officeDocument/2006/extended-properties\"><Application>Ramus</Application></Properties>"
    }

    private func coreXML() -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        let now = f.string(from: Date())
        return XLSXWriter.header +
        "<cp:coreProperties xmlns:cp=\"http://schemas.openxmlformats.org/package/2006/metadata/core-properties\" " +
        "xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:dcterms=\"http://purl.org/dc/terms/\" " +
        "xmlns:xsi=\"http://www.w3.org/2001/XMLSchema-instance\">" +
        "<dc:creator>Ramus</dc:creator>" +
        "<dcterms:created xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:created>" +
        "<dcterms:modified xsi:type=\"dcterms:W3CDTF\">\(now)</dcterms:modified>" +
        "</cp:coreProperties>"
    }

    private func workbookXML(_ wb: Workbook) -> String {
        var s = XLSXWriter.header
        s += "<workbook xmlns=\"\(XLSXWriter.mainNS)\" xmlns:r=\"\(XLSXWriter.relNS)\">"
        s += wb.date1904 ? "<workbookPr date1904=\"1\"/>" : "<workbookPr/>"
        s += "<bookViews><workbookView activeTab=\"0\"/></bookViews><sheets>"
        for (i, sheet) in wb.sheets.enumerated() {
            s += "<sheet name=\"\(XML.escapeAttribute(sheet.name))\" sheetId=\"\(i + 1)\" r:id=\"rId\(i + 1)\"/>"
        }
        s += "</sheets></workbook>"
        return s
    }

    private func workbookRels(sheetCount: Int) -> String {
        var s = XLSXWriter.header
        s += "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
        for i in 1...sheetCount {
            s += "<Relationship Id=\"rId\(i)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet\" Target=\"worksheets/sheet\(i).xml\"/>"
        }
        s += "<Relationship Id=\"rId\(sheetCount + 1)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles\" Target=\"styles.xml\"/>"
        s += "<Relationship Id=\"rId\(sheetCount + 2)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings\" Target=\"sharedStrings.xml\"/>"
        s += "</Relationships>"
        return s
    }

    // MARK: Worksheet

    private func sheetDocument(_ sheet: Sheet, date1904: Bool, strings: inout SharedStrings, styles: inout StyleTable) -> String {
        var s = XLSXWriter.header
        s.reserveCapacity(64 * max(1, sheet.rows.count) * max(1, sheet.lastColumnIndex + 1))
        s += "<worksheet xmlns=\"\(XLSXWriter.mainNS)\" xmlns:r=\"\(XLSXWriter.relNS)\">"
        if sheet.fitToPage { s += "<sheetPr><pageSetUpPr fitToPage=\"1\"/></sheetPr>" }
        let lastRow = sheet.lastRowIndex, lastCol = sheet.lastColumnIndex
        if lastRow >= 0 && lastCol >= 0 {
            s += "<dimension ref=\"A1:\(CellReference.string(row: lastRow, column: lastCol))\"/>"
        } else {
            s += "<dimension ref=\"A1\"/>"
        }
        s += "<sheetViews><sheetView workbookViewId=\"0\""
        if !sheet.showGridLines { s += " showGridLines=\"0\"" }
        if sheet.frozenRows > 0 {
            let top = CellReference.string(row: sheet.frozenRows, column: 0)
            s += "><pane ySplit=\"\(sheet.frozenRows)\" topLeftCell=\"\(top)\" activePane=\"bottomLeft\" state=\"frozen\"/>"
            s += "<selection pane=\"bottomLeft\" activeCell=\"\(top)\" sqref=\"\(top)\"/></sheetView>"
        } else {
            s += "/>"
        }
        s += "</sheetViews><sheetFormatPr defaultRowHeight=\"15\"/>"
        if !sheet.columnWidths.isEmpty {
            s += "<cols>"
            for col in sheet.columnWidths.keys.sorted() {
                let w = sheet.columnWidths[col]!
                s += "<col min=\"\(col + 1)\" max=\"\(col + 1)\" width=\"\(XML.number(w))\" customWidth=\"1\"/>"
            }
            s += "</cols>"
        }
        s += "<sheetData>"
        for r in sheet.sortedRowIndices {
            let row = sheet.rows[r]!
            s += "<row r=\"\(r + 1)\""
            if let h = row.height { s += " ht=\"\(XML.number(h))\" customHeight=\"1\"" }
            if row.cells.isEmpty { s += "/>"; continue }
            s += ">"
            for c in row.cells.keys.sorted() {
                let cell = row.cells[c]!
                let ref = CellReference.string(row: r, column: c)
                var style = cell.style
                if case .date = cell.value {
                    var st = style ?? CellStyle()
                    if st.numberFormat == nil || !NumberFormats.isDateFormat(st.numberFormat!) { st.numberFormat = "m/d/yy" }
                    style = st
                }
                let xf = style.map { styles.index(for: $0) } ?? 0
                let sAttr = xf != 0 ? " s=\"\(xf)\"" : ""
                let f = cell.formula.map { "<f>\(XML.escapeText($0))</f>" } ?? ""
                switch cell.value {
                case .empty:
                    if cell.formula != nil {
                        s += "<c r=\"\(ref)\"\(sAttr)>\(f)</c>"
                    } else {
                        s += "<c r=\"\(ref)\"\(sAttr)/>"
                    }
                case .string(let str):
                    if cell.formula != nil {
                        s += "<c r=\"\(ref)\"\(sAttr) t=\"str\">\(f)<v>\(XML.escapeText(str))</v></c>"
                    } else {
                        s += "<c r=\"\(ref)\"\(sAttr) t=\"s\"><v>\(strings.index(for: str))</v></c>"
                    }
                case .number(let d):
                    if d.isFinite {
                        s += "<c r=\"\(ref)\"\(sAttr)>\(f)<v>\(XML.number(d))</v></c>"
                    } else {
                        s += "<c r=\"\(ref)\"\(sAttr) t=\"e\">\(f)<v>#NUM!</v></c>"
                    }
                case .bool(let b):
                    s += "<c r=\"\(ref)\"\(sAttr) t=\"b\">\(f)<v>\(b ? 1 : 0)</v></c>"
                case .date(let date):
                    let serial = ExcelDate.serial(from: date, date1904: date1904, timeZone: timeZone)
                    s += "<c r=\"\(ref)\"\(sAttr)>\(f)<v>\(XML.number(serial))</v></c>"
                case .error(let e):
                    s += "<c r=\"\(ref)\"\(sAttr) t=\"e\">\(f)<v>\(XML.escapeText(e))</v></c>"
                }
            }
            s += "</row>"
        }
        s += "</sheetData>"
        if sheet.horizontallyCentered { s += "<printOptions horizontalCentered=\"1\"/>" }
        s += "<pageMargins left=\"0.7\" right=\"0.7\" top=\"0.75\" bottom=\"0.75\" header=\"0.3\" footer=\"0.3\"/>"
        if sheet.fitToPage { s += "<pageSetup fitToWidth=\"1\" fitToHeight=\"0\"/>" }
        s += "</worksheet>"
        return s
    }
}

// MARK: - Shared strings

private struct SharedStrings {
    var list: [String] = []
    var map: [String: Int] = [:]
    var total = 0

    mutating func index(for s: String) -> Int {
        total += 1
        if let i = map[s] { return i }
        list.append(s)
        map[s] = list.count - 1
        return list.count - 1
    }

    func xml() -> String {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        s += "<sst xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\" count=\"\(total)\" uniqueCount=\"\(list.count)\">"
        for str in list {
            s += "<si>" + XML.textElement(str) + "</si>"
        }
        s += "</sst>"
        return s
    }
}

// MARK: - Styles

private struct StyleTable {
    struct Font: Hashable { var bold: Bool; var italic: Bool; var size: Double }
    struct Fill: Hashable { var color: String }

    var fonts: [Font] = [Font(bold: false, italic: false, size: 11)]
    var fills: [Fill?] = [nil, nil]          // 0: none, 1: gray125 (both mandatory)
    var borders: [CellBorders] = [.none]
    var numFmts: [String: Int] = [:]
    var xfs: [CellStyle] = [CellStyle()]
    var xfIndex: [CellStyle: Int] = [CellStyle(): 0]

    mutating func index(for style: CellStyle) -> Int {
        if let i = xfIndex[style] { return i }
        xfs.append(style)
        xfIndex[style] = xfs.count - 1
        return xfs.count - 1
    }

    private mutating func fontId(_ st: CellStyle) -> Int {
        let f = Font(bold: st.bold, italic: st.italic, size: st.fontSize ?? 11)
        if let i = fonts.firstIndex(of: f) { return i }
        fonts.append(f); return fonts.count - 1
    }
    private mutating func fillId(_ st: CellStyle) -> Int {
        guard let c = st.fillColor else { return 0 }
        let f = Fill(color: c)
        if let i = fills.firstIndex(of: f) { return i }
        fills.append(f); return fills.count - 1
    }
    private mutating func borderId(_ st: CellStyle) -> Int {
        if let i = borders.firstIndex(of: st.borders) { return i }
        borders.append(st.borders); return borders.count - 1
    }
    private mutating func numFmtId(_ st: CellStyle) -> Int {
        guard let code = st.numberFormat, code.lowercased() != "general" else { return 0 }
        if let b = NumberFormats.builtInId(for: code) { return b }
        if let i = numFmts[code] { return i }
        let id = 164 + numFmts.count
        numFmts[code] = id
        return id
    }

    mutating func xml() -> String {
        // Resolve component ids first (this grows fonts/fills/borders/numFmts).
        var rows: [(font: Int, fill: Int, border: Int, numFmt: Int, style: CellStyle)] = []
        for st in xfs {
            rows.append((fontId(st), fillId(st), borderId(st), numFmtId(st), st))
        }
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
        s += "<styleSheet xmlns=\"http://schemas.openxmlformats.org/spreadsheetml/2006/main\">"
        if !numFmts.isEmpty {
            s += "<numFmts count=\"\(numFmts.count)\">"
            for (code, id) in numFmts.sorted(by: { $0.value < $1.value }) {
                s += "<numFmt numFmtId=\"\(id)\" formatCode=\"\(XML.escapeAttribute(code))\"/>"
            }
            s += "</numFmts>"
        }
        s += "<fonts count=\"\(fonts.count)\">"
        for f in fonts {
            s += "<font>"
            if f.bold { s += "<b/>" }
            if f.italic { s += "<i/>" }
            s += "<sz val=\"\(XML.number(f.size))\"/><color theme=\"1\"/><name val=\"Calibri\"/><family val=\"2\"/><scheme val=\"minor\"/></font>"
        }
        s += "</fonts><fills count=\"\(fills.count)\">"
        s += "<fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill>"
        for f in fills.dropFirst(2) {
            s += "<fill><patternFill patternType=\"solid\"><fgColor rgb=\"FF\(f!.color.uppercased())\"/><bgColor indexed=\"64\"/></patternFill></fill>"
        }
        s += "</fills><borders count=\"\(borders.count)\">"
        for b in borders {
            s += "<border>"
            for (tag, st) in [("left", b.left), ("right", b.right), ("top", b.top), ("bottom", b.bottom)] {
                if st == .none {
                    s += "<\(tag)/>"
                } else {
                    let color = b.color.map { "<color rgb=\"FF\($0.uppercased())\"/>" } ?? "<color indexed=\"64\"/>"
                    s += "<\(tag) style=\"\(st.rawValue)\">\(color)</\(tag)>"
                }
            }
            s += "<diagonal/></border>"
        }
        s += "</borders>"
        s += "<cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs>"
        s += "<cellXfs count=\"\(rows.count)\">"
        for r in rows {
            s += "<xf numFmtId=\"\(r.numFmt)\" fontId=\"\(r.font)\" fillId=\"\(r.fill)\" borderId=\"\(r.border)\" xfId=\"0\""
            if r.numFmt != 0 { s += " applyNumberFormat=\"1\"" }
            if r.font != 0 { s += " applyFont=\"1\"" }
            if r.fill != 0 { s += " applyFill=\"1\"" }
            if r.border != 0 { s += " applyBorder=\"1\"" }
            let st = r.style
            let needsAlign = st.horizontalAlignment != .general || st.verticalAlignment != .bottom || st.wrapText
            if needsAlign {
                s += " applyAlignment=\"1\"><alignment"
                if st.horizontalAlignment != .general { s += " horizontal=\"\(st.horizontalAlignment.rawValue)\"" }
                if st.verticalAlignment != .bottom { s += " vertical=\"\(st.verticalAlignment.rawValue)\"" }
                if st.wrapText { s += " wrapText=\"1\"" }
                s += "/></xf>"
            } else {
                s += "/>"
            }
        }
        s += "</cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles>"
        s += "</styleSheet>"
        return s
    }
}

// MARK: - XML helpers

enum XML {
    /// Removes characters that are illegal in XML 1.0.
    static func clean(_ s: String) -> String {
        guard s.unicodeScalars.contains(where: { isIllegal($0) }) else { return s }
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars where !isIllegal(u) { out.append(u) }
        return String(out)
    }

    @inline(__always) private static func isIllegal(_ u: Unicode.Scalar) -> Bool {
        let v = u.value
        if v < 0x20 { return v != 0x09 && v != 0x0A && v != 0x0D }
        return v == 0xFFFE || v == 0xFFFF
    }

    static func escapeText(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.utf8.count)
        for ch in clean(s).unicodeScalars {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\r": out += "&#13;"
            default: out.unicodeScalars.append(ch)
            }
        }
        return out
    }

    static func escapeAttribute(_ s: String) -> String {
        var out = ""
        for ch in clean(s).unicodeScalars {
            switch ch {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "\n": out += "&#10;"
            case "\r": out += "&#13;"
            case "\t": out += "&#9;"
            default: out.unicodeScalars.append(ch)
            }
        }
        return out
    }

    /// `<t>` with xml:space="preserve" when whitespace would otherwise be lost.
    static func textElement(_ s: String) -> String {
        let needsPreserve = s.first?.isWhitespace == true || s.last?.isWhitespace == true || s.contains("\n") || s.contains("\t")
        return (needsPreserve ? "<t xml:space=\"preserve\">" : "<t>") + escapeText(s) + "</t>"
    }

    /// Shortest round-trippable decimal, never exponent-free garbage like "1e+20" issues for Excel (Excel accepts E notation).
    static func number(_ d: Double) -> String {
        if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
        return "\(d)"
    }
}
