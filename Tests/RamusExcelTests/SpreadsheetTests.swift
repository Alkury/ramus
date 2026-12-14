// Part of Ramus for macOS, GPL-3.0.

import XCTest
import ZIPFoundation
@testable import RamusExcel

final class SpreadsheetModelTests: XCTestCase {
    func testCellReferences() {
        XCTAssertEqual(CellReference.columnName(0), "A")
        XCTAssertEqual(CellReference.columnName(25), "Z")
        XCTAssertEqual(CellReference.columnName(26), "AA")
        XCTAssertEqual(CellReference.columnName(701), "ZZ")
        XCTAssertEqual(CellReference.columnName(702), "AAA")
        XCTAssertEqual(CellReference.string(row: 9, column: 2), "C10")
        XCTAssertEqual(CellReference.parse("C10")?.row, 9)
        XCTAssertEqual(CellReference.parse("$AB$3")?.column, 27)
        XCTAssertNil(CellReference.parse("10C"))
        XCTAssertNil(CellReference.parse("A0"))
        for i in [0, 1, 25, 26, 27, 51, 52, 701, 702, 16383] {
            XCTAssertEqual(CellReference.parse(CellReference.string(row: 0, column: i))?.column, i)
        }
    }

    func testSheetNames() {
        XCTAssertEqual(Workbook.validSheetName(nil, existing: []), "Sheet0")
        XCTAssertEqual(Workbook.validSheetName("", existing: ["Sheet0"]), "Sheet1")
        XCTAssertEqual(Workbook.validSheetName("a/b:c?", existing: []), "a_b_c_")
        XCTAssertEqual(Workbook.validSheetName(String(repeating: "я", count: 40), existing: []).count, 31)
        XCTAssertEqual(Workbook.validSheetName("Data", existing: ["data"]), "Data (2)")
    }

    func testRowValues() {
        var s = Sheet(name: "x")
        s.set(.string("a"), row: 0, column: 0)
        s.set(.number(2), row: 0, column: 2)
        XCTAssertEqual(s.rowValues(0), [.string("a"), .empty, .number(2)])
        XCTAssertEqual(s.lastRowIndex, 0)
        XCTAssertEqual(s.lastColumnIndex, 2)
        XCTAssertFalse(s.hasRow(1))
        XCTAssertEqual(CellValue.number(5).stringValue, "5")
        XCTAssertEqual(CellValue.number(2.5).stringValue, "2.5")
    }
}

final class ExcelDateTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, tz: TimeZone) -> Date {
        var c = Calendar(identifier: .gregorian); c.timeZone = tz
        return c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))!
    }

    func testKnownSerials() {
        XCTAssertEqual(ExcelDate.serial(from: date(2024, 3, 15, tz: utc), timeZone: utc), 45366)
        XCTAssertEqual(ExcelDate.serial(from: date(1900, 1, 1, tz: utc), timeZone: utc), 1)
        XCTAssertEqual(ExcelDate.serial(from: date(1900, 2, 28, tz: utc), timeZone: utc), 59)
        XCTAssertEqual(ExcelDate.serial(from: date(1900, 3, 1, tz: utc), timeZone: utc), 61)
        XCTAssertEqual(ExcelDate.serial(from: date(1999, 12, 31, 12, tz: utc), timeZone: utc), 36525.5)
        XCTAssertEqual(ExcelDate.serial(from: date(1904, 1, 2, tz: utc), date1904: true, timeZone: utc), 1)
        XCTAssertEqual(ExcelDate.date(fromSerial: 45366, timeZone: utc), date(2024, 3, 15, tz: utc))
        XCTAssertEqual(ExcelDate.date(fromSerial: 1, timeZone: utc), date(1900, 1, 1, tz: utc))
        XCTAssertEqual(ExcelDate.date(fromSerial: 61, timeZone: utc), date(1900, 3, 1, tz: utc))
    }

    func testLocalWallClockRoundTrip() {
        let tz = TimeZone(identifier: "Europe/Moscow")!
        let d = date(2021, 7, 4, 13, 45, tz: tz)
        let s = ExcelDate.serial(from: d, timeZone: tz)
        XCTAssertEqual(s, 44381 + (13 * 60 + 45) / 1440.0, accuracy: 1e-9)
        XCTAssertEqual(ExcelDate.date(fromSerial: s, timeZone: tz), d)
    }

    func testDateFormatDetection() {
        XCTAssertTrue(NumberFormats.isDateFormat(id: 14, code: nil))
        XCTAssertTrue(NumberFormats.isDateFormat("dd.mm.yyyy hh:mm"))
        XCTAssertTrue(NumberFormats.isDateFormat("[$-419]d mmmm yyyy"))
        XCTAssertTrue(NumberFormats.isDateFormat("[h]:mm"))
        XCTAssertFalse(NumberFormats.isDateFormat("0.00"))
        XCTAssertFalse(NumberFormats.isDateFormat("General"))
        XCTAssertFalse(NumberFormats.isDateFormat("#,##0.00\"ds\""))
        XCTAssertFalse(NumberFormats.isDateFormat("[Red]0.00"))
        XCTAssertFalse(NumberFormats.isDateFormat("0.00E+00"))
        XCTAssertFalse(NumberFormats.isDateFormat("_(* #,##0_)"))
    }
}

final class XLSXRoundTripTests: XCTestCase {
    func makeWorkbook() -> Workbook {
        var wb = Workbook()
        var s1 = Sheet(name: "Процессы")
        let header = CellStyle(bold: true, fillColor: "CCCCFF", borders: .all(.thin), horizontalAlignment: .center)
        s1.set(.string("Название"), row: 0, column: 0, style: header)
        s1.set(.string("Дата"), row: 0, column: 1, style: header)
        s1.set(.string("Сумма"), row: 0, column: 2, style: header)
        s1.set(.string("Флаг"), row: 0, column: 3, style: header)
        s1.set(.string("Ошибка"), row: 0, column: 4, style: header)
        s1.set(.string("Закупка <материалов> & \"доставка\""), row: 1, column: 0,
               style: CellStyle(borders: .all(.thin), horizontalAlignment: .left, wrapText: true))
        var c = Calendar(identifier: .gregorian); c.timeZone = .current
        s1.set(.date(c.date(from: DateComponents(year: 2024, month: 3, day: 15))!), row: 1, column: 1)
        s1.set(.number(1234.5), row: 1, column: 2, style: CellStyle(numberFormat: "#,##0.00\" ₽\""))
        s1.set(.bool(true), row: 1, column: 3)
        s1.set(.error("#N/A"), row: 1, column: 4)
        s1.set(.string("  leading and trailing  "), row: 2, column: 0)
        s1.set(.string("multi\nline\ttab"), row: 3, column: 0)
        s1.set(.string("ctl\u{1}char"), row: 4, column: 0)
        s1.set(.string("😀 emoji, 中文"), row: 5, column: 0)
        s1.set(.date(c.date(from: DateComponents(year: 1999, month: 12, day: 31, hour: 12, minute: 30))!), row: 5, column: 1,
               style: CellStyle(numberFormat: "dd.mm.yyyy hh:mm"))
        s1.set(.number(-0.125), row: 5, column: 2)
        s1.set(.number(1e-7), row: 5, column: 3)
        s1.set(.empty, row: 6, column: 0, style: CellStyle(borders: .all(.medium, color: "FF0000")))
        s1[7, 0] = Cell(.number(4), formula: "2+2")
        s1.touchRow(8, height: 30)
        s1.setRowHeight(12.75, row: 0)
        s1.columnWidths = [0: 40, 2: 12.5]
        s1.showGridLines = false
        s1.fitToPage = true
        s1.horizontallyCentered = true
        s1.frozenRows = 1
        wb.sheets.append(s1)
        var s2 = Sheet(name: "Second")
        s2.set(.string("Название"), row: 0, column: 0)   // shared string reused across sheets
        s2.set(.number(42), row: 4, column: 1)
        wb.sheets.append(s2)
        return wb
    }

    func testRoundTrip() throws {
        let wb = makeWorkbook()
        let data = try wb.xlsxData()
        XCTAssertEqual(SpreadsheetFormat.detect(data), .xlsx)
        let back = try Workbook.read(data: data)
        XCTAssertEqual(back.sheets.map(\.name), ["Процессы", "Second"])
        let a = wb.sheets[0], b = back.sheets[0]
        for r in 0...7 {
            for col in 0...4 {
                var expected = a.value(row: r, column: col)
                if case .string(let s) = expected, s.contains("\u{1}") { expected = .string("ctlchar") }
                XCTAssertEqual(b.value(row: r, column: col), expected, "cell \(CellReference.string(row: r, column: col))")
            }
        }
        XCTAssertEqual(b[1, 0]?.style, a[1, 0]?.style)
        XCTAssertEqual(b[0, 0]?.style?.bold, true)
        XCTAssertEqual(b[0, 0]?.style?.fillColor, "CCCCFF")
        XCTAssertEqual(b[0, 0]?.style?.borders, .all(.thin))
        XCTAssertEqual(b[0, 0]?.style?.horizontalAlignment, .center)
        XCTAssertEqual(b[1, 1]?.style?.numberFormat, "m/d/yy")
        XCTAssertEqual(b[1, 2]?.style?.numberFormat, "#,##0.00\" ₽\"")
        XCTAssertEqual(b[5, 1]?.style?.numberFormat, "dd.mm.yyyy hh:mm")
        XCTAssertEqual(b[6, 0]?.style?.borders, .all(.medium, color: "FF0000"))
        XCTAssertEqual(b[7, 0]?.formula, "2+2")
        XCTAssertTrue(b.hasRow(8))
        XCTAssertEqual(b.rows[8]?.height, 30)
        XCTAssertEqual(b.rows[0]?.height, 12.75)
        XCTAssertEqual(b.columnWidths, [0: 40, 2: 12.5])
        XCTAssertFalse(b.showGridLines)
        XCTAssertTrue(b.fitToPage)
        XCTAssertTrue(b.horizontallyCentered)
        XCTAssertEqual(b.frozenRows, 1)
        XCTAssertEqual(back.sheets[1].value(row: 4, column: 1), .number(42))
        XCTAssertEqual(back.sheets[1].value(row: 0, column: 0), .string("Название"))
        XCTAssertFalse(back.sheets[1].hasRow(1))
    }

    func testWrittenPartsAreWellFormedXML() throws {
        let data = try makeWorkbook().xlsxData()
        let archive = try Archive(data: data, accessMode: .read)
        var paths: [String] = []
        for entry in archive {
            paths.append(entry.path)
            var d = Data()
            _ = try archive.extract(entry) { d.append($0) }
            XCTAssertNoThrow(try XMLDocument(data: d, options: []), entry.path)
        }
        XCTAssertTrue(paths.contains("[Content_Types].xml"))
        XCTAssertTrue(paths.contains("xl/worksheets/sheet2.xml"))
    }

    func testDate1904RoundTrip() throws {
        var wb = Workbook(sheets: [Sheet(name: "d")])
        wb.date1904 = true
        let d = Date(timeIntervalSince1970: 1_700_000_000)
        wb.sheets[0].set(.date(d), row: 0, column: 0)
        let back = try Workbook.read(data: wb.xlsxData())
        XCTAssertTrue(back.date1904)
        guard case .date(let r) = back.sheets[0].value(row: 0, column: 0) else { return XCTFail() }
        XCTAssertEqual(r.timeIntervalSince1970, d.timeIntervalSince1970, accuracy: 0.001)
    }

    func testEmptyWorkbookStillValid() throws {
        let back = try Workbook.read(data: Workbook().xlsxData())
        XCTAssertEqual(back.sheets.count, 1)
    }

    func testGarbageIsRejected() {
        XCTAssertThrowsError(try Workbook.read(data: Data("hello".utf8))) {
            XCTAssertEqual($0 as? SpreadsheetError, .unrecognizedFormat)
        }
    }

    func testLargeSheetPerformanceSanity() throws {
        var sheet = Sheet(name: "big")
        let base = Date(timeIntervalSince1970: 1_600_000_000)
        for r in 0..<10_000 {
            sheet.set(.string("Элемент № \(r)"), row: r, column: 0)
            sheet.set(.number(Double(r) * 1.5), row: r, column: 1)
            sheet.set(.date(base.addingTimeInterval(Double(r) * 86_400)), row: r, column: 2)
            sheet.set(.string(r % 2 == 0 ? "чёт" : "нечёт"), row: r, column: 3, style: ExcelExporter.normalStyle)
            sheet.set(.bool(r % 3 == 0), row: r, column: 4)
        }
        let wb = Workbook(sheets: [sheet])
        let t0 = Date()
        let data = try wb.xlsxData()
        let t1 = Date()
        let back = try Workbook.read(data: data)
        let t2 = Date()
        print("10k rows: write \(t1.timeIntervalSince(t0))s, read \(t2.timeIntervalSince(t1))s, \(data.count) bytes")
        XCTAssertEqual(back.sheets[0].rows.count, 10_000)
        XCTAssertEqual(back.sheets[0].value(row: 9_999, column: 0), .string("Элемент № 9999"))
        XCTAssertEqual(back.sheets[0].value(row: 9_999, column: 1), .number(14998.5))
        XCTAssertEqual(back.sheets[0].value(row: 5_000, column: 2), .date(base.addingTimeInterval(5_000 * 86_400)))
        XCTAssertLessThan(t2.timeIntervalSince(t0), 20, "10k-row write+read should take seconds, not minutes")
    }
}

final class ForeignFixtureTests: XCTestCase {
    private func localDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    /// Workbook saved by Microsoft Excel 16 (.xlsx).
    func testExcelXLSX() throws {
        let wb = try Workbook.read(data: Fixtures.excelXLSX)
        try checkExcelFixture(wb, formulasKnown: true)
    }

    /// Same workbook saved by Excel as 97-2003 (.xls, BIFF8) — the format Java Ramus wrote.
    func testExcelXLS() throws {
        XCTAssertEqual(SpreadsheetFormat.detect(Fixtures.excelXLS), .xls)
        let wb = try Workbook.read(data: Fixtures.excelXLS)
        try checkExcelFixture(wb, formulasKnown: false)
    }

    private func checkExcelFixture(_ wb: Workbook, formulasKnown: Bool) throws {
        XCTAssertEqual(wb.sheets.map(\.name), ["Процессы", "Second"])
        let s = wb.sheets[0]
        XCTAssertEqual(s.rowValues(0), ["Название", "Дата", "Сумма", "Флаг", "Формула"].map { .string($0) })
        XCTAssertEqual(s.value(row: 1, column: 0), .string("Закупка материалов"))
        XCTAssertEqual(s.value(row: 1, column: 1), .date(localDate(2024, 3, 15)))
        XCTAssertEqual(s.value(row: 1, column: 2), .number(1234.5))
        XCTAssertEqual(s.value(row: 1, column: 3), .bool(true))
        XCTAssertEqual(s.value(row: 1, column: 4), .number(2469))
        XCTAssertEqual(s.value(row: 2, column: 0), .string("Second row"))
        XCTAssertEqual(s.value(row: 2, column: 1), .date(localDate(1999, 12, 31, 12)))
        XCTAssertEqual(s.value(row: 2, column: 2), .number(-7))
        XCTAssertEqual(s.value(row: 2, column: 4), .string("Second row x"))
        XCTAssertNotNil(s[1, 4]?.formula)
        if formulasKnown { XCTAssertEqual(s[1, 4]?.formula, "C2*2") }
        XCTAssertEqual(s[0, 0]?.style?.bold, true)
        XCTAssertEqual(s.columnWidths[0] ?? 0, 30, accuracy: 1)
        XCTAssertEqual(wb.sheets[1].value(row: 0, column: 0), .string("only"))
        XCTAssertEqual(wb.sheets[1].value(row: 4, column: 1), .number(42))
    }

    /// Export from Apple Numbers 14 (table title in row 1, header row 2).
    func testNumbersXLSX() throws {
        let wb = try Workbook.read(data: Fixtures.numbersXLSX)
        XCTAssertEqual(wb.sheets.first?.name, "Лист Numbers")
        let s = wb.sheets[0]
        XCTAssertEqual(s.rowValues(1).prefix(3), [.string("Имя"), .string("Число"), .string("Дата")])
        XCTAssertEqual(s.value(row: 2, column: 0), .string("Привет, мир"))
        XCTAssertEqual(s.value(row: 2, column: 1), .number(3.25))
        XCTAssertEqual(s.value(row: 2, column: 2), .date(localDate(2024, 3, 15)))
        XCTAssertEqual(s.value(row: 3, column: 1), .number(100))
    }

    func testRKDecoding() {
        XCTAssertEqual(BIFFParser.rk(0x0000_0002 | (5 << 2)), 5)
        XCTAssertEqual(BIFFParser.rk(0x0000_0003 | (12345 << 2)), 123.45)
        XCTAssertEqual(BIFFParser.rk(UInt32(truncatingIfNeeded: (-3 << 2) | 2)), -3)
        // 1.0 as double: high word 0x3FF00000
        XCTAssertEqual(BIFFParser.rk(0x3FF0_0000), 1)
    }
}

/// Hand-built package exercising quirks of other writers: prefixed SpreadsheetML namespace
/// (Open XML SDK), absolute relationship targets and a non-default workbook path,
/// inline strings with rich runs and phonetic text, cells/rows without `r` attributes,
/// `t="str"`/`t="d"` cells, `_xHHHH_` escapes, no styles or shared-strings parts.
final class QuirkyPackageTests: XCTestCase {
    func testQuirks() throws {
        let archive = try Archive(data: Data(), accessMode: .create)
        func add(_ p: String, _ s: String) throws {
            let d = Data(s.utf8)
            try archive.addEntry(with: p, type: .file, uncompressedSize: Int64(d.count), compressionMethod: .deflate) { pos, size in
                d.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }
        let ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let rns = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        try add("[Content_Types].xml", "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\"/>")
        try add("_rels/.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"R1\" Type=\"\(rns)/officeDocument\" Target=\"/book/main.xml\"/></Relationships>")
        try add("book/main.xml", "<x:workbook xmlns:x=\"\(ns)\" xmlns:r=\"\(rns)\"><x:workbookPr date1904=\"false\"/><x:sheets><x:sheet name=\"Данные\" sheetId=\"7\" r:id=\"Rs\"/></x:sheets></x:workbook>")
        try add("book/_rels/main.xml.rels", "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\"><Relationship Id=\"Rs\" Type=\"\(rns)/worksheet\" Target=\"/book/sheets/s.xml\"/></Relationships>")
        try add("book/sheets/s.xml", """
        <x:worksheet xmlns:x="\(ns)"><x:sheetData>
        <x:row><x:c t="inlineStr"><x:is><x:r><x:t>При</x:t></x:r><x:r><x:t>вет</x:t></x:r><x:rPh><x:t>ignored</x:t></x:rPh></x:is></x:c><x:c><x:v>2.5</x:v></x:c><x:c t="b"><x:v>0</x:v></x:c></x:row>
        <x:row><x:c t="str"><x:f>A1&amp;"!"</x:f><x:v>Привет!</x:v></x:c><x:c t="d"><x:v>2024-03-15T00:00:00</x:v></x:c><x:c t="inlineStr"><x:is><x:t>tab_x0009_here</x:t></x:is></x:c></x:row>
        </x:sheetData></x:worksheet>
        """)
        let wb = try Workbook.read(data: archive.data!)
        XCTAssertEqual(wb.sheets.map(\.name), ["Данные"])
        let s = wb.sheets[0]
        XCTAssertEqual(s.rowValues(0), [.string("Привет"), .number(2.5), .bool(false)])
        XCTAssertEqual(s.value(row: 1, column: 0), .string("Привет!"))
        XCTAssertEqual(s[1, 0]?.formula, "A1&\"!\"")
        XCTAssertEqual(s.value(row: 1, column: 1), .date(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2024, month: 3, day: 15))!))
        XCTAssertEqual(s.value(row: 1, column: 2), .string("tab\there"))
    }
}
