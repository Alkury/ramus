// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.elements.{Ordinate,Point} (model parts).
//
// Arrow geometry is orthogonal: every polyline vertex (`Point`) references one shared x line
// (`Ordinate` TYPE_X) and one shared y line (TYPE_Y). Moving an ordinate moves every point on it,
// which keeps joined/parallel segments of different sectors aligned.

import Foundation

/// Java `Ordinate`: a shared vertical (TYPE_X: an x position) or horizontal (TYPE_Y) line.
public final class Ordinate: CustomStringConvertible {
    public static let typeX = 0
    public static let typeY = 1

    private struct WeakPoint { weak var point: Point? }
    /// Weak (points are owned by their PaintSector; avoids point <-> ordinate retain cycles).
    private var refs: [WeakPoint] = []
    /// Java `getPoints()`.
    public var points: [Point] { refs.compactMap { $0.point } }
    public var position: Double = 0
    public let type: Int
    /// Persistent id (sequence "ordinates__sequence"), -1 until saved.
    public var ordinateId: Int = -1
    private var rec = false

    public init(type: Int) {
        self.type = type
    }

    public func addPoint(_ point: Point) {
        if isPointPresent(point) { return }
        refs.removeAll { $0.point == nil }
        refs.append(WeakPoint(point: point))
    }

    public func removePoint(_ point: Point) { refs.removeAll { $0.point == nil || $0.point === point } }

    public func isPointPresent(_ point: Point) -> Bool { points.contains { $0 === point } }

    /// Java `isMoveable(double)`: every point on the line allows the move.
    public func isMoveable(_ position: Double, ctrlPressed: Bool = false) -> Bool {
        if rec { return true }
        rec = true
        defer { rec = false }
        var res = true
        for p in points where !p.isMoveable(position, type: type, ctrlPressed: ctrlPressed) { res = false }
        return res
    }

    /// Java `replacePoints(Ordinate)`: moves this line's points onto `ordinate`.
    public func replacePoints(_ ordinate: Ordinate) {
        let all = points + ordinate.points
        for p in all {
            if type == Ordinate.typeX {
                if p.xOrdinate === self { p.setXOrdinate(ordinate) }
            } else {
                if p.yOrdinate === self { p.setYOrdinate(ordinate) }
            }
        }
    }

    /// Java `Ordinate.saveToStream`.
    func save(to saver: DataSaver) {
        saver.saveInteger(type)
        saver.saveDouble(position)
    }

    /// Java `Ordinate.loadFromStream`.
    static func load(from loader: DataLoader) -> Ordinate {
        let o = Ordinate(type: loader.readInteger())
        o.position = loader.readDouble()
        return o
    }

    public var description: String { String(position) }
}

/// Java `Point`: a polyline vertex of a `PaintSector` (x and y given by its ordinates).
public final class Point: CustomStringConvertible {
    public static let left = IDEF0Side.left
    public static let right = IDEF0Side.right
    public static let top = IDEF0Side.top
    public static let bottom = IDEF0Side.bottom

    public private(set) var xOrdinate: Ordinate!
    public private(set) var yOrdinate: Ordinate!
    /// Java `type` field: `Ordinate.typeX/typeY` of the segment leaving the point, or -1.
    public var storedType: Int = -1
    public weak var sector: PaintSector?
    private var rec = false

    public init() {}

    public init(xOrdinate: Ordinate, yOrdinate: Ordinate) {
        setXOrdinate(xOrdinate)
        setYOrdinate(yOrdinate)
    }

    public var x: Double {
        get { xOrdinate.position }
        set { xOrdinate.position = newValue }
    }

    public var y: Double {
        get { yOrdinate.position }
        set { yOrdinate.position = newValue }
    }

    /// Java `getPoint()`.
    public var point: FloatPoint { FloatPoint(x, y) }

    public func setXOrdinate(_ o: Ordinate) {
        xOrdinate?.removePoint(self)
        xOrdinate = o
        o.addPoint(self)
    }

    public func setYOrdinate(_ o: Ordinate) {
        yOrdinate?.removePoint(self)
        yOrdinate = o
        o.addPoint(self)
    }

    /// Java `remove()`: detaches from both ordinates.
    public func remove() {
        xOrdinate?.removePoint(self)
        yOrdinate?.removePoint(self)
    }

    private var isStart: Bool { sector.map { $0.point(0) === self } ?? true }
    private var isEnd: Bool { sector.map { $0.point($0.pointCount - 1) === self } ?? false }

    /// Java `getType()`: stored type, or derived from the border the end point lies on.
    public var type: Int {
        if storedType >= 0 { return storedType }
        let t = borderType
        if t >= 0 { return (t == Point.left || t == Point.right) ? Ordinate.typeX : Ordinate.typeY }
        return storedType
    }

    private var borderType: Int {
        guard let s = sector?.sector else { return -1 }
        if isStart { return s.start.borderType }
        if isEnd { return s.end.borderType }
        return -1
    }

    private var pointType: Int {
        guard let s = sector?.sector else { return SectorBorderType.spot }
        if isStart { return s.start.type }
        if isEnd { return s.end.type }
        return SectorBorderType.spot
    }

    /// Java `isMoveable(double, int)`: whether the point (and recursively its ordinate) may move to
    /// `position` along `type` without leaving its box side or reversing a stub.
    public func isMoveable(_ position: Double, type: Int, ctrlPressed: Bool = false) -> Bool {
        if rec { return true }
        if !isMoveablePoint(position, type, ctrlPressed) { return false }
        rec = true
        defer { rec = false }
        return type == Ordinate.typeX ? xOrdinate.isMoveable(position, ctrlPressed: ctrlPressed)
                                      : yOrdinate.isMoveable(position, ctrlPressed: ctrlPressed)
    }

    private func isMoveablePoint(_ position: Double, _ type: Int, _ ctrl: Bool) -> Bool {
        guard sector != nil else { return true }
        switch pointType {
        case SectorBorderType.border: return true
        case SectorBorderType.function: return isMoveableFunctionPoint(position, type, ctrl)
        case SectorBorderType.spot: return isMoveableSpotPoint(position, type)
        default: return false
        }
    }

    /// Java `isMoveableDFDSRow(Function)` (Java read the Ctrl modifier from the MovingArea).
    public func isMoveableDFDSRow(_ function: NFunction?, ctrlPressed: Bool) -> Bool {
        guard ctrlPressed, let f = function else { return false }
        return f.type == FunctionType.dfdsRole && f.owner == nil
    }

    private func isMoveableFunctionPoint(_ position: Double, _ type: Int, _ ctrl: Bool) -> Bool {
        guard let ps = sector, let s = ps.sector else { return true }
        let funType = isStart ? s.start.functionType : s.end.functionType
        guard let fun = isStart ? s.start.function : s.end.function else { return true }
        if isMoveableDFDSRow(fun, ctrlPressed: ctrl) { return true }
        // Java used the IDEF0Object of the MovingArea; its bounds are the function bounds.
        let b = fun.bounds
        if funType == Point.left || funType == Point.right {
            if type == Ordinate.typeY { return position >= b.top && position <= b.bottom }
            if funType == Point.left { return position > ps.point(ps.pointCount - 2).x }
            return position < ps.point(1).x
        } else {
            if type == Ordinate.typeX { return position >= b.left && position <= b.right }
            if funType == Point.top { return position > ps.point(ps.pointCount - 2).y }
            return position < ps.point(ps.pointCount - 2).y
        }
    }

    private func isMoveableSpotPoint(_ position: Double, _ type: Int) -> Bool {
        guard let ps = sector, let s = ps.sector else { return true }
        var i = 1
        while i < ps.pointCount - 1 {
            if ps.point(i) === self { break }
            i += 1
        }
        if i == 1 && type == Ordinate.typeX && s.start.functionType == Point.right && s.start.function != nil {
            return position > ps.startPoint.x
        }
        if i == 1 && type == Ordinate.typeX && s.start.functionType == Point.left && s.start.function != nil {
            return position < ps.startPoint.x
        } else if i == ps.pointCount - 2 && s.end.function != nil {
            if s.end.functionType == Point.left && type == Ordinate.typeX { return position < ps.endPoint.x }
            if s.end.functionType == Point.top && type == Ordinate.typeY { return position < ps.endPoint.y }
            if s.end.functionType == Point.bottom && type == Ordinate.typeY { return position > ps.endPoint.y }
        }
        if type != storedType { return true }
        if ps.isPart { return true }
        if ps.startPoint === self {
            let p = ps.point(1)
            return type == Ordinate.typeX ? (p.x - position) * (p.x - x) > 0 : (p.y - position) * (p.y - y) > 0
        } else if ps.endPoint === self {
            let p = ps.point(ps.pointCount - 2)
            return type == Ordinate.typeX ? (p.x - position) * (p.x - x) > 0 : (p.y - position) * (p.y - y) > 0
        }
        return true
    }

    /// Java `load(MemoryData, SectorPointPersistent)`.
    func load(_ memory: MemoryData, _ p: SectorPointPersistent) {
        xOrdinate = memory.xOrdinate(for: p)
        yOrdinate = memory.yOrdinate(for: p)
        yOrdinate.addPoint(self)
        xOrdinate.addPoint(self)
        storedType = p.pointType
    }

    /// Java `loadFromStreamOld(InputStream, MemoryData, DataPlugin)`.
    func loadOld(_ loader: DataLoader, _ memory: MemoryData) {
        xOrdinate = loader.readOrdinate(memory)
        yOrdinate = loader.readOrdinate(memory)
        yOrdinate.addPoint(self)
        xOrdinate.addPoint(self)
        storedType = loader.readInteger()
        _ = loader.readInteger() // old
        let id = GlobalId.load(from: loader)
        if id.localId >= 0 { _ = loader.readInteger() } // old
    }

    /// Java `saveToStreamOld`.
    func saveOld(_ saver: DataSaver, _ memory: MemoryData) {
        saver.saveOrdinate(xOrdinate, memory)
        saver.saveOrdinate(yOrdinate, memory)
        saver.saveInteger(storedType)
        saver.saveInteger(-1)
        saver.saveInteger(-1)
    }

    /// Java `save(Engine)`: assigns ordinate ids on first save.
    func save(nextOrdinateId: () -> Int) -> SectorPointPersistent {
        let p = SectorPointPersistent()
        if xOrdinate.ordinateId < 0 { xOrdinate.ordinateId = nextOrdinateId() }
        if yOrdinate.ordinateId < 0 { yOrdinate.ordinateId = nextOrdinateId() }
        p.xOrdinateId = xOrdinate.ordinateId
        p.yOrdinateId = yOrdinate.ordinateId
        p.xPosition = xOrdinate.position
        p.yPosition = yOrdinate.position
        p.pointType = storedType
        return p
    }

    /// Java `getPins()`: the one or two pins (segments) touching this point in its sector.
    func pins() -> [PaintSector.Pin] {
        guard let ps = sector else { return [] }
        guard let pos = (0..<ps.pointCount).first(where: { ps.point($0) === self }) else { return [] }
        if pos == 0 { return [ps.pin(0)] }
        if pos == ps.pinCount { return [ps.pin(pos - 1)] }
        return [ps.pin(pos - 1), ps.pin(pos)]
    }

    /// Java `Point.equals(Object)`: two points are equal when they share both ordinates (Ordinate
    /// does not override equals, so the ordinates are compared by identity).
    public func isSame(as other: Point) -> Bool { xOrdinate === other.xOrdinate && yOrdinate === other.yOrdinate }

    /// Java `getAllPins()`: pins of all points equal to this one (Java `equals`: same x and y
    /// ordinates), i.e. of every sector meeting at this point.
    public func allPins() -> [PaintSector.Pin] {
        xOrdinate.points.filter { $0.isSame(as: self) }.flatMap { $0.pins() }
    }

    private func pins(ofType pinType: Int) -> [PaintSector.Pin] { allPins().filter { $0.type == pinType } }

    /// Java `getPointWayType(int)`.
    public func pointWayType(_ pinType: Int) -> Int {
        let pins = pins(ofType: pinType == PaintSector.pinTypeY ? PaintSector.pinTypeX : PaintSector.pinTypeY)
        guard let first = pins.first else { return -1 }
        for p in pins.dropFirst() where p.wayType != first.wayType { return -1 }
        return first.wayType
    }

    private var tmpType = -1

    /// Java `isCanConnected(double, double, int)`: pin type a new segment towards (x, y) would use, or -1.
    private func canConnect(_ x: Double, _ y: Double, _ pinType: Int) -> Int {
        let pins = pins(ofType: pinType)
        let t: Int
        if pinType == PaintSector.pinTypeY {
            t = y < self.y ? IDEF0Side.top : IDEF0Side.bottom
        } else {
            t = x < self.x ? IDEF0Side.left : IDEF0Side.right
        }
        for p in pins where p.enterWay(self) == t { return -1 }
        tmpType = t
        return pinType
    }

    private func canConnect(_ x: Double, _ y: Double, _ pinType: Int, startPoint: Bool) -> Int {
        let pins = pins(ofType: pinType)
        var res = canConnect(x, y, pinType)
        if res != -1 {
            if !startPoint { tmpType = IDEF0Side.opposite(tmpType) }
            if let pin = pins.first, tmpType != pin.wayType { res = -1 }
        }
        return res
    }

    /// Java `isCanConnected(double, double, boolean)`.
    public func isCanConnected(_ x: Double, _ y: Double, startPoint: Bool) -> Int {
        if abs(y - self.y) > abs(x - self.x) {
            let r = canConnect(x, y, PaintSector.pinTypeY, startPoint: startPoint)
            return r == -1 ? canConnect(x, y, PaintSector.pinTypeX, startPoint: startPoint) : r
        }
        let r = canConnect(x, y, PaintSector.pinTypeX, startPoint: startPoint)
        return r == -1 ? canConnect(x, y, PaintSector.pinTypeY, startPoint: startPoint) : r
    }

    /// Java `isCanConnected(double, double)`.
    public func isCanConnected(_ ox: Double, _ oy: Double) -> Int {
        let r = canConnect(ox, oy, PaintSector.pinTypeX)
        return r == -1 ? canConnect(ox, oy, PaintSector.pinTypeY) : r
    }

    public var description: String { "[\(xOrdinate?.description ?? "nil"), \(yOrdinate?.description ?? "nil")]" }
}
