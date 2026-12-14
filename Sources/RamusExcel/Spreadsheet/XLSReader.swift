// Part of Ramus for macOS, GPL-3.0.
//
// Legacy Excel 97-2003 (.xls, BIFF8) reader — cell values only, plus the bits
// needed to classify dates (FORMAT/XF), bold fonts, column widths and sheet
// names. The original Java Ramus read and wrote this format through Apache
// POI's HSSF, so workbooks exported by old Ramus versions open here.
//
// Layers: CompoundFile (OLE2/CFB container) → "Workbook" stream → BIFF records.
// BIFF5 ("Book" stream, Excel 5/95) is rejected exactly like POI does.

import Foundation

public struct XLSReader {
    public var timeZone: TimeZone
    public init(timeZone: TimeZone = .current) { self.timeZone = timeZone }

    public func read(contentsOf url: URL) throws -> Workbook {
        try read(data: Data(contentsOf: url))
    }

    public func read(data: Data) throws -> Workbook {
        let cfb = try CompoundFile(data: data)
        guard let stream = try cfb.stream(named: "Workbook") else {
            if try cfb.stream(named: "Book") != nil {
                throw SpreadsheetError.unsupportedVersion("Excel 5.0/95 (BIFF5) workbooks are not supported; resave as .xlsx")
            }
            if try cfb.stream(named: "EncryptedPackage") != nil { throw SpreadsheetError.encrypted }
            throw SpreadsheetError.corrupt("no Workbook stream")
        }
        var parser = BIFFParser(bytes: [UInt8](stream), timeZone: timeZone)
        return try parser.parse()
    }
}

// MARK: - Little-endian helpers

@inline(__always) func le16(_ b: [UInt8], _ o: Int) -> Int {
    guard o + 1 < b.count else { return 0 }
    return Int(b[o]) | Int(b[o + 1]) << 8
}
@inline(__always) func le32(_ b: [UInt8], _ o: Int) -> UInt32 {
    guard o + 3 < b.count else { return 0 }
    return UInt32(b[o]) | UInt32(b[o + 1]) << 8 | UInt32(b[o + 2]) << 16 | UInt32(b[o + 3]) << 24
}
@inline(__always) func le64(_ b: [UInt8], _ o: Int) -> UInt64 {
    UInt64(le32(b, o)) | UInt64(le32(b, o + 4)) << 32
}

// MARK: - Compound File Binary (OLE2)

struct CompoundFile {
    private let b: [UInt8]
    private let sectorSize: Int
    private let miniSectorSize: Int
    private let miniCutoff: Int
    private var fat: [UInt32] = []
    private var miniFat: [UInt32] = []
    private var entries: [(name: String, type: UInt8, start: UInt32, size: Int)] = []
    private var miniStream: [UInt8] = []

    static let signature: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]
    private static let endOfChain: UInt32 = 0xFFFF_FFFE
    private static let freeSect: UInt32 = 0xFFFF_FFFF

    init(data: Data) throws {
        b = [UInt8](data)
        guard b.count >= 512, Array(b[0..<8]) == CompoundFile.signature else { throw SpreadsheetError.unrecognizedFormat }
        let shift = le16(b, 30), miniShift = le16(b, 32)
        guard shift == 9 || shift == 12, miniShift == 6 else { throw SpreadsheetError.corrupt("bad sector size") }
        sectorSize = 1 << shift
        miniSectorSize = 1 << miniShift
        let numFat = Int(le32(b, 44))
        let firstDir = le32(b, 48)
        miniCutoff = Int(le32(b, 56))
        let firstMiniFat = le32(b, 60)
        var difatSector = le32(b, 68)

        // DIFAT: 109 entries in the header, then a chain of DIFAT sectors.
        var fatSectors: [UInt32] = []
        for i in 0..<109 {
            let s = le32(b, 76 + i * 4)
            if s < 0xFFFF_FFFA { fatSectors.append(s) }
        }
        var guardCount = 0
        while difatSector < 0xFFFF_FFFA && fatSectors.count < numFat && guardCount < 100_000 {
            let off = (Int(difatSector) + 1) * sectorSize
            let per = sectorSize / 4 - 1
            for i in 0..<per {
                let s = le32(b, off + i * 4)
                if s < 0xFFFF_FFFA { fatSectors.append(s) }
            }
            difatSector = le32(b, off + per * 4)
            guardCount += 1
        }
        for s in fatSectors.prefix(numFat) {
            let off = (Int(s) + 1) * sectorSize
            guard off + sectorSize <= b.count else { throw SpreadsheetError.corrupt("FAT sector out of range") }
            for i in 0..<(sectorSize / 4) { fat.append(le32(b, off + i * 4)) }
        }

        // Directory
        let dir = try chain(start: firstDir, fat: fat, unit: sectorSize, source: nil)
        var i = 0
        while i + 128 <= dir.count {
            let nameLen = min(64, le16(dir, i + 64))
            var units: [UInt16] = []
            var k = 0
            while k + 1 < nameLen { units.append(UInt16(le16(dir, i + k))); k += 2 }
            if units.last == 0 { units.removeLast() }
            let name = String(decoding: units, as: UTF16.self)
            let type = dir[i + 66]
            let start = le32(dir, i + 116)
            let size = Int(le32(dir, i + 120))  // v3 files: high dword must be ignored
            entries.append((name, type, start, size))
            i += 128
        }
        if firstMiniFat < 0xFFFF_FFFA {
            let mf = try chain(start: firstMiniFat, fat: fat, unit: sectorSize, source: nil)
            miniFat = stride(from: 0, to: mf.count - 3, by: 4).map { le32(mf, $0) }
        }
        if let root = entries.first(where: { $0.type == 5 }), root.start < 0xFFFF_FFFA {
            miniStream = try chain(start: root.start, fat: fat, unit: sectorSize, source: nil)
        }
    }

    private func chain(start: UInt32, fat: [UInt32], unit: Int, source: [UInt8]?, limit: Int? = nil) throws -> [UInt8] {
        var out: [UInt8] = []
        var s = start
        var seen = 0
        let maxSectors = fat.count + 1
        while s != CompoundFile.endOfChain && s != CompoundFile.freeSect {
            guard Int(s) < fat.count, seen <= maxSectors else { throw SpreadsheetError.corrupt("broken sector chain") }
            if let src = source {
                let off = Int(s) * unit
                guard off + unit <= src.count else { throw SpreadsheetError.corrupt("mini sector out of range") }
                out.append(contentsOf: src[off..<off + unit])
            } else {
                let off = (Int(s) + 1) * unit
                let end = min(off + unit, b.count)
                guard off < end else { throw SpreadsheetError.corrupt("sector out of range") }
                out.append(contentsOf: b[off..<end])
            }
            if let limit, out.count >= limit { break }
            s = fat[Int(s)]
            seen += 1
        }
        return out
    }

    func stream(named name: String) throws -> Data? {
        guard let e = entries.first(where: { $0.type == 2 && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return nil }
        if e.size == 0 { return Data() }
        var bytes: [UInt8]
        if e.size < miniCutoff {
            bytes = try chain(start: e.start, fat: miniFat, unit: miniSectorSize, source: miniStream, limit: e.size)
        } else {
            bytes = try chain(start: e.start, fat: fat, unit: sectorSize, source: nil, limit: e.size)
        }
        if bytes.count > e.size { bytes.removeLast(bytes.count - e.size) }
        return Data(bytes)
    }
}

// MARK: - BIFF8

private struct BIFFRecord {
    var id: Int
    var offset: Int      // stream offset of the record header
    var data: [UInt8]
    var continues: [[UInt8]] = []
}

struct BIFFParser {
    let bytes: [UInt8]
    let timeZone: TimeZone

    private var sst: [String] = []
    private var formats: [Int: String] = [:]
    private var xfFormat: [Int] = []
    private var xfFont: [Int] = []
    private var fontBold: [Bool] = []
    private var date1904 = false
    private var boundSheets: [(offset: Int, name: String, type: Int)] = []

    init(bytes: [UInt8], timeZone: TimeZone) { self.bytes = bytes; self.timeZone = timeZone }

    private func records() -> [BIFFRecord] {
        var out: [BIFFRecord] = []
        var p = 0
        while p + 4 <= bytes.count {
            let id = le16(bytes, p), len = le16(bytes, p + 2)
            let start = p + 4, end = min(start + len, bytes.count)
            let data = Array(bytes[start..<end])
            if id == 0x003C, !out.isEmpty {
                out[out.count - 1].continues.append(data)
            } else {
                out.append(BIFFRecord(id: id, offset: p, data: data))
            }
            p = end
        }
        return out
    }

    mutating func parse() throws -> Workbook {
        let recs = records()
        guard let first = recs.first, first.id == 0x0809 else { throw SpreadsheetError.corrupt("missing BOF") }
        let version = le16(first.data, 0)
        guard version == 0x0600 else { throw SpreadsheetError.unsupportedVersion(String(format: "BIFF 0x%04X", version)) }

        // Pass 1: globals substream.
        var idx = 1
        while idx < recs.count {
            let r = recs[idx]
            idx += 1
            switch r.id {
            case 0x000A: idx = recs.count + 1   // EOF of globals
            case 0x002F: throw SpreadsheetError.encrypted   // FILEPASS
            case 0x0022: date1904 = le16(r.data, 0) == 1
            case 0x0031: fontBold.append(le16(r.data, 6) >= 700)
            case 0x041E:
                var rd = BIFFStringReader(record: r)
                rd.skip(2)
                let id = le16(r.data, 0)
                formats[id] = rd.readUnicodeString(lengthBytes: 2)
            case 0x00E0:
                xfFont.append(le16(r.data, 0))
                xfFormat.append(le16(r.data, 2))
            case 0x0085:
                let off = Int(le32(r.data, 0))
                let type = r.data.count > 5 ? Int(r.data[5]) : 0
                var rd = BIFFStringReader(record: r)
                rd.skip(6)
                boundSheets.append((off, rd.readUnicodeString(lengthBytes: 1), type))
            case 0x00FC:
                sst = Self.parseSST(r)
            default: break
            }
            if idx > recs.count { break }
        }

        let byOffset = Dictionary(recs.enumerated().map { ($1.offset, $0) }, uniquingKeysWith: { a, _ in a })
        var wb = Workbook()
        wb.date1904 = date1904
        for bs in boundSheets where bs.type == 0 {
            guard let start = byOffset[bs.offset], recs[start].id == 0x0809 else { continue }
            var sheet = parseSheet(recs, from: start + 1)
            sheet.name = bs.name
            wb.sheets.append(sheet)
        }
        return wb
    }

    private func isDateXF(_ xf: Int) -> Bool {
        guard xf < xfFormat.count else { return false }
        let id = xfFormat[xf]
        return NumberFormats.isDateFormat(id: id, code: formats[id])
    }

    private func style(forXF xf: Int) -> CellStyle? {
        guard xf < xfFormat.count else { return nil }
        var st = CellStyle()
        let id = xfFormat[xf]
        if id != 0 { st.numberFormat = formats[id] ?? NumberFormats.builtIn[id] ?? "General" }
        var f = xfFont[xf]
        if f >= 4 { f -= 1 }   // font index 4 does not exist in BIFF
        if f < fontBold.count { st.bold = fontBold[f] }
        return st == CellStyle() ? nil : st
    }

    private func numberCell(_ d: Double, xf: Int) -> Cell {
        if isDateXF(xf), let date = ExcelDate.date(fromSerial: d, date1904: date1904, timeZone: timeZone) {
            return Cell(.date(date), style: style(forXF: xf))
        }
        return Cell(.number(d), style: style(forXF: xf))
    }

    private func parseSheet(_ recs: [BIFFRecord], from start: Int) -> Sheet {
        var sheet = Sheet(name: "")
        var rows: [Int: SheetRow] = [:]
        func put(_ r: Int, _ c: Int, _ cell: Cell) { rows[r, default: SheetRow()].cells[c] = cell }
        var pendingFormula: (row: Int, col: Int, xf: Int)?
        var depth = 0
        var i = start
        while i < recs.count {
            let r = recs[i]; i += 1
            let d = r.data
            switch r.id {
            case 0x0809: depth += 1   // embedded substream (chart)
            case 0x000A:
                if depth == 0 { sheet.setRowStorage(rows); return sheet }
                depth -= 1
            case _ where depth > 0: continue
            case 0x0208:   // ROW
                let row = le16(d, 0)
                var sr = rows[row] ?? SheetRow()
                let miyRw = le16(d, 6)
                if miyRw & 0x8000 == 0, d.count > 13, (le32(d, 12) & 0x40) != 0 { sr.height = Double(miyRw & 0x7FFF) / 20 }
                rows[row] = sr
            case 0x00FD:   // LABELSST
                let isst = Int(le32(d, 6))
                put(le16(d, 0), le16(d, 2), Cell(isst < sst.count ? .string(sst[isst]) : .empty, style: style(forXF: le16(d, 4))))
            case 0x0204, 0x00D6:   // LABEL, RSTRING
                var rd = BIFFStringReader(record: r); rd.skip(6)
                put(le16(d, 0), le16(d, 2), Cell(.string(rd.readUnicodeString(lengthBytes: 2)), style: style(forXF: le16(d, 4))))
            case 0x0203:   // NUMBER
                put(le16(d, 0), le16(d, 2), numberCell(Double(bitPattern: le64(d, 6)), xf: le16(d, 4)))
            case 0x027E:   // RK
                put(le16(d, 0), le16(d, 2), numberCell(Self.rk(le32(d, 6)), xf: le16(d, 4)))
            case 0x00BD:   // MULRK
                let row = le16(d, 0), first = le16(d, 2)
                let n = (d.count - 6) / 6
                for k in 0..<max(0, n) {
                    let o = 4 + k * 6
                    put(row, first + k, numberCell(Self.rk(le32(d, o + 2)), xf: le16(d, o)))
                }
            case 0x0201:   // BLANK
                put(le16(d, 0), le16(d, 2), Cell(.empty, style: style(forXF: le16(d, 4))))
            case 0x00BE:   // MULBLANK
                let row = le16(d, 0), first = le16(d, 2)
                let n = (d.count - 6) / 2
                for k in 0..<max(0, n) { put(row, first + k, Cell(.empty, style: style(forXF: le16(d, 4 + k * 2)))) }
            case 0x0205:   // BOOLERR
                let v = d.count > 6 ? d[6] : 0, isErr = d.count > 7 ? d[7] : 0
                put(le16(d, 0), le16(d, 2), Cell(isErr == 0 ? .bool(v != 0) : .error(Self.errorText(v)), style: style(forXF: le16(d, 4))))
            case 0x0006:   // FORMULA (cached result)
                let row = le16(d, 0), col = le16(d, 2), xf = le16(d, 4)
                if d.count >= 14, d[12] == 0xFF, d[13] == 0xFF {
                    switch d[6] {
                    case 0: pendingFormula = (row, col, xf)   // string follows in STRING record
                    case 1: put(row, col, Cell(.bool(d[8] != 0), style: style(forXF: xf), formula: ""))
                    case 2: put(row, col, Cell(.error(Self.errorText(d[8])), style: style(forXF: xf), formula: ""))
                    default: put(row, col, Cell(.string(""), style: style(forXF: xf), formula: ""))
                    }
                } else {
                    var c = numberCell(Double(bitPattern: le64(d, 6)), xf: xf)
                    c.formula = ""
                    put(row, col, c)
                }
            case 0x0207:   // STRING (formula result)
                if let p = pendingFormula {
                    var rd = BIFFStringReader(record: r)
                    put(p.row, p.col, Cell(.string(rd.readUnicodeString(lengthBytes: 2)), style: style(forXF: p.xf), formula: ""))
                    pendingFormula = nil
                }
            case 0x007D:   // COLINFO
                let firstC = le16(d, 0), lastC = le16(d, 2), w = le16(d, 4)
                if firstC <= lastC, lastC < 256 {
                    for c in firstC...lastC { sheet.columnWidths[c] = Double(w) / 256 }
                }
            case 0x023E:   // WINDOW2
                let flags = le16(d, 0)
                sheet.showGridLines = flags & 0x0002 != 0
            default: break
            }
        }
        sheet.setRowStorage(rows)
        return sheet
    }

    static func rk(_ v: UInt32) -> Double {
        var d: Double
        if v & 0x02 != 0 {
            d = Double(Int32(bitPattern: v) >> 2)
        } else {
            d = Double(bitPattern: UInt64(v & 0xFFFF_FFFC) << 32)
        }
        if v & 0x01 != 0 { d /= 100 }
        return d
    }

    static func errorText(_ code: UInt8) -> String {
        switch code {
        case 0x00: return "#NULL!"
        case 0x07: return "#DIV/0!"
        case 0x0F: return "#VALUE!"
        case 0x17: return "#REF!"
        case 0x1D: return "#NAME?"
        case 0x24: return "#NUM!"
        case 0x2A: return "#N/A"
        default: return "#ERR!"
        }
    }

    fileprivate static func parseSST(_ r: BIFFRecord) -> [String] {
        var rd = BIFFStringReader(record: r)
        rd.skip(4)
        let unique = Int(rd.u32())
        var out: [String] = []
        out.reserveCapacity(min(unique, 1_000_000))
        for _ in 0..<unique {
            if rd.atEnd { break }
            out.append(rd.readUnicodeString(lengthBytes: 2))
        }
        return out
    }
}

/// Reads XLUnicodeRichExtendedString values across CONTINUE boundaries. When a
/// string's characters are split, the continuation segment starts with a fresh
/// option byte that selects 8-bit or 16-bit characters.
private struct BIFFStringReader {
    private var segments: [[UInt8]]
    private var seg = 0
    private var pos = 0

    init(record: BIFFRecord) { segments = [record.data] + record.continues }

    var atEnd: Bool {
        var s = seg, p = pos
        while s < segments.count {
            if p < segments[s].count { return false }
            s += 1; p = 0
        }
        return true
    }

    private mutating func normalize() {
        while seg < segments.count && pos >= segments[seg].count && seg + 1 < segments.count { seg += 1; pos = 0 }
    }

    mutating func byte() -> UInt8 {
        normalize()
        guard seg < segments.count, pos < segments[seg].count else { return 0 }
        defer { pos += 1 }
        return segments[seg][pos]
    }
    mutating func u16() -> Int { let a = Int(byte()); return a | Int(byte()) << 8 }
    mutating func u32() -> UInt32 { UInt32(u16()) | UInt32(u16()) << 16 }
    mutating func skip(_ n: Int) { for _ in 0..<n { _ = byte() } }

    mutating func readUnicodeString(lengthBytes: Int) -> String {
        let cch = lengthBytes == 1 ? Int(byte()) : u16()
        var flags = byte()
        let rich = flags & 0x08 != 0, ext = flags & 0x04 != 0
        let runs = rich ? u16() : 0
        let extLen = ext ? Int(u32()) : 0
        var units: [UInt16] = []
        units.reserveCapacity(cch)
        var remaining = cch
        while remaining > 0 {
            normalize()
            guard seg < segments.count else { break }
            if pos >= segments[seg].count { break }
            let wide = flags & 0x01 != 0
            let avail = segments[seg].count - pos
            let take = min(remaining, wide ? avail / 2 : avail)
            if take == 0 { break }
            let s = segments[seg]
            if wide {
                for k in 0..<take { units.append(UInt16(s[pos + 2 * k]) | UInt16(s[pos + 2 * k + 1]) << 8) }
                pos += take * 2
            } else {
                for k in 0..<take { units.append(UInt16(s[pos + k])) }
                pos += take
            }
            remaining -= take
            if remaining > 0 {
                // Characters continue in the next CONTINUE record, prefixed by a new option byte.
                guard seg + 1 < segments.count else { break }
                seg += 1; pos = 0
                flags = segments[seg].first ?? 0
                pos = 1
            }
        }
        skip(runs * 4 + extLen)
        return String(decoding: units, as: UTF16.self)
    }
}
