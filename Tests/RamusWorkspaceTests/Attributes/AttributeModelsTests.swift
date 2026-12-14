// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Tests of the Attributes view, attribute preferences dialog, element
// inspector, attribute editor view, formula dialogs and icons.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

final class AttributeModelsTests: AttributeEditorTestCase {

    func testAttributeListCreateRenameSortDeleteUndo() throws {
        let list = AttributeListModel(engine: engine, language: .en)
        defer { list.close() }
        XCTAssertTrue(list.rows.isEmpty)
        let create = list.makeCreateAttributeModel()
        XCTAssertEqual(create.title, WorkspaceStrings.string("CreateAttributeDialog.Title", language: .en))
        create.name = "Zeta"
        create.selectedType = AttributeType(pluginName: "Core", typeName: "Long")
        try create.apply()
        let c2 = list.makeCreateAttributeModel()
        c2.name = "Alpha"
        try c2.apply()
        XCTAssertEqual(list.rows.map(\.name), ["Zeta", "Alpha"])
        XCTAssertEqual(list.rows.first?.typeName, "Integer")
        list.sortByName()
        XCTAssertEqual(list.rows.map(\.name), ["Alpha", "Zeta"])
        undo()
        XCTAssertEqual(list.rows.map(\.name), ["Zeta", "Alpha"], "sort is one undo step")
        let zeta = list.rows[0]
        list.rename(elementId: zeta.elementId, to: "Omega")
        XCTAssertEqual(engine.attribute(withId: zeta.attributeId!)?.name, "Omega")
        XCTAssertEqual(list.rows[0].name, "Omega")
        list.selection = [zeta.elementId]
        XCTAssertTrue(list.canDelete)
        XCTAssertTrue(list.canEditPreferences)
        let pm = try XCTUnwrap(list.makePreferencesModel())
        XCTAssertEqual(pm.name, "Omega")
        XCTAssertTrue(pm.isTypeLocked)
        list.deleteSelected()
        XCTAssertEqual(list.rows.map(\.name), ["Alpha"])
        undo()
        XCTAssertEqual(list.rows.map(\.name), ["Omega", "Alpha"])
        undo()
        XCTAssertEqual(list.rows.map(\.name), ["Zeta", "Alpha"])
    }

    func testPreferencesQualifierMembershipAndTypeOptions() throws {
        let (q1, _) = makeQualifier("One")
        let (q2, _) = makeQualifier("Two")
        let m = AttributePreferencesModel(engine: engine, language: .en)
        XCTAssertEqual(m.title, WorkspaceStrings.string("CreateAttributeDialog.Title", language: .en))
        let titles = m.typeOptions.map(\.title)
        XCTAssertEqual(titles, titles.sorted { $0.compare($1, locale: Locale(identifier: "en_US")) == .orderedAscending })
        XCTAssertTrue(titles.contains("String"))
        XCTAssertFalse(m.typeOptions.contains { $0.type.typeName == "Hierarchical" }, "system types are not offered")
        m.name = "Shared"
        m.selectedType = AttributeType(pluginName: "Core", typeName: "Text")
        m.setQualifier(q1.id, selected: true)
        m.setQualifier(q2.id, selected: true)
        let a = try m.apply()
        XCTAssertTrue(engine.qualifier(withId: q1.id)!.attributes.contains { $0.id == a.id })
        let edit = AttributePreferencesModel(engine: engine, attribute: a, language: .en)
        XCTAssertEqual(edit.qualifierSelection.filter(\.isSelected).count, 2)
        edit.setQualifier(q2.id, selected: false)
        edit.name = "Shared2"
        try edit.apply()
        XCTAssertFalse(engine.qualifier(withId: q2.id)!.attributes.contains { $0.id == a.id })
        XCTAssertEqual(engine.attribute(withId: a.id)?.name, "Shared2")
        undo()
        XCTAssertTrue(engine.qualifier(withId: q2.id)!.attributes.contains { $0.id == a.id })
        XCTAssertEqual(engine.attribute(withId: a.id)?.name, "Shared")
        // Missing preferences are reported.
        let bad = AttributePreferencesModel(engine: engine, language: .en)
        bad.selectedType = AttributeType(pluginName: "Core", typeName: "OtherElement")
        (bad.typeEditor as? OtherElementPreferencesEditor)?.selectedAttributeId = nil
        XCTAssertThrowsError(try bad.apply())
    }

    func testElementInspectorApplyCancelUndo() throws {
        let (q, a) = makeQualifier("Q", types: ["Core.Double", "Core.Boolean", "Core.Table"])
        let e = makeElement(q, name: "first")
        let other = makeElement(q, name: "second")
        let inspector = ElementInspectorModel(engine: engine, language: .en)
        defer { inspector.close() }
        inspector.select(element: e)
        XCTAssertEqual(inspector.columnTitles, [WorkspaceStrings.string("OtherElement.Attribute", language: .en), WorkspaceStrings.string("Attribute.Value", language: .en)])
        XCTAssertEqual(inspector.fields.map(\.attribute.id), a.map(\.id))
        XCTAssertEqual(inspector.fields[0].displayText, "first")
        XCTAssertEqual(inspector.fields[3].cellEditorKind, .dialog)
        let num = inspector.fields[1]
        XCTAssertFalse(num.setText("x"))
        XCTAssertTrue(num.setText("3.25"))
        XCTAssertTrue(inspector.fields[2].setText("No"))
        XCTAssertTrue(inspector.isDirty)
        XCTAssertEqual(inspector.apply(), .applied)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[1]) as? Double, 3.25)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[2]) as? Bool, false)
        XCTAssertEqual(num.displayText, "3.25")
        XCTAssertFalse(inspector.isDirty)
        undo()
        XCTAssertEqual(inspector.fields[1].value, .empty, "both fields reverted by one undo")
        XCTAssertEqual(inspector.fields[2].value, .empty)
        redo()
        XCTAssertEqual(inspector.fields[1].value, .number(3.25))
        // Name clash needs confirmation.
        inspector.fields[0].setText("second")
        if case .needsConfirmation = inspector.apply() {} else { XCTFail("expected Warning.ElementsExists") }
        XCTAssertEqual(inspector.apply(confirmed: true), .applied)
        inspector.fields[1].setText("9")
        inspector.cancel()
        XCTAssertEqual(inspector.fields[1].value, .number(3.25))
        // Another element of the same qualifier.
        inspector.select(element: other)
        XCTAssertEqual(inspector.fields[0].displayText, "second")
        XCTAssertEqual(inspector.fields[1].value, .empty)
        // Value changed elsewhere is picked up.
        engine.startUserTransaction()
        engine.setAttributeValue(element: other, attribute: a[1], value: 7.0)
        engine.commitUserTransaction()
        XCTAssertEqual(inspector.fields[1].value, .number(7))
        // Deleting the element clears the panel.
        engine.startUserTransaction()
        engine.deleteElement(id: other.id)
        engine.commitUserTransaction()
        XCTAssertNil(inspector.element)
        XCTAssertTrue(inspector.fields.isEmpty)
    }

    func testAttributeEditorViewAutoApplies() {
        let (q, a) = makeQualifier("Q", types: ["Core.Text"])
        let e = makeElement(q, name: "x")
        let view = AttributeEditorViewModel(engine: engine, language: .en)
        defer { view.close() }
        XCTAssertNil(view.session)
        XCTAssertEqual(view.emptyText, "Select attribute to start editing")
        view.activate(element: e, attribute: a[1])
        view.session?.setText("draft")
        XCTAssertEqual(view.session?.isDirty, true)
        view.activate(element: e, attribute: a[0])
        XCTAssertEqual(engine.attributeValue(element: e, attribute: a[1]) as? String, "draft", "switching applies pending edits")
        view.session?.setText("renamed")
        view.cancel()
        XCTAssertEqual(view.session?.value, .text("x"))
        XCTAssertEqual(view.session?.title, "Attribute editor - x | Q name")
    }

    func testFormulaDialogValidationAndStorage() {
        let (q, a) = makeQualifier("Q", types: ["Core.Double", "Core.Double"])
        let e = makeElement(q, name: "x")
        let service = StubFormulaService(engine: engine)
        WorkspaceFormulaServices.install(service, for: engine)
        let f = FormulaDialogModel(engine: engine, element: e, attribute: a[1], language: .en)
        XCTAssertEqual(f.text, "")
        f.text = "[nope]*2"
        XCTAssertEqual(f.apply(), .rejected(["Unknown value \"nope\""]))
        f.text = "foo([\(a[2].name)])"
        XCTAssertEqual(f.apply(), .rejected(["Unknown function \"foo\""]))
        f.text = "sum([\(a[2].name)])*2"
        XCTAssertEqual(f.apply(), .applied)
        XCTAssertEqual(engine.calculateInfo(elementId: e.id, attributeId: a[1].id)?.formula, "sum([E\(e.id)A\(a[2].id)])*2")
        // A formula on the source referencing the target is recursive.
        let g = FormulaDialogModel(engine: engine, element: e, attribute: a[2], language: .en)
        g.text = "[\(a[1].name)]+1"
        XCTAssertEqual(g.apply(), .rejected(["Recursive link is found"]))
        // Reopen: decompiled text; empty removes.
        let again = FormulaDialogModel(engine: engine, element: e, attribute: a[1], language: .en)
        XCTAssertEqual(again.text, "sum([\(a[2].name)])*2")
        again.text = ""
        XCTAssertEqual(again.apply(), .applied)
        XCTAssertNil(engine.calculateInfo(elementId: e.id, attributeId: a[1].id)?.formula)
        undo()
        XCTAssertNotNil(engine.calculateInfo(elementId: e.id, attributeId: a[1].id)?.formula)
    }

    func testFormulaReferenceInsertion() {
        let (q, a) = makeQualifier("Q", types: ["Core.Double", "Core.Double"])
        let e = makeElement(q, name: "x")
        let (q2, a2) = makeQualifier("Other")
        let o = makeElement(q2, name: "y.z")
        let f = FormulaDialogModel(engine: engine, element: e, attribute: a[1], language: .en, service: StubFormulaService(engine: engine))
        XCTAssertNil(f.userReference(element: e, attribute: a[1]))
        XCTAssertEqual(f.userReference(element: o, attribute: a2[0]), "Other.y\\.z.Other name")
        let caret = f.insertReference(element: e, attribute: a[2], caret: 0)
        XCTAssertEqual(f.text, "[Q Double 1]")
        XCTAssertEqual(caret, f.text.count)
        f.text += "+"
        _ = f.insertReference(element: e, attribute: a[0], caret: f.text.count)
        XCTAssertEqual(f.text, "[Q Double 1]+[Q name]")
    }

    func testQualifierFormulasValidation() throws {
        let (q, a) = makeQualifier("Q", types: ["Core.Double", "Core.Double"])
        let service = StubFormulaService(engine: engine)
        let m = QualifierFormulasModel(engine: engine, qualifier: q, language: .en, service: service)
        XCTAssertEqual(m.rows.map(\.name), a.map { "[\($0.name)]" })
        m.setFunction("[\(a[2].name)]*2", row: 1)
        m.setAutochange(true, row: 1)
        m.setFunction("[\(a[1].name)]+1", row: 2)
        m.setAutochange(true, row: 2)
        XCTAssertEqual(m.errors(), ["Recursive link is found"])
        m.setFunction("[missing]", row: 2)
        XCTAssertEqual(m.errors(), ["Unknown value \"missing\""])
        m.setFunction("", row: 2)
        XCTAssertEqual(m.errors(), [])
        try m.save()
        XCTAssertEqual(service.storedQualifierFormulas[q.id]?.map(\.function), ["[\(a[2].name)]*2"])
        XCTAssertEqual(m.elementName, "ITEM")
    }

    func testIconLibraryAndAssignment() throws {
        // A stored ZIP with one PNG and one ignored text entry.
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        let zip = makeStoredZip([("icons/a.png", png), ("readme.txt", Data("x".utf8))])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-icons-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try zip.write(to: dir.appendingPathComponent("default.zip"))
        let lib = IconLibraryModel(directories: [dir], language: .en)
        XCTAssertEqual(lib.icons.map(\.name), ["icons/a.png"])
        XCTAssertEqual(lib.icons.first?.data, png)
        XCTAssertEqual(lib.emptyIconTitle, WorkspaceStrings.string("EmptyIcon"))
        XCTAssertEqual(lib.selection(row: 0), .some(nil))
        try lib.importImage(png, name: "b.png")
        XCTAssertEqual(lib.icons.count, 2)

        let a = try XCTUnwrap(lib.icons.first { $0.name == "icons/a.png" })
        let b = try XCTUnwrap(lib.icons.first { $0.name == "b.png" })
        let (q, _) = makeQualifier("Q")
        let e = makeElement(q, name: "x")
        IconAssignment.setIcon(engine: engine, icon: a, elements: [e])
        XCTAssertEqual(IconAssignment.icon(engine: engine, element: e, hasChildren: false, expanded: false)?.name, "icons/a.png")
        undo()
        XCTAssertNil(IconAssignment.icon(engine: engine, element: e, hasChildren: false, expanded: false))
        engine.startUserTransaction()
        IconAssignment.setDefaultIcon(engine: engine, icon: b, qualifier: q, kind: .leaf)
        engine.commitUserTransaction()
        XCTAssertEqual(IconAssignment.defaultIcons(engine: engine, kind: .leaf)[q.id]?.name, "b.png")
        XCTAssertEqual(IconAssignment.icon(engine: engine, element: e, hasChildren: false, expanded: false)?.name, "b.png")
        engine.startUserTransaction()
        IconAssignment.setDefaultIcon(engine: engine, icon: nil, qualifier: q, kind: .leaf)
        engine.commitUserTransaction()
        XCTAssertNil(IconAssignment.defaultIcons(engine: engine, kind: .leaf)[q.id])
    }

    func testCellDisplayBridge() {
        let (q, a) = makeQualifier("Q", types: ["Core.Double", "Core.Boolean", "Core.Table"])
        let e = makeElement(q, name: "x")
        engine.startUserTransaction()
        engine.setAttributeValue(element: e, attribute: a[1], value: 1234.5678)
        engine.setAttributeValue(element: e, attribute: a[2], value: true)
        engine.commitUserTransaction()
        AttributeFormatters.registerWithCellDisplay()
        defer { for k in AttributeEditorRegistry.shared.registeredTypeKeys { AttributeDisplayRegistry.unregister(typeName: k) } }
        func cell(_ attr: Attribute) -> CellDisplay {
            AttributeDisplayRegistry.display(engine.attributeValue(element: e, attribute: attr),
                                             context: CellContext(engine: engine, attribute: attr, element: e, language: .english))
        }
        XCTAssertEqual(cell(a[1]), CellDisplay(text: "1,234.568", alignment: .trailing))
        XCTAssertEqual(cell(a[2]).text, "Yes")
        XCTAssertEqual(cell(a[3]), CellDisplay(text: "Table", isPlaceholder: true))
        XCTAssertEqual(AttributeFormatters.displayText(engine: engine, attribute: a[1], value: 0.5, language: .ru), "0,5")
    }

    /// Builds a ZIP with stored (uncompressed) entries.
    private func makeStoredZip(_ entries: [(String, Data)]) -> Data {
        var out = Data(), central = Data()
        func le16(_ v: Int) -> Data { Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)]) }
        func le32(_ v: Int) -> Data { le16(v & 0xFFFF) + le16((v >> 16) & 0xFFFF) }
        for (name, data) in entries {
            let offset = out.count
            let n = Data(name.utf8)
            out += le32(0x04034b50) + le16(10) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0)
            out += le32(data.count) + le32(data.count) + le16(n.count) + le16(0) + n + data
            central += le32(0x02014b50) + le16(20) + le16(10) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0)
            central += le32(data.count) + le32(data.count) + le16(n.count) + le16(0) + le16(0) + le16(0) + le16(0) + le32(0) + le32(offset) + n
        }
        let cdOffset = out.count
        out += central
        out += le32(0x06054b50) + le16(0) + le16(0) + le16(entries.count) + le16(entries.count) + le32(central.count) + le32(cdOffset) + le16(0)
        return out
    }
}
