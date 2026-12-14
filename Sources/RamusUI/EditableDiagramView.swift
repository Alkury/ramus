// Part of Ramus for macOS, GPL-3.0.
// The interactive diagram canvas: draws DiagramEditor's render model (the exact geometry Ramus
// stores and prints) in the macOS 27 look, and feeds pointer/keyboard input back to the editor.

import AppKit
import RamusDesign
import RamusIDEF0
import SwiftUI

struct EditableDiagramView: View {
    @Bindable var host: DiagramEditorHost
    var zoom: CGFloat
    var showsGrid: Bool

    var body: some View {
        GeometryReader { geo in
            if let e = host.editor {
                let _ = host.revision
                let page = CGSize(width: e.clientWidth, height: e.metrics.topPart + e.clientHeight + e.metrics.bottomPart)
                let fit = max(0.1, min((geo.size.width - 64) / page.width, (geo.size.height - 120) / page.height))
                let scale = fit * zoom
                let size = CGSize(width: page.width * scale, height: page.height * scale)
                ScrollView([.horizontal, .vertical]) {
                    ZStack(alignment: .topLeading) {
                        DiagramPage(model: e.renderModel, kit: e.frameKit, top: e.metrics.topPart, bottom: e.metrics.bottomPart,
                                    showsGrid: showsGrid)
                            .frame(width: page.width, height: page.height)
                            .scaleEffect(scale, anchor: .topLeading)
                            .frame(width: size.width, height: size.height, alignment: .topLeading)
                            .background(RamusTheme.Palette.canvas)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        DiagramInteraction(host: host, scale: scale, top: e.metrics.topPart)
                            .frame(width: size.width, height: size.height)
                    }
                    .padding(.horizontal, max(32, (geo.size.width - size.width) / 2))
                    .padding(.vertical, max(40, (geo.size.height - size.height) / 2))
                }
                .defaultScrollAnchor(.center)
                .overlay(alignment: .top) {
                    if let pending = e.pendingCrossDiagramStart {
                        Label(pending.canFinishHere
                              ? String(localized: "Click where the arrow should end on this diagram")
                              : String(localized: "Open a diagram that is not a parent or child to finish the arrow"),
                              systemImage: "arrow.triangle.turn.up.right.diamond")
                            .font(.callout)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .glassEffect(.regular, in: .capsule)
                            .padding(.top, 12)
                    }
                }
            }
        }
        .background(.background.secondary)
        .sheet(item: $host.renameRequest) { r in RenameSheet(host: host, request: r) }
        .sheet(isPresented: Binding(get: { host.decomposeFunctionId != nil }, set: { if !$0 { host.decomposeFunctionId = nil } })) {
            DecomposeSheet(host: host)
        }
        .sheet(isPresented: Binding(get: { host.arrowOptionsFor != nil }, set: { if !$0 { host.arrowOptionsFor = nil } })) {
            if let id = host.arrowOptionsFor { ArrowOptionsSheet(host: host, sectorId: id) }
        }
        .alert(host.message ?? "", isPresented: Binding(get: { host.message != nil }, set: { if !$0 { host.message = nil } })) {
            Button("OK") { host.message = nil }
        }
    }
}

// MARK: - Drawing

/// Renders one page (IDEF0 frame + drawing area) in diagram units.
struct DiagramPage: View {
    let model: DiagramRenderModel
    let kit: DiagramFrameKit
    let top: Double
    let bottom: Double
    let showsGrid: Bool
    /// The look of Ramus for Java/Windows (cream paper, black lines, Java frame) for teachers.
    var classic = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { ctx, size in
            drawFrame(&ctx, width: size.width)
            var c = ctx
            c.translateBy(x: 0, y: top)
            c.clip(to: Path(CGRect(x: 0, y: 0, width: model.clientWidth, height: model.clientHeight)))
            if showsGrid || model.showNet { drawGrid(&c) }
            if let b = model.borderHighlight {
                c.fill(Path(rect(b)), with: .color(Color.accentColor.opacity(0.18)))
            }
            for a in model.arrows { draw(a, &c) }
            for l in model.labels { draw(l, &c) }
            for b in model.boxes { draw(b, &c) }
            for t in model.texts {
                drawText(t.text, &c)
                if t.isSelected { c.stroke(Path(rect(t.bounds).insetBy(dx: -2, dy: -2)), with: .color(.accentColor), style: StrokeStyle(lineWidth: 1, dash: [3, 2])) }
            }
            for r in model.selectedOutlines {
                c.stroke(Path(roundedRect: rect(r).insetBy(dx: -2, dy: -2), cornerRadius: 3), with: .color(.accentColor), lineWidth: 1.5)
            }
            for h in model.handles {
                for sq in h.squares {
                    let r = rect(sq).insetBy(dx: -1, dy: -1)
                    c.fill(Path(roundedRect: r, cornerRadius: 1.5), with: .color(.white))
                    c.stroke(Path(roundedRect: r, cornerRadius: 1.5), with: .color(.accentColor), lineWidth: 1)
                }
                if let g = h.grip { c.fill(Path(rect(g)), with: .color(Color.accentColor.opacity(0.25))) }
            }
            if let (a, b) = model.rubberBand {
                var p = Path(); p.move(to: pt(a)); p.addLine(to: pt(b))
                c.stroke(p, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.2, dash: [5, 6]))
            }
            if let s = model.selectionRect {
                c.fill(Path(rect(s)), with: .color(Color.accentColor.opacity(0.08)))
                c.stroke(Path(rect(s)), with: .color(.accentColor), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
        }
    }

    // Colours: the model's black lines and text follow the appearance; other colours keep their hue
    // and are lifted in dark mode so they stay legible.
    func ink(_ c: RGBA) -> Color {
        if classic { return fill(c) }
        if c.red == 0 && c.green == 0 && c.blue == 0 { return .primary }
        var r = Double(c.red) / 255, g = Double(c.green) / 255, b = Double(c.blue) / 255
        if scheme == .dark {
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let t = lum < 0.4 ? (0.4 - lum) * 1.4 : 0
            r += (1 - r) * t; g += (1 - g) * t; b += (1 - b) * t
        }
        return Color(red: r, green: g, blue: b, opacity: Double(c.alpha) / 255)
    }

    func fill(_ c: RGBA) -> Color {
        Color(red: Double(c.red) / 255, green: Double(c.green) / 255, blue: Double(c.blue) / 255, opacity: Double(c.alpha) / 255)
    }

    func pt(_ p: FloatPoint) -> CGPoint { CGPoint(x: p.x, y: p.y) }
    func rect(_ r: FRectangle) -> CGRect { CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }

    func path(_ p: DrawPrimitive) -> (Path, filled: Bool) {
        var path = Path()
        switch p {
        case .line(let a, let b): path.move(to: pt(a)); path.addLine(to: pt(b)); return (path, false)
        case .arc: path.addLines(p.flatten(segments: 10).map(pt)); return (path, false)
        case .polygon(let ps, let filled): path.addLines(ps.map(pt)); path.closeSubpath(); return (path, filled)
        case .ellipse(let r, let filled): path.addEllipse(in: rect(r)); return (path, filled)
        }
    }

    func stroke(_ p: DrawPrimitive, _ color: Color, _ width: Double, dash: [CGFloat] = [], _ c: inout GraphicsContext) {
        let (path, filled) = self.path(p)
        if filled { c.fill(path, with: .color(color)) } else {
            c.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
        }
    }

    func draw(_ a: RenderArrow, _ c: inout GraphicsContext) {
        let color = ink(a.color)
        var width = 1.0, dash: [CGFloat] = []
        if case let .basic(w, _, _, _, d, _) = a.stroke {
            width = max(1, w)
            dash = (d ?? []).map { CGFloat($0) }
        }
        if a.isHighlighted {
            for p in a.strokes { stroke(p, Color.accentColor.opacity(0.28), width + 6, &c) }
        }
        for p in a.strokes { stroke(p, color, width, dash: dash, &c) }
        if let head = a.arrowHead {
            var h = Path(); h.addLines(head.map(pt)); h.closeSubpath()
            c.fill(h, with: .color(color))
        }
        for end in [a.start, a.end] {
            for p in end.primitives { stroke(p, color, 1, &c) }
            if let t = end.linkText { drawText(t, &c) }
        }
        for p in a.tilde { stroke(p, color, 0.8, &c) }
        for p in a.selectedEnd { stroke(p, .accentColor, 3, &c) }
    }

    func draw(_ l: RenderLabel, _ c: inout GraphicsContext) {
        for o in l.stackedOutlines {
            var p = Path(); p.addLines(o.map(pt))
            c.stroke(p, with: .color(.primary.opacity(0.7)), lineWidth: 0.8)
        }
        if let o = l.outline {
            var p = Path(); p.addLines(o.map(pt))
            c.fill(p, with: .color(RamusTheme.Palette.canvas))
            c.stroke(p, with: .color(.primary.opacity(0.7)), lineWidth: 0.8)
        }
        drawText(l.text, &c)
        if l.isSelected {
            c.stroke(Path(roundedRect: rect(l.bounds).insetBy(dx: -2, dy: -1), cornerRadius: 3), with: .color(.accentColor),
                     style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        }
    }

    func draw(_ b: RenderBox, _ c: inout GraphicsContext) {
        let r = rect(b.bounds)
        let shape: Path
        switch b.shape {
        case .roundRectangle(let arc): shape = Path(roundedRect: r, cornerRadius: arc / 2, style: .continuous)
        default: shape = Path(r)
        }
        var shadowed = c
        if !classic { shadowed.addFilter(.shadow(color: .black.opacity(0.14), radius: 4, y: 2)) }
        shadowed.fill(shape, with: .color(fill(b.fill)))
        if case .rectangle = b.shape { c.stroke(shape, with: .color(.black.opacity(0.8)), lineWidth: 1) }
        if case .roundRectangle = b.shape { c.stroke(shape, with: .color(.black.opacity(0.8)), lineWidth: 1) }
        for p in b.lines { stroke(p, .black.opacity(0.8), 1, &c) }
        for p in b.dashedLines { stroke(p, .black.opacity(0.8), 1, dash: [4, 3], &c) }
        for p in b.roleTildes { stroke(p, ink(b.lineColor), 1, &c) }
        if let side = b.sideHighlight {
            var p = Path(); p.addLines(side.map(pt)); p.closeSubpath()
            c.fill(p, with: .color(Color.accentColor.opacity(0.45)))
        }
        drawText(b.text, &c, keepColor: true)
        for t in b.extraTexts { drawText(t, &c, keepColor: true) }
        if b.isSelected {
            c.stroke(Path(roundedRect: r.insetBy(dx: -3, dy: -3), cornerRadius: 4), with: .color(.accentColor), lineWidth: 2)
        }
    }

    /// Text lines at Ramus's baselines. Box text keeps its stored colour (it sits on the box fill).
    func drawText(_ t: RenderText, _ c: inout GraphicsContext, keepColor: Bool = false) {
        guard !t.lines.isEmpty else { return }
        let size = CGFloat(t.font.size)
        let ns = NSFont(name: t.font.isBold ? "LucidaGrande-Bold" : "LucidaGrande", size: size) ?? .systemFont(ofSize: size)
        var font = Font(ns)
        if t.font.isItalic { font = font.italic() }
        let color = keepColor ? fill(t.color) : ink(t.color)
        for line in t.lines {
            c.draw(Text(line.text).font(font).foregroundStyle(color),
                   at: CGPoint(x: line.origin.x, y: line.origin.y - ns.ascender), anchor: .topLeading)
        }
    }

    func drawGrid(_ c: inout GraphicsContext) {
        var p = Path()
        let step = 6.0 * 3
        var x = step
        while x < model.clientWidth { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: model.clientHeight)); x += step }
        var y = step
        while y < model.clientHeight { p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: model.clientWidth, y: y)); y += step }
        c.stroke(p, with: .color(RamusTheme.Palette.canvasGrid), lineWidth: 0.5)
    }

    // MARK: IDEF0 frame ("kit")

    func drawFrame(_ ctx: inout GraphicsContext, width W: Double) {
        let H = model.clientHeight, fy = top + H
        let lineColor: Color = classic ? .black : RamusTheme.Palette.frameLine
        let textColor: Color = classic ? .black : .primary
        let capColor: Color = classic ? .black : RamusTheme.Palette.frameText
        let line = GraphicsContext.Shading.color(lineColor)
        // Java's cell geometry (MovingArea.paintTop / paintBottom).
        let L = FrameHeaderLayout(pageWidth: Int(W), height: Int(top))
        let x3 = Double(L.x3), x2 = Double(L.x2), row = Double(L.row), rx = Double(L.readerX), cx = Double(L.contextX)
        let dateX = x3 + (x2 - x3) * 0.62
        var p = Path()
        p.addRect(CGRect(x: 0.5, y: 0.5, width: W - 1, height: top + H + bottom - 1))
        p.move(to: CGPoint(x: 0, y: top)); p.addLine(to: CGPoint(x: W, y: top))
        p.move(to: CGPoint(x: 0, y: fy)); p.addLine(to: CGPoint(x: W, y: fy))
        for x in [x3, x2, x2 + row, rx, cx] { p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: top)) }
        for i in 1..<4 {
            let y = row * Double(i)
            p.move(to: CGPoint(x: x2, y: y)); p.addLine(to: CGPoint(x: cx, y: y))
        }
        let F = FrameFooterLayout(pageWidth: Int(W), height: Int(bottom))
        let f1 = Double(F.titleX), f2 = Double(F.numberX)
        for x in [f1, f2] { p.move(to: CGPoint(x: x, y: fy)); p.addLine(to: CGPoint(x: x, y: fy + bottom)) }
        ctx.stroke(p, with: line, lineWidth: classic ? 1 : 0.8)

        let capFont: Font = classic ? .system(size: 7.5) : .system(size: 6.5, weight: .semibold)
        let valFont: Font = .system(size: classic ? 7.5 : 8)
        /// Draws a caption and returns where its value may start.
        @discardableResult
        func cap(_ t: String, _ x: Double, _ y: Double) -> Double {
            let r = ctx.resolve(Text(t).font(capFont).foregroundStyle(capColor))
            ctx.draw(r, at: CGPoint(x: x + 3, y: y), anchor: .topLeading)
            return x + 3 + r.measure(in: CGSize(width: 400, height: 40)).width + 4
        }
        /// A value wrapped inside its cell, never spilling into the next one.
        func value(_ t: String, _ r: CGRect, center: Bool = false) {
            guard !t.isEmpty, r.width > 4 else { return }
            let text = ctx.resolve(Text(t).font(valFont).foregroundStyle(textColor))
            let size = text.measure(in: CGSize(width: r.width, height: r.height))
            let x = center ? r.minX + max(0, (r.width - size.width) / 2) : r.minX
            ctx.draw(text, in: CGRect(x: x, y: r.minY, width: min(r.width, size.width + 1), height: r.height))
        }
        // USED AT: label, value centred below and wrapped.
        cap("USED AT:", 0, 3)
        value(kit.usedAt, CGRect(x: 4, y: row + 1, width: x3 - 8, height: top - row - 3), center: true)
        // AUTHOR / PROJECT / NOTES with DATE / REV on the right of the cell.
        let ax = max(cap("AUTHOR:", x3, 3), cap("PROJECT:", x3, row + 3))
        value(kit.author, CGRect(x: ax, y: 2.5, width: dateX - ax - 4, height: row - 1))
        value(kit.project, CGRect(x: ax, y: row + 2.5, width: dateX - ax - 4, height: row * 2 - 2))
        let nx = cap("NOTES:", x3, row * 3 + 3)
        value("1 2 3 4 5 6 7 8 9 10", CGRect(x: nx, y: row * 3 + 2.5, width: x2 - nx - 2, height: row))
        let dx = max(cap("DATE:", dateX, 3), cap("REV:", dateX, row + 3))
        value(kit.date, CGRect(x: dx, y: 2.5, width: x2 - dx - 2, height: row))
        value(kit.revision, CGRect(x: dx, y: row + 2.5, width: x2 - dx - 2, height: row))
        // Status column: the current one is a filled square.
        for (i, name) in ["WORKING", "DRAFT", "RECOMMENDED", "PUBLICATION"].enumerated() {
            let y = row * Double(i)
            if kit.statusType == i {
                ctx.fill(Path(CGRect(x: x2, y: y, width: row, height: row)), with: .color(classic ? .black : RamusTheme.Palette.accent))
            }
            cap(name, x2 + row, y + 3)
        }
        cap("READER", rx, 3)
        cap("DATE", cx - 26, 3)
        for (i, r) in kit.readers.prefix(3).enumerated() {
            value(r.name, CGRect(x: rx + 3, y: row * Double(i + 1) + 2, width: (cx - rx) * 0.6, height: row))
            value(r.date, CGRect(x: rx + (cx - rx) * 0.62, y: row * Double(i + 1) + 2, width: (cx - rx) * 0.38 - 3, height: row))
        }
        cap("CONTEXT:", cx, 3)
        if kit.isTopDiagram {
            ctx.draw(Text("TOP").font(.system(size: 9, weight: .medium)).foregroundStyle(textColor), at: CGPoint(x: (cx + W) / 2, y: top * 0.62))
        } else if !kit.contextBoxes.isEmpty {
            // Thumbnail of the parent diagram with this box highlighted.
            let area = CGRect(x: cx + 6, y: row * 0.9, width: W - cx - 12, height: top - row * 1.2)
            let s = min(area.width / model.clientWidth, area.height / model.clientHeight)
            for (i, b) in kit.contextBoxes.enumerated() {
                let r = CGRect(x: area.minX + b.x * s, y: area.minY + b.y * s, width: b.width * s, height: b.height * s)
                if i == kit.contextCurrentIndex { ctx.fill(Path(r), with: .color(textColor)) } else { ctx.stroke(Path(r), with: line, lineWidth: 0.6) }
            }
        }
        cap(classic ? "Node:" : "NODE:", 0, fy + 3)
        value(kit.node, CGRect(x: 4, y: fy + bottom * 0.4, width: f1 - 8, height: bottom * 0.6))
        cap(classic ? "Title:" : "TITLE:", f1, fy + 3)
        let title = ctx.resolve(Text(kit.title).font(.system(size: 10, weight: classic ? .regular : .semibold)).foregroundStyle(textColor))
        let ts = title.measure(in: CGSize(width: f2 - f1 - 12, height: bottom - 12))
        ctx.draw(title, in: CGRect(x: (f1 + f2 - ts.width) / 2, y: fy + max(12, (bottom - ts.height) / 2 + 4), width: ts.width + 1, height: ts.height))
        cap(classic ? "Number:" : "NUMBER:", f2, fy + 3)
        value(kit.number, CGRect(x: f2 + 4, y: fy + bottom * 0.4, width: W - f2 - 8, height: bottom * 0.6))
    }
}

// MARK: - Input

/// Transparent AppKit layer over the page: exact clicks, click counts, modifiers, right-click menus,
/// cursor shapes and editing keys go straight to the DiagramEditor.
struct DiagramInteraction: NSViewRepresentable {
    let host: DiagramEditorHost
    let scale: CGFloat
    let top: Double

    func makeNSView(context: Context) -> InteractionView {
        let v = InteractionView()
        v.host = host
        return v
    }

    func updateNSView(_ v: InteractionView, context: Context) {
        v.host = host
        v.scale = scale
        v.top = top
    }

    final class InteractionView: NSView {
        weak var host: DiagramEditorHost?
        var scale: CGFloat = 1
        var top: Double = 0
        private var tracking: NSTrackingArea?

        override var isFlipped: Bool { true }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let t = tracking { removeTrackingArea(t) }
            let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                   owner: self, userInfo: nil)
            addTrackingArea(t)
            tracking = t
        }

        func point(_ e: NSEvent) -> FloatPoint {
            let p = convert(e.locationInWindow, from: nil)
            return FloatPoint(p.x / scale, p.y / scale - top)
        }

        func mods(_ e: NSEvent) -> PointerModifiers {
            var m: PointerModifiers = []
            if e.modifierFlags.contains(.shift) { m.insert(.shift) }
            if e.modifierFlags.contains(.command) || e.modifierFlags.contains(.control) { m.insert(.control) }
            if e.modifierFlags.contains(.option) { m.insert(.option) }
            return m
        }

        var editor: DiagramEditor? { MainActor.assumeIsolated { host?.editor } }

        override func mouseDown(with e: NSEvent) {
            window?.makeFirstResponder(self)
            guard let ed = editor else { return }
            let r = ed.pointerDown(point(e), modifiers: mods(e))
            MainActor.assumeIsolated { host?.handle(r) }
        }

        override func mouseDragged(with e: NSEvent) {
            editor?.pointerDragged(point(e))
        }

        override func mouseUp(with e: NSEvent) {
            guard let ed = editor else { return }
            let r = ed.pointerUp(point(e), modifiers: mods(e), clickCount: e.clickCount)
            MainActor.assumeIsolated { host?.handle(r) }
        }

        override func mouseMoved(with e: NSEvent) {
            guard let ed = editor else { return }
            ed.pointerMoved(point(e))
            cursor(for: ed.cursor).set()
        }

        override func mouseExited(with e: NSEvent) {
            editor?.pointerExited()
            NSCursor.arrow.set()
        }

        override func rightMouseDown(with e: NSEvent) {
            window?.makeFirstResponder(self)
            guard let ed = editor else { return }
            let p = point(e)
            let r = ed.pointerDown(p, modifiers: mods(e), button: .secondary) + ed.pointerUp(p, modifiers: mods(e), button: .secondary)
            let target: ContextMenuTarget? = r.lazy.compactMap { req -> ContextMenuTarget? in
                if case .contextMenu(let t, _) = req { return t } else { return nil }
            }.first
            MainActor.assumeIsolated {
                guard let host, let target else { return }
                NSMenu.popUpContextMenu(host.menu(for: target), with: e, for: self)
            }
        }

        // Trackpad pinch and ⌘ + scroll zoom the canvas.
        override func magnify(with e: NSEvent) {
            MainActor.assumeIsolated { host?.zoomBy(1 + e.magnification) }
        }

        override func scrollWheel(with e: NSEvent) {
            if e.modifierFlags.contains(.command) {
                let d = e.hasPreciseScrollingDeltas ? e.scrollingDeltaY / 300 : e.scrollingDeltaY / 30
                MainActor.assumeIsolated { host?.zoomBy(1 + d) }
            } else {
                super.scrollWheel(with: e)
            }
        }

        override func keyDown(with e: NSEvent) {
            guard let ed = editor else { return super.keyDown(with: e) }
            let cmd: KeyCommand?
            switch e.keyCode {
            case 51, 117: cmd = .delete          // ⌫, ⌦
            case 53: cmd = .escape
            case 120: cmd = .rename               // F2
            case 36, 76: cmd = .rename            // Return: rename, as in Finder
            default: cmd = nil
            }
            if let cmd {
                let r = ed.keyCommand(cmd)
                MainActor.assumeIsolated { host?.handle(r) }
            } else {
                super.keyDown(with: e)
            }
        }

        func cursor(for c: CursorShape) -> NSCursor {
            switch c {
            case .move: .openHand
            case .resizeN, .resizeS: .resizeUpDown
            case .resizeE, .resizeW: .resizeLeftRight
            case .resizeNE, .resizeSW: .frameResize(position: .topRight, directions: .all)
            case .resizeNW, .resizeSE: .frameResize(position: .topLeft, directions: .all)
            case .formatPainter: .crosshair
            case .default: .arrow
            }
        }
    }
}

// MARK: - Sheets

struct RenameSheet: View {
    let host: DiagramEditorHost
    @State var request: DiagramEditorHost.RenameRequest
    @Environment(\.dismiss) private var dismiss

    init(host: DiagramEditorHost, request: DiagramEditorHost.RenameRequest) {
        self.host = host
        _request = State(initialValue: request)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RamusTheme.Space.m) {
            Text(request.title).font(.headline)
            TextField("Name", text: $request.text, axis: .vertical)
                .lineLimit(1...4)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 320)
                .onSubmit(apply)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Rename", action: apply).keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
            }
        }
        .padding(RamusTheme.Space.xl)
    }

    func apply() {
        host.applyRename(request)
        dismiss()
    }
}

struct DecomposeSheet: View {
    let host: DiagramEditorHost
    @Environment(\.dismiss) private var dismiss
    @State private var template = 0
    @State private var count = 3
    @State private var type = DiagramType.idef0

    var body: some View {
        VStack(alignment: .leading, spacing: RamusTheme.Space.l) {
            Label { Text("Decompose Activity").font(.headline) } icon: { RamusIconView(.createDiagram) }
            Form {
                Picker("Notation", selection: $type) {
                    Text("IDEF0").tag(DiagramType.idef0)
                    Text("DFD").tag(DiagramType.dfd)
                    Text("DFDS").tag(DiagramType.dfds)
                }
                .pickerStyle(.segmented)
                Picker("Template", selection: $template) {
                    Text("Simple").tag(0)
                    Text("Classic").tag(1)
                    Text("Detailed").tag(2)
                }
                if template == 0 {
                    Stepper("Activities: \(count)", value: $count, in: 2...20)
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Create Diagram") {
                    guard let id = host.decomposeFunctionId, let e = host.editor else { return }
                    let t: DecompositionTemplate = template == 1 ? .classic : template == 2 ? .detailed : .simple(count: count)
                    e.decompose(functionId: id, template: t, diagramType: type)
                    host.decomposeFunctionId = nil
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.glassProminent)
            }
        }
        .padding(RamusTheme.Space.xl)
        .frame(width: 420)
    }
}
