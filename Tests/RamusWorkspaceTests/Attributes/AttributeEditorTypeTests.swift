// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Parse / format / apply round trips of every attribute type editor.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

final class AttributeEditorTypeTests: AttributeEditorTestCase {

    func testTextRoundTripAndEmpty() {
        let (q, a) = makeQualifier("Q", types: ["Core.Text"])
        let e = makeElement(q, name: "one")
        applyText("hello world", a[1], e)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[1]) as? String, "hello world")
        XCTAssertEqual(display(a[1], e), "hello world")
        // Empty text on a null value stays null; on a value it stores "".
        let ctx = context(a[1], e)
        XCTAssertEqual(editor(a[1]).parse("", original: .empty, context: ctx), .value(.empty))
        XCTAssertEqual(editor(a[1]).parse("", original: .text("x"), context: ctx), .value(.text("")))
        undo()
        XCTAssertNil(engine.attributeValue(element: e, attribute: a[1]))
        XCTAssertEqual(TextAttributeEditor.links(in: "see http://ramussoft.com now").first?.url, "http://ramussoft.com")
        XCTAssertNotNil(TextAttributeEditor.htmlWithLinks("x www.example.org"))
    }

    func testDoubleParseFormatApply() {
        let (q, a) = makeQualifier("Q", types: ["Core.Double"])
        let e = makeElement(q, name: "one")
        applyText("1234.5678", a[1], e)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[1]) as? Double, 1234.5678)
        XCTAssertEqual(display(a[1], e), "1,234.568")
        applyText("=2*3", a[1], e)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[1]) as? Double, 6)
        let ctx = context(a[1], e)
        if case .invalid = editor(a[1]).parse("abc", original: .empty, context: ctx) {} else { XCTFail("abc must be invalid") }
        applyText("", a[1], e)
        XCTAssertNil(engine.attributeValue(element: e, attribute: a[1]))
        XCTAssertEqual(editor(a[1]).alignment, .trailing)
        XCTAssertEqual(editor(a[1]).displayText(Double.nan, context: ctx), "Wrong data")
        undo()
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[1]) as? Double, 6)
    }

    func testNumberFormatWithFix() {
        let en = RamusNumberFormat(language: .en)
        XCTAssertEqual(en.format(1234.5678), "1,234.568")
        XCTAssertEqual(en.format(0.1234), "0.123", "3 significant digits below 1")
        XCTAssertEqual(en.format(0.000012345), "0.0000123")
        XCTAssertEqual(en.format(5), "5")
        XCTAssertEqual(en.format(-1234.5), "-1,234.5")
        XCTAssertEqual(en.format(1.1), "1.1")
        XCTAssertEqual(RamusNumberFormat(language: .ru).format(1234.5), "1 234,5")
        XCTAssertEqual(RamusNumberFormat(language: .uk).base.parse("1 234,5"), 1234.5)
        XCTAssertEqual(JavaDecimalFormat(pattern: "###,###.##", symbols: .javaDefault(.en)).format(0.5), ".5")
        XCTAssertEqual(JavaDecimalFormat(symbols: .javaDefault(.en)).format(0.125), "0.125")
        XCTAssertEqual(JavaDecimalFormat(symbols: .javaDefault(.en)).format(1.0005), "1", "exact value 1.000499... rounds down")
        XCTAssertEqual(JavaDecimalFormat(symbols: .javaDefault(.en)).format(2.0005), "2.001", "exact value 2.0005000...078 rounds up")
    }

    func testLong() {
        let (q, a) = makeQualifier("Q", types: ["Core.Long"])
        let e = makeElement(q, name: "one")
        applyText("-42", a[1], e)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[1]) as? Int, -42)
        XCTAssertEqual(display(a[1], e), "-42")
        let ctx = context(a[1], e)
        for bad in ["1.5", " 3", "x"] {
            if case .invalid = editor(a[1]).parse(bad, original: .empty, context: ctx) {} else { XCTFail("\(bad) must be invalid") }
        }
    }

    func testDateAndBoolean() {
        let (q, a) = makeQualifier("Q", types: ["Core.Date", "Core.Boolean"])
        let e = makeElement(q, name: "one")
        applyText("01.02.2024", a[1], e)
        XCTAssertEqual(display(a[1], e), "01.02.2024")
        XCTAssertNotNil(engine.attributeValue(element: e, attribute: a[1]) as? Date)
        applyText("Yes", a[2], e)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[2]) as? Bool, true)
        XCTAssertEqual(display(a[2], e), "Yes")
        XCTAssertEqual(editor(a[2]).choices(context: context(a[2], e)).map(\.title), ["", "Yes", "No"])
        applyText("", a[2], e)
        XCTAssertNil(engine.attributeValue(element: e, attribute: a[2]))
        XCTAssertEqual(editor(a[1]).cellEditorKind, .datePicker)
    }

    func testCurrencyPreferencesAndDisplay() throws {
        let (q, a) = makeQualifier("Q", types: ["Core.Currency"])
        let e = makeElement(q, name: "one")
        applyText("1234.5", a[1], e)
        XCTAssertEqual(display(a[1], e), "1,234.5", "no code: number format")
        let prefs = AttributePreferencesModel(engine: engine, attribute: a[1], showsQualifierSelection: false, language: .en)
        let ce = try XCTUnwrap(prefs.typeEditor as? CurrencyPreferencesEditor)
        XCTAssertNil(ce.selectedCode)
        ce.selectedCode = "USD"
        try prefs.apply()
        XCTAssertEqual(CurrencyAttributeEditor.currencyCode(engine: engine, attribute: a[1]), "USD")
        XCTAssertEqual(display(a[1], e), "$ 1,234.5")
        XCTAssertEqual(RamusCurrencyFormat.format(code: "JPY", language: .en).format(1234.5), "1,234 JPY")
        XCTAssertEqual(RamusCurrencyFormat.format(code: "UAH", language: .uk).format(1234.5), "1 234,5 \u{0433}\u{0440}\u{043D}.")
        undo()
        XCTAssertNil(CurrencyAttributeEditor.currencyCode(engine: engine, attribute: a[1]))
    }

    func testPriceSession() {
        let (q, a) = makeQualifier("Q", types: ["Core.Price"])
        let e = makeElement(q, name: "one")
        let s = AttributeEditorSessionModel(engine: engine, element: e, attribute: a[1], language: .en)
        defer { s.close() }
        XCTAssertEqual(s.value, .empty)
        s.addPriceRow()
        s.addPriceRow()
        XCTAssertTrue(s.setPriceValueText(0, "10"))
        XCTAssertTrue(s.setPriceValueText(1, "12.5"))
        s.setPriceRow(0, PriceRow(startDate: Date(timeIntervalSince1970: 0), value: 10))
        s.setPriceRow(1, PriceRow(startDate: Date(timeIntervalSince1970: 86_400), value: 12.5))
        XCTAssertFalse(s.setPriceValueText(1, "oops"))
        XCTAssertTrue(s.apply())
        let p = engine.attributeValue(element: e, attribute: a[1]) as? Price
        XCTAssertEqual(p?.data.count, 2)
        XCTAssertEqual(display(a[1], e), "$12.50")
        s.removePriceRows(IndexSet([0, 1]))
        XCTAssertTrue(s.apply())
        XCTAssertTrue(((engine.attributeValue(element: e, attribute: a[1]) as? Price)?.data ?? []).isEmpty)
        undo()
        XCTAssertEqual((engine.attributeValue(element: e, attribute: a[1]) as? Price)?.data.count, 2)
        XCTAssertEqual(s.priceRows.count, 2, "session follows undo while not dirty")
    }

    func testVariantPreferencesAndNewValue() throws {
        let prefs = AttributePreferencesModel(engine: engine, showsQualifierSelection: false, language: .en)
        prefs.name = "Status"
        prefs.selectedType = AttributeType(pluginName: "Core", typeName: "Variant")
        let ve = try XCTUnwrap(prefs.typeEditor as? VariantPreferencesEditor)
        ve.rename(at: ve.add(), to: "Open")
        ve.rename(at: ve.add(), to: "Closed")
        XCTAssertEqual(ve.moveUp([1]), [0])
        let attr = try prefs.apply()
        XCTAssertEqual(VariantAttributeEditor.variants(engine: engine, attribute: attr).map(\.value), ["Closed", "Open"])
        let (q, _) = makeQualifier("Q")
        engine.startUserTransaction()
        q.attributes.append(attr); engine.updateQualifier(q)
        engine.commitUserTransaction()
        let e = makeElement(q, name: "e")
        XCTAssertEqual(editor(attr).choices(context: context(attr, e)).map(\.title), ["", "Closed", "Open"])
        applyText("Pending", attr, e)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: attr) as? String, "Pending")
        XCTAssertEqual(VariantAttributeEditor.variants(engine: engine, attribute: attr).count, 3, "typed text adds a variant")
        // Reload preferences
        let again = AttributePreferencesModel(engine: engine, attribute: attr, showsQualifierSelection: false, language: .en)
        XCTAssertTrue(again.isTypeLocked)
        XCTAssertEqual(Set((again.typeEditor as? VariantPreferencesEditor)?.variants.map(\.value) ?? []), ["Closed", "Open", "Pending"])
    }

    func testOtherElement() throws {
        let (target, ta) = makeQualifier("Target")
        let t1 = makeElement(target, name: "Alpha")
        _ = makeElement(target, name: "Beta")
        let (q, _) = makeQualifier("Q")
        let prefs = AttributePreferencesModel(engine: engine, showsQualifierSelection: true, language: .en)
        prefs.name = "Ref"
        prefs.selectedType = AttributeType(pluginName: "Core", typeName: "OtherElement")
        prefs.setQualifier(q.id, selected: true)
        let oe = try XCTUnwrap(prefs.typeEditor as? OtherElementPreferencesEditor)
        oe.selectedQualifierId = target.id
        XCTAssertEqual(oe.attributes.map(\.id), [ta[0].id])
        XCTAssertTrue(oe.canApply)
        let attr = try prefs.apply()
        XCTAssertTrue(engine.qualifier(withId: q.id)!.attributes.contains { $0.id == attr.id })
        let e = makeElement(engine.qualifier(withId: q.id)!, name: "x")
        let ctx = context(attr, e)
        let choices = editor(attr).choices(context: ctx)
        XCTAssertEqual(choices.first?.title, "Empty value")
        XCTAssertEqual(Set(choices.dropFirst().map(\.title)), ["Alpha", "Beta"])
        XCTAssertEqual(Set(choices.dropFirst().map(\.code)), ["1", "2"])
        let bi = try XCTUnwrap(OtherElementAttributeEditor.indexOfChoice(byValue: "bet", in: choices))
        XCTAssertEqual(choices[bi].title, "Beta")
        applyText("Alpha", attr, e)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: attr) as? Int, t1.id)
        XCTAssertEqual(display(attr, e), "Alpha")
        let again = AttributePreferencesModel(engine: engine, attribute: attr, language: .en)
        let oe2 = try XCTUnwrap(again.typeEditor as? OtherElementPreferencesEditor)
        XCTAssertTrue(oe2.isQualifierLocked)
        XCTAssertEqual(oe2.selectedQualifierId, target.id)
        XCTAssertEqual(oe2.selectedAttributeId, ta[0].id)
        XCTAssertTrue(again.qualifierSelection.first { $0.qualifierId == q.id }!.isSelected)
    }

    func testElementList() throws {
        let (left, _) = makeQualifier("Left")
        let (right, _) = makeQualifier("Right")
        let l1 = makeElement(left, name: "L1")
        let r1 = makeElement(right, name: "R1")
        let r2 = makeElement(right, name: "R2")
        let prefs = AttributePreferencesModel(engine: engine, showsQualifierSelection: true, language: .en)
        prefs.setQualifier(left.id, selected: true)
        prefs.setQualifier(right.id, selected: true)
        prefs.name = "Links"
        prefs.selectedType = AttributeType(pluginName: "Core", typeName: "ElementList")
        let el = try XCTUnwrap(prefs.typeEditor as? ElementListPreferencesEditor)
        el.qualifier1Id = left.id
        el.qualifier2Id = left.id
        XCTAssertFalse(el.canApply, "same qualifier twice")
        el.qualifier2Id = right.id
        el.connectionTypes = "uses\nowns"
        let attr = try prefs.apply()
        XCTAssertEqual(ElementListAttributeEditor.connectionTypes(engine: engine, attribute: attr), ["uses", "owns"])
        let s = AttributeEditorSessionModel(engine: engine, element: l1, attribute: attr, language: .en)
        defer { s.close() }
        XCTAssertEqual(Set(s.choices.map(\.title)), ["R1", "R2"])
        s.toggleElement(r2.id)
        s.toggleElement(r1.id)
        XCTAssertTrue(s.apply())
        XCTAssertEqual(Set(ElementListPlugin.elements(engine, attribute: attr, element: l1)), [r1.id, r2.id])
        // From the other side the editor shows the left element.
        let s2 = AttributeEditorSessionModel(engine: engine, element: r1, attribute: attr, language: .en)
        defer { s2.close() }
        XCTAssertEqual(s2.value, .elements([l1.id]))
        XCTAssertEqual(display(attr, l1), "Projection")
    }

    func testFileAndHTML() throws {
        let (q, a) = makeQualifier("Q", types: ["Core.File", "Core.HTMLText"])
        let e = makeElement(q, name: "one")
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-ws-\(UUID().uuidString).txt")
        try Data("payload".utf8).write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let s = AttributeEditorSessionModel(engine: engine, element: e, attribute: a[1], language: .en)
        defer { s.close() }
        try s.loadFile(from: tmp)
        XCTAssertTrue(s.apply())
        let fp = try XCTUnwrap(engine.attributeValue(element: e, attribute: a[1]) as? FilePersistent)
        XCTAssertEqual(fp.name, tmp.lastPathComponent)
        XCTAssertEqual(fp.data, Data("payload".utf8))
        XCTAssertEqual(display(a[1], e), "Attached file")
        let copy = try XCTUnwrap(s.temporaryFileCopy())
        XCTAssertEqual(try Data(contentsOf: copy), Data("payload".utf8))
        try? FileManager.default.removeItem(at: copy)
        s.clearFile()
        XCTAssertTrue(s.apply())
        XCTAssertNil(engine.attributeValue(element: e, attribute: a[1]))

        let h = AttributeEditorSessionModel(engine: engine, element: e, attribute: a[2], language: .en)
        defer { h.close() }
        h.value = .html("<html><body><p>Hi</p></body></html>")
        XCTAssertTrue(h.apply())
        XCTAssertEqual((engine.attributeValue(element: e, attribute: a[2]) as? HTMLPage)?.description, "<html><body><p>Hi</p></body></html>")
        h.value = .html("<html><head></head><body>  </body></html>")
        XCTAssertTrue(h.apply())
        XCTAssertNil(engine.attributeValue(element: e, attribute: a[2]), "blank HTML stores nothing")
        undo()
        XCTAssertNotNil(engine.attributeValue(element: e, attribute: a[2]))
        XCTAssertEqual(h.actions.map(\.command), ["HTMLEditor.Options", "HTMLEditor.OpenInEditor"])
    }

    func testTableAttribute() throws {
        let (q, cols) = makeQualifier("Cols", types: ["Core.Double"])
        let prefs = AttributePreferencesModel(engine: engine, showsQualifierSelection: false, language: .en)
        prefs.name = "Lines"
        prefs.selectedType = AttributeType(pluginName: "Core", typeName: "Table")
        let te = try XCTUnwrap(prefs.typeEditor as? TablePreferencesEditor)
        XCTAssertFalse(te.canApply)
        te.setSelected(cols[0].id, true)
        te.setSelected(cols[1].id, true)
        te.setGroup("G", forColumn: 1)
        XCTAssertEqual(te.moveDown([0]), [1])
        XCTAssertEqual(te.columns.map(\.attributeId), [cols[1].id, cols[0].id])
        let table = try prefs.apply()
        let tq = try XCTUnwrap(StandardAttributesPlugin.tableQualifier(engine, forAttribute: table))
        XCTAssertEqual(tq.attributes.map(\.id), [cols[1].id, cols[0].id])

        engine.startUserTransaction()
        q.attributes.append(table); engine.updateQualifier(q)
        engine.commitUserTransaction()
        let owner = makeElement(engine.qualifier(withId: q.id)!, name: "owner")
        let s = AttributeEditorSessionModel(engine: engine, element: owner, attribute: table, language: .en)
        defer { s.close() }
        XCTAssertFalse(s.isAcceptable)
        let tm = try XCTUnwrap(s.tableModel)
        XCTAssertEqual(tm.columns.map(\.title), [cols[1].name, cols[0].name])
        XCTAssertEqual(tm.columnGroups.map(\.title), ["G"])
        tm.addRow(); tm.addRow()
        XCTAssertEqual(tm.rows.count, 2)
        XCTAssertTrue(tm.setText("2.5", row: 0, column: 0))
        XCTAssertFalse(tm.setText("bad", row: 0, column: 0))
        XCTAssertEqual(tm.rows[0].cells[0], "2.5")
        tm.moveRows([1], to: 0)
        XCTAssertEqual(tm.rows[1].cells[0], "2.5")
        tm.selectedRows = [1]; tm.selectedColumn = 0
        XCTAssertTrue(tm.actions.allSatisfy(\.isEnabled))
        let other = makeElement(engine.qualifier(withId: q.id)!, name: "other")
        tm.copySelectedRows(to: other)
        XCTAssertEqual(StandardAttributesPlugin.tableElements(engine, attribute: table, element: other).count, 1)
        tm.removeRows([0])
        XCTAssertEqual(tm.rows.count, 1)
        undo()
        XCTAssertEqual(tm.rows.count, 2, "table follows undo")
        XCTAssertEqual(display(table, owner), "Table")
    }

    func testRegistryFallbackAndCustomType() {
        let custom = AttributeType(pluginName: "IDEF0", typeName: "Custom")
        let reg = AttributeEditorRegistry()
        XCTAssertTrue(reg.editor(for: custom) is GenericAttributeEditorModel)
        final class Custom: AttributeEditorModel {
            override var typeKey: String { "IDEF0.Custom" }
            override func displayText(_ value: Any?, context: AttributeEditingContext) -> String { "custom" }
        }
        reg.register("IDEF0.Custom") { Custom() }
        XCTAssertTrue(reg.hasEditor(for: custom))
        XCTAssertTrue(reg.editor(for: custom) is Custom)
        XCTAssertTrue(reg.registeredTypeKeys.contains("Core.Table"))
    }
}
