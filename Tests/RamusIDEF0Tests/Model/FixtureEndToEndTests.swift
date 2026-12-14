// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// End-to-end: open Fixtures/*.rsf with the real RamusCore engine + RamusAttributes + IDEF0 plugins
// and walk models, function trees and diagrams.

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

final class FixtureEndToEndTests: XCTestCase {
    /// Structural invariants on every diagram of every fixture.
    func testAllFixturesLoadConsistently() throws {
        let fixtures = IDEF0TestSupport.fixtures
        XCTAssertEqual(fixtures.count, 3)
        for url in fixtures {
            let doc = try IDEF0TestSupport.open(url)
            defer { doc.close() }
            let engine = doc.engine
            let models = IDEF0Models.models(engine)
            XCTAssertEqual(models.count, 1, url.lastPathComponent)
            for model in models {
                let root = try XCTUnwrap(IDEF0Models.root(model, engine: engine))
                XCTAssertTrue(root.isBase)
                XCTAssertEqual(root.name, model.name)
                XCTAssertEqual(FunctionCodes.idef0Kod(root), "A-0")
                let all = IDEF0Models.allFunctions(root)
                // every element of the model qualifier is in the tree exactly once
                XCTAssertEqual(all.count - 1, engine.elements(qualifierId: model.id).count, url.lastPathComponent)
                let codes = all.map { FunctionCodes.idef0Kod($0) }
                XCTAssertEqual(Set(codes).count, codes.count, "duplicate node numbers in \(url.lastPathComponent)")
                var arrowCount = 0
                for f in all where f.childCount > 0 {
                    let d = IDEF0Models.diagram(f)
                    XCTAssertEqual(d.refactor.loadVersion, 1)
                    XCTAssertEqual(d.boxes.count, f.childCount)
                    for (i, b) in d.boxes.enumerated() {
                        XCTAssertEqual(b.number, i + 1)
                        let prefix = d.code == "A-0" ? "" : (d.code == "A0" ? "A" : d.code)
                        if !prefix.isEmpty && i < 9 { XCTAssertEqual(b.code, prefix + String(i + 1)) }
                        XCTAssertGreaterThan(b.bounds.width, 0)
                        XCTAssertGreaterThan(b.bounds.height, 0)
                        XCTAssertNotNil(b.background)
                        XCTAssertNotNil(b.font)
                    }
                    arrowCount += d.arrows.count
                    for a in d.arrows {
                        XCTAssertGreaterThanOrEqual(a.points.count, 2)
                        for i in 1..<a.points.count {
                            let p = a.points[i - 1], q = a.points[i]
                            XCTAssertTrue(p.x == q.x || p.y == q.y, "non-orthogonal segment in \(d.code)")
                        }
                        XCTAssertTrue(a.sector.function == f)
                        // bound ends lie on the side of their box
                        for (end, pt) in [(a.start, a.points.first!), (a.end, a.points.last!)] {
                            guard let id = end.functionId,
                                  let box = d.boxes.first(where: { $0.function.elementId == id }) else { continue }
                            let r = box.bounds
                            switch end.functionSide {
                            case IDEF0Side.left: XCTAssertEqual(pt.x, r.left, accuracy: 0.5)
                            case IDEF0Side.right: XCTAssertEqual(pt.x, r.right, accuracy: 0.5)
                            case IDEF0Side.top: XCTAssertEqual(pt.y, r.top, accuracy: 0.5)
                            case IDEF0Side.bottom: XCTAssertEqual(pt.y, r.bottom, accuracy: 0.5)
                            default: XCTFail("bound end without side")
                            }
                        }
                        if a.end.functionId != nil {
                            XCTAssertEqual(a.endArrowHead?.side, a.end.functionSide)
                        }
                    }
                }
                XCTAssertGreaterThan(arrowCount, 100)
            }
        }
    }

    /// Concrete values of "Model example.rsf" (cross-checked against the XML tables).
    func testModelExampleValues() throws {
        let doc = try IDEF0TestSupport.open(IDEF0TestSupport.fixture("Model example.rsf"))
        defer { doc.close() }
        let engine = doc.engine
        let model = try XCTUnwrap(IDEF0Models.models(engine).first)
        XCTAssertEqual(model.name, "Деятельность предприятия")
        let root = try XCTUnwrap(IDEF0Models.root(model, engine: engine))
        let context = IDEF0Models.diagram(root)
        XCTAssertEqual(context.boxes.map { $0.code }, ["A0"])
        XCTAssertEqual(context.arrows.count, 12)
        XCTAssertEqual(context.texts.count, 2)
        let a0 = try XCTUnwrap(root.childFunctions.first)
        XCTAssertEqual(a0.name, "Деятельность предприятия")
        let d = IDEF0Models.diagram(a0)
        XCTAssertEqual(d.boxes.map { $0.code }, ["A1", "A2", "A3"])
        XCTAssertEqual(d.boxes.map { $0.name }, ["Управленческие процессы", "Поддерживающие процессы", "Основные процессы"])
        XCTAssertEqual(d.arrows.count, 29)
        let sold = try XCTUnwrap(d.arrows.first { $0.labelText == "Реализованная продукция" })
        XCTAssertEqual(sold.points.first?.x, 584)
        XCTAssertEqual(sold.endArrowHead?.side, IDEF0Side.left)
        XCTAssertEqual(sold.end.borderSide, IDEF0Side.right)
        XCTAssertEqual(sold.label?.bounds, FRectangle(668, 164, 76, 28))
        XCTAssertEqual(sold.font, FontSpec(name: "Dialog", style: 0, size: 10))
        let transport = try XCTUnwrap(d.arrows.first { $0.labelText.hasPrefix("Транспортные средства;") })
        XCTAssertEqual(transport.color, RGBA(red: 0, green: 170, blue: 170))
        XCTAssertEqual(transport.end.functionSide, IDEF0Side.bottom)
        // boundary arrows of A0 connect through crosspoints to the context diagram
        let boundary = d.arrows.filter { $0.start.borderSide >= 0 || $0.end.borderSide >= 0 }
        XCTAssertFalse(boundary.isEmpty)
        let contextCrosspoints = Set(context.arrows.flatMap { [$0.start.crosspointId, $0.end.crosspointId] }.compactMap { $0 })
        XCTAssertTrue(boundary.contains { a in
            [a.start.crosspointId, a.end.crosspointId].compactMap { $0 }.contains { contextCrosspoints.contains($0) }
        })
        // streams: arrows of the model have names via F_STREAMS
        XCTAssertTrue(d.arrows.allSatisfy { $0.sector.stream != nil || !$0.sector.alternativeText.isEmpty })
        // project options / page metrics
        XCTAssertEqual(d.metrics.clientWidth, 800)
        XCTAssertEqual(root.projectOptions.diagramSize ?? "A4", "A4")
    }
}
