// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.elements.PointBuilder.
//
// Orthogonal routing of one arrow segment (sector) between two end points. This is a line-by-line
// port: the branch structure, the comparisons (strict / non-strict), the order in which ordinates
// are created and shared and the side effects on the end points (`setType`, shared ordinates,
// moving the start ordinate) are exactly Java's, so a diagram edited here routes like Java Ramus.
// Golden tests (Tests/RamusIDEF0Tests/Visual/PointBuilderOracleTests.swift) were produced by
// compiling the original Java class.

import Foundation

/// Java `PointBuilder`: builds the polyline points of `sector` from point `a` to point `b`.
public final class PointBuilder {
    private static let START = 0
    private static let END = 1

    /// Java `PointBuilder.MPoint`.
    private struct MPoint {
        let point: Point
        let type: Int
        unowned let sector: NSector

        var xOrdinate: Ordinate { point.xOrdinate }
        var yOrdinate: Ordinate { point.yOrdinate }
        /// Java `getType()` = `point.getType()`.
        var pointOrdinateType: Int { point.type }
        var x: Double { point.x }
        var y: Double { point.y }

        /// Java `getFunctionType()`.
        var functionType: Int { type == PointBuilder.START ? sector.start.functionType : sector.end.functionType }
        /// Java `getPointType()`.
        var pointType: Int { type == PointBuilder.START ? sector.start.type : sector.end.type }

        func setYOrdinate(_ o: Ordinate) { point.setYOrdinate(o) }
        func setXOrdinate(_ o: Ordinate) { point.setXOrdinate(o) }
    }

    private var a: MPoint
    private var b: MPoint
    private var fA: NFunction?
    private var fB: NFunction?
    private var top = 0.0, bottom = 0.0, right = 0.0, left = 0.0
    private let sector: NSector
    private static var L: Double { PaintSector.lineMinLength }

    /// Java `PointBuilder(Point, Point, Sector)`.
    public init(_ a: Point, _ b: Point, sector: NSector) {
        self.sector = sector
        self.a = MPoint(point: a, type: PointBuilder.START, sector: sector)
        self.b = MPoint(point: b, type: PointBuilder.END, sector: sector)
    }

    /// Convenience used as the Model's `PaintSector.pointBuilder` hook.
    public static func build(_ a: Point, _ b: Point, _ sector: NSector) -> [Point] {
        PointBuilder(a, b, sector: sector).points()
    }

    /// Installs this router as `PaintSector.pointBuilder` (done automatically by `DiagramEditor`).
    public static func install() {
        PaintSector.pointBuilder = PointBuilder.build
    }

    private func betv(_ a: Double, _ b: Double, _ c: Double) -> Bool {
        (a <= c && c <= b) || (a >= c && c >= b)
    }

    /// Java `getPoints()`.
    public func points() -> [Point] {
        if a.xOrdinate === b.xOrdinate || a.yOrdinate === b.yOrdinate {
            return [a.point, b.point]
        }
        fA = sector.start.function
        fB = sector.end.function
        if fA == nil {
            return fB == nil ? ccPoints() : cfPoints()
        }
        return fB == nil ? fcPoints() : ffPoints()
    }

    private func bounds(_ f: NFunction?) -> FRectangle { f?.bounds ?? FRectangle() }

    // MARK: crosspoint -> crosspoint

    private func ccPoints() -> [Point] {
        if a.pointOrdinateType == Ordinate.typeX {
            return b.pointOrdinateType == Ordinate.typeY ? cxcyPoint() : cxcxPoint()
        }
        return b.pointOrdinateType == Ordinate.typeY ? cycyPoint() : cycxPoint()
    }

    private func cxcyPoint() -> [Point] {
        [a.point, Point(xOrdinate: b.xOrdinate, yOrdinate: a.yOrdinate), b.point]
    }

    private func cycxPoint() -> [Point] {
        [a.point, Point(xOrdinate: a.xOrdinate, yOrdinate: b.yOrdinate), b.point]
    }

    private func cxcxPoint() -> [Point] {
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = (b.x + a.x) / 2
        let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    private func cycyPoint() -> [Point] {
        let p1 = createNext(a.point, Ordinate.typeY)
        p1.y = (b.y + a.y) / 2
        let p2 = Point(xOrdinate: b.xOrdinate, yOrdinate: p1.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    // MARK: function -> function

    private func ffPoints() -> [Point] {
        let ba = bounds(fA), bb = bounds(fB)
        top = ba.top
        bottom = ba.bottom
        right = ba.right
        left = ba.left
        if bb.top < top { top = bb.top }
        if bb.bottom > bottom { bottom = bb.bottom }
        if bb.right > right { right = bb.right }
        if bb.left < left { left = bb.left }

        let L = PointBuilder.L
        if a.functionType == Point.right {
            if b.functionType == Point.left {
                return a.x + L * 2 <= b.x ? flfrPoints() : frflPoints()
            } else if b.functionType == Point.top {
                return fftPoints()
            } else if b.functionType == Point.bottom {
                return ffbPoints()
            }
        }

        var start: Point?
        var end: Point?
        if a.functionType == Point.top {
            if a.y + L * 2 < b.y {
                let s = createNext(a.point, Ordinate.typeY)
                s.y = ba.top - L
                s.storedType = Ordinate.typeX
                start = s
            }
            a.point.storedType = Ordinate.typeY
        } else if a.functionType == Point.bottom {
            if a.y + L * 2 > b.y {
                let s = createNext(a.point, Ordinate.typeY)
                s.y = ba.bottom + L
                s.storedType = Ordinate.typeX
                start = s
            }
            a.point.storedType = Ordinate.typeY
        } else if a.functionType == Point.left {
            if a.x + L * 2 < b.x {
                let s = createNext(a.point, Ordinate.typeX)
                s.x = ba.left - L
                s.storedType = Ordinate.typeY
                start = s
            }
            a.point.storedType = Ordinate.typeX
        } else if a.functionType == Point.right {
            if a.x + L * 2 > b.x {
                let s = createNext(a.point, Ordinate.typeX)
                s.x = ba.right + L
                s.storedType = Ordinate.typeY
                start = s
            }
            a.point.storedType = Ordinate.typeX
        }

        if b.functionType == Point.right {
            if b.x - L > a.x {
                let e = Point(xOrdinate: Ordinate(type: Ordinate.typeX), yOrdinate: b.point.yOrdinate)
                e.x = bb.right + L
                e.storedType = Ordinate.typeY
                end = e
            }
            b.point.storedType = Ordinate.typeX
        } else if b.functionType == Point.left {
            if b.x + L < a.x {
                let e = Point(xOrdinate: Ordinate(type: Ordinate.typeX), yOrdinate: b.point.yOrdinate)
                e.x = bb.left - L
                e.storedType = Ordinate.typeY
                end = e
            }
            b.point.storedType = Ordinate.typeX
        } else if b.functionType == Point.top {
            if a.y + L > b.y {
                let e = Point(xOrdinate: b.point.xOrdinate, yOrdinate: Ordinate(type: Ordinate.typeY))
                e.y = bb.top - L
                e.storedType = Ordinate.typeX
                end = e
            }
            b.point.storedType = Ordinate.typeY
        } else if b.functionType == Point.bottom {
            if a.y - L < b.y {
                let e = Point(xOrdinate: b.point.xOrdinate, yOrdinate: Ordinate(type: Ordinate.typeY))
                e.y = bb.bottom + L
                e.storedType = Ordinate.typeX
                end = e
            }
            b.point.storedType = Ordinate.typeY
        }
        let oldA = a.point
        let oldB = b.point
        if let s = start { a = MPoint(point: s, type: PointBuilder.START, sector: sector) }
        if let e = end { b = MPoint(point: e, type: PointBuilder.END, sector: sector) }
        var points = ccPoints()
        if start != nil { points.insert(oldA, at: 0) }
        if end != nil { points.append(oldB) }
        return points
    }

    // MARK: function -> crosspoint

    private func prepend(_ old: Point, _ points: [Point]) -> [Point] { [old] + points }

    private func fcPoints() -> [Point] {
        let L = PointBuilder.L
        if a.functionType == Point.left {
            a.point.storedType = Ordinate.typeX
            if b.x + L < a.x { return ccPoints() }
            let x = Ordinate(type: Ordinate.typeX)
            let oldPoint = a.point
            x.position = oldPoint.x - L
            let point = Point(xOrdinate: x, yOrdinate: a.point.yOrdinate)
            a = MPoint(point: point, type: a.type, sector: sector)
            a.point.storedType = Ordinate.typeY
            return prepend(oldPoint, ccPoints())
        } else if a.functionType == Point.top {
            a.point.storedType = Ordinate.typeY
            if b.y + L < a.y { return ccPoints() }
            let y = Ordinate(type: Ordinate.typeY)
            let oldPoint = a.point
            y.position = oldPoint.y - L
            let point = Point(xOrdinate: a.point.xOrdinate, yOrdinate: y)
            a = MPoint(point: point, type: a.type, sector: sector)
            a.point.storedType = Ordinate.typeX
            return prepend(oldPoint, ccPoints())
        } else if a.functionType == Point.bottom {
            a.point.storedType = Ordinate.typeY
            if b.y - L > a.y { return ccPoints() }
            let y = Ordinate(type: Ordinate.typeY)
            let oldPoint = a.point
            y.position = oldPoint.y + L
            let point = Point(xOrdinate: a.point.xOrdinate, yOrdinate: y)
            a = MPoint(point: point, type: a.type, sector: sector)
            a.point.storedType = Ordinate.typeX
            return prepend(oldPoint, ccPoints())
        }
        return b.pointOrdinateType == Ordinate.typeX ? fcxPoints() : fcyPoints()
    }

    private func fcxPoints() -> [Point] {
        let L = PointBuilder.L
        let ba = bounds(fA)
        if b.pointType == SectorBorderType.border && betv(ba.bottom, ba.top, b.y) {
            a.setYOrdinate(b.yOrdinate)
            return [a.point, b.point]
        }
        if a.x + 2 * L < b.x {
            let p1 = createNext(a.point, Ordinate.typeX)
            p1.x = a.x + L
            let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
            let points = [a.point, p1, p2, b.point]
            if ba.top < b.point.yOrdinate.position && ba.bottom > b.point.yOrdinate.position {
                a.point.yOrdinate.position = b.y
            }
            return points
        }
        if b.y > ba.top - L && b.y < ba.bottom + L {
            let p1 = createNext(a.point, Ordinate.typeX)
            p1.x = a.x + L
            let p2 = createNext(p1, Ordinate.typeY)
            p2.y = a.y < b.y ? ba.top - L : ba.bottom + L
            let p3 = createNext(p2, Ordinate.typeX)
            p3.x = ba.left - L * 2 > b.x ? b.x + L : b.x - L
            let p4 = Point(xOrdinate: p3.xOrdinate, yOrdinate: b.yOrdinate)
            return [a.point, p1, p2, p3, p4, b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = a.x + L
        let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    private func fcyPoints() -> [Point] {
        let L = PointBuilder.L
        let ba = bounds(fA)
        if a.x + 2 * L < b.x {
            return [a.point, Point(xOrdinate: b.xOrdinate, yOrdinate: a.yOrdinate), b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = a.x + L
        let p2 = createNext(p1, Ordinate.typeY)
        p2.y = b.y < a.y ? ba.top - L : ba.bottom + L
        let p3 = Point(xOrdinate: b.xOrdinate, yOrdinate: p2.yOrdinate)
        return [a.point, p1, p2, p3, b.point]
    }

    // MARK: crosspoint -> function

    private func cfPoints() -> [Point] {
        if a.pointOrdinateType == Ordinate.typeX {
            switch b.functionType {
            case Point.top: return cxftPoints()
            case Point.left: return cxflPoints()
            case Point.bottom: return cxfbPoints()
            default: return cxfrPoints()
            }
        }
        switch b.functionType {
        case Point.top: return cyftPoints()
        case Point.left: return cyflPoints()
        case Point.bottom: return cyfbPoints()
        default: return cyfrPoints()
        }
    }

    private func cyfrPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.x - 2 * L > b.x {
            return [a.point, Point(xOrdinate: a.xOrdinate, yOrdinate: b.yOrdinate), b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeY)
        p1.y = b.y > a.y ? bb.top - L : bb.bottom + L
        let p2 = createNext(p1, Ordinate.typeX)
        p2.x = b.x + L
        let p3 = Point(xOrdinate: p2.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, p3, b.point]
    }

    private func cxfrPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.pointType == SectorBorderType.border {
            let p1 = createNext(a.point, Ordinate.typeX)
            p1.x = bb.right + L
            let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
            return [a.point, p1, p2, b.point]
        }
        if a.x - 2 * L < b.x {
            let p1 = createNext(a.point, Ordinate.typeX)
            p1.x = bb.right + L
            let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
            let points = [a.point, p1, p2, b.point]
            if a.point.yOrdinate.isMoveable(b.y) { a.point.yOrdinate.position = b.y }
            return points
        }
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = b.x + L
        let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    private func cxftPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.y <= b.y - L {
            return [a.point, Point(xOrdinate: b.xOrdinate, yOrdinate: a.yOrdinate), b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeX)
        if a.y > bb.top - L && a.y < bb.bottom + L {
            p1.x = bb.left - L
        } else {
            p1.x = bb.right + L
        }
        let p2 = createNext(p1, Ordinate.typeY)
        p2.y = bb.top - L
        let p3 = Point(xOrdinate: b.xOrdinate, yOrdinate: p2.yOrdinate)
        return [a.point, p1, p2, p3, b.point]
    }

    private func cxflPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.pointType == SectorBorderType.border && betv(bb.bottom, bb.top, a.y) {
            a.setYOrdinate(b.yOrdinate)
            return [a.point, b.point]
        }
        if a.x + 2 * L < b.x {
            let p1 = createNext(a.point, Ordinate.typeX)
            p1.x = b.x - L
            let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
            let points = [a.point, p1, p2, b.point]
            if a.point.yOrdinate.isMoveable(b.y) { a.point.yOrdinate.position = b.y }
            return points
        }
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = b.x - L
        let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    private func cxfbPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.y >= b.y + L {
            return [a.point, Point(xOrdinate: b.xOrdinate, yOrdinate: a.yOrdinate), b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeX)
        if a.y > bb.top - L && a.y < bb.bottom + L {
            p1.x = bb.left - L
        } else {
            p1.x = bb.right + L
        }
        let p2 = createNext(p1, Ordinate.typeY)
        p2.y = bb.bottom + L
        let p3 = Point(xOrdinate: b.xOrdinate, yOrdinate: p2.yOrdinate)
        return [a.point, p1, p2, p3, b.point]
    }

    private func cyftPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.pointType == SectorBorderType.border && betv(bb.left, bb.right, a.x) {
            a.setXOrdinate(b.xOrdinate)
            return [a.point, b.point]
        }
        if a.y < bb.top - L {
            let p1 = createNext(a.point, Ordinate.typeY)
            p1.y = bb.top - L
            let p2 = Point(xOrdinate: b.xOrdinate, yOrdinate: p1.yOrdinate)
            if a.point.xOrdinate.isMoveable(b.x) { a.point.xOrdinate.position = b.x }
            return [a.point, p1, p2, b.point]
        }
        if a.x < bb.right + L && a.x > bb.left - L {
            let p1 = createNext(a.point, Ordinate.typeY)
            p1.y = bb.bottom + L
            let p2 = createNext(p1, Ordinate.typeX)
            p2.x = bb.right + L
            let p3 = createNext(p2, Ordinate.typeY)
            p3.y = bb.top - L
            let p4 = Point(xOrdinate: b.xOrdinate, yOrdinate: p3.yOrdinate)
            return [a.point, p1, p2, p3, p4, b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeY)
        p1.y = bb.top - L
        let p2 = Point(xOrdinate: b.xOrdinate, yOrdinate: p1.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    private func cyflPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.x + 2 * L < b.x {
            return [a.point, Point(xOrdinate: a.xOrdinate, yOrdinate: b.yOrdinate), b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeY)
        p1.y = b.y > a.y ? bb.top - L : bb.bottom + L
        let p2 = createNext(p1, Ordinate.typeX)
        p2.x = b.x - L
        let p3 = Point(xOrdinate: p2.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, p3, b.point]
    }

    private func cyfbPoints() -> [Point] {
        let L = PointBuilder.L
        let bb = bounds(fB)
        if a.pointType == SectorBorderType.border && betv(bb.left, bb.right, a.x) {
            a.setXOrdinate(b.xOrdinate)
            return [a.point, b.point]
        }
        if a.y > bb.bottom + L {
            let p1 = createNext(a.point, Ordinate.typeY)
            p1.y = bb.bottom + L
            if a.point.xOrdinate.isMoveable(b.x) { a.point.xOrdinate.position = b.x }
            let p2 = Point(xOrdinate: b.xOrdinate, yOrdinate: p1.yOrdinate)
            return [a.point, p1, p2, b.point]
        }
        if a.x < bb.right + L && a.x > bb.left - L {
            let p1 = createNext(a.point, Ordinate.typeY)
            p1.y = bb.top - L
            let p2 = createNext(p1, Ordinate.typeX)
            p2.x = bb.right + L
            let p3 = createNext(p2, Ordinate.typeY)
            p3.y = bb.bottom + L
            let p4 = Point(xOrdinate: b.xOrdinate, yOrdinate: p3.yOrdinate)
            return [a.point, p1, p2, p3, p4, b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeY)
        p1.y = bb.bottom + L
        let p2 = Point(xOrdinate: b.xOrdinate, yOrdinate: p1.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    // MARK: function (right side) -> function

    private func frflPoints() -> [Point] {
        let L = PointBuilder.L
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = right + L
        let p2 = createNext(p1, Ordinate.typeY)
        p2.y = bottom + L
        let p3 = createNext(p2, Ordinate.typeX)
        p3.x = b.x - L
        let p4 = Point(xOrdinate: p3.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, p3, p4, b.point]
    }

    private func flfrPoints() -> [Point] {
        let ba = bounds(fA), bb = bounds(fB)
        if betv(ba.top, ba.bottom, b.y) {
            let points = [a.point, b.point]
            a.setYOrdinate(b.yOrdinate)
            return points
        } else if betv(bb.top, bb.bottom, a.y) {
            let points = [a.point, b.point]
            b.setYOrdinate(a.yOrdinate)
            return points
        }
        let center = (a.x + b.x) / 2
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = center
        let p2 = Point(xOrdinate: p1.xOrdinate, yOrdinate: b.yOrdinate)
        return [a.point, p1, p2, b.point]
    }

    private func fftPoints() -> [Point] {
        let L = PointBuilder.L
        let ba = bounds(fA), bb = bounds(fB)
        if a.y > b.y - L || b.x < ba.left {
            let p1 = createNext(a.point, Ordinate.typeX)
            if a.y > b.y - L && a.y < bb.bottom && b.x > ba.right {
                p1.x = bb.left - L
            } else {
                p1.x = right + L
            }
            let p2 = createNext(p1, Ordinate.typeY)
            p2.y = b.x < ba.left ? top - L : b.y - L
            let p3 = Point(xOrdinate: b.xOrdinate, yOrdinate: p2.yOrdinate)
            return [a.point, p1, p2, p3, b.point]
        } else if a.x + L < b.x {
            return [a.point, Point(xOrdinate: b.xOrdinate, yOrdinate: a.yOrdinate), b.point]
        }
        let p1 = createNext(a.point, Ordinate.typeX)
        p1.x = right + L
        let p2 = createNext(p1, Ordinate.typeY)
        p2.y = ba.bottom + L
        let p3 = Point(xOrdinate: b.xOrdinate, yOrdinate: p2.yOrdinate)
        return [a.point, p1, p2, p3, b.point]
    }

    private func ffbPoints() -> [Point] {
        let L = PointBuilder.L
        let ba = bounds(fA), bb = bounds(fB)
        if a.y < b.y + L || (a.x > b.x && ba.top - L * 2 < b.y) {
            let p1 = createNext(a.point, Ordinate.typeX)
            if a.y < b.y + L && a.y < bb.bottom && a.y > bb.top && a.x < b.x {
                p1.x = bb.left - L
            } else {
                p1.x = right + L
            }
            let p2 = createNext(p1, Ordinate.typeY)
            p2.y = bottom + L
            let p3 = Point(xOrdinate: b.xOrdinate, yOrdinate: p2.yOrdinate)
            return [a.point, p1, p2, p3, b.point]
        }
        if a.x + L > b.x {
            let p1 = createNext(a.point, Ordinate.typeX)
            p1.x = right + L
            let p2 = createNext(p1, Ordinate.typeY)
            p2.y = bottom + L
            let p3 = Point(xOrdinate: b.xOrdinate, yOrdinate: p2.yOrdinate)
            return [a.point, p1, p2, p3, b.point]
        }
        return [a.point, Point(xOrdinate: b.xOrdinate, yOrdinate: a.yOrdinate), b.point]
    }

    /// Java `createNext(Point, int)`.
    private func createNext(_ point: Point, _ ordinateType: Int) -> Point {
        let res = Point()
        if ordinateType == Ordinate.typeY {
            res.setXOrdinate(point.xOrdinate)
            res.setYOrdinate(Ordinate(type: Ordinate.typeY))
        } else {
            res.setYOrdinate(point.yOrdinate)
            res.setXOrdinate(Ordinate(type: Ordinate.typeX))
        }
        return res
    }
}
