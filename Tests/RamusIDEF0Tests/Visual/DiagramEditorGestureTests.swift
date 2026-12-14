// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Gesture-level tests of DiagramEditor (pointer events like the Java MovingArea received), each
// checked against the expected Java geometry and for exact undo/redo.

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

final class DiagramEditorGestureTests: XCTestCase {
    var doc: RamusDocument!
    var model: Qualifier!
    var dp: ModelDataPlugin!
    var a0: NFunction!
    var a1: NFunction!
    var a2: NFunction!
    var editor: DiagramEditor!

    override func setUp() {
        super.setUp()
        let (d, q, p) = VisualTestSupport.newModel()
        doc = d
        model = q
        dp = p
        let engine = d.engine
        engine.startUserTransaction()
        let root = p.baseFunction!
        a0 = p.createFunction(parent: root, type: FunctionType.process)
        a0.setName("Run business")
        a1 = p.createFunction(parent: a0, type: FunctionType.process)
        a1.setName("Plan")
        a1.bounds = FRectangle(99, 99, 120, 81)
        a2 = p.createFunction(parent: a0, type: FunctionType.process)
        a2.setName("Act")
        a2.bounds = FRectangle(351, 249, 120, 81)
        engine.commitUserTransaction()
        editor = DiagramEditor(function: a0)
    }

    override func tearDown() {
        editor?.close()
        editor = nil
        doc?.close()
        doc = nil
        super.tearDown()
    }

    private var snapshot: String { VisualTestSupport.snapshot(doc.engine, model: model) }

    private func click(_ x: Double, _ y: Double, modifiers: PointerModifiers = [], count: Int = 1) {
        let p = FloatPoint(x, y)
        editor.pointerDown(p, modifiers: modifiers)
        editor.pointerUp(p, modifiers: modifiers, clickCount: count)
    }

    private func drag(_ from: FloatPoint, _ to: FloatPoint) {
        editor.pointerDown(from)
        editor.pointerDragged(FloatPoint((from.x + to.x) / 2, (from.y + to.y) / 2))
        editor.pointerDragged(to)
        editor.pointerUp(to)
    }

    /// The operation is one undo step: undo restores `before` exactly, redo restores `after`.
    private func assertUndoRedo(_ before: String, file: StaticString = #filePath, line: UInt = #line) {
        let after = snapshot
        XCTAssertNotEqual(before, after, "operation changed nothing", file: file, line: line)
        editor.undo()
        XCTAssertEqual(snapshot, before, "undo", file: file, line: line)
        editor.redo()
        XCTAssertEqual(snapshot, after, "redo", file: file, line: line)
        VisualTestSupport.checkRenderModel(editor.renderModel, editor, file: file, line: line, context: "after redo")
    }

    private func sectors() -> [PaintSector] { editor.refactor.sectors }

    @discardableResult
    private func drawFrameToA1() -> PaintSector? {
        editor.tool = .arrow
        click(10, 140)            // left frame strip
        click(104, 140)           // A1, left side trapezoid
        return sectors().first { $0.sector.end.function == a1 }
    }

    func testDrawArrowFrameToBox() throws {
        let before = snapshot
        let ps = try XCTUnwrap(drawFrameToA1())
        XCTAssertEqual(sectors().count, 1)
        XCTAssertEqual(ps.sector.start.borderType, IDEF0Side.left)
        XCTAssertEqual(ps.sector.end.functionType, IDEF0Side.left)
        // Java: border point at PART_SPACE (7); CXFL with the border y inside the box -> straight.
        XCTAssertEqual(ps.polyline, [FloatPoint(7, 140), FloatPoint(99, 140)])
        XCTAssertEqual(editor.renderModel.arrows.first?.arrowHead?.first, FloatPoint(99, 140))
        // the stub that will appear on A1's child diagram (Java createPartIn)
        XCTAssertEqual(a1.sectors.count, 1)
        XCTAssertEqual(a1.sectors.first?.createState, -1)
        XCTAssertEqual(editor.tool, .arrow)
        assertUndoRedo(before)
    }

    func testDrawArrowBoxToBox() throws {
        let before = snapshot
        editor.tool = .arrow
        click(215, 120)   // A1 right side
        click(355, 290)   // A2 left side
        let ps = try XCTUnwrap(sectors().first)
        XCTAssertEqual(ps.sector.start.function, a1)
        XCTAssertEqual(ps.sector.start.functionType, IDEF0Side.right)
        XCTAssertEqual(ps.sector.end.function, a2)
        XCTAssertEqual(ps.sector.end.functionType, IDEF0Side.left)
        // Java getFLFRPoints: bend at the middle x
        XCTAssertEqual(ps.polyline, [FloatPoint(219, 120), FloatPoint(285, 120), FloatPoint(285, 290), FloatPoint(351, 290)])
        assertUndoRedo(before)
    }

    func testBoxStartOnlyFromRightSide() {
        editor.tool = .arrow
        click(104, 140)   // A1 left side: not a valid start in IDEF0
        XCTAssertTrue(sectors().isEmpty)
        XCTAssertEqual(editor.state, .startPointAdding)
    }

    func testBranchFromArrow() throws {
        try XCTUnwrap(drawFrameToA1())
        let before = snapshot
        click(50, 140)    // on the arrow: branch start
        XCTAssertEqual(editor.state, .endPointAdding)
        click(400, 253)   // A2 top side
        XCTAssertEqual(sectors().count, 3)
        let branch = try XCTUnwrap(sectors().first { $0.sector.end.function == a2 })
        XCTAssertEqual(branch.sector.end.functionType, IDEF0Side.top)
        let c = try XCTUnwrap(branch.startCrosspoint)
        XCTAssertEqual(c.ins.count, 1)
        XCTAssertEqual(c.outs.count, 2)
        XCTAssertEqual(branch.startPoint.point, FloatPoint(50, 140))
        XCTAssertEqual(branch.endPoint.point, FloatPoint(400, 249))
        assertUndoRedo(before)
    }

    func testMoveBoxArrowEndsFollow() throws {
        try XCTUnwrap(drawFrameToA1())
        let before = snapshot
        drag(FloatPoint(160, 140), FloatPoint(190, 170))
        // bounds snapped to the 3-unit grid (Java FRectangle.transform)
        XCTAssertEqual(a1.bounds, FRectangle(129, 129, 120, 81))
        let ps = try XCTUnwrap(sectors().first)
        // y = 129 + 81 * (140 - 99) / 81 = 170; the border point shares the y ordinate
        XCTAssertEqual(ps.polyline, [FloatPoint(7, 170), FloatPoint(129, 170)])
        assertUndoRedo(before)
    }

    func testResizeBoxArrowEndsScale() throws {
        editor.tool = .arrow
        click(215, 120)
        click(355, 290)
        editor.tool = .cursor
        let before = snapshot
        // bottom-right corner grip of A1 (4 px)
        drag(FloatPoint(218, 179), FloatPoint(248, 209))
        XCTAssertEqual(a1.bounds, FRectangle(99, 99, 150, 111))
        let ps = try XCTUnwrap(sectors().first)
        XCTAssertEqual(ps.startPoint.x, 249)
        XCTAssertEqual(ps.startPoint.y, 99 + 111 * (120 - 99) / 81.0, accuracy: 1e-9)
        assertUndoRedo(before)
    }

    func testMoveSegment() throws {
        editor.tool = .arrow
        click(215, 120)
        click(355, 290)
        editor.tool = .cursor
        let before = snapshot
        // the vertical middle segment at x = 285
        drag(FloatPoint(285, 200), FloatPoint(301, 200))
        let ps = try XCTUnwrap(sectors().first)
        // Pin.onEndMove snaps the ordinate to the grid: 301 -> 300
        XCTAssertEqual(ps.polyline, [FloatPoint(219, 120), FloatPoint(300, 120), FloatPoint(300, 290), FloatPoint(351, 290)])
        assertUndoRedo(before)
    }

    func testDeleteBoxRemovesArrows() throws {
        try XCTUnwrap(drawFrameToA1())
        editor.tool = .cursor
        let before = snapshot
        click(160, 140)
        XCTAssertEqual(editor.selection.functionIds, [a1.elementId])
        editor.keyCommand(.delete)
        XCTAssertTrue(sectors().isEmpty)
        XCTAssertEqual(a0.childFunctions.count, 1)
        assertUndoRedo(before)
    }

    func testDeleteArrow() throws {
        try XCTUnwrap(drawFrameToA1())
        editor.tool = .cursor
        let before = snapshot
        click(50, 140)
        XCTAssertNotNil(editor.selection.sectorId)
        editor.keyCommand(.delete)
        XCTAssertTrue(sectors().isEmpty)
        assertUndoRedo(before)
    }

    func testAddBoxWithTool() throws {
        let before = snapshot
        editor.tool = .function
        click(500, 60)
        XCTAssertEqual(a0.childFunctions.count, 3)
        let f = try XCTUnwrap(a0.childFunctions.first { $0.bounds.x == 500 })
        XCTAssertEqual(f.type, FunctionType.operation)
        XCTAssertEqual(f.bounds.width, IDEF0Defaults.defaultWidth * 1.2, accuracy: 1e-9)
        XCTAssertEqual(f.font, VisualConstants.newBoxFont)
        assertUndoRedo(before)
    }

    func testNameArrowCreatesLabel() throws {
        let ps = try XCTUnwrap(drawFrameToA1())
        let before = snapshot
        editor.setArrowName(sectorId: ps.sector.elementId, "Orders")
        let ps2 = try XCTUnwrap(sectors().first)
        XCTAssertEqual(ps2.sector.name, "Orders")
        let label = try XCTUnwrap(editor.renderModel.labels.first)
        XCTAssertEqual(label.text.text, "Orders")
        assertUndoRedo(before)
        // tilde on/off is one step too
        let b2 = snapshot
        editor.toggleTilde(sectorId: ps.sector.elementId)
        XCTAssertTrue(editor.refactor.sectors.first!.showTilda)
        XCTAssertFalse(editor.renderModel.arrows.first!.tilde.isEmpty)
        assertUndoRedo(b2)
    }

    func testTextTool() throws {
        let before = snapshot
        editor.tool = .text
        click(300, 50)
        XCTAssertEqual(editor.refactor.texts.count, 1)
        XCTAssertEqual(editor.tool, .cursor)
        assertUndoRedo(before)
        let b2 = snapshot
        editor.setText(index: 0, text: "Note")
        XCTAssertEqual(editor.renderModel.texts.first?.text.text, "Note")
        assertUndoRedo(b2)
    }

    func testDecomposeMigratesArrowsToChildFrame() throws {
        try XCTUnwrap(drawFrameToA1())
        click(215, 120)
        click(355, 290)
        editor.tool = .cursor
        click(160, 140)
        var requests: [EditorRequest] = []
        editor.onRequest = { requests.append($0) }
        editor.down()
        XCTAssertEqual(requests.last, .chooseDecompositionTemplate(functionId: a1.elementId))
        let before = snapshot
        editor.decompose(functionId: a1.elementId, template: .simple(count: 3), diagramType: DiagramType.idef0)
        XCTAssertEqual(editor.functionId, a1.elementId)
        let m = editor.renderModel
        XCTAssertEqual(m.boxes.count, 3)
        // the two arrows of A1 appear as frame stubs on its diagram
        XCTAssertEqual(m.arrows.count, 2)
        let ins = editor.refactor.sectors.filter { $0.sector.start.borderType == IDEF0Side.left }
        let outs = editor.refactor.sectors.filter { $0.sector.end.borderType == IDEF0Side.right }
        XCTAssertEqual(ins.count, 1)
        XCTAssertEqual(outs.count, 1)
        XCTAssertEqual(ins.first?.startPoint.x, IDEF0Defaults.partSpace)
        XCTAssertEqual(outs.first?.endPoint.x, editor.clientWidth - IDEF0Defaults.partSpace)
        VisualTestSupport.checkRenderModel(m, editor, context: "child")
        assertUndoRedo(before)
        editor.up()
        XCTAssertEqual(editor.functionId, a0.elementId)
        XCTAssertTrue(editor.renderModel.boxes.first { $0.functionId == a1.elementId }!.isDecomposed)
    }

    func testClassicAndDetailedTemplates() throws {
        for (t, f) in [(DecompositionTemplate.classic, a1!), (.detailed, a2!)] {
            let before = snapshot
            editor.decompose(functionId: f.elementId, template: t, diagramType: DiagramType.idef0)
            let m = editor.renderModel
            XCTAssertEqual(m.boxes.count, 4)
            XCTAssertGreaterThanOrEqual(m.arrows.count, 5)
            VisualTestSupport.checkRenderModel(m, editor, context: "\(t)")
            assertUndoRedo(before)
            editor.up()
        }
    }

    func testCopyPasteBoxesWithArrows() throws {
        editor.tool = .arrow
        click(215, 120)
        click(355, 290)
        editor.tool = .cursor
        // rubber-band select both boxes
        drag(FloatPoint(60, 60), FloatPoint(600, 400))
        XCTAssertEqual(Set(editor.selection.functionIds), [a1.elementId, a2.elementId])
        let data = try XCTUnwrap(editor.copySelection())
        XCTAssertEqual(data.boxes.count, 2)
        XCTAssertEqual(data.sectors.count, 1)
        let before = snapshot
        editor.paste(data)
        XCTAssertEqual(a0.childFunctions.count, 4)
        XCTAssertEqual(editor.refactor.sectors.count, 2)
        assertUndoRedo(before)
    }

    func testCenterAllSectors() throws {
        try XCTUnwrap(drawFrameToA1())
        editor.tool = .cursor
        let before = snapshot
        editor.centerAllSectors()
        let ps = try XCTUnwrap(sectors().first)
        // one end on the left side: centred at top + h/2
        XCTAssertEqual(ps.endPoint.y, 99 + 81 / 2.0, accuracy: 1e-9)
        assertUndoRedo(before)
    }

    func testTunnelResolution() throws {
        // A1 gets a child diagram, then an arrow into A1 shows a tunnel option at its end
        editor.decompose(functionId: a1.elementId, template: .simple(count: 2), diagramType: DiagramType.idef0)
        editor.up()
        let ps = try XCTUnwrap(drawFrameToA1())
        let id = ps.sector.elementId
        let before = snapshot
        editor.resolveTunnel(sectorId: id, atStart: false, .roundTunnel)
        let arrow = try XCTUnwrap(editor.renderModel.arrows.first { $0.sectorId == id })
        _ = arrow
        XCTAssertEqual(editor.refactor.sectors.first { $0.sector.elementId == id }?.sector.end.tunnelSoft,
                       CrosspointConstants.tunnelSoft)
        assertUndoRedo(before)
    }

    func testExternalChangeRefreshesEditor() throws {
        var changes = 0
        editor.onChange = { _ in changes += 1 }
        doc.engine.startUserTransaction()
        a2.setName("Act now")
        doc.engine.commitUserTransaction()
        XCTAssertGreaterThan(changes, 0)
        XCTAssertEqual(editor.renderModel.boxes.first { $0.functionId == a2.elementId }?.text.text, "Act now")
    }

    func testSaveReopenEquality() throws {
        try XCTUnwrap(drawFrameToA1())
        click(215, 120)
        click(355, 290)
        let s1 = snapshot
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("visual-gest-\(UUID()).rsf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try doc.save(to: tmp)
        let doc2 = try IDEF0TestSupport.open(tmp)
        defer { doc2.close() }
        let q2 = try XCTUnwrap(IDEF0Models.models(doc2.engine).first)
        XCTAssertEqual(VisualTestSupport.snapshot(doc2.engine, model: q2), s1)
        let a0b = try XCTUnwrap(IDEF0Models.root(q2, engine: doc2.engine)?.childFunctions.first)
        let e2 = DiagramEditor(function: a0b)
        defer { e2.close() }
        XCTAssertEqual(e2.renderModel.arrows.map { $0.points }, editor.renderModel.arrows.map { $0.points })
    }
}
