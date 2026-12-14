// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Geometry helpers (ArrowPainter), text layout, arrow end re-attachment, DFD/DFDS objects,
// hit testing and hover state.

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

final class ArrowGeometryTests: XCTestCase {
    func testArrowHeadLikeJava() {
        // paintArrowEnd(type LEFT): opposite = RIGHT -> (x - h, y - w), (x - h, y + w)
        XCTAssertEqual(ArrowPainterGeometry.arrowHead(tip: FloatPoint(99, 140), side: IDEF0Side.left),
                       [FloatPoint(99, 140), FloatPoint(91, 137), FloatPoint(91, 143)])
        // entering the TOP side: opposite = BOTTOM -> (x - w, y - h), (x + w, y - h)
        XCTAssertEqual(ArrowPainterGeometry.arrowHead(tip: FloatPoint(50, 20), side: IDEF0Side.top),
                       [FloatPoint(50, 20), FloatPoint(47, 12), FloatPoint(53, 12)])
    }

    func testTunnelShapes() {
        let round = ArrowPainterGeometry.tunnel(at: FloatPoint(100, 100), type: IDEF0Side.right, soft: true)
        XCTAssertEqual(round, [.arc(rect: FRectangle(100, 94.5, 11, 6), start: 180, extent: -180),
                               .arc(rect: FRectangle(100, 99.5, 11, 6), start: 180, extent: 180)])
        let square = ArrowPainterGeometry.tunnel(at: FloatPoint(100, 100), type: IDEF0Side.bottom, soft: false)
        XCTAssertEqual(square.count, 6)
        XCTAssertEqual(square[0], .line(FloatPoint(94.5, 100), FloatPoint(96.5, 100)))
    }

    func testTildeZigZag() {
        let t = ArrowPainterGeometry.tilde(anchor: FloatPoint(0, 0), label: FRectangle(10, -5, 20, 10), dotDiameter: 2)
        XCTAssertEqual(t.count, 4)
        XCTAssertEqual(t[0], .ellipse(FRectangle(-1, -1, 2, 2), filled: true))
        // nearest label point (10, 0); middle (5, 0); normal of length 3
        XCTAssertEqual(t[1], .line(FloatPoint(0, 0), FloatPoint(5, -3)))
        XCTAssertEqual(t[2], .line(FloatPoint(5, -3), FloatPoint(5, 3)))
        XCTAssertEqual(t[3], .line(FloatPoint(5, 3), FloatPoint(10, 0)))
    }

    func testTextLayoutWrapsLikeLineBreakMeasurer() {
        let m = DefaultTextMeasurer()
        let f = FontSpec(name: "Dialog", style: 0, size: 10)   // 6 units per char
        let b = TextLayoutEngine.layout("Plan the work", font: f, width: 60, measurer: m)
        XCTAssertEqual(b.lines.map { $0.text }, ["Plan the ", "work"])
        XCTAssertEqual(b.height, 20)
        XCTAssertEqual(b.width, 54)
        let forced = TextLayoutEngine.layout("a\nb", font: f, width: 100, measurer: m)
        XCTAssertEqual(forced.lines.map { $0.text }, ["a", "\nb"])
        let long = TextLayoutEngine.layout("abcdefghij", font: f, width: 30, measurer: m)
        XCTAssertEqual(long.lines.map { $0.text }, ["abcde", "fghij"])
    }
}

final class DiagramEditorDetailTests: XCTestCase {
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
        d.engine.startUserTransaction()
        a0 = p.createFunction(parent: p.baseFunction!, type: FunctionType.process)
        a1 = p.createFunction(parent: a0, type: FunctionType.process)
        a1.bounds = FRectangle(99, 99, 120, 81)
        a2 = p.createFunction(parent: a0, type: FunctionType.process)
        a2.bounds = FRectangle(351, 249, 120, 81)
        d.engine.commitUserTransaction()
        editor = DiagramEditor(function: a0)
    }

    override func tearDown() {
        editor?.close()
        doc?.close()
        super.tearDown()
    }

    private var snapshot: String { VisualTestSupport.snapshot(doc.engine, model: model) }

    private func click(_ x: Double, _ y: Double) {
        editor.pointerDown(FloatPoint(x, y))
        editor.pointerUp(FloatPoint(x, y))
    }

    func testReattachArrowEnd() throws {
        editor.tool = .arrow
        click(10, 140)
        click(104, 140)
        XCTAssertEqual(a1.sectors.count, 1)
        editor.tool = .cursor
        // near the arrow's end (within 11 units): Java selEnd -> END_POINT_CHANGING
        guard case .arrow(_, _, _, let nearEnd) = editor.hitTest(FloatPoint(95, 140)) else { return XCTFail("no arrow hit") }
        XCTAssertTrue(nearEnd)
        let before = snapshot
        click(95, 140)
        XCTAssertEqual(editor.state, .endPointChanging)
        click(355, 290)
        XCTAssertEqual(editor.tool, .cursor)
        let ps = try XCTUnwrap(editor.refactor.sectors.first)
        XCTAssertEqual(ps.sector.end.function, a2)
        XCTAssertEqual(ps.sector.end.functionType, IDEF0Side.left)
        XCTAssertEqual(ps.endPoint.point, FloatPoint(351, 290))
        XCTAssertEqual(a1.sectors.count, 0, "the old stub on A1's diagram is removed")
        XCTAssertEqual(a2.sectors.count, 1)
        VisualTestSupport.checkRenderModel(editor.renderModel, editor, context: "reattach")
        editor.undo()
        XCTAssertEqual(snapshot, before)
    }

    func testEscapeCancelsPendingArrow() {
        editor.tool = .arrow
        click(10, 140)
        XCTAssertEqual(editor.state, .endPointAdding)
        editor.pointerMoved(FloatPoint(300, 300))
        XCTAssertNotNil(editor.renderModel.rubberBand)
        editor.keyCommand(.escape)
        XCTAssertEqual(editor.state, .startPointAdding)
        XCTAssertTrue(editor.refactor.sectors.isEmpty)
    }

    func testHoverCursorsAndFrameHighlight() {
        editor.pointerMoved(FloatPoint(219, 179))
        XCTAssertEqual(editor.cursor, .resizeSE)
        editor.pointerMoved(FloatPoint(160, 140))
        XCTAssertEqual(editor.cursor, .move)
        editor.tool = .arrow
        editor.pointerMoved(FloatPoint(5, 200))
        XCTAssertEqual(editor.renderModel.borderHighlight, FRectangle(0, 0, VisualConstants.borderWidth, editor.clientHeight))
        editor.pointerMoved(FloatPoint(214, 139))
        XCTAssertEqual(editor.renderModel.boxes.first { $0.functionId == a1.elementId }?.sideHighlight?.count, 4)
        XCTAssertEqual(editor.hitTest(FloatPoint(10, 300)), .frameBorder(side: IDEF0Side.left))
    }

    func testContextMenuAndDoubleClickRequests() throws {
        let r = editor.pointerDown(FloatPoint(160, 140), button: .secondary)
        XCTAssertEqual(r, [.contextMenu(.box(functionId: a1.elementId), at: FloatPoint(160, 140))])
        editor.pointerUp(FloatPoint(160, 140), button: .secondary)
        editor.pointerDown(FloatPoint(160, 140))
        let r2 = editor.pointerUp(FloatPoint(160, 140), clickCount: 2)
        XCTAssertEqual(r2, [.editDialog(.box(functionId: a1.elementId))])
        XCTAssertEqual(editor.keyCommand(.rename), [.rename(.box(functionId: a1.elementId))])
    }

    func testOnlyOneBoxOnContextDiagram() throws {
        let root = try XCTUnwrap(dp.baseFunction)
        let ctx = DiagramEditor(function: root)
        defer { ctx.close() }
        XCTAssertNil(ctx.addObject(at: FloatPoint(300, 300)))
        XCTAssertEqual(root.childFunctions.count, 1)
    }

    func testDFDObjectsAndArrowFromAnySide() throws {
        editor.decompose(functionId: a1.elementId, template: .simple(count: 2), diagramType: DiagramType.dfd)
        XCTAssertEqual(editor.diagramType, DiagramType.dfd)
        XCTAssertTrue(editor.availableTools.contains(.externalReference))
        let before = snapshot
        editor.tool = .externalReference
        click(30, 300)
        let ext = try XCTUnwrap(a1.childFunctions.first { $0.type == FunctionType.externalReference })
        XCTAssertEqual(ext.bounds.width, 20)
        XCTAssertEqual(ext.bounds.height, 12)
        XCTAssertEqual(editor.renderModel.boxes.first { $0.functionId == ext.elementId }?.kind, .externalReference)
        editor.undo()
        XCTAssertEqual(snapshot, before)
        editor.redo()
        // undo/redo rebuild the data plugin (Java fullRefrash): re-resolve model objects
        let a1 = editor.function
        editor.tool = .dataStore
        click(400, 380)
        let ds = try XCTUnwrap(a1.childFunctions.first { $0.type == FunctionType.dataStore })
        XCTAssertEqual(ds.bounds.height, IDEF0Defaults.defaultHeight * 1.2 / 2, accuracy: 1e-9)
        // a DFD function accepts an arrow end on its LEFT side as a *start*
        let box = try XCTUnwrap(editor.renderModel.boxes.first { $0.kind == .dfdFunction })
        editor.tool = .arrow
        click(box.bounds.x + 3, box.bounds.center.y)
        XCTAssertEqual(editor.state, .endPointAdding)
        click(780, 200)   // DFD: the right frame strip
        let ps = try XCTUnwrap(editor.refactor.sectors.first { $0.sector.start.function?.elementId == box.functionId })
        XCTAssertEqual(ps.sector.start.functionType, IDEF0Side.left)
        XCTAssertEqual(ps.sector.end.borderType, IDEF0Side.right)
        VisualTestSupport.checkRenderModel(editor.renderModel, editor, context: "dfd")
    }

    func testDFDSRoleTool() throws {
        editor.decompose(functionId: a2.elementId, template: .simple(count: 2), diagramType: DiagramType.dfds)
        XCTAssertTrue(editor.availableTools.contains(.dfdsRole))
        editor.tool = .dfdsRole
        click(30, 30)
        let role = try XCTUnwrap(a2.childFunctions.first { $0.type == FunctionType.dfdsRole })
        XCTAssertEqual(role.bounds, FRectangle(30, 30, 20, 12))
        XCTAssertEqual(editor.renderModel.boxes.last?.kind, .dfdsRole)
    }

    func testRubberBandAndGroupMove() throws {
        let before = snapshot
        editor.pointerDown(FloatPoint(60, 60))
        editor.pointerDragged(FloatPoint(600, 400))
        XCTAssertNotNil(editor.renderModel.selectionRect)
        editor.pointerUp(FloatPoint(600, 400))
        XCTAssertEqual(editor.renderModel.selectedOutlines.count, 2)
        // drag one selected box: both move by the snapped delta
        editor.pointerDown(FloatPoint(160, 140))
        editor.pointerDragged(FloatPoint(190, 140))
        editor.pointerUp(FloatPoint(190, 140))
        XCTAssertEqual(a1.bounds.x, 129)
        XCTAssertEqual(a2.bounds.x, 381)
        editor.undo()
        XCTAssertEqual(snapshot, before)
    }

    private func makeClassificatorRow(_ name: String) throws -> Int {
        let engine = doc.engine
        engine.startUserTransaction()
        let q = engine.createQualifier()
        q.name = "Departments"
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        a.name = "Name"
        engine.updateAttribute(a)
        q.attributes.append(a)
        q.attributeForName = a.id
        engine.updateQualifier(q)
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: a, value: name)
        engine.commitUserTransaction()
        return e.id
    }

    func testStreamRowsAndNaming() throws {
        let rowId = try makeClassificatorRow("Sales")
        editor.tool = .arrow
        click(10, 140)
        click(104, 140)
        let id = try XCTUnwrap(editor.refactor.sectors.first?.sector.elementId)
        let before = snapshot
        editor.addRows(sectorId: id, rowIds: [rowId])
        let ps = try XCTUnwrap(editor.refactor.sectors.first)
        XCTAssertEqual(ps.stream?.added.map { $0.elementId }, [rowId])
        XCTAssertEqual(ps.sector.name, "Sales")
        XCTAssertEqual(editor.renderModel.labels.first?.text.text, "Sales")
        editor.undo()
        XCTAssertEqual(snapshot, before)
        editor.redo()
        let b2 = snapshot
        editor.removeRows(sectorId: id, rowIds: [rowId])
        XCTAssertEqual(editor.refactor.sectors.first?.stream?.added.count ?? 0, 0)
        editor.undo()
        XCTAssertEqual(snapshot, b2)
    }
}
