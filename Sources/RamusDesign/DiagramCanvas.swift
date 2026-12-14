// Part of Ramus for macOS, GPL-3.0.
// Draws a DiagramScene: the IDEF0 kit frame, activity boxes, routed arrows, labels and squiggles.
// Pure rendering; hit-testing and editing gestures are layered on top by RamusUI.

import SwiftUI

public struct DiagramCanvas: View {
    public let scene: DiagramScene
    public var selection: Set<String>
    public var showsGrid: Bool

    public init(scene: DiagramScene, selection: Set<String> = [], showsGrid: Bool = false) {
        self.scene = scene; self.selection = selection; self.showsGrid = showsGrid
    }

    public static let headerHeight: CGFloat = 64
    public static let footerHeight: CGFloat = 44

    public var pageSize: CGSize {
        CGSize(width: scene.size.width, height: scene.size.height + Self.headerHeight + Self.footerHeight)
    }

    public var body: some View {
        Canvas { ctx, _ in
            let page = CGRect(origin: .zero, size: pageSize)
            let body = CGRect(x: 0, y: Self.headerHeight, width: scene.size.width, height: scene.size.height)

            if showsGrid { drawGrid(&ctx, in: body) }
            drawFrame(&ctx, page: page, body: body)

            var c = ctx
            c.translateBy(x: body.minX, y: body.minY)
            for arrow in scene.arrows { draw(arrow, in: &c) }
            for label in scene.labels { draw(label, in: &c) }
            for box in scene.boxes { draw(box, in: &c) }
        }
        .frame(width: pageSize.width, height: pageSize.height)
        .background(RamusTheme.Palette.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    // MARK: Frame

    private func drawGrid(_ ctx: inout GraphicsContext, in body: CGRect) {
        var p = Path()
        let step: CGFloat = 20
        var x = body.minX + step
        while x < body.maxX { p.move(to: CGPoint(x: x, y: body.minY)); p.addLine(to: CGPoint(x: x, y: body.maxY)); x += step }
        var y = body.minY + step
        while y < body.maxY { p.move(to: CGPoint(x: body.minX, y: y)); p.addLine(to: CGPoint(x: body.maxX, y: y)); y += step }
        ctx.stroke(p, with: .color(RamusTheme.Palette.canvasGrid), lineWidth: 0.5)
    }

    private func drawFrame(_ ctx: inout GraphicsContext, page: CGRect, body: CGRect) {
        let line = GraphicsContext.Shading.color(RamusTheme.Palette.frameLine)
        let w = page.width, hh = Self.headerHeight
        var p = Path()
        p.addRect(page.insetBy(dx: 0.5, dy: 0.5))
        p.move(to: CGPoint(x: 0, y: body.minY)); p.addLine(to: CGPoint(x: w, y: body.minY))
        p.move(to: CGPoint(x: 0, y: body.maxY)); p.addLine(to: CGPoint(x: w, y: body.maxY))
        // Header columns: USED AT | AUTHOR/PROJECT/NOTES | status | READER/DATE | CONTEXT
        let x1 = w * 0.165, x2 = w * 0.50, x3 = w * 0.69, x4 = w * 0.86
        for x in [x1, x2, x3, x4] { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: hh)) }
        let rowH = hh / 4
        for i in 1..<4 {
            p.move(to: CGPoint(x: x2, y: rowH * CGFloat(i))); p.addLine(to: CGPoint(x: x4, y: rowH * CGFloat(i)))
        }
        // Footer columns: NODE | TITLE | NUMBER
        let f1 = w * 0.2, f2 = w * 0.8
        for x in [f1, f2] { p.move(to: CGPoint(x: x, y: body.maxY)); p.addLine(to: CGPoint(x: x, y: page.maxY)) }
        ctx.stroke(p, with: line, lineWidth: 1)

        let s = scene.sheet
        func caption(_ t: String, _ x: CGFloat, _ y: CGFloat, value: String = "") {
            let text = Text(t).font(.system(size: 8.5, weight: .medium)).foregroundStyle(RamusTheme.Palette.frameText)
                + Text(value.isEmpty ? "" : "  " + value).font(.system(size: 10)).foregroundStyle(.primary)
            ctx.draw(text, at: CGPoint(x: x + 5, y: y), anchor: .leading)
        }
        caption("USED AT:", 0, rowH * 0.5, value: s.usedAt)
        caption("AUTHOR:", x1, rowH * 0.5, value: s.author)
        caption("PROJECT:", x1, rowH * 1.5, value: s.project)
        caption("NOTES:", x1, rowH * 3.5, value: s.notes)
        caption("DATE:", x1 + (x2 - x1) * 0.62, rowH * 0.5, value: s.date)
        caption("REV:", x1 + (x2 - x1) * 0.62, rowH * 1.5, value: s.revision)
        for (i, name) in ["WORKING", "DRAFT", "RECOMMENDED", "PUBLICATION"].enumerated() {
            let y = rowH * (CGFloat(i) + 0.5)
            let mark = CGRect(x: x2 + 5, y: y - 4, width: 8, height: 8)
            if s.status == i {
                ctx.fill(Path(roundedRect: mark, cornerRadius: 2), with: .color(RamusTheme.Palette.accent))
            } else {
                ctx.stroke(Path(roundedRect: mark, cornerRadius: 2), with: line, lineWidth: 0.75)
            }
            caption(name, x2 + 14, y)
        }
        caption("READER", x3, rowH * 0.5, value: s.reader)
        caption("DATE", x3 + (x4 - x3) * 0.62, rowH * 0.5, value: s.readerDate)
        caption("CONTEXT:", x4, rowH * 0.5)
        ctx.draw(Text(s.context).font(.system(size: 11, weight: .medium)), at: CGPoint(x: (x4 + w) / 2, y: hh * 0.62))

        let fy = body.maxY + Self.footerHeight / 2
        caption("NODE:", 0, fy, value: s.node)
        caption("TITLE:", f1, body.maxY + 11)
        ctx.draw(Text(s.title).font(.system(size: 13, weight: .medium)), at: CGPoint(x: (f1 + f2) / 2, y: fy + 4))
        caption("NUMBER:", f2, fy, value: s.number)
    }

    // MARK: Elements

    private func draw(_ arrow: DiagramScene.Arrow, in ctx: inout GraphicsContext) {
        guard arrow.points.count > 1 else { return }
        let selected = selection.contains(arrow.id)
        let path = Self.roundedPolyline(arrow.points, radius: 9)
        if selected {
            ctx.stroke(path, with: .color(RamusTheme.Palette.selectionHalo),
                       style: StrokeStyle(lineWidth: arrow.width + 7, lineCap: .round, lineJoin: .round))
        }
        ctx.stroke(path, with: .color(arrow.color),
                   style: StrokeStyle(lineWidth: arrow.width, lineCap: .round, lineJoin: .round, dash: arrow.dash))
        if arrow.end == .arrow, let tip = arrow.points.last {
            let prev = arrow.points[arrow.points.count - 2]
            let a = atan2(tip.y - prev.y, tip.x - prev.x)
            let l: CGFloat = 9 + arrow.width, spread: CGFloat = 0.36
            var head = Path()
            head.move(to: tip)
            head.addLine(to: CGPoint(x: tip.x - cos(a - spread) * l, y: tip.y - sin(a - spread) * l))
            head.addLine(to: CGPoint(x: tip.x - cos(a + spread) * l, y: tip.y - sin(a + spread) * l))
            head.closeSubpath()
            ctx.fill(head, with: .color(arrow.color))
        }
        for j in arrow.junctions {
            ctx.fill(Path(ellipseIn: CGRect(x: j.x - 2.5, y: j.y - 2.5, width: 5, height: 5)), with: .color(arrow.color))
        }
    }

    private func draw(_ label: DiagramScene.Label, in ctx: inout GraphicsContext) {
        if label.tilde.count > 1 {
            var p = Path(); p.addLines(label.tilde)
            ctx.stroke(p, with: .color(label.color.opacity(0.8)),
                       style: StrokeStyle(lineWidth: 0.8, lineCap: .round, lineJoin: .round))
        }
        let text = Text(label.text).font(label.font).foregroundStyle(label.color)
        let resolved = ctx.resolve(text)
        ctx.draw(resolved, in: label.frame)
        if selection.contains(label.id) {
            ctx.stroke(Path(roundedRect: label.frame.insetBy(dx: -4, dy: -3), cornerRadius: 5),
                       with: .color(RamusTheme.Palette.selection), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }

    private func draw(_ box: DiagramScene.Box, in ctx: inout GraphicsContext) {
        let selected = selection.contains(box.id)
        let r = box.frame
        let shape: Path
        switch box.kind {
        case .function: shape = Path(roundedRect: r, cornerRadius: 7, style: .continuous)
        case .role: shape = Path(roundedRect: r, cornerRadius: min(r.height, r.width) / 2, style: .continuous)
        case .externalReference, .dataStore: shape = Path(roundedRect: r, cornerRadius: 3, style: .continuous)
        }
        if selected {
            ctx.stroke(shape, with: .color(RamusTheme.Palette.selectionHalo), lineWidth: 8)
        }
        var shadowed = ctx
        shadowed.addFilter(.shadow(color: .black.opacity(0.16), radius: 5, y: 2))
        shadowed.fill(shape, with: .color(box.fill))
        ctx.stroke(shape, with: .color(selected ? RamusTheme.Palette.selection : .black.opacity(0.75)),
                   lineWidth: selected ? 2 : 1)
        if box.kind == .dataStore {
            var p = Path(); p.move(to: CGPoint(x: r.minX + 22, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + 22, y: r.maxY))
            ctx.stroke(p, with: .color(.black.opacity(0.75)), lineWidth: 1)
        }
        ctx.draw(ctx.resolve(Text(box.title).font(box.font).foregroundStyle(box.textColor)),
                 in: r.insetBy(dx: 8, dy: 8).offsetBy(dx: 0, dy: max(0, (r.height - 16) / 2 - 10)))
        ctx.draw(Text(box.nodeNumber).font(RamusTheme.Typography.nodeNumber).foregroundStyle(box.textColor.opacity(0.85)),
                 at: CGPoint(x: r.maxX - 6, y: r.maxY - 5), anchor: .bottomTrailing)
        if !box.hasChildren, box.kind == .function {
            // Leaf marker: a short diagonal in the top-left corner, as IDEF0 prescribes.
            var p = Path(); p.move(to: CGPoint(x: r.minX + 12, y: r.minY + 1)); p.addLine(to: CGPoint(x: r.minX + 1, y: r.minY + 12))
            ctx.stroke(p, with: .color(.black.opacity(0.75)), lineWidth: 1)
        }
    }

    /// Orthogonal polyline with rounded corners — IDEF0 arrows bend in arcs, never sharp corners.
    public static func roundedPolyline(_ pts: [CGPoint], radius: CGFloat) -> Path {
        var p = Path()
        guard let first = pts.first else { return p }
        p.move(to: first)
        guard pts.count > 2 else { pts.dropFirst().forEach { p.addLine(to: $0) }; return p }
        for i in 1..<(pts.count - 1) {
            let a = pts[i - 1], b = pts[i], c = pts[i + 1]
            let r = min(radius, hypot(b.x - a.x, b.y - a.y) / 2, hypot(c.x - b.x, c.y - b.y) / 2)
            p.addArc(tangent1End: b, tangent2End: c, radius: r)
        }
        p.addLine(to: pts[pts.count - 1])
        return p
    }
}
