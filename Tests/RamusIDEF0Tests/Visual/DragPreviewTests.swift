// Part of Ramus for macOS, GPL-3.0.
import Foundation
import RamusCore
import XCTest
@testable import RamusIDEF0

/// Arrows attached to a box follow it live while it is dragged (before the release re-routes).
final class DragPreviewTests: XCTestCase {
    func testArrowFollowsBoxDuringDrag() throws {
        let (doc, _, p) = VisualTestSupport.newModel()
        defer { doc.close() }
        doc.engine.startUserTransaction()
        let a0 = try XCTUnwrap(p.createFunction(parent: p.baseFunction!, type: FunctionType.process))
        let a1 = try XCTUnwrap(p.createFunction(parent: a0, type: FunctionType.process))
        a1.bounds = FRectangle(99, 99, 120, 81)
        doc.engine.commitUserTransaction()
        let e = DiagramEditor(function: a0)
        defer { e.close() }
        e.tool = .arrow
        for pt in [FloatPoint(10, 140), FloatPoint(104, 140)] { e.pointerDown(pt); e.pointerUp(pt) }
        e.tool = .cursor
        let before = try XCTUnwrap(e.renderModel.arrows.first?.points.last)
        XCTAssertEqual(before, FloatPoint(99, 140))

        e.pointerDown(FloatPoint(160, 140))
        e.pointerDragged(FloatPoint(175, 155))
        e.pointerDragged(FloatPoint(190, 170))
        let live = try XCTUnwrap(e.renderModel.arrows.first)
        let box = try XCTUnwrap(e.renderModel.boxes.first { $0.functionId == a1.elementId }?.bounds)
        XCTAssertNotEqual(box.x, 99, "box moves while dragging")
        XCTAssertEqual(live.points.last!.x, box.x, accuracy: 0.5, "arrow end stays on the box's left side")
        for (a, b) in zip(live.points, live.points.dropFirst()) {
            XCTAssertTrue(abs(a.x - b.x) < 1e-6 || abs(a.y - b.y) < 1e-6, "orthogonal preview")
        }
        e.pointerUp(FloatPoint(190, 170))
        XCTAssertEqual(e.renderModel.arrows.first?.points.last?.x ?? 0, a1.bounds.x, accuracy: 0.5)
    }
}
