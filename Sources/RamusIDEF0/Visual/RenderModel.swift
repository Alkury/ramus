// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the painting code of MovingArea.paint/paintBackground,
// IDEF0Object.paint/paintTringle, MovingText.paintText, MovingPanel.paintBorder, DFDFunction,
// DFDSFunction, DFDSRole, External, DataStore, DFDSMovingLabel.paint, PaintSector.paint,
// MouseSelection.paint — turned into an immutable description the SwiftUI canvas draws.
//
// Units: diagram units (multiply by zoom). Stroke widths are *device* pixels like Java's.

import Foundation

/// Box outline shapes.
public enum BoxShape: Hashable {
    /// IDEF0 box: rectangle.
    case rectangle
    /// DFD function / DFDS role: rounded rectangle (`RoundRectangle2D` arc width/height).
    case roundRectangle(arc: Double)
    /// DFD data store: open rectangle (top, left, bottom lines) + a vertical line at `x + left`.
    case dataStore(left: Double)
    /// DFD external reference: rectangle + two lines 2 units inside the top-left corner.
    case externalReference
}

public struct RenderBox: Hashable {
    public var functionId: Int
    public var kind: PanelObjectKind
    public var shape: BoxShape
    /// Current (possibly dragged) bounds.
    public var bounds: FRectangle
    public var fill: RGBA
    public var lineColor: RGBA
    /// Name lines.
    public var text: RenderText
    /// Extra texts (node number, DFDS term / long name, data store/external code).
    public var extraTexts: [RenderText]
    /// Extra line work (no-children tick, DFDS dashed separators, external corner lines).
    public var lines: [DrawPrimitive]
    /// Dashed separators of DFDS names: `BasicStroke(1, ROUND, ROUND, 2, {1, 2}, 2)`.
    public var dashedLines: [DrawPrimitive]
    /// Highlighted side trapezoid while drawing an arrow (filled black).
    public var sideHighlight: [FloatPoint]?
    /// DFDS functions: tildes linking owned roles outside the box.
    public var roleTildes: [DrawPrimitive]
    public var isSelected: Bool
    public var isDecomposed: Bool
    /// IDEF0 node code ("A12").
    public var code: String
}

public struct RenderArrowEnd: Hashable {
    /// Tunnel brackets or link circle at this end.
    public var primitives: [DrawPrimitive]
    /// Link text (boundary arrow continued on a non-parent diagram).
    public var linkText: RenderText?
}

public struct RenderArrow: Hashable {
    public var sectorId: Int
    /// The orthogonal polyline (model points).
    public var points: [FloatPoint]
    /// What Java strokes: shortened straight parts and rounded bends (radius 5).
    public var strokes: [DrawPrimitive]
    /// Filled arrowhead triangle (tip first).
    public var arrowHead: [FloatPoint]?
    public var stroke: StrokeSpec
    public var color: RGBA
    /// Drawn with `BasicStroke(4)` (hovered or selected / related to the selection).
    public var isHighlighted: Bool
    /// Bold grab zone at the start / end (Java drawSelStart/drawSelEnd, BasicStroke(4)).
    public var selectedEnd: [DrawPrimitive]
    public var start: RenderArrowEnd
    public var end: RenderArrowEnd
    /// Tilde (dot + zig-zag, BasicStroke 0.5) if shown.
    public var tilde: [DrawPrimitive]
}

public struct RenderLabel: Hashable {
    public var sectorId: Int
    public var bounds: FRectangle
    public var isTransparent: Bool
    public var text: RenderText
    /// DFDS labels: document outline (closed path) and the stacked copies (one per extra row).
    public var outline: [FloatPoint]?
    public var stackedOutlines: [[FloatPoint]]
    public var isSelected: Bool
    /// Inverted colours (Java "negative": the stream under the pointer).
    public var isNegative: Bool
}

public struct RenderFreeText: Hashable {
    public var index: Int
    public var bounds: FRectangle
    public var text: RenderText
    public var isSelected: Bool
}

/// The 8 selection squares / hovered grip outline of a focused panel.
public struct RenderHandles: Hashable {
    public var squares: [FRectangle]
    public var grip: FRectangle?
}

public struct DiagramRenderModel: Hashable {
    public var functionId: Int
    public var diagramType: Int
    public var clientWidth: Double
    public var clientHeight: Double
    /// Page divider x positions (dashed, `BasicStroke(0.7, ROUND, ROUND, 2, {6, 10}, 10)`).
    public var pageDividers: [Double]
    public var showNet: Bool
    public var boxes: [RenderBox]
    public var arrows: [RenderArrow]
    public var labels: [RenderLabel]
    public var texts: [RenderFreeText]
    public var handles: [RenderHandles]
    /// Frame strip highlighted for an arrow end (filled with the foreground colour).
    public var borderHighlight: FRectangle?
    /// Rubber band of the arrow being drawn: dashed 1 px {5, 10} black line.
    public var rubberBand: (FloatPoint, FloatPoint)? {
        get { rubberBandStorage.map { ($0[0], $0[1]) } }
        set { rubberBandStorage = newValue.map { [$0.0, $0.1] } }
    }
    var rubberBandStorage: [FloatPoint]?
    /// Rubber-band selection rectangle (dashed {1, 5}, 1.5 px, dark gray) and the outlines of the
    /// selected objects (2 units outset).
    public var selectionRect: FRectangle?
    public var selectedOutlines: [FRectangle]
    public var cursor: CursorShape
    public var tool: DiagramEditorTool
}

extension DiagramEditor {
    /// The current render model (rebuilt on each call; cheap enough for interactive use).
    public var renderModel: DiagramRenderModel {
        ensureFresh()
        var m = DiagramRenderModel(functionId: functionId, diagramType: diagramType, clientWidth: clientWidth,
                                   clientHeight: clientHeight, pageDividers: [], showNet: showNet, boxes: [], arrows: [],
                                   labels: [], texts: [], handles: [], borderHighlight: nil, rubberBandStorage: nil,
                                   selectionRect: nil, selectedOutlines: [], cursor: cursor, tool: tool)
        let hp = metrics.horizontalPageCount
        if hp > 1 {
            let step = clientWidth / Double(hp)
            m.pageDividers = (1...hp).map { Double($0) * step }
        }
        for p in panels where p.isIDEF0Object && p.objectKind != .dfdsRole { m.boxes.append(renderBox(p)) }
        for p in panels where p.objectKind == .dfdsRole { m.boxes.append(renderBox(p)) }
        for ps in refactor.sectors { m.arrows.append(renderArrow(ps)) }
        if mousePressed && draggedSincePress && drawPin == nil && pressedPanel != nil { applyDragPreview(&m) }
        for p in panels {
            switch p.kind {
            case .label(let ps): m.labels.append(renderLabel(ps, p))
            case .text(let i): m.texts.append(renderFreeText(i, p))
            default: break
            }
        }
        for p in panels where p.isFocused || (p.mouseType != .move && p.mouseType != .stop && p === enteredPanel) {
            m.handles.append(handles(p))
        }
        if isArrowChangingState || state == .startPointAdding {
            let W = VisualConstants.borderWidth
            switch borderTypeAt(mousePoint) {
            case IDEF0Side.left: m.borderHighlight = FRectangle(0, 0, W, clientHeight)
            case IDEF0Side.top: m.borderHighlight = FRectangle(0, 0, clientWidth, W)
            case IDEF0Side.right: m.borderHighlight = FRectangle(clientWidth - W, 0, W, clientHeight)
            case IDEF0Side.bottom: m.borderHighlight = FRectangle(0, clientHeight - W, clientWidth, W)
            default: break
            }
        }
        if isArrowChangingState && state != .startPointAdding, let o = rubberBandOrigin, let mp = mousePoint {
            m.rubberBand = (o, mp)
        }
        if let sel = mouseSelection {
            if sel.dr { m.selectionRect = sel.normalized }
            for f in sel.functions {
                let r = f.bounds
                m.selectedOutlines.append(FRectangle(r.x - 2, r.y - 2, r.width + 4, r.height + 4))
            }
            for l in sel.labels {
                if let r = sel.labelBoundsCopy[ObjectIdentifier(l)] ?? l.label?.bounds {
                    m.selectedOutlines.append(FRectangle(r.x - 2, r.y - 2, r.width + 4, r.height + 4))
                }
            }
        }
        return m
    }

    func layoutText(_ text: String, font: FontSpec, color: RGBA, rect: FRectangle, align: Int, pos: Int) -> RenderText {
        let b = TextLayoutEngine.layout(text, font: font, width: rect.width, measurer: measurer)
        let lines = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? []
            : TextLayoutEngine.place(b, in: rect, align: align, pos: pos)
        return RenderText(text: text, font: font, color: color, rect: rect, align: align, lines: lines)
    }

    private func renderBox(_ p: DiagramPanel) -> RenderBox {
        let f = p.function!
        let b = p.bounds
        let font = p.font
        let fg = f.foreground ?? .black
        let bg = f.background ?? .white
        var shape = BoxShape.rectangle
        var lines: [DrawPrimitive] = []
        var dashed: [DrawPrimitive] = []
        var extra: [RenderText] = []
        var textRect = b
        var roleTildes: [DrawPrimitive] = []
        var nameText = p.xText
        var align = TextAlign.center
        var pos = 1
        let code = FunctionCodes.idef0Kod(f)
        switch p.objectKind {
        case .box:
            textRect = FRectangle(b.x, b.y, b.width, b.height - 7)
            if !f.isHaveChilds { lines.append(.line(FloatPoint(b.x + 4, b.y), FloatPoint(b.x, b.y + 4))) }
            let h = TextLayoutEngine.layout(code, font: font, width: 10000, measurer: measurer).height * 0.7
            extra.append(layoutText(code, font: font, color: fg, rect: FRectangle(b.x, b.bottom - h - 3, b.width - 3, h),
                                    align: TextAlign.right, pos: 1))
        case .dfdFunction:
            shape = .roundRectangle(arc: 20)
            textRect = FRectangle(b.x + 2, b.y, b.width - 4, b.height)
            if !f.isHaveChilds { lines.append(.line(FloatPoint(b.x + 15, b.y), FloatPoint(b.x, b.y + 15))) }
            let s = String(f.id)
            let h = TextLayoutEngine.layout(s, font: font, width: 10000, measurer: measurer).height
            extra.append(layoutText(s, font: font, color: fg, rect: FRectangle(b.x, b.bottom - h, b.width - 3, h),
                                    align: TextAlign.right, pos: 1))
        case .dfdsFunction:
            textRect = FRectangle(b.x + 2, b.y, b.width - 4, b.height)
            var short = f.name, long = ""
            if let dn = f.nameObject() as? DFDSName {
                short = dn.shortName ?? ""
                long = dn.longName ?? ""
            }
            nameText = short
            align = TextAlign.center
            pos = 0
            let first = TextLayoutEngine.layout(short, font: font, width: textRect.width, measurer: measurer)
            var rest = textRect
            rest.y += first.height + 2
            rest.height -= first.height + 2
            var bottom = textRect.y + first.height
            let small = FontSpec(name: font.name, style: font.style, size: max(1, font.size - VisualConstants.secondNamePartMinus))
            if let term = f.term, !term.isEmpty {
                dashed.append(.line(FloatPoint(b.x, bottom + 1), FloatPoint(b.right, bottom + 1)))
                let cap = layoutText(VisualConstants.termCaption, font: small, color: fg, rect: rest, align: TextAlign.left, pos: 0)
                let capW = TextLayoutEngine.layout(VisualConstants.termCaption, font: small, width: rest.width, measurer: measurer).width
                extra.append(cap)
                var r = rest
                r.x += capW + 2
                r.width -= capW + 2
                let tb = TextLayoutEngine.layout(term, font: small, width: r.width, measurer: measurer)
                extra.append(layoutText(term, font: small, color: fg, rect: r, align: TextAlign.left, pos: 0))
                bottom = rest.y + tb.height
                rest.y += tb.height + 2
                rest.height -= tb.height + 2
            }
            if !long.isEmpty {
                dashed.append(.line(FloatPoint(b.x, bottom + 1), FloatPoint(b.right, bottom + 1)))
                extra.append(layoutText(long, font: small, color: fg, rect: rest, align: TextAlign.left, pos: 0))
            }
            if !f.isHaveRealChilds { lines.append(.line(FloatPoint(b.right - 4, b.y), FloatPoint(b.right, b.y + 4))) }
            for role in dfdsRoles(of: f) where !b.intersects(role.bounds) {
                let r = role.bounds
                var x = r.center.x, y = r.center.y
                let xc = b.center.x, yc = b.center.y
                if abs(xc - x) > abs(yc - y) { x = xc < x ? r.x : r.right } else { y = yc < y ? r.y : r.bottom }
                roleTildes += ArrowPainterGeometry.tilde(anchor: FloatPoint(x, y), label: b, dotDiameter: 4)
            }
            textRect = FRectangle(textRect.x, textRect.y, textRect.width, textRect.height)
        case .externalReference:
            shape = .externalReference
            lines.append(.line(FloatPoint(b.x + 2, b.y + 2), FloatPoint(b.x + 2, b.bottom)))
            lines.append(.line(FloatPoint(b.x + 2, b.y + 2), FloatPoint(b.right, b.y + 2)))
            if let row = nDataPlugin.findRow(globalId: f.link) {
                extra.append(layoutText(row.kod, font: font, color: fg, rect: FRectangle(b.x + 3, b.y + 3, b.width - 3, b.height - 3),
                                        align: TextAlign.left, pos: 0))
            }
        case .dataStore:
            var left = 20.0
            if let row = nDataPlugin.findRow(globalId: f.link) {
                left = measurer.advance(row.kod, font: font) + 1
                extra.append(layoutText(row.kod, font: font, color: fg, rect: FRectangle(b.x + 0.5, b.y, left - 0.5, b.height),
                                        align: TextAlign.left, pos: 1))
            }
            shape = .dataStore(left: left)
            textRect = FRectangle(b.x + left, b.y, b.width - left, b.height)
        case .dfdsRole:
            shape = .roundRectangle(arc: 4)
        default: break
        }
        var side: [FloatPoint]?
        if p.paintTriangle >= 0 {
            if p.objectKind == .dfdsRole, f.owner != nil {
                side = [FloatPoint(b.x + 3, b.y + 3), FloatPoint(b.right - 3, b.y + 3), FloatPoint(b.right - 3, b.bottom - 3), FloatPoint(b.x + 3, b.bottom - 3)]
            } else if p.objectKind == .externalReference || p.objectKind == .dataStore {
                let c = b.center
                switch p.paintTriangle {
                case IDEF0Side.top: side = [c, FloatPoint(b.x - 1, b.y - 1), FloatPoint(b.right + 1, b.y - 1)]
                case IDEF0Side.left: side = [c, FloatPoint(b.x - 1, b.y - 1), FloatPoint(b.x - 1, b.bottom + 1)]
                case IDEF0Side.right: side = [c, FloatPoint(b.right + 1, b.y - 1), FloatPoint(b.right + 1, b.bottom + 1)]
                default: side = [c, FloatPoint(b.x - 1, b.bottom + 1), FloatPoint(b.right + 1, b.bottom + 1)]
                }
            } else {
                side = p.trianglePath(p.paintTriangle)
            }
        }
        let text = layoutText(nameText, font: font, color: fg, rect: textRect, align: align, pos: pos)
        return RenderBox(functionId: f.elementId, kind: p.objectKind, shape: shape, bounds: b, fill: bg, lineColor: fg,
                         text: text, extraTexts: extra, lines: lines, dashedLines: dashed, sideHighlight: side,
                         roleTildes: roleTildes, isSelected: p.isFocused || (mouseSelection?.contains(p) ?? false),
                         isDecomposed: f.isHaveRealChilds, code: code)
    }

    /// Java `PaintSector.isSelected(MovingArea)`.
    func isSectorSelected(_ ps: PaintSector, _ rec: inout Set<ObjectIdentifier>) -> Bool {
        let as_ = activeSector
        if as_ === ps { return true }
        if rec.contains(ObjectIdentifier(ps)) { return false }
        rec.insert(ObjectIdentifier(ps))
        var res = false
        if as_ != nil {
            if let s = ps.startCrosspoint, !s.isOne(ps.sector) {
                if let o = refactor.opposite(ps, s).first, o.function == ps.function, isSectorSelected(o, &rec) { res = true }
            } else if let e = ps.endCrosspoint, !e.isOne(ps.sector) {
                if let o = refactor.opposite(ps, e).first, o.function == ps.function, isSectorSelected(o, &rec) { res = true }
            }
        }
        if !res, case .panel(let p)? = activeObject, let f = p.function {
            if f == ps.sector.start.function || f == ps.sector.end.function { res = true }
        }
        return res
    }

    /// While boxes are being dragged their stored geometry is unchanged until release (Java re-routes
    /// on mouse release). For live feedback the attached arrow ends follow the boxes here: each end
    /// is mapped proportionally into the moved/resized box and the neighbouring segment keeps the
    /// polyline orthogonal. Release runs the real Ramus routing.
    func applyDragPreview(_ m: inout DiagramRenderModel) {
        var moved: [Int: (old: FRectangle, new: FRectangle)] = [:]
        for p in panels {
            guard let f = p.function, let old = f.storedBounds else { continue }
            let new = p.bounds
            if old != new { moved[f.elementId] = (old, new) }
        }
        guard !moved.isEmpty else { return }
        func map(_ pt: FloatPoint, _ r: (old: FRectangle, new: FRectangle)) -> FloatPoint {
            let fx = r.old.width == 0 ? 0 : (pt.x - r.old.x) / r.old.width
            let fy = r.old.height == 0 ? 0 : (pt.y - r.old.y) / r.old.height
            return FloatPoint(r.new.x + fx * r.new.width, r.new.y + fy * r.new.height)
        }
        for (i, ps) in refactor.sectors.enumerated() {
            let s = moved[ps.sector.start.function?.elementId ?? -1]
            let e = moved[ps.sector.end.function?.elementId ?? -1]
            guard s != nil || e != nil else { continue }
            var pts = ps.polyline
            guard pts.count > 1 else { continue }
            func reconnect(_ endIndex: Int, _ neighbour: Int, to new: FloatPoint) {
                let old = pts[endIndex]
                let horizontal = abs(pts[neighbour].y - old.y) < 0.5
                pts[endIndex] = new
                if pts.count == 2 {
                    // A straight arrow gets a dog-leg through the middle.
                    let a = pts[0], b = pts[1]
                    pts = horizontal
                        ? [a, FloatPoint((a.x + b.x) / 2, a.y), FloatPoint((a.x + b.x) / 2, b.y), b]
                        : [a, FloatPoint(a.x, (a.y + b.y) / 2), FloatPoint(b.x, (a.y + b.y) / 2), b]
                } else if horizontal {
                    pts[neighbour].y = new.y
                } else {
                    pts[neighbour].x = new.x
                }
            }
            if let s { reconnect(0, 1, to: map(pts[0], s)) }
            if let e { let n = pts.count; reconnect(n - 1, n - 2, to: map(pts[n - 1], e)) }
            var a = m.arrows[i]
            let delta = FloatPoint(pts.last!.x - ps.polyline.last!.x, pts.last!.y - ps.polyline.last!.y)
            a.points = pts
            a.strokes = zip(pts, pts.dropFirst()).map { DrawPrimitive.line($0, $1) }
            a.arrowHead = a.arrowHead.map { $0.map { FloatPoint($0.x + delta.x, $0.y + delta.y) } }
            a.tilde = []
            a.start.primitives = []
            a.end.primitives = []
            m.arrows[i] = a
        }
    }

    private func renderArrow(_ ps: PaintSector) -> RenderArrow {
        var strokes: [DrawPrimitive] = []
        var head: [FloatPoint]?
        for i in 0..<ps.pinCount {
            let r = ArrowPainterGeometry.pinPrimitives(ps.pin(i))
            strokes += r.stroke
            if let h = r.head { head = h }
        }
        var rec = Set<ObjectIdentifier>()
        let hovered = mousePin?.sector === ps && !ps.selStart && !ps.selEnd
        let highlighted = hovered || isSectorSelected(ps, &rec)
        var selEnd: [DrawPrimitive] = []
        if ps.selStart, ps.pinCount > 0 { selEnd.append(.line(ps.pin(0).start.point, ps.pin(0).minStart)) }
        if ps.selEnd, ps.pinCount > 0 { selEnd.append(.line(ps.lastPin.end.point, ps.lastPin.minEnd)) }
        func endInfo(start: Bool) -> RenderArrowEnd {
            let tt = start ? ps.startTunnelType : ps.endTunnelType
            let pt = start ? ps.startPoint.point : ps.endPoint.point
            let vt = ps.vectorType(start: start)
            switch tt {
            case CrosspointConstants.tunnelSoft, CrosspointConstants.tunnelSimpleSoft:
                return RenderArrowEnd(primitives: ArrowPainterGeometry.tunnel(at: pt, type: vt, soft: true), linkText: nil)
            case CrosspointConstants.tunnelHard:
                return RenderArrowEnd(primitives: ArrowPainterGeometry.tunnel(at: pt, type: vt, soft: false), linkText: nil)
            default:
                if let l = ps.boundaryLink(start: start), let outer = l.outer {
                    let g = ArrowPainterGeometry.link(at: pt, type: vt, clientWidth: clientWidth, clientHeight: clientHeight)
                    let text = FunctionCodes.linkText(inner: l.inner, outer: outer)
                    return RenderArrowEnd(primitives: [.ellipse(g.circle, filled: false)],
                                          linkText: layoutText(text, font: ps.font, color: ps.color, rect: g.textRect,
                                                               align: g.align, pos: g.verticalPos))
                }
                return RenderArrowEnd(primitives: [], linkText: nil)
            }
        }
        var tilde: [DrawPrimitive] = []
        if ps.showTilda, let l = ps.label {
            tilde = ArrowPainterGeometry.tilde(anchor: ps.tildaPoint, label: realLabelBounds(ps, l.bounds),
                                               dotDiameter: ArrowPainterGeometry.tildeDotDiameter(ps.stroke))
        }
        return RenderArrow(sectorId: ps.sector.elementId, points: ps.polyline, strokes: strokes, arrowHead: head,
                           stroke: ps.stroke, color: ps.color, isHighlighted: highlighted, selectedEnd: selEnd,
                           start: endInfo(start: true), end: endInfo(start: false), tilde: tilde)
    }

    /// Java `getRealWidth/getRealHeight` (DFDS labels grow by 2 per extra row).
    func realLabelBounds(_ ps: PaintSector, _ b: FRectangle) -> FRectangle {
        guard isDFDSLabel(ps), let n = ps.stream?.added.count, n > 1 else { return b }
        return FRectangle(b.x, b.y, b.width + Double(n - 1) * 2, b.height + Double(n - 1) * 2)
    }

    private func renderLabel(_ ps: PaintSector, _ p: DiagramPanel) -> RenderLabel {
        let b = p.bounds
        var outline: [FloatPoint]?
        var stacked: [[FloatPoint]] = []
        var rect = b
        let dfds = isDFDSLabel(ps)
        if dfds {
            rect.x += 0.5
            let maxX = b.right + 0.5
            var xm = maxX - 4
            if b.x > xm - 2 { xm = maxX }
            var ym = b.bottom - 2
            if b.y > ym - 1 { ym = b.bottom }
            let path = [FloatPoint(xm, b.bottom), FloatPoint(xm, ym), FloatPoint(maxX, ym), FloatPoint(maxX, b.y),
                        FloatPoint(b.x, b.y), FloatPoint(b.x, b.bottom), FloatPoint(xm, b.bottom), FloatPoint(maxX, ym)]
            outline = path
            let transparent = ps.label?.isTransparent ?? true
            let c = (!transparent ? ps.stream?.added.count : nil) ?? 1
            var i = c - 1
            while i > 0 {
                stacked.append(path.map { FloatPoint($0.x + Double(i) * 2, $0.y + Double(i) * 2) })
                i -= 1
            }
        }
        let text = layoutText(dfds ? labelText(ps) : p.xText, font: ps.font, color: ps.color, rect: rect,
                              align: ps.sector.textAligment, pos: dfds ? 0 : 1)
        return RenderLabel(sectorId: ps.sector.elementId, bounds: b, isTransparent: ps.label?.isTransparent ?? true,
                           text: text, outline: outline, stackedOutlines: stacked,
                           isSelected: p.isFocused, isNegative: enteredPanel?.labelSector?.stream != nil
                            && enteredPanel?.labelSector?.stream == ps.stream)
    }

    private func renderFreeText(_ i: Int, _ p: DiagramPanel) -> RenderFreeText {
        let t = refactor.texts[i]
        return RenderFreeText(index: i, bounds: p.bounds,
                              text: layoutText(p.xText, font: p.font, color: t.color ?? .black, rect: p.bounds,
                                               align: TextAlign.center, pos: 1),
                              isSelected: p.isFocused)
    }

    /// Java `MovingPanel.paintBorder`: 8 squares (4 screen px) when focused, hovered grip outline.
    private func handles(_ p: DiagramPanel) -> RenderHandles {
        let r = p.bounds
        let w = VisualConstants.resizeGripPixels / zoom, h = w
        var squares: [FRectangle] = []
        if p.isFocused {
            squares = [FRectangle(r.x, r.y, w, h), FRectangle(r.right - w, r.y, w, h), FRectangle(r.x, r.bottom - h, w, h),
                       FRectangle(r.right - w, r.bottom - h, w, h), FRectangle(r.x + r.width / 2 - w / 2, r.y, w, h),
                       FRectangle(r.right - w, r.y + r.height / 2 - h / 2, w, h),
                       FRectangle(r.x + r.width / 2 - w / 2, r.bottom - h, w, h), FRectangle(r.x, r.y + r.height / 2 - h / 2, w, h)]
        }
        var grip: FRectangle?
        switch p.mouseType {
        case .resizeBottom: grip = FRectangle(r.x, r.bottom - h, r.width, h)
        case .resizeTop: grip = FRectangle(r.x, r.y, r.width, h)
        case .resizeLeft: grip = FRectangle(r.x, r.y, w, r.height)
        case .resizeRight: grip = FRectangle(r.right - w, r.y, w, r.height)
        case .resizeBottomLeft: grip = FRectangle(r.x, r.bottom - h, w, h)
        case .resizeLeftTop: grip = FRectangle(r.x, r.y, w, h)
        case .resizeTopRight: grip = FRectangle(r.right - w, r.y, w, h)
        case .resizeRightBottom: grip = FRectangle(r.right - w, r.bottom - h, w, h)
        default: break
        }
        return RenderHandles(squares: squares, grip: grip)
    }
}

extension DiagramRenderModel {
    public static func == (a: DiagramRenderModel, b: DiagramRenderModel) -> Bool {
        a.functionId == b.functionId && a.boxes == b.boxes && a.arrows == b.arrows && a.labels == b.labels
            && a.texts == b.texts && a.handles == b.handles && a.borderHighlight == b.borderHighlight
            && a.rubberBandStorage == b.rubberBandStorage && a.selectionRect == b.selectionRect
            && a.selectedOutlines == b.selectedOutlines && a.cursor == b.cursor && a.tool == b.tool
            && a.clientWidth == b.clientWidth && a.clientHeight == b.clientHeight && a.pageDividers == b.pageDividers
            && a.showNet == b.showNet && a.diagramType == b.diagramType
    }

    public func hash(into h: inout Hasher) {
        h.combine(functionId)
        h.combine(boxes)
        h.combine(arrows)
        h.combine(labels)
    }
}
