// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Tests of ElementTableModel (Java RowTreeTableModel / AbstractTableView).

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusWorkspace

final class ElementTableModelTests: QualifierTestCase {
    func makeModel(_ q: Qualifier, options: ElementTableModel.Options = .init()) -> ElementTableModel {
        ElementTableModel(engine: engine, accessRules: rules, qualifier: q, options: options)
    }

    func testAddRenameCodesAndUndo() {
        let q = makeQualifier("Q")
        let m = makeModel(q)
        defer { m.close() }
        XCTAssertTrue(m.rows.isEmpty)
        XCTAssertEqual(m.columns.map(\.title), ["Q name"])
        let ids = addElements(m, ["A", "B", "C"])
        XCTAssertEqual(m.rows.map(\.code), ["1", "2", "3"])
        XCTAssertEqual(m.rows.map(\.title), ["A", "B", "C"])
        let child = addElements(m, ["A1", "A2"], parent: ids[0])
        XCTAssertEqual(m.rows.map { "\($0.code) \($0.title)" }, ["1 A", "1.1 A1", "1.2 A2", "2 B", "3 C"])
        XCTAssertTrue(m.rows[0].isExpanded)
        XCTAssertEqual(m.rows[1].depth, 1)
        XCTAssertEqual(modelOutline(m), freshOutline(q))
        // undo rename of A2, then its creation
        undo()
        XCTAssertEqual(m.rows.map(\.title), ["A", "A1", "", "B", "C"])
        undo()
        XCTAssertEqual(m.rows.map(\.title), ["A", "A1", "B", "C"])
        redo()
        redo()
        XCTAssertEqual(m.rows.map(\.title), ["A", "A1", "A2", "B", "C"])
        XCTAssertEqual(child.count, 2)
        m.collapseAll()
        XCTAssertEqual(m.rows.map(\.title), ["A", "B", "C"])
        m.expandAll()
        XCTAssertEqual(m.rows.count, 5)
    }

    func testDuplicateNameNeedsConfirmation() {
        let q = makeQualifier("Q")
        let m = makeModel(q)
        defer { m.close() }
        let ids = addElements(m, ["A", "B"])
        XCTAssertEqual(m.rename(elementId: ids[1], to: "A"), .duplicateName(elementIds: [ids[0]]))
        XCTAssertEqual(m.rows[1].title, "B")
        XCTAssertEqual(m.rename(elementId: ids[1], to: "A", allowDuplicateName: true), .applied)
        XCTAssertEqual(m.rows[1].title, "A")
    }

    func testMovesAndUndoRestore() {
        let q = makeQualifier("Q")
        let m = makeModel(q)
        defer { m.close() }
        let ids = addElements(m, ["A", "B", "C", "D"])
        let start = modelOutline(m)
        func check(_ d: MoveDirection, select: [Int], expect: [String], line: UInt = #line) {
            let before = modelOutline(m)
            m.select(elementIds: select)
            XCTAssertTrue(m.moveSelection(d), "\(d)", line: line)
            XCTAssertEqual(modelOutline(m), expect, line: line)
            XCTAssertEqual(freshOutline(q), expect, "persisted", line: line)
            undo()
            XCTAssertEqual(modelOutline(m), before, "undo", line: line)
            XCTAssertEqual(freshOutline(q), before, "undo persisted", line: line)
            redo()
            XCTAssertEqual(modelOutline(m), expect, "redo", line: line)
            undo()
        }
        check(.up, select: [ids[2]], expect: ["1 A", "2 C", "3 B", "4 D"])
        check(.up, select: [ids[2], ids[3]], expect: ["1 A", "2 C", "3 D", "4 B"])
        check(.down, select: [ids[0]], expect: ["1 B", "2 A", "3 C", "4 D"])
        check(.right, select: [ids[1], ids[2]], expect: ["1 A", "1.1 B", "1.2 C", "2 D"])
        XCTAssertEqual(modelOutline(m), start)
        m.select(elementIds: [ids[0]])
        XCTAssertFalse(m.canMoveSelection(.up))
        XCTAssertFalse(m.canMoveSelection(.left))
        XCTAssertFalse(m.canMoveSelection(.right))
        // left after right
        m.select(elementIds: [ids[1], ids[2]])
        XCTAssertTrue(m.moveSelection(.right))
        check(.left, select: [ids[1]], expect: ["1 A", "1.1 C", "2 B", "3 D"])
    }

    func testDropRules() {
        let q = makeQualifier("Q")
        let m = makeModel(q)
        defer { m.close() }
        let ids = addElements(m, ["A", "B", "C"])
        let a1 = addElements(m, ["A1"], parent: ids[0])[0]
        XCTAssertFalse(m.canDrop(ids: [ids[0]], target: .on(elementId: a1)), "into own branch")
        XCTAssertFalse(m.canDrop(ids: [ids[0]], target: .on(elementId: ids[0])))
        XCTAssertTrue(m.drop(ids: [ids[2]], target: .on(elementId: ids[0])))
        XCTAssertEqual(modelOutline(m), ["1 A", "1.1 A1", "1.2 C", "2 B"])
        XCTAssertEqual(freshOutline(q), modelOutline(m))
        XCTAssertTrue(m.drop(ids: [ids[1]], target: .before(elementId: a1)))
        XCTAssertEqual(modelOutline(m), ["1 A", "1.1 B", "1.2 A1", "1.3 C"])
        undo(); undo()
        XCTAssertEqual(modelOutline(m), ["1 A", "1.1 A1", "2 B", "3 C"])
        XCTAssertEqual(freshOutline(q), modelOutline(m))
    }

    func testDeleteConfirmationAndUndo() {
        let q = makeQualifier("Q")
        let m = makeModel(q)
        defer { m.close() }
        let ids = addElements(m, ["A", "B", "C"])
        addElements(m, ["A1"], parent: ids[0])
        let c1 = m.delete(ids: [ids[0]])
        XCTAssertEqual(c1.problem, .hasChildren)
        XCTAssertFalse(m.confirmDelete(c1))
        m.select(elementIds: [ids[0]])
        XCTAssertFalse(m.isEnabled(.deleteElement))
        m.select(elementIds: [ids[1]])
        XCTAssertTrue(m.isEnabled(.deleteElement))
        let c = m.delete()
        XCTAssertTrue(c.isAllowed)
        XCTAssertNil(c.detailsHTML)
        XCTAssertEqual(c.question, QualifierStrings.string("DeleteActiveElementsDialog.Warning", language: .current))
        XCTAssertTrue(m.confirmDelete(c))
        XCTAssertEqual(modelOutline(m), ["1 A", "1.1 A1", "2 C"])
        XCTAssertEqual(freshOutline(q), modelOutline(m))
        undo()
        XCTAssertEqual(modelOutline(m), ["1 A", "1.1 A1", "2 B", "3 C"])
        XCTAssertEqual(freshOutline(q), modelOutline(m))
        redo()
        XCTAssertEqual(modelOutline(m), ["1 A", "1.1 A1", "2 C"])
    }

    func testCellsFormattingAndCheckMarks() {
        let q = makeQualifier("Q", extra: [AttributeType(pluginName: "Core", typeName: "Double", isComparable: true),
                                           AttributeType(pluginName: "Core", typeName: "Boolean", isComparable: true)])
        let m = makeModel(q, options: .init(settingsViewClassName: nil, selectType: .check))
        defer { m.close() }
        let ids = addElements(m, ["A", "B"])
        XCTAssertEqual(m.columns.map(\.editorKind), [.inline, .inline, .checkbox])
        XCTAssertEqual(m.setValue(1234.5, elementId: ids[0], attributeId: q.attributes[1].id), .applied)
        XCTAssertEqual(m.setValue(true, elementId: ids[0], attributeId: q.attributes[2].id), .applied)
        XCTAssertEqual(m.rows[0].cells[1].alignment, .trailing)
        XCTAssertFalse(m.rows[0].cells[1].text.isEmpty)
        XCTAssertEqual(m.rows[0].cells[2].checkState, true)
        XCTAssertEqual(m.rows[1].cells[2].checkState, false)
        XCTAssertEqual(m.rows[0].checkState, false)
        m.checkAll()
        XCTAssertEqual(m.checkedElementIdsInOrder, ids)
        m.uncheckAll()
        m.toggleCheck(m.rows[1].id)
        XCTAssertEqual(m.checkedElementIdsInOrder, [ids[1]])
        // custom formatter registry
        AttributeDisplayRegistry.register(typeName: "Double", formatter: ClosureCellFormatter { v, _ in
            CellDisplay(text: "X\(v.map { "\($0)" } ?? "")")
        })
        defer { AttributeDisplayRegistry.unregister(typeName: "Double") }
        m.refresh()
        XCTAssertEqual(m.rows[0].cells[1].text, "X1234.5")
    }

    func testFindAndClipboardAndSort() {
        let q = makeQualifier("Q")
        let m = makeModel(q)
        defer { m.close() }
        let ids = addElements(m, ["Beta house", "Alpha", "gamma ray"])
        addElements(m, ["deep child"], parent: ids[2])
        m.collapseAll()
        XCTAssertTrue(m.find("child"))
        XCTAssertEqual(m.selectedElementIds.count, 1)
        XCTAssertTrue(m.rows.contains { $0.title == "deep child" }, "revealed")
        m.findConsiderWordsOrder = false
        XCTAssertTrue(m.find("ho be"))
        XCTAssertEqual(m.rows.first { m.selection.contains($0.id) }?.title, "Beta house")
        XCTAssertFalse(m.find("zzz"))
        XCTAssertTrue(m.findFailed)
        m.select(elementIds: [ids[0], ids[1]])
        XCTAssertEqual(m.copySelection(), "Beta house\nAlpha\n")
        m.sortByName()
        XCTAssertEqual(freshOutline(q), ["1 Alpha", "2 Beta house", "3 gamma ray", "3.1 deep child"])
        XCTAssertEqual(modelOutline(m), freshOutline(q))
        undo()
        XCTAssertEqual(modelOutline(m), ["1 Beta house", "2 Alpha", "3 gamma ray", "3.1 deep child"])
    }

    func testCutPasteCopyAndMoveToOtherQualifier() {
        let q = makeQualifier("Q")
        let q2 = makeQualifier("Q2")
        let m = makeModel(q)
        let m2 = makeModel(q2)
        defer { m.close(); m2.close() }
        let ids = addElements(m, ["A", "B", "C"])
        addElements(m, ["B1"], parent: ids[1])
        m.select(elementIds: [ids[2]])
        m.cutSelection()
        XCTAssertEqual(m.paste(into: ids[0]), [ids[2]])
        XCTAssertEqual(modelOutline(m), ["1 A", "1.1 C", "2 B", "2.1 B1"])
        undo()
        XCTAssertEqual(modelOutline(m), ["1 A", "2 B", "2.1 B1", "3 C"])
        m.select(elementIds: [ids[1]])
        m.copySelection()
        let pasted = m2.paste()
        XCTAssertEqual(pasted.count, 1)
        XCTAssertEqual(freshOutline(q2), ["1 ", "1.1 "], "names are not shared between different attributes")
        undo()
        XCTAssertEqual(freshOutline(q2), [])
        // move C to Q2
        m.moveElements(ids: [ids[2]], to: q2)
        XCTAssertEqual(modelOutline(m), ["1 A", "2 B", "2.1 B1"])
        XCTAssertEqual(freshOutline(q2), ["1 C"].map { _ in "1 " })
        XCTAssertEqual(m2.rows.count, 1)
        undo()
        XCTAssertEqual(modelOutline(m), ["1 A", "2 B", "2.1 B1", "3 C"])
        XCTAssertEqual(m2.rows.count, 0)
    }

    func testJoinAndSelectUnconnected() {
        let q = makeQualifier("Q")
        let m = makeModel(q)
        defer { m.close() }
        let ids = addElements(m, ["A", "B", "C"])
        m.selectUnconnected()
        XCTAssertEqual(m.selectedElementIds, ids)
        m.join(ids: [ids[0], ids[1]], into: ids[0])
        XCTAssertEqual(m.rows.map(\.title), ["A", "C"])
        undo()
        XCTAssertEqual(m.rows.map(\.title), ["A", "B", "C"])
    }

    func testSettingsRoundTripAndGrouping() {
        let q = makeQualifier("Q", extra: [AttributeType(pluginName: "Core", typeName: "Text", isComparable: true)])
        let m = makeModel(q)
        let ids = addElements(m, ["A", "B", "C"])
        addElements(m, ["A1"], parent: ids[0])
        m.setValue("x", elementId: ids[0], attributeId: q.attributes[1].id)
        m.setValue("x", elementId: ids[2], attributeId: q.attributes[1].id)
        var s = m.settings
        s.hierarchies = [TableHierarchy(attributeIds: [q.attributes[1].id])]
        s.activeHierarchy = 0
        s.hiddenAttributeIds = [q.attributes[1].id]
        m.apply(settings: s)
        XCTAssertEqual(m.columns.count, 1)
        XCTAssertEqual(m.rows.map(\.isGroup), [true, true])
        XCTAssertEqual(m.rows.map(\.title), ["x", QualifierStrings.string("EmptyGroupNodeValue", language: .current)])
        m.expandAll()
        XCTAssertEqual(m.rows.map(\.title), ["x", "A", "C", QualifierStrings.string("EmptyGroupNodeValue", language: .current), "A1", "B"])
        m.collapseAll()
        m.setExpanded(m.rows[0].id, true)
        m.saveSettings()
        m.close()
        let path = TableViewSettings.path(viewClassName: TableViewSettings.tabViewClassName, qualifierId: q.id)
        let p = engine.properties(path: path)
        XCTAssertEqual(p["hideAttributes"], "[\(q.attributes[1].id)]")
        XCTAssertEqual(p["activeHierarchy"], "0")
        XCTAssertEqual(p["expandedRows"], "[0]")
        let m2 = makeModel(q)
        defer { m2.close() }
        XCTAssertEqual(m2.rows.map(\.title), ["x", "A", "C", QualifierStrings.string("EmptyGroupNodeValue", language: .current)])
    }
}
