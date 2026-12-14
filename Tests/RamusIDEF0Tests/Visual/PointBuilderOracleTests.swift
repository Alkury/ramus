// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// PointBuilder against outputs of the original Java class (see PointBuilderGolden.swift).

import Foundation
import XCTest
import RamusCore
@testable import RamusIDEF0

final class PointBuilderOracleTests: XCTestCase {
    func testRoutingMatchesJavaOracle() throws {
        let (doc, _, dp) = VisualTestSupport.newModel()
        defer { doc.close() }
        let engine = doc.engine
        let nd = dp.nDataPlugin
        engine.startUserTransaction()
        let root = try XCTUnwrap(dp.baseFunction)
        let a0 = try XCTUnwrap(dp.createFunction(parent: root, type: FunctionType.process))
        let fa = try XCTUnwrap(dp.createFunction(parent: a0, type: FunctionType.process))
        let fb = try XCTUnwrap(dp.createFunction(parent: a0, type: FunctionType.process))
        var checked = 0
        var failures = 0
        for line in PointBuilderGolden.data.split(separator: "\n") {
            let parts = line.components(separatedBy: " | ")
            let t = parts[0].split(separator: " ").map { Double(String($0))! }
            let g = parts[1].split(separator: " ")
            let sector = nd.createSector()
            sector.setFunction(a0)
            var i = 0
            for (k, border) in [sector.start!, sector.end!].enumerated() {
                let hasF = t[i] == 1
                let r = FRectangle(t[i + 1], t[i + 2], t[i + 3], t[i + 4])
                let f = k == 0 ? fa : fb
                if hasF { f.bounds = r }
                border.setFunctionA(hasF ? f : nil)
                border.setFunctionTypeA(Int(t[i + 5]))
                border.setBorderTypeA(Int(t[i + 6]))
                border.commit()
                i += 7
            }
            var pts: [Point] = []
            for _ in 0..<2 {
                let ox = Ordinate(type: Ordinate.typeX)
                ox.position = t[i]
                let oy = Ordinate(type: Ordinate.typeY)
                oy.position = t[i + 1]
                let p = Point(xOrdinate: ox, yOrdinate: oy)
                p.storedType = Int(t[i + 2])
                pts.append(p)
                i += 3
            }
            let shared = Int(t[i])
            if shared == 1 { pts[1].setXOrdinate(pts[0].xOrdinate) } else if shared == 2 { pts[1].setYOrdinate(pts[0].yOrdinate) }
            let res = PointBuilder.build(pts[0], pts[1], sector)
            var ords: [Ordinate] = []
            func idx(_ o: Ordinate) -> Int {
                if let i = ords.firstIndex(where: { $0 === o }) { return i }
                ords.append(o)
                return ords.count - 1
            }
            var got = ["\(res.count)"]
            for p in res {
                let xi = idx(p.xOrdinate), yi = idx(p.yOrdinate)
                got.append("\(p.x),\(p.y),\(p.storedType),\(xi),\(yi)")
            }
            let expected = g.map(String.init)
            // compare numerically (Java prints doubles like Swift's description except "-0.0"/exponent forms)
            var ok = got.count == expected.count
            if ok {
                for (a, b) in zip(got.dropFirst(), expected.dropFirst()) {
                    let x = a.split(separator: ","), y = b.split(separator: ",")
                    if Double(x[0]) != Double(y[0]) || Double(x[1]) != Double(y[1]) || x[2...] != y[2...] { ok = false }
                }
            }
            if !ok {
                failures += 1
                if failures <= 10 { XCTFail("case \(checked): \(parts[0])\n expected \(parts[1])\n got      \(got.joined(separator: " "))") }
            }
            checked += 1
            sector.remove()
        }
        engine.commitUserTransaction()
        XCTAssertEqual(checked, 900)
        XCTAssertEqual(failures, 0)
    }
}
