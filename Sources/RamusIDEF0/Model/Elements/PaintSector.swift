// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.elements.PaintSector (model/topology parts:
// points, pins, tilde position, tunnels, arrowheads, label placement state, load/save, split/join,
// removal) and the geometric entry of PointBuilder.
//
// VISUAL: painting (`paint`, `Pin.paint`, `drawSelStart/End`, `ArrowPainter.*`, `getTildaOPoint`
// needs label size in screen units), hit-testing (`isOnMe`, `Pin.isOnMe/isNearStart/isNearEnd/
// isNearPinStart/isNearPinEnd`), interactive moving (`Pin.move`, `Pin.onEndMove`, `setStart/setEnd`
// with PointBuilder routing, `regeneratePoints`), selection state (`selStart/selEnd`), label text
// layout (`MovingLabel`/`DFDSMovingLabel` sizing, `resetBoundsX`) and WayStroke/ArrowedStroke
// rendering are left to the Visual layer.

import Foundation
import RamusCore

/// Replaces `MovingLabel` as far as the model is concerned: where an arrow's name is drawn.
public struct SectorLabel: Hashable {
    /// Label rectangle in diagram coordinates.
    public var bounds: FRectangle
    /// Java `MovingLabel.isTransparent()` (no background fill).
    public var isTransparent: Bool
    /// True when the label was created from scratch (Java `createText()` placed it at the tilde
    /// point and let MovingLabel compute the size): the Visual layer must measure the text and set
    /// `bounds.width/height`.
    public var needsLayout: Bool

    public init(bounds: FRectangle, isTransparent: Bool = false, needsLayout: Bool = false) {
        self.bounds = bounds
        self.isTransparent = isTransparent
        self.needsLayout = needsLayout
    }
}

/// Arrowhead drawn at the end of a sector (Java `Pin.paint` -> `ArrowPainter.paintArrowEnd`).
public struct ArrowHead: Hashable {
    /// Direction the arrow points to, as the side it enters (`IDEF0Side`): e.g. `left` = the arrow
    /// enters a box through its LEFT side (points to the right on screen); see `ArrowPainter`.
    public var side: Int
}

/// Java `PaintSector`: the drawn polyline of one `NSector` on its diagram.
public final class PaintSector {
    public static let pinTypeX = Ordinate.typeX
    public static let pinTypeY = Ordinate.typeY
    /// Java `LINE_WIDTH`, `LINE_MIN_LENGTH`, `LINE_SEL_LENGTH` (model units).
    public static let lineWidth: Double = 2
    public static let lineMinLength: Double = 6
    public static let lineSelLength: Double = 11

    /// Java `PointBuilder`: routes an orthogonal polyline between two end points. Defaults to the
    /// full port in Visual/PointBuilder.swift (`defaultPointBuilder` is the old one-bend fallback).
    nonisolated(unsafe) public static var pointBuilder: (Point, Point, NSector) -> [Point] = PointBuilder.build

    public static func defaultPointBuilder(_ a: Point, _ b: Point, _ sector: NSector) -> [Point] {
        if a.xOrdinate === b.xOrdinate || a.yOrdinate === b.yOrdinate { return [a, b] }
        // One bend: leave `a` horizontally when it sits on a LEFT/RIGHT side, else vertically.
        let fType = sector.start.function != nil ? sector.start.functionType : IDEF0Side.opposite(sector.start.borderType)
        let horizontal = fType == IDEF0Side.left || fType == IDEF0Side.right || fType < 0
        let m = horizontal ? Point(xOrdinate: b.xOrdinate, yOrdinate: a.yOrdinate)
                           : Point(xOrdinate: a.xOrdinate, yOrdinate: b.yOrdinate)
        return [a, m, b]
    }

    public internal(set) var sector: NSector!
    public internal(set) var points: [Point] = []
    /// Java `showTilda`: draw a "~" squiggle linking the label to the arrow.
    public var showTilda = false
    /// Java `TildaPos.pos`: relative position (0...1) along the polyline of the tilde/label anchor.
    public var tildaPos: Double = 0.5
    /// Java `text` (MovingLabel); nil = no label drawn for this sector.
    public var label: SectorLabel?
    public var stroke: StrokeSpec = IDEF0Defaults.arrowStroke
    public var font: FontSpec = IDEF0Defaults.arrowFont
    public var color: RGBA = IDEF0Defaults.arrowColor
    /// Replaces `movingArea.getRefactor()`.
    public weak var refactor: SectorRefactor?
    /// Java `selStart/selEnd`: set by hit-testing (Visual layer) when the pointer is near the
    /// grab zone of the arrow's first / last segment.
    public var selStart = false
    public var selEnd = false

    public init(refactor: SectorRefactor? = nil) {
        self.refactor = refactor
    }

    /// Java `PaintSector(Sector, Point, Point, MovingArea)`.
    public convenience init(sector: NSector, a: Point, b: Point, refactor: SectorRefactor?) {
        self.init(refactor: refactor)
        self.sector = sector
        points = PaintSector.pointBuilder(a, b, sector)
        setSectorPoints()
        createTexts()
        loadVisuals()
    }

    // MARK: points & pins

    public var pointCount: Int { points.count }
    public func point(_ i: Int) -> Point { points[i] }
    public var startPoint: Point { points[0] }
    public var endPoint: Point { points[points.count - 1] }
    /// Polyline as plain coordinates.
    public var polyline: [FloatPoint] { points.map { $0.point } }

    public var pinCount: Int { max(0, points.count - 1) }
    public func pin(_ i: Int) -> Pin { Pin(sector: self, startPoint: i) }
    public var firstPin: Pin { pin(0) }
    public var lastPin: Pin { pin(pinCount - 1) }

    func setSectorPoints() { for p in points { p.sector = self } }

    /// Java `setPoints(Point[])`.
    public func setPoints(_ points: [Point]) {
        self.points = points
        setSectorPoints()
    }

    /// Java `Pin`: one straight segment `points[startPoint] -> points[startPoint + 1]`.
    public struct Pin: Equatable {
        public let sector: PaintSector
        public let startPoint: Int

        public var start: Point { sector.points[startPoint] }
        public var end: Point { sector.points[startPoint + 1] }

        /// Java `getType()`: `pinTypeX` (horizontal, shared y ordinate) or `pinTypeY` (vertical).
        public var type: Int { start.yOrdinate === end.yOrdinate ? PaintSector.pinTypeX : PaintSector.pinTypeY }

        /// Java `getLength()`.
        public var length: Double {
            type == PaintSector.pinTypeX ? abs(start.x - end.x) : abs(start.y - end.y)
        }

        /// Java `getWayType()`: direction of travel (`IDEF0Side`).
        public var wayType: Int {
            if type == PaintSector.pinTypeX { return start.x < end.x ? IDEF0Side.right : IDEF0Side.left }
            return start.y < end.y ? IDEF0Side.bottom : IDEF0Side.top
        }

        public var isFirst: Bool { startPoint == 0 }
        public var isEnd: Bool { startPoint == sector.points.count - 2 }
        public var pos: Int { startPoint }
        public var next: Pin { sector.pin(startPoint + 1) }
        public var prev: Pin { sector.pin(startPoint - 1) }

        /// Java `getEnterWay(Point)`.
        public func enterWay(_ point: Point) -> Int { start.isSame(as: point) ? wayType : IDEF0Side.opposite(wayType) }

        /// Java `getOrdinate()`: the shared line of this segment.
        public var ordinate: Ordinate { type == Ordinate.typeX ? start.yOrdinate : start.xOrdinate }
        /// Java `getPOrdinate()`.
        public var pOrdinate: Ordinate { type == Ordinate.typeX ? end.xOrdinate : end.yOrdinate }

        /// Java `isHaveOpposite(boolean)`.
        public func isHaveOpposite(_ first: Bool) -> Bool {
            guard let r = sector.refactor else { return false }
            let t = wayType
            if first, let c = sector.startCrosspoint {
                return r.opposite(sector, c).contains { $0.lastPin.wayType == t }
            }
            if !first, let c = sector.endCrosspoint {
                return r.opposite(sector, c).contains { $0.firstPin.wayType == t }
            }
            return false
        }

        public static func == (a: Pin, b: Pin) -> Bool { a.sector === b.sector && a.startPoint == b.startPoint }
    }

    /// Java `getStart()`: crosspoint at the start (nil if none).
    public var startCrosspoint: NCrosspoint? { sector.start.crosspoint }
    /// Java `getEnd()`.
    public var endCrosspoint: NCrosspoint? { sector.end.crosspoint }
    /// Java `getFunction()`: the diagram's function.
    public var function: NFunction? { sector.function }
    /// Java `getStream()`.
    public var stream: NStream? { sector.stream }

    /// Java `isPart()`: a stub (one end free).
    public var isPart: Bool { startCrosspoint == nil || endCrosspoint == nil }

    /// Java `getLength()`.
    public var length: Double { (0..<pinCount).reduce(0) { $0 + pin($1).length } }

    // MARK: tilde / label anchor

    /// Java `TildaPos.getPoint()`: anchor point on the polyline at `tildaPos`.
    public var tildaPoint: FloatPoint {
        guard pinCount > 0 else { return points.first?.point ?? FloatPoint() }
        var pos = tildaPos * length
        var pin = self.pin(0)
        for i in 0..<pinCount {
            let pLength = self.pin(i).length
            if pLength >= pos {
                pin = self.pin(i)
                break
            } else {
                pos -= pLength
            }
        }
        var res = FloatPoint(pin.start.x, pin.start.y)
        if pin.type == PaintSector.pinTypeX {
            res.addX(pin.start.x < pin.end.x ? pos : -pos)
        } else {
            res.addY(pin.start.y < pin.end.y ? pos : -pos)
        }
        return res
    }

    /// Java `TildaPos.setPos(double x, double y)` for a point on pin `pin`.
    public func setTildaPos(onPin pin: Pin, x: Double, y: Double) {
        var pos = 0.0
        for i in 0..<pinCount where pin.pos > i { pos += self.pin(i).length }
        pos += pin.type == PaintSector.pinTypeX ? abs(pin.start.x - x) : abs(pin.start.y - y)
        let l = length
        tildaPos = l == 0 ? 0 : pos / l
    }

    /// Java `setTildaPos(double, double)` (after hit-testing): moves the label of the connected
    /// sectors to this one and shows the tilde; returns the sectors to save.
    /// VISUAL: Java found `pin` with `isOnMe(x, y)`.
    @discardableResult
    public func setTildaPos(onPin pin: Pin, x: Double, y: Double, connected: Bool) -> [PaintSector] {
        setTildaPos(onPin: pin, x: x, y: y)
        var toSave: [PaintSector] = [self]
        setShowTilda(true)
        if connected {
            for s in connectedSectors() where s.label != nil && s !== self {
                label = s.label
                s.label = nil
                s.showTilda = false
                if !toSave.contains(where: { $0 === s }) { toSave.append(s) }
            }
        }
        return toSave
    }

    /// Java `setShowTilda(boolean)`.
    public func setShowTilda(_ show: Bool) {
        showTilda = show
        sector?.isShowText = true
    }

    // MARK: arrowheads, tunnels, links

    /// Arrowhead at the end of this sector (Java `Pin.paint` logic for the last pin), or nil.
    public var endArrowHead: ArrowHead? {
        let end = sector.end!
        if end.function != nil { return ArrowHead(side: end.functionType) }
        if end.borderType >= 0 { return ArrowHead(side: IDEF0Side.opposite(end.borderType)) }
        if endCrosspoint == nil {
            var borderType = sector.start.borderType
            if borderType < 0 { borderType = IDEF0Side.opposite(sector.start.functionType) }
            return ArrowHead(side: borderType)
        }
        return nil
    }

    /// Java `getVectorType(int)`: outward direction of a sector end (`IDEF0Side`).
    public func vectorType(start: Bool) -> Int {
        let b = start ? sector.start! : sector.end!
        if b.function != nil { return b.functionType }
        return IDEF0Side.opposite(b.borderType)
    }

    private func tunnelType(_ border: NSectorBorder, _ crosspoint: NCrosspoint?) -> Int {
        guard crosspoint != nil else { return CrosspointConstants.tunnelNone }
        var res = border.tunnelType
        if let function = sector.function {
            let parent = function.parentRow
            if parent == nil || parent!.description == IDEF0Plugin.F_BASE_FUNCTIONS {
                if border.borderType >= 0 { res = CrosspointConstants.tunnelNone }
            }
        }
        if res != CrosspointConstants.tunnelNone, let f = border.function,
           f.childCount == 0 || f.type == FunctionType.dfdsRole {
            res = CrosspointConstants.tunnelNone
        }
        return res
    }

    /// Java `getStartTunnelType()` (`CrosspointConstants.tunnel*`): `tunnelHard` = round brackets,
    /// `tunnelSoft`/`tunnelSimpleSoft` = soft tunnel drawn at the start point.
    public var startTunnelType: Int { tunnelType(sector.start, startCrosspoint) }

    /// Java `getEndTunnelType()`.
    public var endTunnelType: Int { tunnelType(sector.end, endCrosspoint) }

    /// Java `paint` TUNNEL_NONE branch: a boundary arrow connected to an arrow of a *non-parent*
    /// diagram is labelled with a link (`ArrowPainter.paintLink`). Returns (inner, outer) functions.
    public func boundaryLink(start: Bool) -> (inner: NFunction, outer: NFunction?)? {
        let border = start ? sector.start! : sector.end!
        guard (start ? startTunnelType : endTunnelType) == CrosspointConstants.tunnelNone,
              border.borderType >= 0, let c = start ? startCrosspoint : endCrosspoint, c.isOneInOut else { return nil }
        let outer: NFunction?, inner: NFunction?
        if start {
            outer = c.inSector?.function
            inner = c.outSector?.function
        } else {
            outer = c.outSector?.function
            inner = c.inSector?.function
        }
        guard let i = inner, let p = i.parent as? NFunction else { return nil }
        if let o = outer, p == o { return nil }
        return (i, outer)
    }

    // MARK: label text

    /// Java `MovingLabel.getText()`: alternative text, else the sector (stream) name.
    public var labelText: String {
        let s = sector.alternativeText
        return s.isEmpty ? (sector.name ?? "") : s
    }

    /// Java `isShowText()`.
    public var isShowText: Bool { sector.isShowText }
    public var alternativeText: String { sector.alternativeText }

    /// Java `setAlternativeText(String)` ("" clears).
    public func setAlternativeText(_ text: String) { sector.setAlternativeText(text.isEmpty ? nil : text) }

    /// Java `createText()`: creates a label at the tilde point if the sector shows text.
    func createText() {
        guard isShowText else { return }
        if sector.stream == nil && alternativeText.isEmpty { return }
        // VISUAL: DFDSMovingLabel for DFDS diagrams; size computed from the text.
        label = SectorLabel(bounds: FRectangle(x: tildaPoint.x, y: tildaPoint.y, width: 0, height: 0),
                            isTransparent: false, needsLayout: true)
    }

    /// Java `getConnectedSector(HashSet)`: the sectors sharing one label with this one.
    func connectedSectors() -> [PaintSector] {
        if sector.isShowText && !sector.alternativeText.isEmpty { return [self] }
        guard let r = refactor else { return [self] }
        var z: [PaintSector] = []
        r.streamedSectors(self, &z)
        return z.filter { $0.sector.alternativeText.isEmpty }
    }

    /// Java `createTexts()` / `createTexts(HashSet)`: makes sure exactly one sector of a group of
    /// streamed sectors carries the label.
    public func createTexts(_ processed: inout [PaintSector]) {
        if processed.contains(where: { $0 === self }) { return }
        let v = connectedSectors()
        for s in v where !processed.contains(where: { $0 === s }) { processed.append(s) }
        let haveText = (isShowText && label != nil) || v.contains { $0.label != nil }
        if !haveText {
            createText()
        } else {
            let strs = PaintSector.sorted(v)
            var j = strs.count - 1
            while j >= 0 {
                if strs[j].label != nil {
                    // VISUAL: Java called text.resetBoundsX() here.
                    var k = j - 1
                    while k >= 0 {
                        strs[k].label = nil
                        k -= 1
                    }
                }
                j -= 1
            }
        }
    }

    public func createTexts() {
        var processed: [PaintSector] = []
        createTexts(&processed)
    }

    /// Java `toArray(HashSet)`: sorted by sector element id.
    static func sorted(_ v: [PaintSector]) -> [PaintSector] {
        v.sorted { ($0.sector?.elementId ?? Int.min) < ($1.sector?.elementId ?? Int.min) }
    }

    // MARK: visuals

    private static let strokeBasic = "basic", strokeWay = "way", strokeArrowed = "arrowed"

    /// Java `loadVisuals()`: explicit SectorPersistent fields, else the legacy blob, else defaults.
    public func loadVisuals() {
        let state = sector.visualState
        if state.strokeKind != nil {
            loadVisualsFromFields(state)
            return
        }
        let bs = sector.visualAttributes
        if bs.isEmpty {
            stroke = IDEF0Defaults.arrowStroke
            return
        }
        let memory = MemoryData()
        let loader = DataLoader(bs)
        stroke = loader.readStroke(memory)
        if let f = loader.readFont(memory) { font = f }
        if let c = loader.readColor(memory) { color = c }
    }

    private func loadVisualsFromFields(_ state: SectorPersistent) {
        switch state.strokeKind {
        case PaintSector.strokeBasic?:
            let dash = state.strokeDash.flatMap { s -> [Double]? in
                s.isEmpty ? nil : s.split(separator: ",").compactMap { Double(String($0)) }
            }
            stroke = .basic(width: state.strokeWidth ?? 1, endCap: state.strokeEndCap ?? 2,
                            lineJoin: state.strokeLineJoin ?? 0, miterLimit: state.strokeMiterLimit ?? 10,
                            dash: dash, dashPhase: state.strokeDashPhase ?? 0)
        case PaintSector.strokeWay?:
            stroke = .way(type: state.strokeType ?? 0)
        case PaintSector.strokeArrowed?:
            stroke = .arrowed(type: state.strokeType ?? 0)
        default:
            break
        }
        if let name = state.fontName {
            font = FontSpec(name: name, style: state.fontStyle ?? FontSpec.plain, size: state.fontSize ?? 12)
        }
        if let c = state.color { color = RGBA(argb: c) }
    }

    /// Java `saveVisual()`: writes stroke/font/colour into the explicit SectorPersistent fields.
    public func saveVisual() {
        let state = SectorPersistent()
        switch stroke {
        case .basic(let w, let cap, let join, let ml, let dash, let dp):
            state.strokeKind = PaintSector.strokeBasic
            state.strokeWidth = Double(Float(w))
            state.strokeEndCap = cap
            state.strokeLineJoin = join
            state.strokeDashPhase = Double(Float(dp))
            state.strokeMiterLimit = Double(Float(ml))
            state.strokeDash = dash.flatMap { $0.isEmpty ? nil : $0.map { String(Float($0)) }.joined(separator: ",") }
        case .way(let t):
            state.strokeKind = PaintSector.strokeWay
            state.strokeType = t
        case .arrowed(let t):
            state.strokeKind = PaintSector.strokeArrowed
            state.strokeType = t
        }
        state.fontName = font.name
        state.fontStyle = font.style
        state.fontSize = font.size
        state.color = color.argb
        sector.setVisualState(state)
    }

    /// Java `copyVisual(int)`.
    public func copyVisual(_ type: Int) {
        saveVisual()
        sector.copyVisual(type)
        refactor?.sectors.forEach { $0.loadVisuals() }
    }

    /// Java `setLookForChildrens()`.
    public func setLookForChildrens() { copyVisual(SectorVisualCopy.added) }

    // MARK: load / save

    /// Java `loadFromSector(...)` (format >= 2: SectorPointPersistent + SectorPropertiesPersistent).
    static func load(from sector: NSector, memory: MemoryData, refactor: SectorRefactor?) -> PaintSector {
        let ps = PaintSector(refactor: refactor)
        ps.sector = sector
        let spp = sector.sectorProperties
        ps.showTilda = spp.showTilda == 1
        ps.points = sector.sectorPointPersistents.map { p in
            let point = Point()
            point.load(memory, p)
            return point
        }
        ps.loadVisuals()
        ps.setSectorPoints()
        if spp.showText == 0 {
            ps.label = nil
        } else {
            ps.createText()
            if ps.label != nil {
                ps.label = SectorLabel(bounds: FRectangle(spp.textX, spp.textY, spp.textWidth, spp.textHieght),
                                       isTransparent: spp.transparent == 1)
                if ps.showTilda { ps.tildaPos = spp.tildaPos }
            }
        }
        return ps
    }

    /// Java `loadFromStreamOld(...)` (format 1: sector paint records inside F_VISUAL_DATA).
    static func loadOld(_ loader: DataLoader, memory: MemoryData, dataPlugin: NDataPlugin,
                        refactor: SectorRefactor?, newId: GlobalId? = nil) -> PaintSector? {
        let ps = PaintSector(refactor: refactor)
        _ = loader.readString()
        _ = loader.readString()
        ps.showTilda = loader.readBoolean()
        let l = loader.readInteger()
        var pts: [Point] = []
        for _ in 0..<max(0, l) {
            let p = Point()
            p.loadOld(loader, memory)
            pts.append(p)
        }
        ps.points = pts
        var id = GlobalId.load(from: loader)
        if let n = newId { id = n }
        guard let sector = dataPlugin.findSector(globalId: id) else {
            if !loader.readBoolean() {
                _ = loader.readFRectangle()
                _ = loader.readBoolean()
                if ps.showTilda { _ = loader.readDouble() }
            }
            for p in pts { p.remove() }
            return nil
        }
        ps.sector = sector
        ps.loadVisuals()
        ps.setSectorPoints()
        if loader.readBoolean() {
            ps.label = nil
        } else {
            ps.createText()
            if ps.label == nil {
                _ = loader.readFRectangle()
                _ = loader.readBoolean()
                if ps.showTilda { _ = loader.readDouble() }
            } else {
                let bounds = loader.readFRectangle()
                let transparent = loader.readBoolean()
                ps.label = SectorLabel(bounds: bounds, isTransparent: transparent)
                if ps.showTilda { ps.tildaPos = loader.readDouble() }
            }
        }
        return ps
    }

    /// Java `PaintSector.save(PaintSector, MemoryData, Engine)`: writes points and properties.
    public static func save(_ ps: PaintSector, engine: Engine) {
        let spp = SectorPropertiesPersistent()
        spp.showTilda = ps.showTilda ? 1 : 0
        ps.sector.sectorPointPersistents = ps.points.map { $0.save(nextOrdinateId: { IDEF0Plugin.nextOrdinateId(engine) }) }
        if let label = ps.label {
            spp.showText = 1
            spp.textX = label.bounds.x
            spp.textY = label.bounds.y
            spp.textWidth = label.bounds.width
            spp.textHieght = label.bounds.height
            spp.transparent = label.isTransparent ? 1 : 0
            spp.showTilda = ps.showTilda ? 1 : 0
            if ps.showTilda { spp.tildaPos = ps.tildaPos }
        } else {
            spp.showText = 0
        }
        if ps.sector.createState >= 0 { ps.sector.setCreateState(-1, pos: 0) }
        ps.sector.sectorProperties = spp
    }

    // MARK: topology editing

    /// Java `joinSector(PaintSector)`: appends `other` (which starts at this sector's end crosspoint).
    public func joinSector(_ other: PaintSector) {
        let less = lastPin.type == other.pin(0).type ? 2 : 1
        var pts = Array(points[0..<(points.count - less + 1)])
        pts.append(contentsOf: other.points[1...])
        let oldEnd = endPoint
        points = pts
        sector.joinSector(other.sector)
        if less == 2 {
            oldEnd.remove()
            other.startPoint.remove()
        } else {
            other.startPoint.remove()
        }
        setSectorPoints()
        refactor?.removeSector(other)
    }

    /// Java `PaintSector.SplitSectorType`.
    public struct SplitSectorType {
        public let paintSector: PaintSector
        public let type: Int
    }

    /// Java `splitSector(Pin, FloatPoint, double, double, double, double, boolean)`: splits this
    /// sector at `point` on `pin`; the new sector continues to the old end.
    public func splitSector(pin: Pin, point: FloatPoint, opX: Double, opY: Double, startPoint: Bool) -> SplitSectorType {
        let start = pin.pos
        var nstart = false
        let pinType = pin.type
        let newSector = PaintSector(refactor: refactor)
        saveVisual()
        newSector.sector = sector.splitSector()
        newSector.loadVisuals()
        let p = Point()
        let p2 = Point()
        p.sector = self
        p2.sector = newSector
        var cross: Point?
        func near(_ a: Double, _ c: Double) -> Bool { c > a - PaintSector.lineSelLength && c < a + PaintSector.lineSelLength }
        if (pinType == PaintSector.pinTypeY ? near(pin.start.y, point.y) : near(pin.start.x, point.x)) && start > 0 {
            nstart = true
            cross = pin.start
        } else if (pinType == PaintSector.pinTypeY ? near(pin.end.y, point.y) : near(pin.end.x, point.x))
                    && start < pinCount - 1 {
            cross = pin.end
            nstart = false
        }
        var moreLengthM = 2
        var moreLengthN = 2
        var ct = cross.map { $0.isCanConnected(opX, opY, startPoint: startPoint) } ?? -1
        if ct != -1 {
            var st = start
            if nstart {
                moreLengthM = 1
                moreLengthN = 2
            } else {
                moreLengthM = 2
                moreLengthN = 1
                st = start + 1
            }
            p.setXOrdinate(points[st].xOrdinate)
            p.setYOrdinate(points[st].yOrdinate)
            p.storedType = points[st].type
            p2.setXOrdinate(p.xOrdinate)
            p2.setYOrdinate(p.yOrdinate)
            p2.storedType = self.pin(st).type
            points[st].remove()
        } else {
            if pinType == Ordinate.typeY {
                p.setXOrdinate(points[start].xOrdinate)
                p.setYOrdinate(Ordinate(type: Ordinate.typeY))
                p.y = point.y
                p.storedType = Ordinate.typeY
                p2.storedType = Ordinate.typeY
            } else {
                p.setYOrdinate(points[start].yOrdinate)
                p.setXOrdinate(Ordinate(type: Ordinate.typeX))
                p.x = point.x
                p.storedType = Ordinate.typeX
                p2.storedType = Ordinate.typeX
            }
        }
        p2.setXOrdinate(p.xOrdinate)
        p2.setYOrdinate(p.yOrdinate)
        var tmp: [Point] = Array(points[0...start])
        if moreLengthM == 1 { tmp[start] = p } else { tmp.append(p) }
        let n2 = points.count - start - 2 + moreLengthN
        var tmp2 = [Point](repeating: p2, count: n2)
        var i = points.count - 1
        while i - start - 2 + moreLengthN > 0 {
            tmp2[i - start - 2 + moreLengthN] = points[i]
            i -= 1
        }
        tmp2[0] = p2
        points = tmp
        newSector.points = tmp2
        newSector.setSectorPoints()
        setSectorPoints()
        if ct == -1 { ct = newSector.startPoint.type == Ordinate.typeX ? Ordinate.typeY : Ordinate.typeX }
        return SplitSectorType(paintSector: newSector, type: ct)
    }

    /// Java `removeAther(Crosspoint)`: after detaching from `point`, prunes added rows of parent
    /// arrows and joins a remaining plain bend.
    func removeOther(_ point: NCrosspoint?) {
        guard let point = point else { return }
        let del = stream?.added ?? []
        if !point.isDLevel {
            sector.removeFromParent(del, start: !point.isIn(sector))
        }
        if point.isRemoveable, let r = refactor {
            guard let s = r.sectors.first(where: { point.isIn($0.sector) }) else { return }
            if let o = r.opposite(s, point).first { s.joinSector(o) }
            s.createTexts()
        }
    }

    /// Java `remove()`: removes this arrow branch (and dependent stubs) from the diagram + model.
    public func remove() {
        var others: [NSector] = []
        if let start = startCrosspoint {
            for s in start.ins + start.outs where s !== sector { others.append(s) }
        }
        if let end = endCrosspoint {
            for s in end.ins + end.outs where s !== sector { others.append(s) }
        }
        var resRemove: [PaintSector] = []
        removed(sector, &resRemove)
        if !resRemove.contains(where: { $0 === self }) { resRemove.append(self) }
        for ps in resRemove { ps.removeX() }
        if let dp = refactor?.dataPlugin {
            for s in others { SectorRefactor.fixOwners(s, dp) }
        }
    }

    private func removed(_ sector: NSector, _ res: inout [PaintSector]) {
        guard let ps = refactor?.paintSector(for: sector), !res.contains(where: { $0 === ps }) else { return }
        res.append(ps)
        if let c = sector.start.crosspoint, c.isOne(sector) {
            for s in c.ins { removed(s, &res) }
        }
        if let c = sector.end.crosspoint, c.isOne(sector) {
            for s in c.outs { removed(s, &res) }
        }
    }

    private var removing = false

    private func removeX() {
        if removing { return }
        removing = true
        for p in points { p.remove() }
        refactor?.removeSector(self)
        let start = startCrosspoint
        let end = endCrosspoint
        sector.remove()
        sector.clearMe()
        removeOther(start)
        removeOther(end)
    }

    /// Java `tryRemovePin(MovingArea)`: removes a zero-length jog (two consecutive points the
    /// `isSame` predicate considers equal — Java `movingArea.isSame`).
    @discardableResult
    public func tryRemovePin(isSame: (Point, Point) -> Bool) -> Bool {
        var i = 2
        while i < points.count - 1 {
            if isSame(points[i - 1], points[i]) {
                if pin(i - 2).type == Ordinate.typeY {
                    points[i - 2].xOrdinate.replacePoints(points[i + 1].xOrdinate)
                } else {
                    points[i - 2].yOrdinate.replacePoints(points[i + 1].yOrdinate)
                }
                points[i - 1].remove()
                points[i].remove()
                points.removeSubrange((i - 1)...i)
                return true
            }
            i += 1
        }
        return false
    }

    /// Java `getOrdinateConnectedSectors()`: sectors sharing an ordinate with this one.
    public func ordinateConnectedSectors() -> [PaintSector] {
        var ordinates: [Ordinate] = []
        for p in points {
            if !ordinates.contains(where: { $0 === p.xOrdinate }) { ordinates.append(p.xOrdinate) }
            if !ordinates.contains(where: { $0 === p.yOrdinate }) { ordinates.append(p.yOrdinate) }
        }
        var res: [PaintSector] = []
        for o in ordinates {
            for p in o.points {
                if let s = p.sector, !res.contains(where: { $0 === s }) { res.append(s) }
            }
        }
        return res
    }

    /// Java `savePointOrdinates()`: saves every sector sharing an ordinate with this one.
    public func savePointOrdinates(engine: Engine) {
        for ps in ordinateConnectedSectors() { PaintSector.save(ps, engine: engine) }
    }

    // MARK: streams

    /// Java `setRows(Row[])`.
    public func setRows(_ rows: [AbstractRow]) { sector.setRows(rows) }

    /// Java `setStream(Stream, ReplaceStreamType)` (clones empty-named streams).
    public func setStream(_ stream: NStream?, type: ReplaceStreamType) {
        guard let dp = refactor?.dataPlugin else { return }
        sector.setStream(SectorRefactor.cloneStream(stream, dp), type: type)
    }

    /// Java `setCorrectRows()`.
    public func setCorrectRows() {
        if let s = sector.stream {
            setRows(s.added)
            return
        }
        guard let dp = refactor?.dataPlugin else { return }
        var sectors = startCrosspoint?.opposite(sector) ?? []
        if sectors.isEmpty { sectors = endCrosspoint?.opposite(sector) ?? [] }
        if let first = sectors.first, let st = first.stream {
            sector.setStream(SectorRefactor.cloneStream(st, dp), type: .children)
        }
    }
}
