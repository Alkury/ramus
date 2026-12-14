// Part of Ramus for macOS, GPL-3.0.
// End-to-end tests of the Excel import/export against the real engine (RamusDocument).

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusExcel

final class EngineIntegrationTests: XCTestCase {
    static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Fixtures/Enterprise activity.rsf")

    var doc: RamusDocument!
    var engine: Engine { doc.engine }
    var tmp: URL!

    override func setUpWithError() throws {
        RamusAttributes.registerPlugins()
        // The fixture also lists Eval/IDEF0 plugins, which this test target does not link.
        doc = try RamusDocument.open(url: Self.fixture, providers: [SimpleAttributePluginSuit()],
                                     ignoreFileVersion: true, session: false)
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-excel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() {
        doc?.close()
        if let tmp { try? FileManager.default.removeItem(at: tmp) }
    }

    // MARK: Export

    func testExportClassifiersMatchRowSet() throws {
        for name in ["Documents", "Enterprise activity", "Manpower"] {
            let q = try XCTUnwrap(engine.qualifier(named: name))
            let url = try ExcelQualifierIO.export(qualifier: q, engine: engine, to: tmp.appendingPathComponent(name))
            XCTAssertEqual(url.pathExtension, "xlsx")
            let wb = try Workbook.read(contentsOf: url)
            XCTAssertEqual(wb.sheets.count, 1)
            let sheet = wb.sheets[0]
            XCTAssertEqual(sheet.name, name)
            XCTAssertEqual(sheet.rowValues(0), q.attributes.map { .string($0.name) })

            let rowSet = RowSet(engine: engine, qualifier: q, attributes: q.attributes, readOnly: true)
            defer { rowSet.close() }
            let rows = rowSet.allRows()
            XCTAssertEqual(rows.count, engine.elements(qualifierId: q.id).count)
            XCTAssertEqual(sheet.lastRowIndex, rows.count, "\(name): header + one row per element")
            for (i, row) in rows.enumerated() {
                for (j, a) in q.attributes.enumerated() {
                    let cell = sheet[i + 1, j]
                    if !ExcelValueFormatter.isLight(a) {
                        XCTAssertNil(cell, "\(name): non-light \(a.name) has no cells")
                        continue
                    }
                    let raw = row.attribute(a)
                    switch raw {
                    case let s as String: XCTAssertEqual(cell?.value, s.isEmpty ? .empty : .string(s), "\(name) r\(i + 1) \(a.name)")
                    case nil: XCTAssertEqual(cell?.value, .empty)
                    default: XCTAssertNotNil(cell)
                    }
                }
            }
        }
    }

    func testDisplayTextProviderHook() throws {
        let q = try XCTUnwrap(engine.qualifier(named: "Manpower"))
        let url = try ExcelQualifierIO.export(qualifier: q, engine: engine, to: tmp.appendingPathComponent("m.xlsx"),
                                              displayTextProvider: { a, row, v in .text("[\(a.name)] \(v ?? "-")") })
        let sheet = try Workbook.read(contentsOf: url).sheets[0]
        guard case .string(let s) = sheet.value(row: 1, column: 0) else { return XCTFail() }
        XCTAssertTrue(s.hasPrefix("[Name] "))
    }

    // MARK: Import

    struct Model {
        let qualifier: Qualifier
        let name, price, due, count, manager, steps, stepName, stepHours: Attribute
        let manpower: Qualifier
    }

    private func makeAttribute(_ type: String, _ name: String, light: Bool = true) -> Attribute {
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: type, isLight: light))
        a.name = name
        engine.updateAttribute(a)
        return a
    }

    /// A new qualifier with Text/Double/Date/Long/OtherElement(→ Manpower)/Table attributes.
    private func makeTargetModel() throws -> Model {
        let j = try XCTUnwrap(engine.journaled)
        j.startUserTransaction()
        defer { j.commitUserTransaction() }
        let manpower = try XCTUnwrap(engine.qualifier(named: "Manpower"))
        let name = makeAttribute("Text", "Name")
        let price = makeAttribute("Double", "Price")
        let due = makeAttribute("Date", "Due")
        let count = makeAttribute("Long", "Count")
        let manager = makeAttribute("OtherElement", "Manager")
        let property = OtherElementPropertyPersistent()
        property.qualifier = manpower.id
        property.qualifierAttribute = manpower.attributeForName
        engine.setAttributeValue(element: nil, attribute: manager, value: property)
        let steps = makeAttribute("Table", "Steps", light: false)
        let stepName = makeAttribute("Text", "Step")
        let stepHours = makeAttribute("Double", "Hours")
        let table = engine.createSystemQualifier()
        table.name = StandardAttributesPlugin.tableQualifierName(steps)
        table.attributes = [stepName, stepHours]
        table.systemAttributes = [StandardAttributesPlugin.tableElementIdAttribute(engine)]
        engine.updateQualifier(table)

        let q = engine.createQualifier()
        q.name = "Imported"
        q.attributes = [name, price, due, count, manager, steps]
        q.attributeForName = name.id
        engine.updateQualifier(q)
        return Model(qualifier: try XCTUnwrap(engine.qualifier(withId: q.id)), name: name, price: price, due: due, count: count,
                     manager: manager, steps: steps, stepName: stepName, stepHours: stepHours, manpower: manpower)
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: y, month: m, day: d))!
    }

    /// Writes the import sheet to an .xlsx file (so the full file path is exercised).
    private func writeImportWorkbook(existingManager: String) throws -> URL {
        var s = Sheet(name: "Лист1")
        for (i, h) in ["Name", "Price", "Due", "Count", "Manager", "Steps.Step", "Steps.Hours", "Ignored"].enumerated() {
            s.set(.string(h), row: 0, column: i)
        }
        // Element 1: three table rows (continuation rows have an empty name)
        s.set(.string("Закупка сырья"), row: 1, column: 0)
        s.set(.number(1250.75), row: 1, column: 1)
        s.set(.date(day(2024, 3, 15)), row: 1, column: 2)
        s.set(.number(7), row: 1, column: 3)
        s.set(.string(existingManager), row: 1, column: 4)
        s.set(.string("Заявка"), row: 1, column: 5); s.set(.number(1.5), row: 1, column: 6)
        s.set(.string("Согласование"), row: 2, column: 5); s.set(.number(2), row: 2, column: 6)
        s.set(.string("Оплата"), row: 3, column: 5); s.set(.number(0.5), row: 3, column: 6)
        // Element 2: new manager (created in Manpower), no table rows
        s.set(.string("Отгрузка"), row: 4, column: 0)
        s.set(.number(99), row: 4, column: 1)
        s.set(.string("Новый сотрудник"), row: 4, column: 4)
        s.set(.string("x"), row: 4, column: 7)
        let url = tmp.appendingPathComponent("import.xlsx")
        try Workbook(sheets: [s]).writeXLSX(to: url)
        return url
    }

    func testImportWithTableAndOtherElementThenUndo() throws {
        let m = try makeTargetModel()
        let manpowerBefore = engine.elements(qualifierId: m.manpower.id)
        let existing = try XCTUnwrap(manpowerBefore.first { !$0.name.isEmpty })
        let url = try writeImportWorkbook(existingManager: existing.name)

        let plan = try ExcelQualifierIO.inspectImport(url: url, qualifier: m.qualifier, engine: engine)
        XCTAssertEqual(plan.sheets.map(\.sheetName), ["Лист1"])
        XCTAssertEqual(plan.fields.map(\.label), ["Name", "Price", "Due", "Count", "Manager", "Steps.Step", "Steps.Hours"])
        XCTAssertEqual(plan.sheets[0].columnChoices(strings: .english).prefix(3), ["Do not import", "Sheet Name", "Name"])
        let rules = plan.suggestedRules(forSheet: 0)
        XCTAssertEqual(rules.map(\.source), (0..<7).map { .column($0) })

        let summary = ExcelQualifierIO.runImport(plan, selectedSheet: 0, rules: rules)
        XCTAssertEqual(summary.problems, [])
        XCTAssertEqual(summary.createdElements.count, 2)

        let elements = engine.elements(qualifierId: m.qualifier.id)
        XCTAssertEqual(elements.count, 2)
        let a = try XCTUnwrap(engine.element(named: "Закупка сырья", qualifierId: m.qualifier.id))
        XCTAssertEqual(engine.attributeValue(element: a, attribute: m.price) as? Double, 1250.75)
        XCTAssertEqual(engine.attributeValue(element: a, attribute: m.count) as? Int, 7)
        let due = try XCTUnwrap(engine.attributeValue(element: a, attribute: m.due) as? Date)
        XCTAssertTrue(Calendar.current.isDate(due, inSameDayAs: day(2024, 3, 15)))
        XCTAssertEqual(engine.attributeValue(element: a, attribute: m.manager) as? Int, existing.id)

        let rows = StandardAttributesPlugin.tableElements(engine, attribute: m.steps, element: a)
        XCTAssertEqual(Set(rows.compactMap { engine.attributeValue(element: $0, attribute: m.stepName) as? String }),
                       ["Заявка", "Согласование", "Оплата"])
        XCTAssertEqual(rows.compactMap { engine.attributeValue(element: $0, attribute: m.stepHours) as? Double }.reduce(0, +), 4)

        let b = try XCTUnwrap(engine.element(named: "Отгрузка", qualifierId: m.qualifier.id))
        XCTAssertEqual(StandardAttributesPlugin.tableElements(engine, attribute: m.steps, element: b).count, 0)
        let newManager = try XCTUnwrap(engine.element(named: "Новый сотрудник", qualifierId: m.manpower.id))
        XCTAssertEqual(engine.attributeValue(element: b, attribute: m.manager) as? Int, newManager.id)
        XCTAssertEqual(engine.elements(qualifierId: m.manpower.id).count, manpowerBefore.count + 1)

        // Export of the imported qualifier shows the referenced element's name.
        let out = try ExcelQualifierIO.export(qualifier: m.qualifier, engine: engine, to: tmp.appendingPathComponent("out.xlsx"))
        let sheet = try Workbook.read(contentsOf: out).sheets[0]
        let names = (1...2).map { sheet.value(row: $0, column: 0) }
        XCTAssertEqual(Set(names), [.string("Закупка сырья"), .string("Отгрузка")])
        let rowOfA = names.firstIndex(of: .string("Закупка сырья"))! + 1
        XCTAssertEqual(sheet.value(row: rowOfA, column: 4), .string(existing.name))
        XCTAssertEqual(sheet.value(row: rowOfA, column: 2), .date(due))
        XCTAssertNil(sheet[rowOfA, 5], "Table column is not exported")

        // The whole import is one undo step.
        let j = try XCTUnwrap(engine.journaled)
        XCTAssertTrue(j.canUndo())
        j.undoUserTransaction()
        XCTAssertEqual(engine.elements(qualifierId: m.qualifier.id).count, 0)
        XCTAssertEqual(engine.elements(qualifierId: m.manpower.id).count, manpowerBefore.count)
        XCTAssertNil(engine.element(named: "Новый сотрудник", qualifierId: m.manpower.id))
        let table = try XCTUnwrap(StandardAttributesPlugin.tableQualifier(engine, forAttribute: m.steps))
        XCTAssertEqual(engine.elements(qualifierId: table.id).count, 0)
        // ...and the model set-up (previous transaction) is still there.
        XCTAssertNotNil(engine.qualifier(withId: m.qualifier.id))
    }

    func testUniqueItemOption() throws {
        let m = try makeTargetModel()
        let url = try writeImportWorkbook(existingManager: "Кто-то")
        let plan = try ExcelQualifierIO.inspectImport(url: url, qualifier: m.qualifier, engine: engine)
        let rules = plan.suggestedRules(forSheet: 0)

        ExcelQualifierIO.runImport(plan, selectedSheet: 0, rules: rules)
        XCTAssertEqual(engine.elements(qualifierId: m.qualifier.id).count, 2)

        // Unique Item on (default): existing names are skipped, nothing is updated or duplicated.
        let again = ExcelQualifierIO.runImport(plan, selectedSheet: 0, rules: rules)
        XCTAssertEqual(again.createdElements, [])
        XCTAssertEqual(Set(again.skippedExistingNames), ["Закупка сырья", "Отгрузка"])
        XCTAssertEqual(engine.elements(qualifierId: m.qualifier.id).count, 2)
        let a = try XCTUnwrap(engine.element(named: "Закупка сырья", qualifierId: m.qualifier.id))
        XCTAssertEqual(StandardAttributesPlugin.tableElements(engine, attribute: m.steps, element: a).count, 3)
        // "Кто-то" was created once and then found again.
        let manpower = engine.elements(qualifierId: m.manpower.id).filter { $0.name == "Кто-то" }
        XCTAssertEqual(manpower.count, 1)

        // Unique Item off: duplicates are created.
        var opts = ExcelImportOptions()
        opts.uniqueNames = false
        let dup = ExcelQualifierIO.runImport(plan, selectedSheet: 0, rules: rules, options: opts)
        XCTAssertEqual(dup.createdElements.count, 2)
        XCTAssertEqual(engine.elements(qualifierId: m.qualifier.id).count, 4)
    }

    func testSheetNameAndLegacyXLS() throws {
        let m = try makeTargetModel()
        // Old Ramus exported .xls; the Excel-made .xls fixture has headers Название/Дата/Сумма.
        let wb = try Workbook.read(data: Fixtures.excelXLS)
        let plan = try ExcelQualifierIO.inspectImport(workbook: wb, qualifier: m.qualifier, engine: engine)
        var rules = plan.suggestedRules(forSheet: 0)
        rules[0].source = .column(0)       // Name ← Название
        rules[1].source = .column(2)       // Price ← Сумма
        rules[2].source = .column(1)       // Due ← Дата
        rules[5].source = .sheetName       // Steps.Step ← sheet name
        let s = ExcelQualifierIO.runImport(plan, selectedSheet: 0, rules: rules)
        XCTAssertEqual(s.createdElements.count, 2)
        let e = try XCTUnwrap(engine.element(named: "Second row", qualifierId: m.qualifier.id))
        XCTAssertEqual(engine.attributeValue(element: e, attribute: m.price) as? Double, -7)
        let steps = StandardAttributesPlugin.tableElements(engine, attribute: m.steps, element: e)
        XCTAssertEqual(steps.compactMap { engine.attributeValue(element: $0, attribute: m.stepName) as? String }, ["Процессы"])
    }

    func testEmptyWorkbookIsReported() throws {
        let m = try makeTargetModel()
        XCTAssertThrowsError(try ExcelQualifierIO.inspectImport(workbook: Workbook(), qualifier: m.qualifier, engine: engine)) {
            XCTAssertEqual($0 as? ExcelImportPlanError, .noSheets)
        }
    }
}
