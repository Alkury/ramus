// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Tests of Add level / Remove level (Java MovingArea.addLevel/removeLevel) and of arrows drawn
// between two open diagrams (Java CURRENT_MOVING_AREA).

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

final class LevelAndCrossDiagramTests: XCTestCase {
    var doc: RamusDocument!
    var model: Qualifier!
    var dp: ModelDataPlugin!
    var root: NFunction!
    var a0: NFunction!
    var a1: NFunction!
    var a2: NFunction!
    var b1: NFunction!
    var c1: NFunction!
    var editors: [DiagramEditor] = []

    override func setUp() {
        super.setUp()
        LevelEditingStrings.language = "en"
        let (d, q, p) = VisualTestSupport.newModel()
        doc = d
        model = q
        dp = p
        let engine = d.engine
        engine.startUserTransaction()
        root = p.baseFunction!
        a0 = p.createFunction(parent: root, type: FunctionType.process)
        a0.setName("Run business")
        a0.bounds = FRectangle(300, 150, 180, 120)
        a1 = p.createFunction(parent: a0, type: FunctionType.process)
        a1.setName("Plan")
        a1.bounds = FRectangle(99, 99, 120, 81)
        a2 = p.createFunction(parent: a0, type: FunctionType.process)
        a2.setName("Act")
        a2.bounds = FRectangle(351, 249, 120, 81)
        b1 = p.createFunction(parent: a1, type: FunctionType.process)
        b1.setName("Plan step")
        b1.bounds = FRectangle(100, 100, 120, 80)
        c1 = p.createFunction(parent: a2, type: FunctionType.process)
        c1.setName("Act step")
        c1.bounds = FRectangle(300, 200, 120, 80)
        engine.commitUserTransaction()
    }

    override func tearDown() {
        for e in editors { e.close() }
        editors = []
        LevelEditingStrings.language = nil
        doc?.close()
        doc = nil
        super.tearDown()
    }

    private func open(_ f: NFunction) -> DiagramEditor {
        let e = DiagramEditor(function: f)
        editors.append(e)
        return e
    }

    private var snapshot: String { VisualTestSupport.snapshot(doc.engine, model: model) }

    private func click(_ e: DiagramEditor, _ x: Double, _ y: Double) {
        let p = FloatPoint(x, y)
        e.pointerDown(p)
        e.pointerUp(p)
    }

    private func assertUndoRedo(_ e: DiagramEditor, _ before: String, file: StaticString = #filePath, line: UInt = #line) {
        let after = snapshot
        XCTAssertNotEqual(before, after, "operation changed nothing", file: file, line: line)
        e.undo()
        XCTAssertEqual(snapshot, before, "undo", file: file, line: line)
        e.redo()
        XCTAssertEqual(snapshot, after, "redo", file: file, line: line)
    }

    private func assertSaveReopen(file: StaticString = #filePath, line: UInt = #line) throws {
        let s1 = snapshot
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("visual-level-\(UUID()).rsf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try doc.save(to: tmp)
        let doc2 = try IDEF0TestSupport.open(tmp)
        defer { doc2.close() }
        let q2 = try XCTUnwrap(IDEF0Models.models(doc2.engine).first)
        XCTAssertEqual(VisualTestSupport.snapshot(doc2.engine, model: q2), s1, "save/reopen", file: file, line: line)
    }

    /// Context diagram with an input (left), a control (top) and an output (right) on A0.
    private func drawContextArrows(_ e: DiagramEditor) -> (input: NSector, control: NSector, output: NSector) {
        e.tool = .arrow
        click(e, 10, 200)     // left frame strip
        click(e, 304, 200)    // A0 left side
        click(e, 390, 5)      // top frame strip
        click(e, 390, 154)    // A0 top side
        click(e, 476, 210)    // A0 right side
        click(e, 795, 210)    // right frame strip
        e.tool = .cursor
        let ss = root.sectors
        let input = ss.first { $0.end.function == a0 && $0.end.functionType == IDEF0Side.left }!
        let control = ss.first { $0.end.function == a0 && $0.end.functionType == IDEF0Side.top }!
        let output = ss.first { $0.start.function == a0 }!
        return (input, control, output)
    }

    // MARK: Add level / Remove level

    func testAddLevelThenRemoveLevel() throws {
        let e = open(root)
        var arrows = drawContextArrows(e)
        XCTAssertEqual(root.sectors.count, 3)
        // the stubs of the three arrows on A0's diagram (Java createPartIn)
        a0.clearSectorsBuffer()
        XCTAssertEqual(a0.sectors.count, 3)
        let stubIds = Set(a0.sectors.map { $0.elementId })
        let oldBounds = a0.bounds
        let before = snapshot

        try e.addLevel(functionId: a0.elementId)

        // structure: A0 -> n -> (A1, A2)
        XCTAssertEqual(a0.childFunctions.count, 1)
        let n = try XCTUnwrap(a0.childFunctions.first)
        XCTAssertEqual(n.name, "Run business")
        XCTAssertEqual(a0.name, "Run business (context)")
        XCTAssertEqual(n.childFunctions.map { $0.elementId }, [a1.elementId, a2.elementId])
        XCTAssertEqual(n.bounds, oldBounds)
        XCTAssertEqual(n.type, a0.type)
        XCTAssertEqual(n.font, a0.font)
        // the old stubs moved to n's diagram
        n.clearSectorsBuffer()
        XCTAssertEqual(Set(n.sectors.map { $0.elementId }), stubIds)
        // A0's diagram: one frame arrow per parent arrow, linked on both sides
        a0.clearSectorsBuffer()
        let ctx = a0.sectors
        XCTAssertEqual(ctx.count, 3)
        for (parent, side) in [(arrows.input, IDEF0Side.left), (arrows.control, IDEF0Side.top)] {
            let s = try XCTUnwrap(ctx.first { $0.end.function == n && $0.end.functionType == side })
            XCTAssertEqual(s.start.borderType, side)
            XCTAssertEqual(s.start.crosspoint?.globalId, parent.end.crosspoint?.globalId)
            let stub = try XCTUnwrap(s.end.crosspoint?.opposite(s).first)
            XCTAssertTrue(stubIds.contains(stub.elementId))
            XCTAssertEqual(stub.function, n)
        }
        let out = try XCTUnwrap(ctx.first { $0.start.function == n })
        XCTAssertEqual(out.start.functionType, IDEF0Side.right)
        XCTAssertEqual(out.end.borderType, IDEF0Side.right)
        XCTAssertEqual(out.end.crosspoint?.globalId, arrows.output.start.crosspoint?.globalId)
        XCTAssertTrue(stubIds.contains(try XCTUnwrap(out.start.crosspoint?.opposite(out).first).elementId))
        // geometry (Java: one arrow per side, centred on the side; frame at PART_SPACE)
        let ce = open(a0)
        let input = try XCTUnwrap(ce.refactor.sectors.first { $0.sector.end.functionType == IDEF0Side.left })
        XCTAssertEqual(input.polyline, [FloatPoint(IDEF0Defaults.partSpace, 210), FloatPoint(300, 210)])
        let control = try XCTUnwrap(ce.refactor.sectors.first { $0.sector.end.functionType == IDEF0Side.top })
        XCTAssertEqual(control.polyline, [FloatPoint(390, IDEF0Defaults.partSpace), FloatPoint(390, 150)])
        let output = try XCTUnwrap(ce.refactor.sectors.first { $0.sector.start.function == n })
        XCTAssertEqual(output.polyline, [FloatPoint(480, 210), FloatPoint(ce.clientWidth - IDEF0Defaults.partSpace, 210)])
        XCTAssertEqual(ce.renderModel.boxes.map { $0.functionId }, [n.elementId])
        VisualTestSupport.checkRenderModel(ce.renderModel, ce, context: "context diagram")
        // n's diagram shows A1, A2 and the three stubs
        let ne = open(n)
        XCTAssertEqual(ne.renderModel.boxes.count, 2)
        XCTAssertEqual(ne.renderModel.arrows.count, 3)

        assertUndoRedo(e, before)
        try assertSaveReopen()

        // undo/redo rebuilt the data plugin: re-resolve the rows
        a0 = try XCTUnwrap(e.findFunction(a0.elementId))
        a1 = try XCTUnwrap(e.findFunction(a1.elementId))
        a2 = try XCTUnwrap(e.findFunction(a2.elementId))
        let nd = dp.nDataPlugin
        arrows = (input: try XCTUnwrap(nd.findSector(globalId: arrows.input.elementId)),
                      control: try XCTUnwrap(nd.findSector(globalId: arrows.control.elementId)),
                      output: try XCTUnwrap(nd.findSector(globalId: arrows.output.elementId)))

        // Remove level: back to A0 -> (A1, A2)
        XCTAssertNil(e.removeLevelProblem(functionId: a0.elementId))
        let beforeRemove = snapshot
        try e.removeLevel(functionId: a0.elementId)
        XCTAssertEqual(a0.childFunctions.map { $0.elementId }, [a1.elementId, a2.elementId])
        XCTAssertNil(e.findFunction(n.elementId))
        a0.clearSectorsBuffer()
        let back = a0.sectors
        XCTAssertEqual(back.count, 3)
        for parentEnd in [arrows.input.end!, arrows.control.end!] {
            let s = try XCTUnwrap(back.first { $0.start.crosspoint?.globalId == parentEnd.crosspoint?.globalId })
            XCTAssertEqual(s.start.borderType, parentEnd.functionType)
            XCTAssertNil(s.end.crosspoint)
        }
        let o = try XCTUnwrap(back.first { $0.end.crosspoint?.globalId == arrows.output.start.crosspoint?.globalId })
        XCTAssertEqual(o.end.borderType, IDEF0Side.right)
        XCTAssertEqual(a0.name, "Run business (context)")   // Java does not strip the suffix
        let ae = open(a0)
        XCTAssertEqual(ae.renderModel.boxes.count, 2)
        XCTAssertEqual(ae.renderModel.arrows.count, 3)
        VisualTestSupport.checkRenderModel(ae.renderModel, ae, context: "after remove level")
        assertUndoRedo(e, beforeRemove)
        try assertSaveReopen()
    }

    func testAddLevelKeepsDiagramTexts() throws {
        let ae = open(a0)
        ae.addText(at: FloatPoint(50, 50), text: "Note")
        let e = open(root)
        try e.addLevel(functionId: a0.elementId)
        let n = try XCTUnwrap(a0.childFunctions.first)
        XCTAssertEqual(n.textLabels.map { $0.text }, ["Note"])
        XCTAssertTrue(a0.textLabels.isEmpty)
        try e.removeLevel(functionId: a0.elementId)
        XCTAssertEqual(a0.textLabels.map { $0.text }, ["Note"])
    }

    func testRemoveLevelErrors() throws {
        let e = open(root)
        _ = drawContextArrows(e)
        // A0 has two boxes on its diagram
        XCTAssertThrowsError(try e.removeLevel(functionId: a0.elementId)) { err in
            XCTAssertEqual(err as? LevelEditError, .functionHaveNotOneChild)
            XCTAssertEqual((err as? LevelEditError)?.resourceKey, "MovingArea.functionHaveNotOneChild")
            XCTAssertEqual((err as? LevelEditError)?.localizedMessage, "Activity box has not a one child.")
        }
        // a box without children
        XCTAssertEqual(e.removeLevelProblem(functionId: b1.elementId), .functionHaveNotOneChild)

        try e.addLevel(functionId: a0.elementId)
        let n = try XCTUnwrap(a0.childFunctions.first)
        // an arrow on the context diagram whose frame side differs from the box side
        let ce = open(a0)
        ce.tool = .arrow
        click(ce, 10, 160)   // left frame strip
        click(ce, 330, 154)  // n top side
        XCTAssertTrue(ce.refactor.sectors.contains { $0.sector.start.borderType == IDEF0Side.left && $0.sector.end.functionType == IDEF0Side.top })
        let before = snapshot
        XCTAssertThrowsError(try e.removeLevel(functionId: a0.elementId)) { err in
            XCTAssertEqual(err as? LevelEditError, .removingLevelSectorError)
        }
        XCTAssertEqual(snapshot, before, "a refused command changes nothing")
        XCTAssertEqual(a0.childFunctions.first, n)
    }

    func testLevelStrings() {
        XCTAssertEqual(LevelEditingStrings.string("MovingArea.context", language: "ru"), "контекст")
        XCTAssertEqual(LevelEditingStrings.string("MovingArea.addingLevelWarning", language: "uk"), "Ви додаєте рівень, продовжити?")
        XCTAssertEqual(LevelEditingStrings.string("MovingArea.removingLevelWarning", language: "en"), "You are going to remove level, continue?")
        XCTAssertEqual(LevelEditingStrings.string("MovingArea.removingLevelSectorError", language: "xx"), "Removing level sector error")
        LevelEditingStrings.language = "ru"
        XCTAssertEqual(LevelEditError.functionIsLocked.localizedMessage, "Функциональный блок заблокирован")
    }

    // MARK: arrows between two open diagrams

    func testCrossDiagramArrowBetweenSiblingDiagrams() throws {
        let ea = open(a1)
        let eb = open(a2)
        let before = snapshot
        ea.tool = .arrow
        click(ea, 216, 140)            // b1 right side: start
        XCTAssertEqual(ea.editorState, .endPointAdding)
        let pending = try XCTUnwrap(eb.pendingCrossDiagramStart)
        XCTAssertEqual(pending.sourceFunctionId, a1.elementId)
        XCTAssertEqual(pending.kind, .newArrow)
        XCTAssertTrue(pending.canFinishHere)
        XCTAssertNil(ea.pendingCrossDiagramStart)
        eb.pointerMoved(FloatPoint(304, 240))
        XCTAssertEqual(eb.editorState, .endPointAdding)   // follows the pending arrow
        click(eb, 304, 240)            // c1 left side: end, on the other diagram

        a1.clearSectorsBuffer()
        a2.clearSectorsBuffer()
        let sa = try XCTUnwrap(a1.sectors.first { $0.start.function == b1 })
        XCTAssertEqual(sa.start.functionType, IDEF0Side.right)
        XCTAssertEqual(sa.end.borderType, IDEF0Side.right)
        let sb = try XCTUnwrap(a2.sectors.first { $0.end.function == c1 })
        XCTAssertEqual(sb.end.functionType, IDEF0Side.left)
        XCTAssertEqual(sb.start.borderType, IDEF0Side.left)
        let cp = try XCTUnwrap(sa.end.crosspoint)
        XCTAssertEqual(sb.start.crosspoint?.globalId, cp.globalId)
        XCTAssertEqual(cp.ins.map { $0.elementId }, [sa.elementId])
        XCTAssertEqual(cp.outs.map { $0.elementId }, [sb.elementId])
        // geometry: A's arrow runs to the right frame at the start's y, B's from the left frame
        // at the end's y
        let pa = try XCTUnwrap(ea.refactor.sectors.first { $0.sector == sa })
        XCTAssertEqual(pa.polyline, [FloatPoint(220, 140), FloatPoint(ea.clientWidth - IDEF0Defaults.partSpace, 140)])
        let pb = try XCTUnwrap(eb.refactor.sectors.first { $0.sector == sb })
        XCTAssertEqual(pb.polyline, [FloatPoint(IDEF0Defaults.partSpace, 240), FloatPoint(300, 240)])
        // both editors are back in the arrow tool, nothing pending
        XCTAssertEqual(ea.editorState, .startPointAdding)
        XCTAssertEqual(eb.editorState, .startPointAdding)
        XCTAssertNil(eb.pendingCrossDiagramStart)
        VisualTestSupport.checkRenderModel(ea.renderModel, ea, context: "source")
        VisualTestSupport.checkRenderModel(eb.renderModel, eb, context: "target")
        // one undo step for both diagrams
        assertUndoRedo(eb, before)
        try assertSaveReopen()
    }

    func testCrossDiagramChangeArrowEnd() throws {
        let ea = open(a1)
        let eb = open(a2)
        ea.tool = .arrow
        click(ea, 216, 140)            // b1 right side
        click(ea, 795, 140)            // right frame strip
        let sa = try XCTUnwrap(ea.refactor.sectors.first { $0.sector.start.function == b1 })
        let oldEnd = try XCTUnwrap(sa.endCrosspoint)
        ea.tool = .cursor
        click(ea, ea.clientWidth - IDEF0Defaults.partSpace - 3, 140)   // grab the arrow near its end
        XCTAssertEqual(ea.editorState, .endPointChanging)
        let pending = try XCTUnwrap(eb.pendingCrossDiagramStart)
        XCTAssertEqual(pending.kind, .changeEnd)
        XCTAssertEqual(pending.sectorId, sa.sector.elementId)
        let before = snapshot
        click(eb, 304, 240)            // c1 left side
        a2.clearSectorsBuffer()
        let sb = try XCTUnwrap(a2.sectors.first { $0.end.function == c1 })
        let sector = try XCTUnwrap(dp.nDataPlugin.findSector(globalId: sa.sector.elementId))
        XCTAssertEqual(sector.end.borderType, IDEF0Side.right)
        let cp = try XCTUnwrap(sector.end.crosspoint)
        XCTAssertNotEqual(cp.globalId, oldEnd.globalId)
        XCTAssertEqual(sb.start.crosspoint?.globalId, cp.globalId)
        XCTAssertEqual(ea.editorState, .arrow)
        XCTAssertEqual(eb.editorState, .arrow)
        assertUndoRedo(eb, before)
    }

    func testCrossDiagramRefusedBetweenParentAndChild() throws {
        let ep = open(a0)
        let ec = open(a1)
        ec.tool = .arrow
        click(ec, 216, 140)            // b1 right side (child diagram A1)
        let pending = try XCTUnwrap(ep.pendingCrossDiagramStart)
        XCTAssertFalse(pending.canFinishHere)   // Java isOkForCross: parent/child refused
        let before = snapshot
        click(ep, 355, 290)            // A2 left side on the parent diagram: ignored
        XCTAssertEqual(snapshot, before)
        XCTAssertEqual(ep.editorState, .endPointAdding)
        // Escape in the following editor drops the pending arrow in both
        ep.keyCommand(.escape)
        XCTAssertEqual(ep.editorState, .arrow)
        XCTAssertEqual(ec.editorState, .startPointAdding)
        XCTAssertNil(ep.pendingCrossDiagramStart)
    }

    func testToolSwitchEndsPending() throws {
        let ea = open(a1)
        let eb = open(a2)
        ea.tool = .arrow
        click(ea, 216, 140)
        XCTAssertNotNil(eb.pendingCrossDiagramStart)
        ea.tool = .cursor
        XCTAssertNil(eb.pendingCrossDiagramStart)
        eb.pointerMoved(FloatPoint(10, 10))
        XCTAssertEqual(eb.editorState, .arrow)
        // finishing an arrow on its own diagram clears it too
        ea.tool = .arrow
        click(ea, 216, 140)
        click(ea, 795, 140)
        XCTAssertNil(eb.pendingCrossDiagramStart)
    }
}

extension LevelAndCrossDiagramTests {
    /// Editors open on the context diagram and on the new level while the command is undone.
    func testUndoAddLevelWithOpenEditors() throws {
        let e = open(root)
        _ = drawContextArrows(e)
        let before = snapshot
        try e.addLevel(functionId: a0.elementId)
        let n = try XCTUnwrap(a0.childFunctions.first)
        let ce = open(a0)
        let ne = open(n)
        XCTAssertEqual(ne.renderModel.boxes.count, 2)
        let after = snapshot
        e.undo()
        XCTAssertEqual(snapshot, before)
        // the other editors refreshed once the whole command was undone
        XCTAssertEqual(Set(ce.renderModel.boxes.map { $0.functionId }), [a1.elementId, a2.elementId])
        XCTAssertEqual(ne.renderModel.boxes.count, 1)        // n is gone: back on the model root
        XCTAssertEqual(ne.functionId, root.elementId)
        ce.redo()
        XCTAssertEqual(snapshot, after)
        XCTAssertEqual(ce.renderModel.boxes.map { $0.functionId }, [n.elementId])
    }
}
