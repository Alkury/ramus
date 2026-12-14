// Part of Ramus for macOS, GPL-3.0.
// Vector rendering of a diagram from the editor's render model (the same geometry the app draws:
// routed arrows with rounded bends, arrowheads, tunnels, squiggles, wrapped labels) plus the IDEF0
// frame. Lets agents and pipelines produce diagrams without a window or screenshots.

import Foundation
import RamusIDEF0

enum SVGRenderer {
    static func render(_ e: DiagramEditor) -> String {
        let m = e.renderModel
        let kit = e.frameKit
        let top = e.metrics.topPart, bottom = e.metrics.bottomPart
        let W = m.clientWidth, H = m.clientHeight
        let pageH = top + H + bottom
        var s = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="-6 -6 \(n(W + 12)) \(n(pageH + 12))" width="\(n((W + 12) * 1.5))" height="\(n((pageH + 12) * 1.5))" font-family="'Lucida Grande', -apple-system, Helvetica, Arial, sans-serif">
        <rect x="-6" y="-6" width="\(n(W + 12))" height="\(n(pageH + 12))" fill="#FFFFFF"/>

        """
        s += frame(kit, W: W, top: top, H: H, bottom: bottom)
        s += "<g transform=\"translate(0 \(n(top)))\">\n"
        for a in m.arrows { s += arrow(a) }
        for l in m.labels { s += label(l) }
        for b in m.boxes { s += box(b) }
        for t in m.texts { s += text(t.text) }
        s += "</g>\n</svg>\n"
        return s
    }

    // MARK: Elements

    static func box(_ b: RenderBox) -> String {
        let r = b.bounds
        var s = "<g data-id=\"\(b.functionId)\" data-code=\"\(esc(b.code))\">\n"
        let fill = color(b.fill), line = color(b.lineColor)
        switch b.shape {
        case .roundRectangle(let arc):
            s += "<rect x=\"\(n(r.x))\" y=\"\(n(r.y))\" width=\"\(n(r.width))\" height=\"\(n(r.height))\" rx=\"\(n(arc / 2))\" fill=\"\(fill)\" stroke=\"\(line)\"/>\n"
        case .dataStore, .externalReference:
            s += "<rect x=\"\(n(r.x))\" y=\"\(n(r.y))\" width=\"\(n(r.width))\" height=\"\(n(r.height))\" fill=\"\(fill)\" stroke=\"none\"/>\n"
        case .rectangle:
            s += "<rect x=\"\(n(r.x))\" y=\"\(n(r.y))\" width=\"\(n(r.width))\" height=\"\(n(r.height))\" fill=\"\(fill)\" stroke=\"\(line)\"/>\n"
        }
        for p in b.lines { s += primitive(p, stroke: line, width: 1) }
        for p in b.dashedLines { s += primitive(p, stroke: line, width: 1, dash: "4 3") }
        for p in b.roleTildes { s += primitive(p, stroke: line, width: 1) }
        s += text(b.text)
        for t in b.extraTexts { s += text(t) }
        return s + "</g>\n"
    }

    static func arrow(_ a: RenderArrow) -> String {
        let c = color(a.color)
        var width = 1.0, dash: String?
        if case let .basic(w, _, _, _, d, _) = a.stroke {
            width = max(0.8, w)
            if let d, !d.isEmpty { dash = d.map(n).joined(separator: " ") }
        }
        var s = "<g data-id=\"\(a.sectorId)\">\n"
        for p in a.strokes { s += primitive(p, stroke: c, width: width, dash: dash) }
        if let head = a.arrowHead { s += polygon(head, fill: c) }
        for end in [a.start, a.end] {
            for p in end.primitives { s += primitive(p, stroke: c, width: 1) }
            if let t = end.linkText { s += text(t) }
        }
        for p in a.tilde { s += primitive(p, stroke: c, width: 0.8) }
        return s + "</g>\n"
    }

    static func label(_ l: RenderLabel) -> String {
        var s = ""
        if let o = l.outline { s += "<polygon points=\"\(pts(o))\" fill=\"#FFFFFF\" stroke=\"#000000\" stroke-width=\"0.8\"/>\n" }
        return s + text(l.text)
    }

    static func text(_ t: RenderText) -> String {
        guard !t.lines.isEmpty else { return "" }
        let f = t.font
        let weight = f.isBold ? " font-weight=\"bold\"" : ""
        let style = f.isItalic ? " font-style=\"italic\"" : ""
        // One <text> per line: positioned <tspan>s are not honoured by every SVG renderer.
        return t.lines.map { line in
            "<text x=\"\(n(line.origin.x))\" y=\"\(n(line.origin.y))\" font-size=\"\(n(Double(f.size)))\" fill=\"\(color(t.color))\"\(weight)\(style)>\(esc(line.text))</text>\n"
        }.joined()
    }

    static func primitive(_ p: DrawPrimitive, stroke: String, width: Double, dash: String? = nil) -> String {
        let d = dash.map { " stroke-dasharray=\"\($0)\"" } ?? ""
        switch p {
        case .line(let a, let b):
            return "<line x1=\"\(n(a.x))\" y1=\"\(n(a.y))\" x2=\"\(n(b.x))\" y2=\"\(n(b.y))\" stroke=\"\(stroke)\" stroke-width=\"\(n(width))\"\(d)/>\n"
        case .arc:
            return "<polyline points=\"\(pts(p.flatten(segments: 10)))\" fill=\"none\" stroke=\"\(stroke)\" stroke-width=\"\(n(width))\"\(d)/>\n"
        case .polygon(let ps, let filled):
            return filled ? polygon(ps, fill: stroke)
                : "<polygon points=\"\(pts(ps))\" fill=\"none\" stroke=\"\(stroke)\" stroke-width=\"\(n(width))\"/>\n"
        case .ellipse(let r, let filled):
            return "<ellipse cx=\"\(n(r.x + r.width / 2))\" cy=\"\(n(r.y + r.height / 2))\" rx=\"\(n(r.width / 2))\" ry=\"\(n(r.height / 2))\" "
                + (filled ? "fill=\"\(stroke)\"/>\n" : "fill=\"none\" stroke=\"\(stroke)\" stroke-width=\"\(n(width))\"/>\n")
        }
    }

    static func polygon(_ ps: [FloatPoint], fill: String) -> String {
        "<polygon points=\"\(pts(ps))\" fill=\"\(fill)\"/>\n"
    }

    // MARK: IDEF0 frame ("kit")

    static func frame(_ k: DiagramFrameKit, W: Double, top: Double, H: Double, bottom: Double) -> String {
        let line = "#555555", fy = top + H
        let L = FrameHeaderLayout(pageWidth: Int(W), height: Int(top))
        let x3 = Double(L.x3), x2 = Double(L.x2), row = Double(L.row), rx = Double(L.readerX), cx = Double(L.contextX)
        let dateX = x3 + (x2 - x3) * 0.62
        let F = FrameFooterLayout(pageWidth: Int(W), height: Int(bottom))
        let f1 = Double(F.titleX), f2 = Double(F.numberX)
        var s = "<g fill=\"#222222\" stroke=\"none\">\n"
        func ln(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> String {
            "<line x1=\"\(n(a))\" y1=\"\(n(b))\" x2=\"\(n(c))\" y2=\"\(n(d))\" stroke=\"\(line)\" stroke-width=\"0.8\"/>\n"
        }
        s += "<rect x=\"0\" y=\"0\" width=\"\(n(W))\" height=\"\(n(top + H + bottom))\" fill=\"none\" stroke=\"\(line)\"/>\n"
        s += ln(0, top, W, top) + ln(0, fy, W, fy)
        for x in [x3, x2, x2 + row, rx, cx] { s += ln(x, 0, x, top) }
        for i in 1..<4 { s += ln(x2, row * Double(i), cx, row * Double(i)) }
        for x in [f1, f2] { s += ln(x, fy, x, fy + bottom) }
        func cap(_ t: String, _ x: Double, _ y: Double) -> String {
            "<text x=\"\(n(x + 3))\" y=\"\(n(y + 7))\" font-size=\"6.5\" font-weight=\"bold\">\(esc(t))</text>\n"
        }
        /// Wrapped value inside a cell (lines that do not fit the cell height are dropped).
        func value(_ t: String, x: Double, y: Double, w: Double, h: Double, size: Double = 8, center: Bool = false, bold: Bool = false) -> String {
            guard !t.isEmpty, w > 4 else { return "" }
            let font = DiagramFont(name: "Dialog", style: bold ? DiagramFont.bold : DiagramFont.plain, size: Int(size))
            let block = TextLayoutEngine.layout(t, font: font, width: w, measurer: measurer)
            var out = "", yy = y
            for l in block.lines {
                yy += l.ascent
                if yy > y + h + 1 { break }
                let lw = measurer.advance(l.text.trimmingCharacters(in: .whitespaces), font: font)
                let xx = center ? x + max(0, (w - lw) / 2) : x
                out += "<text x=\"\(n(xx))\" y=\"\(n(yy))\" font-size=\"\(n(size))\"\(bold ? " font-weight=\"600\"" : "")>\(esc(l.text.replacingOccurrences(of: "\n", with: "")))</text>\n"
                yy += l.descent + l.leading
            }
            return out
        }
        s += cap("USED AT:", 0, 1) + value(k.usedAt, x: 4, y: row + 1, w: x3 - 8, h: top - row - 3, center: true)
        let capFont = DiagramFont(name: "Dialog", style: DiagramFont.bold, size: 7)
        func after(_ t: String, _ x: Double) -> Double { x + 3 + measurer.advance(t, font: capFont) * 6.5 / 7 + 4 }
        let ax = max(after("AUTHOR:", x3), after("PROJECT:", x3)), dx = max(after("DATE:", dateX), after("REV:", dateX))
        s += cap("AUTHOR:", x3, 1) + value(k.author, x: ax, y: 1, w: dateX - ax - 4, h: row)
        s += cap("PROJECT:", x3, row + 1) + value(k.project, x: ax, y: row + 1, w: dateX - ax - 4, h: row * 2 - 1)
        s += cap("NOTES: 1 2 3 4 5 6 7 8 9 10", x3, row * 3 + 1)
        s += cap("DATE:", dateX, 1) + value(k.date, x: dx, y: 1, w: x2 - dx - 2, h: row)
        s += cap("REV:", dateX, row + 1) + value(k.revision, x: dx, y: row + 1, w: x2 - dx - 2, h: row)
        for (i, st) in ["WORKING", "DRAFT", "RECOMMENDED", "PUBLICATION"].enumerated() {
            if k.statusType == i { s += "<rect x=\"\(n(x2))\" y=\"\(n(row * Double(i)))\" width=\"\(n(row))\" height=\"\(n(row))\"/>\n" }
            s += cap(st, x2 + row, row * Double(i) + 1)
        }
        s += cap("READER", rx, 1) + cap("DATE", cx - 26, 1) + cap("CONTEXT:", cx, 1)
        if k.isTopDiagram { s += "<text x=\"\(n((cx + W) / 2))\" y=\"\(n(top * 0.65))\" font-size=\"9\" text-anchor=\"middle\">TOP</text>\n" }
        s += cap("NODE:", 0, fy + 1) + value(k.node, x: 4, y: fy + bottom * 0.4, w: f1 - 8, h: bottom * 0.6)
        s += cap("TITLE:", f1, fy + 1) + value(k.title, x: f1 + 6, y: fy + bottom * 0.3, w: f2 - f1 - 12, h: bottom * 0.65, size: 10, center: true, bold: true)
        s += cap("NUMBER:", f2, fy + 1) + value(k.number, x: f2 + 4, y: fy + bottom * 0.4, w: W - f2 - 8, h: bottom * 0.6)
        return s + "</g>\n"
    }

    static let measurer = CoreTextMeasurer()

    // MARK: Helpers

    static func n(_ d: Double) -> String {
        let r = (d * 100).rounded() / 100
        return r == r.rounded() ? String(Int(r)) : String(r)
    }

    static func pts(_ ps: [FloatPoint]) -> String { ps.map { "\(n($0.x)),\(n($0.y))" }.joined(separator: " ") }

    static func color(_ c: RGBA) -> String {
        c.alpha == 255 ? String(format: "#%02X%02X%02X", c.red, c.green, c.blue)
            : String(format: "rgba(%d,%d,%d,%.2f)", c.red, c.green, c.blue, Double(c.alpha) / 255)
    }

    static func esc(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

/// Public entry point for hosts (the app's "Export as SVG").
public enum DiagramSVG {
    public static func render(_ editor: DiagramEditor) -> String { SVGRenderer.render(editor) }
}

extension AgentSession {
    public func renderSVG(diagram: Any?, path: String?) throws -> JSONObject {
        let (f, _) = try resolveFunction(diagram)
        let svg = try withEditor(f.elementId) { SVGRenderer.render($0) }
        if let path {
            let u = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try svg.write(to: u, atomically: true, encoding: .utf8)
            return ["saved": u.path, "node": FunctionCodes.idef0Kod(f), "bytes": svg.utf8.count]
        }
        return ["node": FunctionCodes.idef0Kod(f), "svg": svg]
    }
}
