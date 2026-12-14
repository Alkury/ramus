// Part of Ramus for macOS, GPL-3.0.

import XCTest
@testable import RamusExcel

/// In-memory stand-in for the Ramus engine behind the seam.
final class MockTarget: ExcelImportTarget {
    struct Stored: Equatable { var values: [ExcelAttributeID: ExcelImportValue] = [:]; var owner: ExcelElementID?; var table: ExcelAttributeID? }

    static let name = 1, price = 2, due = 3, count = 4, dept = 5, notes = 6, steps = 7, stepName = 71, stepHours = 72

    var importFields: [ExcelImportField] = [
        .init(attribute: name, label: "Name", kind: .text),
        .init(attribute: price, label: "Price", kind: .double),
        .init(attribute: due, label: "Due", kind: .date),
        .init(attribute: count, label: "Count", kind: .long),
        .init(attribute: dept, label: "Department", kind: .otherElement),
        .init(attribute: notes, label: "Notes", kind: .other),
        .init(attribute: steps, tableAttribute: stepName, label: "Steps.Name", kind: .text),
        .init(attribute: steps, tableAttribute: stepHours, label: "Steps.Hours", kind: .double),
    ]
    var nameAttribute: ExcelAttributeID? = name

    var nextId = 100
    var elements: [ExcelElementID: Stored] = [:]
    var order: [ExcelElementID] = []
    var departments: [String: ExcelElementID] = [:]
    var transactions = 0

    func findElement(named name: String) -> ExcelElementID? {
        order.first { elements[$0]?.values[MockTarget.name] == .text(name) }
    }
    func createElement() throws -> ExcelElementID {
        nextId += 1; elements[nextId] = Stored(); order.append(nextId); return nextId
    }
    func createTableElement(tableAttribute: ExcelAttributeID, owner: ExcelElementID) throws -> ExcelElementID {
        nextId += 1; elements[nextId] = Stored(owner: owner, table: tableAttribute); return nextId
    }
    func hasValue(element: ExcelElementID, attribute: ExcelAttributeID) -> Bool {
        elements[element]?.values[attribute] != nil
    }
    func setValue(_ value: ExcelImportValue?, element: ExcelElementID, attribute: ExcelAttributeID) throws {
        elements[element]?.values[attribute] = value
    }
    func findReferencedElement(named name: String, attribute: ExcelAttributeID) -> ExcelElementID? { departments[name] }
    func createReferencedElement(named name: String, attribute: ExcelAttributeID) throws -> ExcelElementID? {
        nextId += 1; departments[name] = nextId; return nextId
    }
    func beginImport() { transactions += 1 }

    // helpers
    func element(named n: String) -> Stored? { findElement(named: n).flatMap { elements[$0] } }
    func tableRows(of n: String) -> [Stored] {
        guard let id = findElement(named: n) else { return [] }
        return elements.filter { $0.value.owner == id }.sorted { $0.key < $1.key }.map(\.value)
    }
}

final class ExcelImportTests: XCTestCase {
    let tz = TimeZone.current

    func rules(_ target: MockTarget, _ map: [String: ExcelColumnSource]) -> [ExcelImportRule] {
        target.importFields.map { ExcelImportRule(field: $0, source: map[$0.label] ?? .doNotImport) }
    }

    func makeSheet() -> Sheet {
        var s = Sheet(name: "Процессы")
        let header = ["Название", "Цена", "Срок", "Кол-во", "Отдел", "Заметки", "Шаг", "Часы"]
        for (i, h) in header.enumerated() { s.set(.string(h), row: 0, column: i) }
        var c = Calendar(identifier: .gregorian); c.timeZone = tz
        let d = c.date(from: DateComponents(year: 2024, month: 3, day: 15))!
        // element 1 with two step rows
        s.set(.string("Закупка"), row: 1, column: 0)
        s.set(.number(10.5), row: 1, column: 1)
        s.set(.date(d), row: 1, column: 2)
        s.set(.number(3.9), row: 1, column: 3)
        s.set(.string(" Снабжение "), row: 1, column: 4)
        s.set(.string("note"), row: 1, column: 5)
        s.set(.string("Шаг 1"), row: 1, column: 6)
        s.set(.number(2), row: 1, column: 7)
        s.set(.empty, row: 2, column: 0)                 // continuation row
        s.set(.string(""), row: 2, column: 5)            // empty → repeats "note" (fill-down)
        s.set(.string("Шаг 2"), row: 2, column: 6)
        s.set(.number(4), row: 2, column: 7)
        // element 2
        s.set(.string("Продажа"), row: 3, column: 0)
        s.set(.string("1 234,5"), row: 3, column: 1)
        s.set(.number(45366), row: 3, column: 2)        // numeric serial in a date column
        s.set(.string("Снабжение"), row: 3, column: 4)
        s.set(.bool(true), row: 3, column: 5)           // booleans are ignored, as in Java
        // empty row 4 is missing → import stops; row 5 must not be imported
        s.set(.string("Лишний"), row: 5, column: 0)
        return s
    }

    func testLayoutSingleAndDoubleHeader() {
        var s = Sheet(name: "s")
        s.set(.string("A"), row: 0, column: 0); s.set(.string("B"), row: 0, column: 1)
        s.set(.string("C"), row: 0, column: 3)   // gap: header stops at first missing cell
        XCTAssertEqual(ExcelSheetLayout(sheet: s).headers, ["A", "B"])
        XCTAssertEqual(ExcelSheetLayout(sheet: s).firstDataRow, 1)

        var t = Sheet(name: "t")
        t.set(.string("Steps"), row: 0, column: 0); t.set(.empty, row: 0, column: 1)
        t.set(.string("name"), row: 1, column: 0); t.set(.string("hours"), row: 1, column: 1)
        let l = ExcelSheetLayout(sheet: t)
        XCTAssertEqual(l.headers, ["Steps name", " hours"])
        XCTAssertEqual(l.firstDataRow, 2)
        XCTAssertEqual(l.columnChoices(strings: .english), ["Do not import", "Sheet Name", "Steps name", " hours"])
        XCTAssertEqual(ExcelColumnSource(choiceIndex: 0), .doNotImport)
        XCTAssertEqual(ExcelColumnSource(choiceIndex: 1), .sheetName)
        XCTAssertEqual(ExcelColumnSource(choiceIndex: 3), .column(1))
        XCTAssertEqual(ExcelColumnSource.column(1).choiceIndex, 3)
    }

    func testComplexImport() {
        let target = MockTarget()
        var opts = ExcelImportOptions()
        opts.locale = Locale(identifier: "ru_RU"); opts.timeZone = tz
        let importer = ExcelImporter(target: target, options: opts)
        let r = rules(target, ["Name": .column(0), "Price": .column(1), "Due": .column(2), "Count": .column(3),
                               "Department": .column(4), "Notes": .column(5), "Steps.Name": .column(6), "Steps.Hours": .column(7)])
        let summary = importer.run(workbook: Workbook(sheets: [makeSheet()]), selectedSheet: 0, rules: r)

        XCTAssertEqual(target.transactions, 1)
        XCTAssertEqual(summary.createdElements.count, 2)
        XCTAssertEqual(summary.processedRows, 3)
        XCTAssertNil(target.element(named: "Лишний"))

        let a = target.element(named: "Закупка")!
        XCTAssertEqual(a.values[MockTarget.price], .double(10.5))
        var c = Calendar(identifier: .gregorian); c.timeZone = tz
        let d = c.date(from: DateComponents(year: 2024, month: 3, day: 15))!
        XCTAssertEqual(a.values[MockTarget.due], .date(d))
        XCTAssertEqual(a.values[MockTarget.count], .long(3))
        XCTAssertEqual(a.values[MockTarget.notes], .text("note"))
        // Department looked up and created trimmed, reused by "Продажа"
        XCTAssertEqual(target.departments.count, 1)
        XCTAssertEqual(a.values[MockTarget.dept], .element(target.departments["Снабжение"]!))
        let steps = target.tableRows(of: "Закупка")
        XCTAssertEqual(steps.map { $0.values[MockTarget.stepName] }, [.text("Шаг 1"), .text("Шаг 2")])
        XCTAssertEqual(steps.map { $0.values[MockTarget.stepHours] }, [.double(2), .double(4)])

        let b = target.element(named: "Продажа")!
        XCTAssertEqual(b.values[MockTarget.price], .double(1234.5))
        XCTAssertEqual(b.values[MockTarget.due], .date(d))
        XCTAssertNil(b.values[MockTarget.notes])
        XCTAssertEqual(target.tableRows(of: "Продажа").count, 0)
    }

    func testUniqueNamesSkipExistingBlocks() {
        let target = MockTarget()
        let existing = try! target.createElement()
        try! target.setValue(.text("Закупка"), element: existing, attribute: MockTarget.name)
        let importer = ExcelImporter(target: target)
        let r = rules(target, ["Name": .column(0), "Steps.Name": .column(6)])
        let summary = importer.run(workbook: Workbook(sheets: [makeSheet()]), selectedSheet: 0, rules: r)
        XCTAssertEqual(summary.skippedExistingNames, ["Закупка"])
        XCTAssertEqual(summary.createdElements.count, 1)
        XCTAssertEqual(target.tableRows(of: "Закупка").count, 0, "existing element is not updated")

        let t2 = MockTarget()
        try! t2.setValue(.text("Закупка"), element: t2.createElement(), attribute: MockTarget.name)
        var opts = ExcelImportOptions(); opts.uniqueNames = false
        ExcelImporter(target: t2, options: opts).run(workbook: Workbook(sheets: [makeSheet()]), selectedSheet: 0, rules: r)
        XCTAssertEqual(t2.order.count, 3)
    }

    func testSheetNameSourceAndApplyToAll() {
        var s1 = Sheet(name: "Отдел А"), s2 = Sheet(name: "Отдел Б")
        for s in [0, 1] {
            var sh = s == 0 ? s1 : s2
            sh.set(.string("Name"), row: 0, column: 0)
            sh.set(.string("x\(s)"), row: 1, column: 0)
            sh.set(.string("y\(s)"), row: 2, column: 0)
            if s == 0 { s1 = sh } else { s2 = sh }
        }
        let target = MockTarget()
        var opts = ExcelImportOptions(); opts.applyToAllSheets = true
        let r = rules(target, ["Name": .column(0), "Notes": .sheetName])
        ExcelImporter(target: target, options: opts).run(workbook: Workbook(sheets: [s1, s2]), selectedSheet: 0, rules: r)
        XCTAssertEqual(target.order.count, 4)
        XCTAssertEqual(target.element(named: "y1")?.values[MockTarget.notes], .text("Отдел Б"))

        // Name taken from the sheet name: one element per sheet with unique names.
        let t2 = MockTarget()
        ExcelImporter(target: t2, options: opts).run(workbook: Workbook(sheets: [s1, s2]), selectedSheet: 0,
                                                     rules: rules(t2, ["Name": .sheetName]))
        XCTAssertEqual(t2.order.compactMap { t2.elements[$0]?.values[MockTarget.name] }, [.text("Отдел А"), .text("Отдел Б")])
    }

    func testSuggestedRules() {
        let target = MockTarget()
        var s = Sheet(name: "s")
        s.set(.string("price"), row: 0, column: 0); s.set(.string(" Name "), row: 0, column: 1)
        let r = ExcelImporter.suggestedRules(fields: target.importFields, layout: ExcelSheetLayout(sheet: s))
        XCTAssertEqual(r[0].source, .column(1))
        XCTAssertEqual(r[1].source, .column(0))
        XCTAssertEqual(r[2].source, .doNotImport)
    }

    func testBigXLSWithContinuedSST() throws {
        let wb = try Workbook.read(data: Fixtures.bigXLS)
        let s = wb.sheets[0]
        XCTAssertEqual(s.rows.count, 400)
        for i in [1, 57, 123, 200, 311, 400] {
            XCTAssertEqual(s.value(row: i - 1, column: 0), .string("Строка номер \(i) — длинный русский текст для проверки CONTINUE"))
            XCTAssertEqual(s.value(row: i - 1, column: 1), .string("ascii text number \(i) padded padded padded"))
            XCTAssertEqual(s.value(row: i - 1, column: 2), .number(Double(i)))
        }
    }
}

final class ExcelExportTests: XCTestCase {
    struct Source: ExcelExportSource {
        var tableName = "Функции"
        var exportColumns = [ExcelExportColumn(name: "Name"), ExcelExportColumn(name: "Due"),
                             ExcelExportColumn(name: "Steps", isLight: false), ExcelExportColumn(name: "Price")]
        var rows: [[ExcelExportValue?]]
        func exportRows() -> [[ExcelExportValue?]] { rows }
    }

    func testExportLayoutAndStyles() throws {
        let d = Calendar.current.date(from: DateComponents(year: 2020, month: 1, day: 2))!
        let src = Source(rows: [[.text("Корень"), .date(d), .text("ignored"), .text("1 234,5")],
                                [.text("Дочерний"), nil, nil, .number(7)]])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-export-\(UUID()).xlsx")
        defer { try? FileManager.default.removeItem(at: url) }
        try ExcelExporter.export(src, to: url)
        let wb = try Workbook.read(contentsOf: url)
        let s = wb.sheets[0]
        XCTAssertEqual(s.name, "Функции")
        XCTAssertEqual(s.rowValues(0), ["Name", "Due", "Steps", "Price"].map { .string($0) })
        XCTAssertEqual(s[0, 0]?.style?.bold, true)
        XCTAssertEqual(s[0, 0]?.style?.fillColor, ExcelExporter.headerFillColor)
        XCTAssertEqual(s[0, 0]?.style?.horizontalAlignment, .center)
        XCTAssertEqual(s.rows[0]?.height, 12.75)
        XCTAssertEqual(s.value(row: 1, column: 0), .string("Корень"))
        XCTAssertEqual(s.value(row: 1, column: 1), .date(d))
        XCTAssertNil(s[1, 2], "non-light columns get no cells")
        XCTAssertEqual(s.value(row: 1, column: 3), .string("1 234,5"))
        XCTAssertEqual(s[1, 0]?.style?.wrapText, true)
        XCTAssertEqual(s[1, 0]?.style?.borders, .all(.thin))
        XCTAssertNotNil(s[2, 1], "empty light cells are still bordered")
        XCTAssertEqual(s.value(row: 2, column: 3), .number(7))
        XCTAssertFalse(s.showGridLines)
        XCTAssertTrue(s.fitToPage)
        XCTAssertEqual(s.frozenRows, 1)
        XCTAssertEqual(ExcelExporter.normalizedExportURL(URL(fileURLWithPath: "/tmp/a")).lastPathComponent, "a.xlsx")
    }

    func testExportThenImportRoundTrip() throws {
        let src = Source(tableName: "", rows: [[.text("A"), nil, nil, .text("1.5")], [.text("B"), nil, nil, .text("2")]])
        let wb = try Workbook.read(data: ExcelExporter.makeWorkbook(from: src).xlsxData())
        XCTAssertEqual(wb.sheets[0].name, "Sheet0")
        let target = MockTarget()
        var opts = ExcelImportOptions(); opts.locale = Locale(identifier: "en_US")
        let layout = ExcelSheetLayout(sheet: wb.sheets[0])
        var rules = ExcelImporter.suggestedRules(fields: target.importFields, layout: layout)
        rules[1].source = .column(3)
        ExcelImporter(target: target, options: opts).run(workbook: wb, selectedSheet: 0, rules: rules)
        XCTAssertEqual(target.element(named: "A")?.values[MockTarget.price], .double(1.5))
        XCTAssertEqual(target.element(named: "B")?.values[MockTarget.price], .double(2))
    }
}
