// Part of Ramus for macOS, GPL-3.0.
//
// Office Open XML (.xlsx/.xlsm) reader. Streams worksheets through XMLParser
// (SAX) so large sheets stay cheap. Handles shared and inline strings, rich
// text runs (phonetic runs ignored), numbers, booleans, errors, ISO dates
// (t="d"), cached formula results, date detection via number formats,
// the 1904 date system, basic styles, column widths and row heights.
// Tolerates files written by Excel, Numbers, LibreOffice, openpyxl, POI and
// the Open XML SDK (prefixed namespaces, missing r attributes, absolute targets).

import Foundation
import ZIPFoundation

public struct XLSXReader {
    public var timeZone: TimeZone

    public init(timeZone: TimeZone = .current) { self.timeZone = timeZone }

    public func read(contentsOf url: URL) throws -> Workbook {
        try read(data: Data(contentsOf: url))
    }

    public func read(data: Data) throws -> Workbook {
        let archive: Archive
        do { archive = try Archive(data: data, accessMode: .read) } catch { throw SpreadsheetError.unrecognizedFormat }

        func part(_ path: String) throws -> Data? {
            let p = path.hasPrefix("/") ? String(path.dropFirst()) : path
            guard let entry = archive[p] ?? archive.first(where: { $0.path.caseInsensitiveCompare(p) == .orderedSame }) else { return nil }
            var out = Data()
            out.reserveCapacity(Int(entry.uncompressedSize))
            _ = try archive.extract(entry, skipCRC32: true) { out.append($0) }
            return out
        }

        // Locate the workbook part through the package relationships.
        var workbookPath = "xl/workbook.xml"
        if let rels = try part("_rels/.rels") {
            for r in RelationshipsParser.parse(rels) where r.type.hasSuffix("/officeDocument") {
                workbookPath = PathUtil.resolve(r.target, relativeTo: "")
            }
        }
        guard let wbData = try part(workbookPath) else {
            throw archive.contains(where: { $0.path.hasSuffix("Index/Document.iwa") })
                ? SpreadsheetError.unsupportedVersion("Numbers document; export to Excel first")
                : SpreadsheetError.corrupt("workbook part missing")
        }
        let wbDir = PathUtil.directory(of: workbookPath)
        let wbInfo = WorkbookParser.parse(wbData)
        var relMap: [String: Relationship] = [:]
        if let relData = try part(PathUtil.relsPath(for: workbookPath)) {
            for r in RelationshipsParser.parse(relData) { relMap[r.id] = r }
        }

        var sharedStrings: [String] = []
        if let r = relMap.values.first(where: { $0.type.hasSuffix("/sharedStrings") }),
           let d = try part(PathUtil.resolve(r.target, relativeTo: wbDir)) {
            sharedStrings = SharedStringsParser.parse(d)
        } else if let d = try part(wbDir + "sharedStrings.xml") {
            sharedStrings = SharedStringsParser.parse(d)
        }
        var styles = StylesInfo()
        if let r = relMap.values.first(where: { $0.type.hasSuffix("/styles") }),
           let d = try part(PathUtil.resolve(r.target, relativeTo: wbDir)) {
            styles = StylesParser.parse(d)
        } else if let d = try part(wbDir + "styles.xml") {
            styles = StylesParser.parse(d)
        }

        var workbook = Workbook()
        workbook.date1904 = wbInfo.date1904
        for (index, entry) in wbInfo.sheets.enumerated() {
            var path: String
            if let rid = entry.rid, let rel = relMap[rid] {
                // Skip chartsheets / dialog sheets: only worksheets carry cells.
                if !rel.type.hasSuffix("/worksheet") { continue }
                path = PathUtil.resolve(rel.target, relativeTo: wbDir)
            } else {
                path = wbDir + "worksheets/sheet\(index + 1).xml"
            }
            guard let d = try part(path) else { continue }
            let parser = WorksheetParser(sharedStrings: sharedStrings, styles: styles,
                                         date1904: wbInfo.date1904, timeZone: timeZone)
            var sheet = parser.parse(d)
            sheet.name = entry.name
            workbook.sheets.append(sheet)
        }
        return workbook
    }
}

// MARK: - Paths & relationships

struct Relationship { var id: String; var type: String; var target: String }

enum PathUtil {
    static func directory(of path: String) -> String {
        guard let slash = path.lastIndex(of: "/") else { return "" }
        return String(path[...slash])
    }
    static func relsPath(for path: String) -> String {
        let dir = directory(of: path)
        let file = path.dropFirst(dir.count)
        return dir + "_rels/" + file + ".rels"
    }
    /// Resolves a relationship target (relative or absolute) to an archive path without leading slash.
    static func resolve(_ target: String, relativeTo dir: String) -> String {
        var parts: [Substring] = []
        let full = target.hasPrefix("/") ? String(target.dropFirst()) : dir + target
        for comp in full.split(separator: "/") {
            if comp == "." { continue }
            if comp == ".." { _ = parts.popLast(); continue }
            parts.append(comp)
        }
        return parts.joined(separator: "/")
    }
}

/// Base delegate that tracks element text.
class TextCollectingDelegate: NSObject, XMLParserDelegate {
    func run(_ data: Data) {
        let p = XMLParser(data: data)
        p.shouldProcessNamespaces = true
        p.shouldResolveExternalEntities = false
        p.delegate = self
        p.parse()
    }
}

final class RelationshipsParser: TextCollectingDelegate {
    var rels: [Relationship] = []
    static func parse(_ data: Data) -> [Relationship] {
        let p = RelationshipsParser(); p.run(data); return p.rels
    }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        if name == "Relationship", let id = attributes["Id"], let t = attributes["Target"] {
            if attributes["TargetMode"] == "External" { return }
            rels.append(Relationship(id: id, type: attributes["Type"] ?? "", target: t))
        }
    }
}

final class WorkbookParser: TextCollectingDelegate {
    struct Info { var sheets: [(name: String, rid: String?)] = []; var date1904 = false }
    var info = Info()
    static func parse(_ data: Data) -> Info { let p = WorkbookParser(); p.run(data); return p.info }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch name {
        case "workbookPr":
            if let v = attributes["date1904"] { info.date1904 = (v == "1" || v.lowercased() == "true") }
        case "sheet":
            // With namespace processing the r:id attribute arrives as "id" or "r:id" depending on the parser.
            let rid = attributes["r:id"] ?? attributes["id"] ?? attributes.first(where: { $0.key.hasSuffix(":id") })?.value
            info.sheets.append((attributes["name"] ?? "Sheet\(info.sheets.count + 1)", rid))
        default: break
        }
    }
}

final class SharedStringsParser: TextCollectingDelegate {
    var strings: [String] = []
    var current = ""
    var inSI = false, inT = false, phoneticDepth = 0
    static func parse(_ data: Data) -> [String] { let p = SharedStringsParser(); p.run(data); return p.strings }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        switch name {
        case "si": inSI = true; current = ""
        case "rPh": phoneticDepth += 1
        case "t": inT = inSI && phoneticDepth == 0
        default: break
        }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "si": strings.append(OOXMLText.decode(current)); inSI = false
        case "rPh": phoneticDepth -= 1
        case "t": inT = false
        default: break
        }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { if inT { current += string } }
}

enum OOXMLText {
    /// Decodes `_xHHHH_` escapes used by Excel for control characters.
    static func decode(_ s: String) -> String {
        guard s.contains("_x") else { return s }
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "_", let end = s.index(i, offsetBy: 7, limitedBy: s.endIndex),
               s[s.index(after: i)] == "x", s[s.index(before: end)] == "_" {
                let hex = s[s.index(i, offsetBy: 2)..<s.index(before: end)]
                if hex.count == 4, let v = UInt32(hex, radix: 16), let u = Unicode.Scalar(v) {
                    out.unicodeScalars.append(u)
                    i = end
                    continue
                }
            }
            out.append(s[i])
            i = s.index(after: i)
        }
        return out
    }
}

// MARK: - Styles

struct StylesInfo {
    /// Per cellXfs index: resolved style and whether its number format is a date.
    var xfs: [CellStyle] = []
    var xfIsDate: [Bool] = []

    func style(_ i: Int) -> CellStyle? { i >= 0 && i < xfs.count ? xfs[i] : nil }
    func isDate(_ i: Int) -> Bool { i >= 0 && i < xfIsDate.count ? xfIsDate[i] : false }
}

final class StylesParser: TextCollectingDelegate {
    var numFmts: [Int: String] = [:]
    struct Font { var bold = false; var italic = false; var size: Double? }
    var fonts: [Font] = []
    var fills: [String?] = []
    var borders: [CellBorders] = []
    var info = StylesInfo()

    var section = ""
    var curFont: Font?
    var curFill: String?? = nil
    var inFill = false
    var curBorder: CellBorders?
    var borderEdge = ""
    var curXf: CellStyle?
    var curXfDate = false

    static func parse(_ data: Data) -> StylesInfo { let p = StylesParser(); p.run(data); return p.info }

    private func flag(_ v: String?) -> Bool {
        guard let v else { return true }
        return v == "1" || v.lowercased() == "true"
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        switch name {
        case "numFmt":
            if let id = a["numFmtId"].flatMap(Int.init), let code = a["formatCode"] { numFmts[id] = code }
        case "fonts", "fills", "borders", "cellXfs", "cellStyleXfs", "dxfs":
            section = name
        case "font" where section == "fonts": curFont = Font()
        case "b" where curFont != nil: curFont?.bold = flag(a["val"])
        case "i" where curFont != nil: curFont?.italic = flag(a["val"])
        case "sz" where curFont != nil: curFont?.size = a["val"].flatMap(Double.init)
        case "fill" where section == "fills": inFill = true; curFill = .some(nil)
        case "patternFill" where inFill:
            if a["patternType"] == nil || a["patternType"] == "none" { curFill = .some(nil) }
        case "fgColor" where inFill:
            if let rgb = a["rgb"] { curFill = .some(String(rgb.suffix(6)).uppercased()) }
        case "border" where section == "borders": curBorder = CellBorders()
        case "left", "right", "top", "bottom", "start", "end":
            guard curBorder != nil else { break }
            borderEdge = name
            let st = BorderLineStyle(rawValue: a["style"] ?? "none") ?? (a["style"] == nil ? .none : .thin)
            switch name {
            case "left", "start": curBorder?.left = st
            case "right", "end": curBorder?.right = st
            case "top": curBorder?.top = st
            default: curBorder?.bottom = st
            }
        case "color" where curBorder != nil && !borderEdge.isEmpty:
            if let rgb = a["rgb"] { curBorder?.color = String(rgb.suffix(6)).uppercased() }
        case "xf" where section == "cellXfs":
            var st = CellStyle()
            let numId = a["numFmtId"].flatMap(Int.init) ?? 0
            let code = numFmts[numId] ?? NumberFormats.builtIn[numId]
            if numId != 0 { st.numberFormat = code ?? "General" }
            curXfDate = NumberFormats.isDateFormat(id: numId, code: numFmts[numId])
            if let f = a["fontId"].flatMap(Int.init), f < fonts.count {
                st.bold = fonts[f].bold; st.italic = fonts[f].italic
                if let sz = fonts[f].size, sz != 11 { st.fontSize = sz }
            }
            if let f = a["fillId"].flatMap(Int.init), f < fills.count { st.fillColor = fills[f] }
            if let b = a["borderId"].flatMap(Int.init), b < borders.count { st.borders = borders[b] }
            curXf = st
        case "alignment" where curXf != nil:
            if let h = a["horizontal"] { curXf?.horizontalAlignment = HorizontalAlignment(rawValue: h) ?? .general }
            if let v = a["vertical"] { curXf?.verticalAlignment = VerticalAlignment(rawValue: v) ?? .bottom }
            if let w = a["wrapText"] { curXf?.wrapText = flag(w) }
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "fonts", "fills", "borders", "cellXfs", "cellStyleXfs", "dxfs": section = ""
        case "font" where curFont != nil: fonts.append(curFont!); curFont = nil
        case "fill" where inFill: fills.append(curFill ?? nil); inFill = false
        case "left", "right", "top", "bottom", "start", "end": borderEdge = ""
        case "border" where curBorder != nil:
            if curBorder!.isNone { curBorder!.color = nil }
            borders.append(curBorder!); curBorder = nil
        case "xf" where curXf != nil:
            info.xfs.append(curXf!); info.xfIsDate.append(curXfDate); curXf = nil
        default: break
        }
    }
}

// MARK: - Worksheet

final class WorksheetParser: TextCollectingDelegate {
    let sharedStrings: [String]
    let styles: StylesInfo
    let date1904: Bool
    let timeZone: TimeZone

    var sheet = Sheet(name: "")
    var rows: [Int: SheetRow] = [:]
    var rowIndex = -1
    var currentRow: SheetRow?
    var nextColumn = 0

    // current cell
    var inCell = false
    var cellCol = 0
    var cellType = "n"
    var cellStyle = 0
    var value = ""
    var formula: String?
    var inlineText = ""
    var collecting: Collect = .none
    var phoneticDepth = 0
    enum Collect { case none, v, f, t }

    init(sharedStrings: [String], styles: StylesInfo, date1904: Bool, timeZone: TimeZone) {
        self.sharedStrings = sharedStrings; self.styles = styles; self.date1904 = date1904; self.timeZone = timeZone
    }

    func parse(_ data: Data) -> Sheet {
        run(data)
        flushRow()
        sheet.setRowStorage(rows)
        return sheet
    }

    private func flushRow() {
        if let r = currentRow { rows[rowIndex] = r }
        currentRow = nil
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        switch name {
        case "row":
            flushRow()
            if let r = a["r"].flatMap(Int.init) { rowIndex = r - 1 } else { rowIndex += 1 }
            var row = SheetRow()
            if let ht = a["ht"].flatMap(Double.init), a["customHeight"].map({ $0 == "1" || $0 == "true" }) ?? false {
                row.height = ht
            }
            currentRow = row
            nextColumn = 0
        case "c":
            inCell = true
            if let ref = a["r"], let col = CellReference.parseColumn(ref) { cellCol = col } else { cellCol = nextColumn }
            cellType = a["t"] ?? "n"
            cellStyle = a["s"].flatMap(Int.init) ?? 0
            value = ""; formula = nil; inlineText = ""
        case "v" where inCell: collecting = .v
        case "f" where inCell: collecting = .f; formula = formula ?? ""
        case "rPh": phoneticDepth += 1
        case "t" where inCell && phoneticDepth == 0: collecting = .t
        case "col":
            if let mn = a["min"].flatMap(Int.init), let mx = a["max"].flatMap(Int.init),
               let w = a["width"].flatMap(Double.init), (a["customWidth"].map { $0 == "1" || $0 == "true" } ?? true) {
                // Ranges like 1..16384 (LibreOffice "rest of sheet") are capped.
                for c in mn...min(mx, mn + 255) { sheet.columnWidths[c - 1] = w }
            }
        case "sheetView":
            if let g = a["showGridLines"] { sheet.showGridLines = !(g == "0" || g == "false") }
        case "pane":
            if a["state"] == "frozen" || a["state"] == "frozenSplit", let y = a["ySplit"].flatMap(Double.init) {
                sheet.frozenRows = Int(y)
            }
        case "pageSetUpPr":
            if let f = a["fitToPage"] { sheet.fitToPage = (f == "1" || f == "true") }
        case "printOptions":
            if let h = a["horizontalCentered"] { sheet.horizontallyCentered = (h == "1" || h == "true") }
        default: break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        switch collecting {
        case .v: value += string
        case .f: formula! += string
        case .t: inlineText += string
        case .none: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "v", "f", "t": collecting = .none
        case "rPh": phoneticDepth -= 1
        case "c" where inCell:
            inCell = false
            finishCell()
        case "row": flushRow()
        default: break
        }
    }

    private func finishCell() {
        let v: CellValue
        switch cellType {
        case "s":
            if let i = Int(value.trimmingCharacters(in: .whitespaces)), i >= 0, i < sharedStrings.count {
                v = .string(sharedStrings[i])
            } else { v = .empty }
        case "inlineStr":
            v = .string(OOXMLText.decode(inlineText))
        case "str":
            v = .string(OOXMLText.decode(value))
        case "b":
            v = .bool(value.trimmingCharacters(in: .whitespaces) == "1" || value.lowercased() == "true")
        case "e":
            v = .error(value)
        case "d":
            v = ISODate.parse(value, timeZone: timeZone).map { .date($0) } ?? (value.isEmpty ? .empty : .string(value))
        default:
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                v = .empty
            } else if let d = Double(trimmed) {
                if styles.isDate(cellStyle), let date = ExcelDate.date(fromSerial: d, date1904: date1904, timeZone: timeZone) {
                    v = .date(date)
                } else {
                    v = .number(d)
                }
            } else {
                v = .string(trimmed)
            }
        }
        if currentRow == nil { rowIndex = max(rowIndex, 0); currentRow = SheetRow() }
        var style = styles.style(cellStyle)
        if style == CellStyle() { style = nil }
        currentRow!.cells[cellCol] = Cell(v, style: style, formula: formula)
        nextColumn = cellCol + 1
    }
}

enum ISODate {
    static func parse(_ s: String, timeZone: TimeZone) -> Date? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = timeZone
        for fmt in ["yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd", "HH:mm:ss"] {
            f.dateFormat = fmt
            if let d = f.date(from: t) { return d }
        }
        let iso = ISO8601DateFormatter()
        return iso.date(from: t)
    }
}
