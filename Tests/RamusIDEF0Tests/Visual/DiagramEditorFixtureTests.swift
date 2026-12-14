// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// The diagram editor on the three fixtures: render model consistency, frame kit, save/reopen.

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

final class DiagramEditorFixtureTests: XCTestCase {
    func testRenderModelOfEveryFixtureDiagram() throws {
        for url in IDEF0TestSupport.fixtures {
            let doc = try IDEF0TestSupport.open(url)
            defer { doc.close() }
            let engine = doc.engine
            for model in IDEF0Models.models(engine) {
                let root = try XCTUnwrap(IDEF0Models.root(model, engine: engine))
                var diagrams = 0
                for f in IDEF0Models.allFunctions(root) where f.childCount > 0 {
                    let editor = DiagramEditor(function: f)
                    defer { editor.close() }
                    let m = editor.renderModel
                    let ctx = "\(url.lastPathComponent) \(FunctionCodes.idef0Kod(f))"
                    XCTAssertEqual(m.boxes.count, f.childCount, ctx)
                    XCTAssertEqual(m.arrows.count, editor.refactor.sectors.count, ctx)
                    VisualTestSupport.checkRenderModel(m, editor, context: ctx)
                    for a in m.arrows {
                        XCTAssertFalse(a.strokes.isEmpty && a.points.count > 1 && a.points.first != a.points.last, ctx)
                        if let h = a.arrowHead { XCTAssertEqual(h.count, 3, ctx) }
                    }
                    for l in m.labels {
                        XCTAssertGreaterThan(l.bounds.width, 0, ctx)
                        XCTAssertGreaterThan(l.bounds.height, 0, ctx)
                        XCTAssertFalse(l.text.lines.isEmpty, ctx)
                    }
                    let kit = editor.frameKit
                    XCTAssertEqual(kit.node, FunctionCodes.idef0Kod(f), ctx)
                    XCTAssertFalse(kit.number.isEmpty, ctx)
                    if f == root {
                        XCTAssertTrue(kit.isTopDiagram)
                        XCTAssertEqual(kit.title, f.childFunctions.first?.name)
                    } else {
                        XCTAssertNotNil(kit.contextCurrentIndex, ctx)
                        XCTAssertEqual(kit.title, f.name)
                    }
                    diagrams += 1
                }
                XCTAssertGreaterThan(diagrams, 0)
            }
        }
    }

    func testFrameLayoutMatchesJavaArithmetic() {
        let h = FrameHeaderLayout(pageWidth: 800, height: 66)
        XCTAssertEqual(h.x3, 133)
        XCTAssertEqual(h.x2, 400)
        XCTAssertEqual(h.row, 16)
        // div = (int)((800 / 66) * 0.65) = (int)(12 * 0.65) = 7
        XCTAssertEqual(h.contextX, 800 - 800 / 7)
        let f = FrameFooterLayout(pageWidth: 800, height: 44)
        XCTAssertEqual(f.titleX, 160)
        XCTAssertEqual(f.numberX, 640)
    }

    /// Re-saving a fixture diagram through the editor and reopening yields the same diagram.
    func testSaveReopenAfterEditorSave() throws {
        let url = IDEF0TestSupport.fixture("Model example.rsf")
        let doc = try IDEF0TestSupport.open(url)
        defer { doc.close() }
        let model = try XCTUnwrap(IDEF0Models.models(doc.engine).first)
        let a0 = try XCTUnwrap(IDEF0Models.root(model, engine: doc.engine)?.childFunctions.first)
        let editor = DiagramEditor(function: a0)
        defer { editor.close() }
        // a real edit: move the first box by one grid step
        let box = try XCTUnwrap(editor.renderModel.boxes.first)
        var r = box.bounds
        r.x += 30
        editor.setBounds(functionId: box.functionId, r)
        let before = VisualTestSupport.snapshot(doc.engine, model: model)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("visual-\(UUID()).rsf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try doc.save(to: tmp)
        let doc2 = try IDEF0TestSupport.open(tmp)
        defer { doc2.close() }
        let model2 = try XCTUnwrap(IDEF0Models.models(doc2.engine).first)
        XCTAssertEqual(VisualTestSupport.snapshot(doc2.engine, model: model2), before)
        let e2 = DiagramEditor(function: try XCTUnwrap(IDEF0Models.root(model2, engine: doc2.engine)?.childFunctions.first))
        defer { e2.close() }
        XCTAssertEqual(e2.renderModel.arrows.map { $0.points }, editor.renderModel.arrows.map { $0.points })
    }
}
