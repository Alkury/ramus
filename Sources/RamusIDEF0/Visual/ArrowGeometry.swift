// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.elements.ArrowPainter (geometry of
// arrowheads, rounded bends, tunnels, tildes and links), PaintSector.paint / Pin.paint, and the
// visual constants of MovingArea / PaintSector.
//
// Everything is expressed in *diagram units* (Java "double ordinates": 1 unit = 1 px at 100 % zoom).
// Java converted every coordinate with `getIDoubleOrdinate` (× zoom) but did NOT scale stroke
// widths (BasicStroke widths are device pixels); the canvas should do the same.

import Foundation

/// Java visual constants (Options defaults).
public enum VisualConstants {
    /// `ArrowPainter.ARROW_WIDTH` (Options "ARROW_WIDTH", 3): half width of an arrowhead.
    nonisolated(unsafe) public static var arrowWidth: Double = 3
    /// `ArrowPainter.ARROW_HEIGHT` (8): arrowhead length.
    nonisolated(unsafe) public static var arrowHeight: Double = 8
    /// `ArrowPainter.TILDA_WIDTH` (3): amplitude of the squiggle zig-zag.
    nonisolated(unsafe) public static var tildaWidth: Double = 3
    /// `ArrowPainter.TUNNEL_LENGTH` (11).
    nonisolated(unsafe) public static var tunnelLength: Double = 11
    /// `ArrowPainter.TUNNEL_WIDTH` (2).
    nonisolated(unsafe) public static var tunnelWidth: Double = 2
    /// `ArrowPainter.ARROW_ROTATE_WIDTH` (5): radius of the rounded bends.
    nonisolated(unsafe) public static var arrowRotateWidth: Double = 5
    /// `MovingArea.BORDER_WIDTH` (Options "MOVING_AREA_ BORDER_WIDTH", 20): frame drop strip.
    nonisolated(unsafe) public static var borderWidth: Double = 20
    /// `MovingArea.NET_LENGTH` (3): grid step used by snapping.
    public static var netLength: Int { IDEF0Defaults.netLength }
    /// `MovingPanel.getPressType`: resize grip (4 *screen* pixels; divide by zoom).
    public static let resizeGripPixels: Double = 4
    /// `MovingPanel.getMinWidth/Height`.
    public static let minPanelSize: Double = 8
    /// `MovingPanel` default bounds of a new text / label (`new FRectangle(0, 0, 40, 20)`).
    public static let defaultPanelWidth: Double = 40
    public static let defaultPanelHeight: Double = 20
    /// Selected-arrow stroke (`PaintSector.getBoldStroke()` = `new BasicStroke(4)`).
    public static let boldStrokeWidth: Double = 4
    /// Rubber band of an arrow being drawn: `BasicStroke(1, CAP_BUTT, JOIN_ROUND, 10, {5, 10}, 0)`.
    public static let rubberBandDash: [Double] = [5, 10]
    /// Selection rectangle: `BasicStroke(1.5f, CAP_ROUND, JOIN_ROUND, 1, {1, 5}, 0)`, DARK_GRAY.
    public static let selectionDash: [Double] = [1, 5]
    /// Default free text font / colour (Options "DEFAULT_TEXT_FONT" = Arial 10).
    nonisolated(unsafe) public static var defaultTextFont = FontSpec(name: "Arial", style: FontSpec.plain, size: 10)
    nonisolated(unsafe) public static var defaultTextColor = RGBA.black
    /// Defaults of DFD objects (MovingArea.createFunctionalObject).
    nonisolated(unsafe) public static var dfdObjectFont = FontSpec(name: "Dialog", style: FontSpec.bold, size: 8)
    nonisolated(unsafe) public static var dfdsRoleWidth: Double = 20
    nonisolated(unsafe) public static var dfdsRoleHeight: Double = 12
    /// Box font of MovingArea.createFunctionalObject (Options "DEFAULT_FUNCTIONAL_BLOCK_FONT" there
    /// defaults to Dialog 12, unlike NFunction.setDefaultValues' Dialog 10).
    nonisolated(unsafe) public static var newBoxFont = FontSpec(name: "Dialog", style: FontSpec.plain, size: 12)
    /// Resource "text" shown for an empty free text.
    nonisolated(unsafe) public static var emptyTextPlaceholder = "(No name)"
    /// Resource "no_dfd_object".
    nonisolated(unsafe) public static var noDFDObjectText = "(No DFD Object)"
    /// Resource "Term" (DFDS function term caption).
    nonisolated(unsafe) public static var termCaption = "Term:"
    /// `MovingArea.secondNamePartMinus` (Options "SECOND_PART_MINUS", 2).
    nonisolated(unsafe) public static var secondNamePartMinus = 2
}

/// A drawing primitive in diagram units.
public enum DrawPrimitive: Hashable {
    /// Straight line.
    case line(FloatPoint, FloatPoint)
    /// Java `Arc2D.Double(rect, start, extent, OPEN)`: angles in degrees, 0° = 3 o'clock, positive =
    /// counter-clockwise *as seen on screen* (y axis pointing down). Use `DrawPrimitive.flatten`.
    case arc(rect: FRectangle, start: Double, extent: Double)
    /// Polygon (filled or outlined).
    case polygon([FloatPoint], filled: Bool)
    /// Ellipse inside `rect` (filled or outlined).
    case ellipse(FRectangle, filled: Bool)

    /// Points approximating the primitive (lines: 2 points; arcs: `segments + 1` points).
    public func flatten(segments: Int = 8) -> [FloatPoint] {
        switch self {
        case .line(let a, let b): return [a, b]
        case .polygon(let p, _): return p
        case .ellipse(let r, _): return DrawPrimitive.arc(rect: r, start: 0, extent: 360).flatten(segments: segments * 4)
        case .arc(let r, let s, let e):
            let cx = r.x + r.width / 2, cy = r.y + r.height / 2
            return (0...segments).map { i in
                let a = (s + e * Double(i) / Double(segments)) * .pi / 180
                return FloatPoint(cx + cos(a) * r.width / 2, cy - sin(a) * r.height / 2)
            }
        }
    }
}

/// Java `ArrowPainter` geometry (no drawing).
public enum ArrowPainterGeometry {
    /// Java `paintArrowEnd(g, x1, y1, x, y, type)`: filled triangle with its tip at `tip`; `type` is
    /// the box side the arrow enters (`IDEF0Side`), i.e. the head points *away* from that side.
    public static func arrowHead(tip: FloatPoint, side type: Int) -> [FloatPoint] {
        let x = tip.x, y = tip.y
        let w = Double(Float(VisualConstants.arrowWidth)), h = Double(Float(VisualConstants.arrowHeight))
        switch IDEF0Side.opposite(type) {
        case IDEF0Side.bottom: return [tip, FloatPoint(x - w, y - h), FloatPoint(x + w, y - h)]
        case IDEF0Side.right: return [tip, FloatPoint(x - h, y - w), FloatPoint(x - h, y + w)]
        case IDEF0Side.top: return [tip, FloatPoint(x - w, y + h), FloatPoint(x + w, y + h)]
        default: return [tip, FloatPoint(x + h, y - w), FloatPoint(x + h, y + w)]
        }
    }

    private static func plusPoint(_ type: Int, _ w: Double) -> FloatPoint {
        switch type {
        case IDEF0Side.right: return FloatPoint(w, 0)
        case IDEF0Side.left: return FloatPoint(-w, 0)
        case IDEF0Side.top: return FloatPoint(0, -w)
        case IDEF0Side.bottom: return FloatPoint(0, w)
        default: return FloatPoint(0, 0)
        }
    }

    /// Java `paintBend2` (bend at the start of a pin).
    static func bend2(_ vx: Double, _ vy: Double, _ type1: Int, _ type2: Int, _ r: Double) -> DrawPrimitive? {
        if type2 == -1 { return nil }
        var x = 0.0, y = 0.0, s = 0.0, e = 0.0
        if (type1 + 1) % 4 == type2 {
            switch type1 {
            case IDEF0Side.bottom: x = vx - r * 2; y = vy - r; s = 270; e = 90
            case IDEF0Side.left: x = vx - r; y = vy - r * 2; s = 180; e = 90
            case IDEF0Side.top: x = vx; y = vy - r; s = 90; e = 90
            case IDEF0Side.right: x = vx - r; y = vy; s = 0; e = 90
            default: break
            }
        } else {
            switch type1 {
            case IDEF0Side.top: x = vx - r * 2; y = vy - r; s = 90; e = -90
            case IDEF0Side.right: x = vx - r; y = vy - r * 2; s = 0; e = -90
            case IDEF0Side.bottom: x = vx; y = vy - r; s = 270; e = -90
            case IDEF0Side.left: x = vx - r; y = vy; s = 180; e = -90
            default: break
            }
        }
        return .arc(rect: FRectangle(x, y, r * 2, r * 2), start: s, extent: e)
    }

    /// Java `paintBend` (bend at the end of a pin).
    static func bend(_ vx: Double, _ vy: Double, _ type1: Int, _ type2: Int, _ r: Double) -> DrawPrimitive? {
        if type2 == -1 { return nil }
        var x = 0.0, y = 0.0, s = 0.0, e = 0.0
        if (type1 + 1) % 4 == type2 {
            switch type1 {
            case IDEF0Side.bottom: x = vx - r * 2; y = vy - r; s = 0; e = -90
            case IDEF0Side.left: x = vx - r; y = vy - r * 2; s = 270; e = -90
            case IDEF0Side.top: x = vx; y = vy - r; s = 180; e = -90
            case IDEF0Side.right: x = vx - r; y = vy; s = 90; e = -90
            default: break
            }
        } else {
            switch type1 {
            case IDEF0Side.top: x = vx - r * 2; y = vy - r; s = 0; e = 90
            case IDEF0Side.right: x = vx - r; y = vy - r * 2; s = 270; e = 90
            case IDEF0Side.bottom: x = vx; y = vy - r; s = 180; e = 90
            case IDEF0Side.left: x = vx - r; y = vy; s = 90; e = 90
            default: break
            }
        }
        return .arc(rect: FRectangle(x, y, r * 2, r * 2), start: s, extent: e)
    }

    /// Java `Pin.paint` + `ArrowPainter.paintPin`: primitives of one segment (shortened straight
    /// part, rounded bends) and the arrowhead polygon if this pin ends with one.
    public static func pinPrimitives(_ pin: PaintSector.Pin) -> (stroke: [DrawPrimitive], head: [FloatPoint]?) {
        let sector = pin.sector
        let ns = sector.sector!
        let x01 = pin.start.x, y01 = pin.start.y, x02 = pin.end.x, y02 = pin.end.y
        var type = -1
        var head: [FloatPoint]?
        let tip = FloatPoint(x02, y02)
        if pin.isEnd {
            if ns.end.function != nil {
                head = arrowHead(tip: tip, side: ns.end.functionType)
                type = ns.end.functionType
            } else if ns.end.borderType >= 0 {
                head = arrowHead(tip: tip, side: IDEF0Side.opposite(ns.end.borderType))
                type = ns.end.borderType
            } else if sector.endCrosspoint == nil {
                var borderType = ns.start.borderType
                if borderType < 0 { borderType = IDEF0Side.opposite(ns.start.functionType) }
                type = borderType
                head = arrowHead(tip: tip, side: borderType)
            }
        }
        let rotateWidth = VisualConstants.arrowRotateWidth
        let pinWay = pin.wayType
        let plus = plusPoint(pinWay, rotateWidth)
        var x1 = x01, x2 = x02, y1 = y01, y2 = y02
        if type >= 0 {
            let arrowHeight = Double(Float(VisualConstants.arrowHeight))
            switch IDEF0Side.opposite(type) {
            case IDEF0Side.bottom: y2 -= arrowHeight
            case IDEF0Side.right: x2 -= arrowHeight
            case IDEF0Side.top: y2 += arrowHeight
            case IDEF0Side.left: x2 += arrowHeight
            default: break
            }
        }
        var res: [DrawPrimitive] = []
        var trank = false
        var way2 = -1
        if !pin.isFirst {
            trank = true
        } else if sector.startCrosspoint != nil && ns.start.type == SectorBorderType.spot {
            if !pin.isHaveOpposite(true) {
                trank = true
                way2 = pin.start.pointWayType(pin.type)
                if way2 != -1 { way2 = IDEF0Side.opposite(way2) }
            }
        }
        if trank {
            x1 += plus.x
            y1 += plus.y
            if let b = bend2(x1, y1, IDEF0Side.opposite(pinWay), way2, rotateWidth) { res.append(b) }
        }
        trank = false
        way2 = -1
        if !pin.isEnd {
            trank = true
            way2 = pin.next.wayType
        } else if sector.endCrosspoint != nil && ns.end.type == SectorBorderType.spot {
            if !pin.isHaveOpposite(false) {
                trank = true
                way2 = pin.end.pointWayType(pin.type)
            }
        }
        if trank {
            x2 -= plus.x
            y2 -= plus.y
            if let b = bend(x2, y2, pinWay, way2, rotateWidth) { res.append(b) }
        }
        if abs(x01 - x02 + y01 - y02) > rotateWidth {
            res.append(.line(FloatPoint(x1, y1), FloatPoint(x2, y2)))
        }
        return (res, head)
    }

    /// Java `paintTunnel(g, point, type, soft)`: `soft == true` (TUNNEL_SOFT / SIMPLE_SOFT) draws
    /// round brackets (arcs), `false` (TUNNEL_HARD) square brackets. `type` = outward direction
    /// (`PaintSector.vectorType`).
    public static func tunnel(at point: FloatPoint, type: Int, soft softIn: Bool) -> [DrawPrimitive] {
        let tl = VisualConstants.tunnelLength, tw = VisualConstants.tunnelWidth
        let squares = !softIn
        var res: [DrawPrimitive] = []
        func d1(_ ox: Double, _ oy: Double) {
            if squares {
                res.append(.line(FloatPoint(ox, oy), FloatPoint(ox + tw, oy)))
                res.append(.line(FloatPoint(ox, oy), FloatPoint(ox, oy + tl)))
                res.append(.line(FloatPoint(ox, oy + tl), FloatPoint(ox + tw, oy + tl)))
            } else {
                res.append(.arc(rect: FRectangle(ox, oy, tw * 3, tl), start: 90, extent: 180))
            }
        }
        func d2(_ ox: Double, _ oy: Double) {
            if squares {
                res.append(.line(FloatPoint(ox, oy), FloatPoint(ox - tw, oy)))
                res.append(.line(FloatPoint(ox, oy), FloatPoint(ox, oy + tl)))
                res.append(.line(FloatPoint(ox, oy + tl), FloatPoint(ox - tw, oy + tl)))
            } else {
                res.append(.arc(rect: FRectangle(ox - tw * 3, oy, tw * 3, tl), start: 90, extent: -180))
            }
        }
        func a1(_ ox: Double, _ oy: Double) {
            if squares {
                res.append(.line(FloatPoint(ox, oy + tw), FloatPoint(ox, oy)))
                res.append(.line(FloatPoint(ox, oy), FloatPoint(ox + tl, oy)))
                res.append(.line(FloatPoint(ox + tl, oy + tw), FloatPoint(ox + tl, oy)))
            } else {
                res.append(.arc(rect: FRectangle(ox, oy, tl, tw * 3), start: 180, extent: -180))
            }
        }
        func a2(_ ox: Double, _ oy: Double) {
            if squares {
                res.append(.line(FloatPoint(ox, oy - tw), FloatPoint(ox, oy)))
                res.append(.line(FloatPoint(ox, oy), FloatPoint(ox + tl, oy)))
                res.append(.line(FloatPoint(ox + tl, oy - tw), FloatPoint(ox + tl, oy)))
            } else {
                res.append(.arc(rect: FRectangle(ox, oy - tw * 3, tl, tw * 3), start: 180, extent: 180))
            }
        }
        let x = point.x, y = point.y
        switch type {
        case IDEF0Side.bottom:
            d1(x - tl / 2, y); d2(x + tl / 2, y)
        case IDEF0Side.top:
            d1(x - tl / 2, y - tl); d2(x + tl / 2, y - tl)
        case IDEF0Side.right:
            a1(x, y - tl / 2); a2(x, y + tl / 2)
        case IDEF0Side.left:
            a1(x - tl, y - tl / 2); a2(x - tl, y + tl / 2)
        default: break
        }
        return res
    }

    /// Java static `paintTilda(g, x1, y1, x2, y2, x3, y3, w)`: a dot of diameter `w` at the arrow
    /// point (x1, y1) and a 3-segment zig-zag to the nearest point of the label rectangle.
    public static func tilde(anchor: FloatPoint, label: FRectangle, dotDiameter w: Double) -> [DrawPrimitive] {
        let x1 = anchor.x, y1 = anchor.y
        let x2 = label.x, y2 = label.y, x3 = label.right, y3 = label.bottom
        var x = x1, y = y1
        if x3 < x { x = x3 } else if x2 > x { x = x2 }
        if y3 < y { y = y3 } else if y2 > y { y = y2 }
        var res: [DrawPrimitive] = [.ellipse(FRectangle(x1 - w / 2, y1 - w / 2, w, w), filled: true)]
        // Java `getIntOrdinate(TILDA_WIDTH)` (integer at 100 % zoom).
        let tWidth = Double(Int(VisualConstants.tildaWidth))
        let bx = (x1 + x) / 2, by = (y1 + y) / 2
        var dy = y - y1, dx = x - x1
        let len = (dx * dx + dy * dy).squareRoot()
        if len <= 0.2 { return res }
        dx = dx / len * tWidth
        dy = dy / len * tWidth
        let n1 = FloatPoint(bx + dy, by - dx), n2 = FloatPoint(bx - dy, by + dx)
        res.append(.line(FloatPoint(x1, y1), n1))
        res.append(.line(n1, n2))
        res.append(.line(n2, FloatPoint(x, y)))
        return res
    }

    /// Dot diameter of a sector's tilde (Java `ArrowPainter.paintTilda(Graphics2D, PaintSector)`).
    public static func tildeDotDiameter(_ stroke: StrokeSpec) -> Double {
        var lw = 1.0
        if case .basic(let w, _, _, _, _, _) = stroke { lw = Double(Float(w)) }
        return max(lw * 1.5, 2)
    }

    /// Java `paintLink`: circle at a boundary arrow end + where the link text goes.
    public static func link(at point: FloatPoint, type: Int, clientWidth: Double, clientHeight: Double)
        -> (circle: FRectangle, textRect: FRectangle, align: Int, verticalPos: Int) {
        let tl = VisualConstants.tunnelLength, tw = VisualConstants.tunnelWidth
        let x = point.x, y = point.y, helf = tl / 2
        switch type {
        case IDEF0Side.bottom:
            let circle = FRectangle(x - helf, y, tl, tl)
            if !(point.x < clientWidth / 2) {
                return (circle, FRectangle(point.x + tl, 0, clientWidth - point.x - tw * 10, clientHeight), TextAlign.left, 0)
            }
            return (circle, FRectangle(0, 0, point.x - tl, clientHeight), TextAlign.right, 0)
        case IDEF0Side.top:
            let circle = FRectangle(x - helf, y - tl, tl, tl)
            if !(point.x < clientWidth / 2) {
                return (circle, FRectangle(point.x + tl, 0, clientWidth - point.x - tw * 10, clientHeight), TextAlign.left, 2)
            }
            return (circle, FRectangle(0, 0, point.x - tl, clientHeight), TextAlign.right, 2)
        case IDEF0Side.right:
            let circle = FRectangle(x, y - helf, tl, tl)
            if !(point.y < clientHeight / 2) {
                return (circle, FRectangle(2, point.y + tl / 2, clientWidth * 0.20, clientHeight - point.y - tl / 2), TextAlign.left, 0)
            }
            return (circle, FRectangle(2, 0, clientWidth * 0.20, point.y - tl / 2), TextAlign.left, 2)
        default:
            let circle = FRectangle(x - tl, y - helf, tl, tl)
            if !(point.y < clientHeight / 2) {
                return (circle, FRectangle(clientWidth * 0.80, point.y + tl / 2, clientWidth * 0.20 - 2,
                                           clientHeight - point.y - tl / 2), TextAlign.right, 0)
            }
            return (circle, FRectangle(clientWidth * 0.80, 0, clientWidth * 0.20 - 2, point.y - tl / 2), TextAlign.right, 2)
        }
    }
}

/// Java `com.ramussoft.pb.print.old.Line` alignments (also `Sector.getTextAligment()`).
public enum TextAlign {
    public static let left = 0
    public static let center = 1
    public static let right = 2
}
