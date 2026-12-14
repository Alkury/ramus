// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.visual.{MovingPanel, MovingText,
// IDEF0Object, MovingFunction, MovingLabel}, com.ramussoft.pb.dfd.visual.{DFDObject, DFDFunction,
// External, DataStore}, com.ramussoft.pb.dfds.visual.{DFDSFunction, DFDSRole, DFDSMovingLabel}.
//
// One `DiagramPanel` replaces the Swing-free "panel" objects of MovingArea: a box (or DFD object /
// DFDS role), a free text or an arrow label. It owns the press/drag/resize mechanics of
// MovingPanel (in diagram units) and the box behaviours of IDEF0Object (arrow ends follow a moved
// or resized box: `setAddedSectorPos`, `centerAddedSetors`, side triangles).

import Foundation

/// What a panel shows (Java subclass of MovingText).
public enum PanelObjectKind: Hashable {
    /// IDEF0 `MovingFunction`.
    case box
    /// DFD `DFDFunction` (rounded rectangle, radius 20).
    case dfdFunction
    /// DFDS `DFDSFunction`.
    case dfdsFunction
    /// DFD `External` (external reference).
    case externalReference
    /// DFD `DataStore`.
    case dataStore
    /// DFDS `DFDSRole` (rounded rectangle, radius 4).
    case dfdsRole
    /// Free `MovingText`.
    case text
    /// `MovingLabel` / `DFDSMovingLabel` of an arrow.
    case label
}

/// Java `MovingText` family.
public final class DiagramPanel {
    public enum Kind {
        case function(NFunction)
        case text(Int)
        case label(PaintSector)
    }

    unowned let editor: DiagramEditor
    public let kind: Kind
    /// Java `myBounds` of boxes (labels/texts read their model value).
    private var myBounds: FRectangle
    var state: PanelZone = .stop
    var pressedPoint = FloatPoint()
    var xt = 0
    var yt = 0
    var mouseType: PanelZone = .stop
    var isFocused = false
    /// Java `IDEF0Object.paintTriangle`.
    var paintTriangle = -1

    init(editor: DiagramEditor, kind: Kind) {
        self.editor = editor
        self.kind = kind
        switch kind {
        case .function(let f): myBounds = f.bounds
        default: myBounds = FRectangle(0, 0, VisualConstants.defaultPanelWidth, VisualConstants.defaultPanelHeight)
        }
    }

    public var function: NFunction? { if case .function(let f) = kind { return f }; return nil }

    /// Re-reads the box bounds from the model (after a commit, undo or external change).
    func syncFromModel() {
        if case .function(let f) = kind { myBounds = f.bounds }
        state = .stop
    }
    public var labelSector: PaintSector? { if case .label(let s) = kind { return s }; return nil }

    public var objectKind: PanelObjectKind {
        switch kind {
        case .text: return .text
        case .label: return .label
        case .function(let f):
            switch f.type {
            case FunctionType.externalReference: return .externalReference
            case FunctionType.dataStore: return .dataStore
            case FunctionType.dfdsRole: return .dfdsRole
            default:
                let t = editor.diagramType
                if t == DiagramType.dfd { return .dfdFunction }
                if t == DiagramType.dfds { return .dfdsFunction }
                return .box
            }
        }
    }

    var isIDEF0Object: Bool { function != nil }

    /// Java `getBounds()` (the live rectangle).
    public var bounds: FRectangle {
        get {
            switch kind {
            case .function: return myBounds
            case .text(let i): return i < editor.refactor.texts.count ? editor.refactor.texts[i].bounds : FRectangle()
            case .label(let s): return s.label?.bounds ?? FRectangle()
            }
        }
        set {
            switch kind {
            case .function: myBounds = newValue
            case .text(let i): if i < editor.refactor.texts.count { editor.refactor.texts[i].bounds = newValue }
            case .label(let s): s.label?.bounds = newValue
            }
        }
    }

    // MARK: text

    /// Java `getFont()`.
    public var font: FontSpec {
        switch kind {
        case .function(let f): return f.font ?? IDEF0Defaults.functionalBlockFont
        case .text(let i): return editor.refactor.texts[i].font ?? VisualConstants.defaultTextFont
        case .label(let s): return s.font
        }
    }

    /// Java `getText()`.
    public var text: String {
        switch kind {
        case .function(let f):
            if f.type == FunctionType.dfdsRole {
                let nn = f.nativeName
                if !nn.trimmingCharacters(in: .whitespaces).isEmpty { return nn }
                return f.name
            }
            if f.type == FunctionType.externalReference || f.type == FunctionType.dataStore {
                let t = f.name
                return t.isEmpty ? VisualConstants.noDFDObjectText : t
            }
            return f.name
        case .text(let i): return editor.refactor.texts[i].text
        case .label(let s): return editor.labelText(s)
        }
    }

    /// Java `getXText()` (what is measured and drawn).
    var xText: String {
        switch kind {
        case .function(let f) where f.type == FunctionType.dfdsRole: return text
        case .label(let s):
            if editor.isDFDSLabel(s) { return text }
            let t = text.isEmpty ? VisualConstants.emptyTextPlaceholder : text
            return t.replacingOccurrences(of: "\n", with: " ")
        default:
            let t = text
            return t.isEmpty ? VisualConstants.emptyTextPlaceholder : t
        }
    }

    /// Java `getResetsBounds(FRectangle)`: text bounds at `old.width`.
    func resetsBounds(_ old: FRectangle) -> (width: Double, height: Double) {
        let b = TextLayoutEngine.layout(xText, font: font, width: old.width, measurer: editor.measurer)
        return (b.width, b.height)
    }

    // MARK: MovingPanel limits

    private var extraMargin: Double { isIDEF0Object ? PaintSector.lineMinLength * 2 : 0 }
    var minTopHeight: Double { extraMargin }
    var minBottomHeight: Double { extraMargin }
    var minLeftWidth: Double { extraMargin }
    var minRightWidth: Double { extraMargin }
    var minWidth: Double { VisualConstants.minPanelSize }
    /// Java `MovingText.getMinHeight()`: height of the wrapped text.
    var minHeight: Double { resetsBounds(bounds).height }

    /// Java `MovingPanel.setBounds(FRectangle)` (clamped into the client area).
    func setBoundsClamped(_ r: FRectangle) {
        var b = r
        if b.x < minLeftWidth { b.x = minLeftWidth }
        if b.y < minTopHeight { b.y = minTopHeight }
        if b.x + b.width > editor.clientWidth - minRightWidth { b.x = editor.clientWidth - minRightWidth - b.width }
        if b.y + b.height > editor.clientHeight - minBottomHeight { b.y = editor.clientHeight - minBottomHeight - b.height }
        bounds = b
    }

    /// Java `MovingPanel.setLocation(FloatPoint)`.
    func setLocation(_ pIn: FloatPoint) {
        var p = pIn
        let b = bounds
        if p.x + b.width > editor.clientWidth - minRightWidth { p.x = editor.clientWidth - minRightWidth - b.width }
        else if p.x < minLeftWidth { p.x = minLeftWidth }
        if p.y + b.height > editor.clientHeight - minBottomHeight { p.y = editor.clientHeight - minBottomHeight - b.height }
        else if p.y < minTopHeight { p.y = minTopHeight }
        var nb = b
        nb.x = p.x
        nb.y = p.y
        bounds = nb
    }

    /// Java `MovingPanel.contain(FloatPoint)`.
    func contains(_ p: FloatPoint) -> Bool {
        let b = bounds
        return p.x >= b.x && p.y >= b.y && p.x <= b.right && p.y <= b.bottom
    }

    func convert(_ p: FloatPoint) -> FloatPoint { p.minus(bounds.location) }

    /// Java `getPressType(FloatPoint)` (point relative to the panel). The grip is 4 screen pixels.
    func pressType(_ point: FloatPoint) -> PanelZone {
        if isIDEF0Object && paintTriangle >= 0 { return .stop }
        let r = VisualConstants.resizeGripPixels / editor.zoom
        xt = 0
        yt = 0
        let b = bounds
        if point.x <= r { xt = 1 } else if point.x >= b.width - r { xt = 2 }
        if point.y <= r { yt = 1 } else if point.y >= b.height - r { yt = 2 }
        switch (xt, yt) {
        case (1, 0): return .resizeLeft
        case (1, 1): return .resizeLeftTop
        case (1, 2): return .resizeBottomLeft
        case (2, 0): return .resizeRight
        case (2, 1): return .resizeTopRight
        case (2, 2): return .resizeRightBottom
        case (_, 0): return .move
        case (_, 1): return .resizeTop
        default: return .resizeBottom
        }
    }

    /// Hover cursor of a zone (Java `MovingPanel.mouseMoved`).
    static func cursor(for zone: PanelZone) -> CursorShape {
        switch zone {
        case .move, .stop: return .move
        case .resizeLeft: return .resizeW
        case .resizeRight: return .resizeE
        case .resizeTop: return .resizeN
        case .resizeBottom: return .resizeS
        case .resizeBottomLeft: return .resizeSW
        case .resizeRightBottom: return .resizeSE
        case .resizeTopRight: return .resizeNE
        case .resizeLeftTop: return .resizeNW
        }
    }

    func mousePressed(_ point: FloatPoint) {
        state = pressType(point)
        pressedPoint = point
    }

    /// Java `MovingPanel.mouseDragged(FloatPoint)`.
    func mouseDragged(_ point: FloatPoint) {
        var add = point.minus(pressedPoint)
        if xt == 2 { pressedPoint.x = point.x }
        if yt == 2 { pressedPoint.y = point.y }
        switch state {
        case .move: move(&add)
        case .resizeBottom: moveBottomWall(add.y); moveRightWall(0)
        case .resizeTop: moveTopWall(add.y); moveRightWall(0)
        case .resizeLeft: moveLeftWall(add.x); moveBottomWall(0)
        case .resizeRight: moveRightWall(add.x); moveBottomWall(0)
        case .resizeBottomLeft: moveBottomWall(add.y); moveLeftWall(add.x)
        case .resizeLeftTop: moveTopWall(add.y); moveLeftWall(add.x)
        case .resizeTopRight: moveTopWall(add.y); moveRightWall(add.x)
        case .resizeRightBottom: moveBottomWall(add.y); moveRightWall(add.x)
        case .stop: break
        }
    }

    func moveRightWall(_ xIn: Double) {
        var x = xIn
        var b = bounds
        if b.right + x > editor.clientWidth - minRightWidth { x = editor.clientWidth - minRightWidth - b.right }
        if b.width + x < minWidth { x = minWidth - b.width }
        b.width += x
        bounds = b
    }

    func moveLeftWall(_ xIn: Double) {
        var x = xIn
        var b = bounds
        if b.x + x < minLeftWidth { x = minLeftWidth - b.x }
        if b.width - x < minWidth { x = -minWidth + b.width }
        b.width -= x
        b.x += x
        bounds = b
    }

    func moveTopWall(_ yIn: Double) {
        var y = yIn
        var b = bounds
        if b.y + y < minTopHeight { y = minTopHeight - b.y }
        let mh = minHeight
        if b.height - y < mh { y = -mh + b.height }
        b.height -= y
        b.y += y
        bounds = b
    }

    func moveBottomWall(_ yIn: Double) {
        var y = yIn
        var b = bounds
        if b.bottom + y > editor.clientHeight - minBottomHeight { y = editor.clientHeight - minBottomHeight - b.bottom }
        let mh = minHeight
        if b.height + y < mh { y = mh - b.height }
        b.height += y
        bounds = b
    }

    func move(_ point: inout FloatPoint) {
        var b = bounds
        if point.x + b.right > editor.clientWidth - minRightWidth { point.x = editor.clientWidth - minRightWidth - b.right }
        else if point.x + b.x < minLeftWidth { point.x = minLeftWidth - b.x }
        if point.y + b.bottom > editor.clientHeight - minBottomHeight { point.y = editor.clientHeight - minBottomHeight - b.bottom }
        else if point.y + b.y < minTopHeight { point.y = minTopHeight - b.y }
        b.x += point.x
        b.y += point.y
        bounds = b
    }

    /// Java `mouseReleased`: ends a move/resize.
    func mouseReleased() {
        if state != .stop { editor.onEndBoundsChange(self) }
        state = .stop
    }

    // MARK: IDEF0Object geometry

    /// Java `IDEF0Object.getX(y, left, rect)` (rectangle sides; DFDFunctionEllipse is unused).
    func sideX(_ y: Double, left: Bool, _ r: FRectangle) -> Double { left ? r.left : r.right }
    func sideY(_ x: Double, top: Bool, _ r: FRectangle) -> Double { top ? r.top : r.bottom }

    /// Java `getTrianglePath(type)`: the trapezoid of a side (depth min(w, h) / 2).
    func trianglePath(_ type: Int) -> [FloatPoint] {
        let b = bounds
        let m = min(b.width, b.height) / 2
        switch type {
        case IDEF0Side.left:
            return [FloatPoint(b.left, b.top), FloatPoint(b.left, b.bottom), FloatPoint(b.left + m, b.bottom - m), FloatPoint(b.left + m, b.top + m)]
        case IDEF0Side.top:
            return [FloatPoint(b.left, b.top), FloatPoint(b.right, b.top), FloatPoint(b.right - m, b.top + m), FloatPoint(b.left + m, b.top + m)]
        case IDEF0Side.bottom:
            return [FloatPoint(b.left, b.bottom), FloatPoint(b.right, b.bottom), FloatPoint(b.right - m, b.bottom - m), FloatPoint(b.left + m, b.bottom - m)]
        default:
            return [FloatPoint(b.right, b.top), FloatPoint(b.right, b.bottom), FloatPoint(b.right - m, b.bottom - m), FloatPoint(b.right - m, b.top + m)]
        }
    }

    /// `java.awt.geom.GeneralPath.contains` (non-zero/even-odd agree for convex shapes).
    static func polygonContains(_ poly: [FloatPoint], _ p: FloatPoint) -> Bool {
        var inside = false
        var j = poly.count - 1
        for i in 0..<poly.count {
            let a = poly[i], b = poly[j]
            if (a.y > p.y) != (b.y > p.y) {
                let x = (b.x - a.x) * (p.y - a.y) / (b.y - a.y) + a.x
                if p.x < x { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    /// Java `getTriangle(FloatPoint)` (point relative to the panel). IDEF0 boxes only offer the
    /// RIGHT side when an arrow is started and the other sides when it ends; DFD objects any side.
    func triangle(_ point: FloatPoint) -> Int {
        guard let f = function else { return -1 }
        if objectKind == .dfdsFunction, let active = editor.drawSector {
            if editor.pointChangingType == SectorRefactor.typeStart {
                if let c = active.startCrosspoint, c.isDLevel, let f2 = active.sector.start.function, f2.type == FunctionType.dfdsRole { return -1 }
            } else {
                if let c = active.endCrosspoint, c.isDLevel, let f2 = active.sector.end.function, f2.type == FunctionType.dfdsRole { return -1 }
            }
        }
        let l = bounds.location
        let abs = FloatPoint(point.x + l.x, point.y + l.y)
        var res = -1
        for type in IDEF0Side.right...IDEF0Side.top where DiagramPanel.polygonContains(trianglePath(type), abs) {
            res = type
            break
        }
        if objectKind == .box {
            let showRight = editor.pointChangingType == SectorRefactor.typeStart
            if showRight != (res == IDEF0Side.right) { res = -1 }
        }
        _ = f
        return res
    }
}
