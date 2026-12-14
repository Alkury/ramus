// Part of Ramus for macOS, GPL-3.0.
// Reading and editing IDEF0/DFD diagrams for agents: structured descriptions instead of pictures,
// and semantic commands (connect box A's output to box B's control) instead of mouse coordinates.

import Foundation
import RamusCore
import RamusIDEF0

extension AgentSession {

    // MARK: - Vocabulary

    /// Ramus stores IDEF0 as "no diagram type" (-1).
    static func isIDEF0(_ f: NFunction) -> Bool { f.decompositionType <= DiagramType.idef0 }

    /// Box side as an IDEF0 role (ICOM): left = input, top = control, bottom = mechanism, right = output.
    static func roleName(_ side: Int) -> String {
        switch side {
        case IDEF0Side.left: "input"
        case IDEF0Side.top: "control"
        case IDEF0Side.bottom: "mechanism"
        default: "output"
        }
    }

    static func sideName(_ side: Int) -> String {
        switch side {
        case IDEF0Side.left: "left"
        case IDEF0Side.top: "top"
        case IDEF0Side.bottom: "bottom"
        default: "right"
        }
    }

    static func side(_ s: String?) -> Int? {
        switch s?.lowercased() {
        case "input", "in", "i", "left": IDEF0Side.left
        case "control", "c", "top": IDEF0Side.top
        case "mechanism", "m", "bottom": IDEF0Side.bottom
        case "output", "out", "o", "right": IDEF0Side.right
        default: nil
        }
    }

    // MARK: - Describe

    public func describeDiagram(_ ref: Any?, model: Any? = nil) throws -> JSONObject {
        let (f, q) = try resolveFunction(ref, model: model)
        return describe(f, model: q)
    }

    func describe(_ f: NFunction, model q: Qualifier) -> JSONObject {
        let snap = IDEF0Models.diagram(f)
        let m = snap.metrics
        var boxes: [JSONObject] = []
        for b in snap.boxes {
            var o: JSONObject = [
                "id": b.function.elementId, "code": b.code, "name": b.name,
                "x": J.r(b.bounds.x), "y": J.r(b.bounds.y), "w": J.r(b.bounds.width), "h": J.r(b.bounds.height),
                "decomposed": b.isDecomposed,
            ]
            if b.type >= FunctionType.externalReference { o["kind"] = Self.kindName(b.type) }
            if let bg = b.background { o["fill"] = Self.hex(bg) }
            boxes.append(o)
        }
        func end(_ e: ArrowEnd, link: String?) -> JSONObject {
            var o: JSONObject
            switch e.kind {
            case SectorBorderType.function:
                o = ["box": e.functionId ?? -1, "side": Self.roleName(e.functionSide)]
            case SectorBorderType.spot:
                // A stub copied from the parent diagram ends in the air until it is connected.
                o = e.crosspointId.map { ["junction": $0] } ?? ["open": true]
            default:
                o = ["border": Self.sideName(e.borderSide)]
            }
            if let link, !link.isEmpty { o["icom"] = link }
            if e.tunnel != CrosspointConstants.tunnelNone && e.kind != SectorBorderType.spot { o["tunnel"] = true }
            return o
        }
        var arrows: [JSONObject] = []
        for a in snap.arrows {
            var o: JSONObject = [
                "id": a.sector.elementId,
                "name": a.labelText,
                "from": end(a.start, link: a.startLinkText),
                "to": end(a.end, link: a.endLinkText),
                "points": a.points.map { [J.r($0.x), J.r($0.y)] },
            ]
            if let l = a.label, !a.labelText.isEmpty {
                o["label"] = ["x": J.r(l.bounds.x), "y": J.r(l.bounds.y), "w": J.r(l.bounds.width), "h": J.r(l.bounds.height)]
            }
            if let rows = a.sector.stream?.added, !rows.isEmpty {
                o["items"] = rows.map { ["id": $0.elementId, "name": $0.name] }
            }
            arrows.append(o)
        }
        var out: JSONObject = [
            "diagram": [
                "id": f.elementId, "node": FunctionCodes.idef0Kod(f), "title": f.name,
                "type": Self.typeName(f.decompositionType), "model_id": q.id, "model": q.name,
                "width": J.r(m.clientWidth), "height": J.r(m.clientHeight),
                "parent": (f.parent as? NFunction)?.elementId ?? NSNull(),
            ] as JSONObject,
            "boxes": boxes,
            "arrows": arrows,
            "coordinates": "diagram units; origin top-left of the drawing area, y grows downward",
        ]
        if !snap.texts.isEmpty {
            out["notes"] = snap.texts.enumerated().map { i, t in
                ["index": i, "text": t.text, "x": J.r(t.bounds.x), "y": J.r(t.bounds.y)] as JSONObject
            }
        }
        let issues = validate(f, snapshot: snap)
        if !issues.isEmpty { out["issues"] = issues }
        return out
    }

    static func hex(_ c: DiagramColor) -> String { String(format: "#%02X%02X%02X", c.red, c.green, c.blue) }

    static func color(_ s: Any?) throws -> DiagramColor? {
        guard let s = J.string(s)?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        let named: [String: String] = ["red": "E8322A", "green": "33DB61", "blue": "1F5FE0", "yellow": "FFD60A",
                                       "orange": "FF9500", "white": "FFFFFF", "black": "000000", "gray": "8E8E93",
                                       "grey": "8E8E93", "teal": "0FA3A3", "purple": "8E44AD"]
        let hex = named[s.lowercased()] ?? (s.hasPrefix("#") ? String(s.dropFirst()) : s)
        guard hex.count == 6, let v = Int(hex, radix: 16) else {
            throw AgentError("Colour '\(s)': use #RRGGBB or a basic name (red, green, blue, yellow, gray…).")
        }
        return DiagramColor(rgb: v)
    }

    // MARK: - Validation (IDEF0 rules a reviewer would flag)

    func validate(_ f: NFunction, snapshot snap: DiagramSnapshot) -> [String] {
        var issues: [String] = []
        let isIDEF0 = Self.isIDEF0(f)
        let activities = snap.boxes.filter { $0.type < FunctionType.externalReference }
        for b in activities {
            let id = b.function.elementId
            let ins = snap.arrows.filter { $0.end.kind == SectorBorderType.function && $0.end.functionId == id }
            let outs = snap.arrows.filter { $0.start.kind == SectorBorderType.function && $0.start.functionId == id }
            if b.name.trimmingCharacters(in: .whitespaces).isEmpty { issues.append("\(b.code) (id \(id)) has no name") }
            if outs.isEmpty { issues.append("\(b.code) '\(b.name)' has no output") }
            if isIDEF0 && !ins.contains(where: { $0.end.functionSide == IDEF0Side.top }) {
                issues.append("\(b.code) '\(b.name)' has no control (IDEF0 requires at least one)")
            }
        }
        for a in snap.arrows where a.labelText.trimmingCharacters(in: .whitespaces).isEmpty
            && (a.sector.name ?? "").isEmpty {
            issues.append("arrow \(a.sector.elementId) has no name")
        }
        if isIDEF0, f.parent is NFunction, !activities.isEmpty, !(3...6).contains(activities.count) {
            issues.append("IDEF0 recommends 3–6 boxes per diagram; this one has \(activities.count)")
        }
        for (i, a) in activities.enumerated() {
            for b in activities[(i + 1)...] where Self.intersects(a.bounds, b.bounds) {
                issues.append("\(a.code) and \(b.code) overlap")
            }
        }
        // Different arrows must not run on top of each other (branches of one arrow may).
        let geometry = snap.arrows.map { (id: $0.sector.elementId, name: $0.labelText, pts: $0.points) }
        var seen = Set<String>()
        for (x, y) in Self.merges(Self.segments(geometry)) {
            let pair = [x.name, y.name].sorted()
            guard seen.insert(pair.joined(separator: "|")).inserted else { continue }
            issues.append("arrows '\(pair[0])' and '\(pair[1])' run on top of each other — call tidy_labels to separate them")
        }
        return issues
    }

    static func intersects(_ a: FRectangle, _ b: FRectangle, margin: Double = 0) -> Bool {
        a.x - margin < b.right && b.x - margin < a.right && a.y - margin < b.bottom && b.y - margin < a.bottom
    }

    public func validateModel(_ model: Any?) throws -> JSONObject {
        _ = try requireDocument()
        var report: [JSONObject] = []
        for (f, q) in allFunctions() {
            if let m = model, J.int(m) != q.id, J.string(m) != q.name { continue }
            guard !f.childFunctions.isEmpty else { continue }
            let issues = validate(f, snapshot: IDEF0Models.diagram(f))
            if !issues.isEmpty { report.append(["diagram": FunctionCodes.idef0Kod(f), "id": f.elementId, "issues": issues]) }
        }
        return ["ok": report.isEmpty, "diagrams": report]
    }

    // MARK: - Boxes

    static let defaultBox = (w: 132.0, h: 66.0)

    public func addBox(diagram: Any?, name: String, kind: String?, x: Double?, y: Double?, w: Double?, h: Double?) throws -> JSONObject {
        let (f, q) = try resolveFunction(diagram)
        let type: Int
        switch kind?.lowercased() {
        case nil, "", "activity", "box", "process": type = FunctionType.process
        case "external_entity", "external", "entity": type = FunctionType.externalReference
        case "data_store", "store": type = FunctionType.dataStore
        case "role": type = FunctionType.dfdsRole
        default: throw AgentError("kind must be activity, external_entity, data_store or role.")
        }
        let size = (w: w ?? Self.defaultBox.w, h: h ?? Self.defaultBox.h)
        let id: Int = try withEditor(f.elementId) { e in
            let others = e.renderModel.boxes.map(\.bounds)
            let origin: FloatPoint
            if let x, let y { origin = FloatPoint(x, y) } else {
                origin = Self.freeSpot(size: size, existing: others, width: e.clientWidth, height: e.clientHeight)
            }
            guard let id = e.addObject(at: origin, type: type) else {
                throw AgentError(f.parent == nil
                                 ? "The context diagram (A-0) holds exactly one box; decompose it instead."
                                 : "The box could not be added here.")
            }
            if !name.isEmpty { e.rename(functionId: id, to: name) }
            e.setBounds(functionId: id, FRectangle(origin.x, origin.y, size.w, size.h))
            return id
        }
        guard let (nf, _) = function(id) else { throw AgentError("Box created but not found.") }
        return ["id": id, "code": FunctionCodes.idef0Kod(nf), "name": nf.name, "diagram": describe(f, model: q)]
    }

    /// First free place on a staircase (IDEF0 diagonal), then on a grid.
    static func freeSpot(size: (w: Double, h: Double), existing: [FRectangle], width: Double, height: Double) -> FloatPoint {
        let m = 36.0, gx = size.w + 48, gy = size.h + 36
        func free(_ x: Double, _ y: Double) -> Bool {
            let r = FRectangle(x, y, size.w, size.h)
            return r.right <= width - 18 && r.bottom <= height - 18 && !existing.contains { intersects($0, r, margin: 24) }
        }
        var i = 0.0
        while m + i * gx + size.w <= width && m + i * gy + size.h <= height {
            if free(m + i * gx, m + i * gy) { return FloatPoint(m + i * gx, m + i * gy) }
            i += 1
        }
        var y = m
        while y + size.h <= height {
            var x = m
            while x + size.w <= width {
                if free(x, y) { return FloatPoint(x, y) }
                x += gx / 2
            }
            y += gy / 2
        }
        return FloatPoint(m, m)
    }

    public func moveBox(_ box: Any?, x: Double?, y: Double?, w: Double?, h: Double?) throws -> JSONObject {
        let (b, q) = try resolveFunction(box)
        let host = try hostDiagram(ofBox: b.elementId)
        let r = b.bounds
        try withEditor(host) { e in
            e.setBounds(functionId: b.elementId, FRectangle(x ?? r.x, y ?? r.y, w ?? r.width, h ?? r.height))
        }
        return describe(function(host)!.0, model: q)
    }

    /// Arranges the boxes of a diagram on the IDEF0 staircase (top-left to bottom-right) in node
    /// order, then straightens the arrows.
    public func layout(diagram: Any?) throws -> JSONObject {
        let (f, q) = try resolveFunction(diagram)
        try withEditor(f.elementId) { e in
            let boxes = e.renderModel.boxes.sorted { $0.code.localizedStandardCompare($1.code) == .orderedAscending }
            let n = boxes.count
            guard n > 0 else { return }
            // Side margins leave room for the labels of boundary arrows (inputs left, outputs right).
            let W = e.clientWidth, H = e.clientHeight, mx = 108.0, my = 60.0
            let w = min(156, max(96, (W - 2 * mx) / Double(n) * 0.8)), h = min(90, max(54, w * 0.56))
            for (i, b) in boxes.enumerated() {
                let t = n == 1 ? 0.5 : Double(i) / Double(n - 1)
                let x = n == 1 ? (W - w) / 2 : mx + t * (W - 2 * mx - w)
                let y = n == 1 ? (H - h) / 2 : my + t * (H - 2 * my - h)
                e.setBounds(functionId: b.functionId, FRectangle(x, y, w, h))
            }
            e.centerAllSectors()
            for ps in e.refactor.sectors where !ps.labelText.isEmpty { placeLabel(e, sectorId: ps.sector.elementId) }
        }
        return describe(function(f.elementId)!.0, model: q)
    }

    public func decompose(box: Any?, children: [String], count: Int?, type: String?, template: String?) throws -> JSONObject {
        let (b, q) = try resolveFunction(box)
        guard b.childFunctions.isEmpty else {
            throw AgentError("\(FunctionCodes.idef0Kod(b)) is already decomposed; add boxes to its diagram with add_box.")
        }
        let host = (b.parent as? NFunction)?.elementId ?? b.elementId
        let n = max(children.count, count ?? 0)
        let t: DecompositionTemplate
        switch template?.lowercased() {
        case "classic": t = .classic
        case "detailed": t = .detailed
        default: t = .simple(count: min(20, max(2, n == 0 ? 3 : n)))
        }
        let dt = try Self.diagramType(type ?? Self.typeName(b.decompositionType))
        try withEditor(host) { e in e.decompose(functionId: b.elementId, template: t, diagramType: dt) }
        guard let (nb, _) = function(b.elementId) else { throw AgentError("Decomposition failed.") }
        var kids = nb.childFunctions.filter { $0.type < FunctionType.externalReference }
        try withEditor(nb.elementId) { e in
            // A single requested child: the simple template makes two; drop the extra one.
            if children.count == 1, kids.count > 1, let extra = kids.last {
                e.select(functionId: extra.elementId)
                _ = e.deleteSelection()
                kids.removeLast()
            }
            for (k, name) in zip(kids, children) { e.rename(functionId: k.elementId, to: name) }
        }
        if template == nil || template?.lowercased() == "simple" { return try layout(diagram: nb.elementId) }
        return describe(function(nb.elementId)!.0, model: q)
    }

    // MARK: - Levels

    /// Java "Add level": a new box takes the place of `box` (with its diagram); `box` becomes its context.
    public func addLevel(box: Any?) throws -> JSONObject {
        let (b, q) = try resolveFunction(box)
        let host = try hostDiagram(ofBox: b.elementId)
        try withEditor(host) { e in try e.addLevel(functionId: b.elementId) }
        return ["tree": try tree(model: q.id)]
    }

    /// Java "Remove level": the inverse (the box must have exactly one child).
    public func removeLevel(box: Any?) throws -> JSONObject {
        let (b, q) = try resolveFunction(box)
        let host = try hostDiagram(ofBox: b.elementId)
        try withEditor(host) { e in
            if let p = e.removeLevelProblem(functionId: b.elementId) { throw AgentError(p.localizedMessage) }
            try e.removeLevel(functionId: b.elementId)
        }
        return ["tree": try tree(model: q.id)]
    }

    // MARK: - Arrows

    struct EndSpec {
        var box: Int?
        var side: Int?
        var border: Int?
        var arrow: Int?
        var at: Double?
    }

    func parseEnd(_ v: Any?, isStart: Bool) throws -> EndSpec {
        var s = EndSpec()
        if let o = v as? JSONObject {
            if let b = o["box"] {
                let (f, _) = try resolveFunction(b)
                s.box = f.elementId
            }
            if let side = J.string(o["side"]) {
                guard let sd = Self.side(side) else { throw AgentError("Unknown side '\(side)'.") }
                s.side = sd
            }
            if let border = J.string(o["border"]) {
                guard let sd = Self.side(border) else { throw AgentError("border must be left, top, bottom or right.") }
                s.border = sd
            }
            s.arrow = J.int(o["arrow"])
            s.at = J.double(o["at"])
        } else if let str = J.string(v), let sd = ["left", "top", "bottom", "right"].contains(str.lowercased()) ? Self.side(str) : nil {
            s.border = sd
        } else if v != nil {
            let (f, _) = try resolveFunction(v)
            s.box = f.elementId
        }
        if s.box == nil && s.border == nil && s.arrow == nil {
            throw AgentError("Each end needs one of: {\"box\": id|code, \"side\": …}, {\"border\": left|top|bottom|right} or {\"arrow\": id}.")
        }
        if s.box != nil && s.side == nil { s.side = isStart ? IDEF0Side.right : IDEF0Side.left }
        return s
    }

    /// Draws an arrow by driving the editor's Arrow tool exactly like a user would, so routing,
    /// tunnels and parent/child stubs follow the original Ramus rules.
    public func connect(diagram: Any?, from: Any?, to: Any?, name: String?) throws -> JSONObject {
        let (f, q) = try resolveFunction(diagram)
        let a = try parseEnd(from, isStart: true)
        let b = try parseEnd(to, isStart: false)
        let created: [Int] = try withEditor(f.elementId) { e in
            let W = e.clientWidth, H = e.clientHeight
            let boxes = Dictionary(e.renderModel.boxes.map { ($0.functionId, $0.bounds) }, uniquingKeysWith: { x, _ in x })
            let snap = IDEF0Models.diagram(e.function)
            for id in [a.box, b.box].compactMap({ $0 }) where boxes[id] == nil {
                throw AgentError("Box \(id) is not on diagram \(FunctionCodes.idef0Kod(e.function)).")
            }

            /// Point on a box side, avoiding arrows already attached there.
            func sidePoint(_ box: Int, _ side: Int, at: Double?) -> (attach: FloatPoint, click: FloatPoint) {
                let r = boxes[box]!
                let horizontal = side == IDEF0Side.top || side == IDEF0Side.bottom
                let len = horizontal ? r.width : r.height
                let taken: [Double] = snap.arrows.flatMap { ar -> [Double] in
                    var v: [Double] = []
                    if ar.start.kind == SectorBorderType.function, ar.start.functionId == box, ar.start.functionSide == side,
                       let p = ar.points.first { v.append(horizontal ? (p.x - r.x) / len : (p.y - r.y) / len) }
                    if ar.end.kind == SectorBorderType.function, ar.end.functionId == box, ar.end.functionSide == side,
                       let p = ar.points.last { v.append(horizontal ? (p.x - r.x) / len : (p.y - r.y) / len) }
                    return v
                }
                let candidates = [0.5, 0.25, 0.75, 0.375, 0.625, 0.125, 0.875]
                let t = at ?? candidates.max { c1, c2 in
                    (taken.map { abs($0 - c1) }.min() ?? 1) < (taken.map { abs($0 - c2) }.min() ?? 1)
                }!
                let along = (horizontal ? r.x : r.y) + max(0.08, min(0.92, t)) * len
                let inset = 4.0
                switch side {
                case IDEF0Side.left: return (FloatPoint(r.x, along), FloatPoint(r.x + inset, along))
                case IDEF0Side.top: return (FloatPoint(along, r.y), FloatPoint(along, r.y + inset))
                case IDEF0Side.bottom: return (FloatPoint(along, r.bottom), FloatPoint(along, r.bottom - inset))
                default: return (FloatPoint(r.right, along), FloatPoint(r.right - inset, along))
                }
            }
            func arrowPoint(_ id: Int, at: Double?) throws -> FloatPoint {
                guard let ps = e.refactor.sectors.first(where: { $0.sector.elementId == id }) else {
                    throw AgentError("Arrow \(id) is not on diagram \(FunctionCodes.idef0Kod(e.function)).")
                }
                let pts = ps.polyline
                guard pts.count > 1 else { throw AgentError("Arrow \(id) has no geometry.") }
                if at == nil, let st = snap.arrows.first(where: { $0.sector.elementId == id }) {
                    if st.end.kind == SectorBorderType.spot && st.end.crosspointId == nil { return pts.last! }
                    if st.start.kind == SectorBorderType.spot && st.start.crosspointId == nil { return pts.first! }
                }
                if let at {
                    let lens = zip(pts, pts.dropFirst()).map { hypot($1.x - $0.x, $1.y - $0.y) }
                    var d = lens.reduce(0, +) * max(0.05, min(0.95, at))
                    for (i, l) in lens.enumerated() {
                        if d <= l {
                            let p = pts[i], q = pts[i + 1], k = l == 0 ? 0 : d / l
                            return FloatPoint(p.x + (q.x - p.x) * k, p.y + (q.y - p.y) * k)
                        }
                        d -= l
                    }
                }
                let seg = zip(pts, pts.dropFirst()).max { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) < hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }!
                return FloatPoint((seg.0.x + seg.1.x) / 2, (seg.0.y + seg.1.y) / 2)
            }
            func borderClick(_ side: Int, toward p: FloatPoint?) -> FloatPoint {
                let s = 10.0
                switch side {
                case IDEF0Side.left: return FloatPoint(s, p?.y ?? H / 2)
                case IDEF0Side.right: return FloatPoint(W - s, p?.y ?? H / 2)
                case IDEF0Side.top: return FloatPoint(p?.x ?? W / 2, s)
                default: return FloatPoint(p?.x ?? W / 2, H - s)
                }
            }

            // Boundary stubs inherited from the parent box (ICOM): a border end continues the stub
            // of that side with the same name (or the only one), as a user would in Ramus.
            func openStub(border side: Int, atStart: Bool) -> DiagramArrow? {
                let open = snap.arrows.filter { ar in
                    let fixed = atStart ? ar.start : ar.end, free = atStart ? ar.end : ar.start
                    return fixed.kind == SectorBorderType.border && fixed.borderSide == side
                        && free.kind == SectorBorderType.spot && free.crosspointId == nil
                }
                if let name, let hit = open.first(where: { $0.labelText.caseInsensitiveCompare(name) == .orderedSame }) { return hit }
                return name == nil && open.count == 1 ? open[0] : nil
            }
            let aStub = a.border.flatMap { openStub(border: $0, atStart: true) }
            let bStub = b.border.flatMap { openStub(border: $0, atStart: false) }
            /// An arrow of the same name already coming from (or going to) that border: branch from
            /// it / join into it instead of drawing a second boundary arrow.
            func namedBorderArrow(_ side: Int, atStart: Bool) -> FloatPoint? {
                guard let name, !name.isEmpty else { return nil }
                guard let ar = snap.arrows.first(where: { ar in
                    let fixed = atStart ? ar.start : ar.end
                    return fixed.kind == SectorBorderType.border && fixed.borderSide == side
                        && ar.labelText.caseInsensitiveCompare(name) == .orderedSame
                }), ar.points.count > 1 else { return nil }
                let (p, q) = atStart ? (ar.points[0], ar.points[1]) : (ar.points[ar.points.count - 1], ar.points[ar.points.count - 2])
                let k = min(0.5, 24 / max(1, hypot(q.x - p.x, q.y - p.y)))
                return FloatPoint(p.x + (q.x - p.x) * k, p.y + (q.y - p.y) * k)
            }
            let aBranch = aStub == nil ? a.border.flatMap { namedBorderArrow($0, atStart: true) } : nil
            let bJoin = bStub == nil ? b.border.flatMap { namedBorderArrow($0, atStart: false) } : nil

            // Resolve box ends first so border ends line up with them (straight boundary arrows).
            let aBox = a.box.map { sidePoint($0, a.side!, at: a.at) }
            let bBox = b.box.map { sidePoint($0, b.side!, at: b.at) }
            let start: FloatPoint
            if let aBox { start = aBox.click }
            else if let stub = aStub, let p = stub.points.last { start = p }
            else if let p = aBranch { start = p }
            else if let arrow = a.arrow { start = try arrowPoint(arrow, at: a.at) }
            else { start = borderClick(a.border!, toward: bBox?.attach) }
            let end: FloatPoint
            if let bBox { end = bBox.click }
            else if let stub = bStub, let p = stub.points.first { end = p }
            else if let p = bJoin { end = p }
            else if let arrow = b.arrow { end = try arrowPoint(arrow, at: b.at) }
            else { end = borderClick(b.border!, toward: aBox?.attach ?? start) }

            func sector(_ id: Int) -> NSector? { e.refactor.sectors.first { $0.sector.elementId == id }?.sector }

            // Connecting an inherited stub: drag its free end onto the box side (Java end-changing
            // mode: press within 11 units of the end, then click the new attachment).
            func reattach(_ stub: DiagramArrow, freeEnd: FloatPoint, isEnd: Bool, target: FloatPoint, box: Int) throws -> [Int] {
                let id = stub.sector.elementId
                e.tool = .cursor
                e.pointerDown(freeEnd); e.pointerUp(freeEnd, clickCount: 1)
                guard e.editorState == (isEnd ? .endPointChanging : .startPointChanging) else {
                    e.cancelAdding()
                    throw AgentError("Could not grab the open end of stub arrow \(id).")
                }
                e.pointerDown(target); e.pointerUp(target, clickCount: 1)
                let s = sector(id)
                let attached = isEnd ? s?.end.function?.elementId : s?.start.function?.elementId
                guard attached == box else {
                    e.cancelAdding()
                    throw AgentError("The stub could not be attached to that side of box \(box).")
                }
                if let name, !name.isEmpty, name.caseInsensitiveCompare(stub.labelText) != .orderedSame {
                    e.setArrowName(sectorId: id, name)
                }
                placeLabel(e, sectorId: id)
                fixDefaultLabels(e)
                return [id]
            }
            /// A point just inside the free end (hit-testing excludes the exact end point).
            func grip(_ end: FloatPoint, _ prev: FloatPoint) -> FloatPoint {
                let l = hypot(prev.x - end.x, prev.y - end.y)
                let k = l == 0 ? 0 : min(3, l / 3) / l
                return FloatPoint(end.x + (prev.x - end.x) * k, end.y + (prev.y - end.y) * k)
            }
            if let stub = aStub, let bBox, stub.points.count > 1 {
                let n = stub.points.count
                return try reattach(stub, freeEnd: grip(stub.points[n - 1], stub.points[n - 2]), isEnd: true, target: bBox.click, box: b.box!)
            }
            if let stub = bStub, let aBox, stub.points.count > 1 {
                return try reattach(stub, freeEnd: grip(stub.points[0], stub.points[1]), isEnd: false, target: aBox.click, box: a.box!)
            }

            let before = Set(e.refactor.sectors.map { $0.sector.elementId })
            e.tool = .arrow
            e.pointerDown(start); e.pointerUp(start, clickCount: 1)
            guard e.editorState == .endPointAdding else {
                e.cancelAdding()
                let hint = Self.isIDEF0(e.function)
                    ? " In IDEF0 an arrow starts at a box output (right side), the left/top/bottom frame border, or an existing arrow."
                    : " Start at a box side, the frame border or an existing arrow."
                throw AgentError("Could not start an arrow there.\(hint)")
            }
            e.pointerDown(end); e.pointerUp(end, clickCount: 1)
            let new = e.refactor.sectors.map { $0.sector.elementId }.filter { !before.contains($0) }
            if new.isEmpty {
                e.cancelAdding()
                let hint = Self.isIDEF0(e.function)
                    ? " In IDEF0 an arrow ends at a box input/control/mechanism (left/top/bottom side), the right frame border, or an existing arrow."
                    : " End at a box side, the frame border or an existing arrow."
                throw AgentError("Could not end the arrow there.\(hint)")
            }
            e.tool = .cursor
            // The sector that reaches the requested target carries the name.
            let main = e.refactor.sectors.first { ps in
                new.contains(ps.sector.elementId) && {
                    if let bb = b.box { return ps.sector.end.function?.elementId == bb }
                    if let bd = b.border { return ps.sector.end.function == nil && ps.sector.end.borderType == bd }
                    return true
                }()
            }?.sector.elementId ?? new[0]
            if let name, !name.isEmpty { e.setArrowName(sectorId: main, name) }
            for id in [main] + new where !(e.refactor.sectors.first { $0.sector.elementId == id }?.labelText.isEmpty ?? true) {
                placeLabel(e, sectorId: id)
            }
            fixDefaultLabels(e)
            return [main] + new.filter { $0 != main }
        }
        let d = describe(function(f.elementId)!.0, model: q)
        let arrow = (d["arrows"] as? [JSONObject])?.first { J.int($0["id"]) == created[0] } ?? [:]
        return ["arrow": arrow, "created_ids": created, "diagram_issues": d["issues"] ?? []]
    }

    // MARK: - Arrow labels

    /// Sizes an arrow's label to its text and puts it beside the arrow's longest segment, away from
    /// boxes and other labels (Java leaves new labels 40×20 at the squiggle point).
    /// Sizes an arrow's label to its text and puts it beside the arrow, choosing among many
    /// positions the one that crosses no box, no other label and as few lines as possible
    /// (IDEF0 readability rules: a label sits next to its own arrow and never over a line).
    func placeLabel(_ e: DiagramEditor, sectorId: Int) {
        guard let ps = e.refactor.sectors.first(where: { $0.sector.elementId == sectorId }) else { return }
        let text = ps.labelText
        let pts = ps.polyline
        guard !text.isEmpty, pts.count > 1 else { return }
        let font = ps.font
        // Never narrower than the longest word: a label must not break a word in two.
        let longestWord = text.split(whereSeparator: { $0 == " " || $0 == "\n" })
            .map { e.measurer.advance(String($0), font: font) }.max() ?? 0
        func size(maxWidth: Double) -> (w: Double, h: Double) {
            let want = (max(longestWord, min(e.measurer.advance(text, font: font), maxWidth)) + 10).rounded(.up)
            if let r = e.labelSize(sectorId: sectorId, width: want) { return (max(r.width, want).rounded(.up), r.height.rounded(.up)) }
            return (want, (TextLayoutEngine.layout(text, font: font, width: want - 6, measurer: e.measurer).height + 4).rounded(.up))
        }
        let model = e.renderModel
        let boxes = model.boxes.map(\.bounds)
        let others = model.labels.filter { $0.sectorId != sectorId }.map(\.bounds)
        // Every segment of every arrow (own included: a label must not sit on its own line either).
        let segs: [(FloatPoint, FloatPoint)] = e.refactor.sectors.flatMap { s in Array(zip(s.polyline, s.polyline.dropFirst())) }
        let W = e.clientWidth, H = e.clientHeight
        func crossings(_ r: FRectangle) -> Int {
            segs.filter { a, b in
                let lo = FloatPoint(min(a.x, b.x) - 1, min(a.y, b.y) - 1), hi = FloatPoint(max(a.x, b.x) + 1, max(a.y, b.y) + 1)
                return lo.x < r.right && r.x < hi.x && lo.y < r.bottom && r.y < hi.y
            }.count
        }
        var best: (score: Int, rect: FRectangle)?
        let segments = zip(pts, pts.dropFirst()).sorted { hypot($0.1.x - $0.0.x, $0.1.y - $0.0.y) > hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        let ts = stride(from: 0.05, through: 0.95, by: 0.1).map { $0 }
        for (rank, (p, q)) in segments.enumerated() {
            let horizontal = abs(p.y - q.y) < 0.5
            let len = hypot(q.x - p.x, q.y - p.y)
            guard len >= 8 else { continue }
            var sizes = [size(maxWidth: 110), size(maxWidth: 80), size(maxWidth: 60)]
            if horizontal && len >= 44 { sizes.append(size(maxWidth: max(36, len - 16))) }
            for (w, h) in sizes {
                let lo = min(p.x, q.x), hi = max(p.x, q.x), top = min(p.y, q.y), bottom = max(p.y, q.y)
                for gap in [2.0, 8.0, 16.0] {
                    var candidates: [FRectangle] = []
                    for t in ts {
                        if horizontal {
                            let x = lo + (hi - lo) * t - w / 2
                            candidates += [FRectangle(x, p.y - h - gap, w, h), FRectangle(x, p.y + gap + 1, w, h)]
                        } else {
                            let y = top + (bottom - top) * t - h / 2
                            candidates += [FRectangle(p.x + gap + 3, y, w, h), FRectangle(p.x - w - gap - 3, y, w, h)]
                        }
                    }
                    for c in candidates {
                        let r = FRectangle(max(2, min(W - w - 2, c.x)), max(2, min(H - h - 2, c.y)), w, h)
                        var score = crossings(r) * 100 + rank * 3 + Int(w / 40) + Int(gap / 2) + Int(h / 10)
                        if boxes.contains(where: { Self.intersects($0, r, margin: 2) }) { score += 10_000 }
                        if others.contains(where: { Self.intersects($0, r, margin: 1) }) { score += 5_000 }
                        if best == nil || score < best!.score { best = (score, r) }
                    }
                }
            }
            // A crossing-free spot on the longest segments is good enough.
            if let b = best, b.score < 100, rank >= 1 { break }
        }
        // IDEF0 squiggle: when no spot beside the arrow is free of lines, the label may sit in free
        // space nearby, joined to its arrow by a tilde.
        if let b = best, b.score >= 100, let (p, q) = segments.first {
            let mid = FloatPoint((p.x + q.x) / 2, (p.y + q.y) / 2)
            let (w, h) = size(maxWidth: 110)
            var remote: (score: Double, rect: FRectangle)?
            /// The squiggle runs from the label's nearest edge point to the arrow: it must not cross a
            /// box, and should cross as few lines as possible.
            func tildeCost(_ r: FRectangle) -> Double? {
                let a = FloatPoint(min(max(mid.x, r.x), r.right), min(max(mid.y, r.y), r.bottom))
                var linesCrossed = 0
                for i in 1..<24 {
                    let t = Double(i) / 24
                    let pt = FloatPoint(a.x + (mid.x - a.x) * t, a.y + (mid.y - a.y) * t)
                    if boxes.contains(where: { pt.x > $0.x + 1 && pt.x < $0.right - 1 && pt.y > $0.y + 1 && pt.y < $0.bottom - 1 }) { return nil }
                }
                for (s0, s1) in segs where !(s0 == p && s1 == q) {
                    let h = abs(s0.y - s1.y) < 0.5
                    let lo = h ? min(s0.x, s1.x) : min(s0.y, s1.y), hi = h ? max(s0.x, s1.x) : max(s0.y, s1.y)
                    let c = h ? s0.y : s0.x
                    let (u0, u1) = h ? (a.y, mid.y) : (a.x, mid.x)
                    guard (u0 - c) * (u1 - c) < 0 else { continue }
                    let k = (c - u0) / (u1 - u0)
                    let other = h ? a.x + (mid.x - a.x) * k : a.y + (mid.y - a.y) * k
                    if other > lo && other < hi { linesCrossed += 1 }
                }
                return hypot(a.x - mid.x, a.y - mid.y) + Double(linesCrossed) * 60
            }
            for dy in stride(from: -170.0, through: 170, by: 10) {
                for dx in stride(from: -220.0, through: 220, by: 10) {
                    let r = FRectangle(max(2, min(W - w - 2, mid.x + dx - w / 2)), max(2, min(H - h - 2, mid.y + dy - h / 2)), w, h)
                    guard crossings(r) == 0, !boxes.contains(where: { Self.intersects($0, r, margin: 3) }),
                          !others.contains(where: { Self.intersects($0, r, margin: 2) }), let d = tildeCost(r) else { continue }
                    if remote == nil || d < remote!.score { remote = (d, r) }
                }
            }
            if let r = remote {
                e.setLabelBounds(sectorId: sectorId, r.rect)
                if !ps.showTilda { e.toggleTilde(sectorId: sectorId) }
                e.placeTilde(sectorId: sectorId, at: mid)
                return
            }
        }
        if ps.showTilda { e.toggleTilde(sectorId: sectorId) }
        if let best { e.setLabelBounds(sectorId: sectorId, best.rect) }
    }

    /// Labels whose text no longer fits (Java's 40×20 creation size, or split off at a new
    /// junction) are re-placed.
    func fixDefaultLabels(_ e: DiagramEditor) {
        for l in e.renderModel.labels {
            let clipped = (e.labelSize(sectorId: l.sectorId, width: l.bounds.width)?.height ?? 0) > l.bounds.height + 0.5
            if clipped || (l.bounds.width <= 41 && l.bounds.height <= 21) { placeLabel(e, sectorId: l.sectorId) }
        }
    }

    /// A stretch where two different arrows run along each other closer than this reads as one line.
    static let mergeGap = 8.0

    struct Seg { let sector: Int; let name: String; let pin: Int; let last: Int; let p: FloatPoint; let q: FloatPoint
        var vertical: Bool { abs(p.x - q.x) < 0.5 }
    }

    static func segments(_ geometry: [(id: Int, name: String, pts: [FloatPoint])]) -> [Seg] {
        geometry.flatMap { g in g.pts.indices.dropLast().map { i in Seg(sector: g.id, name: g.name, pin: i, last: g.pts.count - 2, p: g.pts[i], q: g.pts[i + 1]) } }
    }

    /// Pairs of segments of different arrows that run along each other. Branches of one arrow
    /// (same name) may share a line: they are one flow.
    static func merges(_ segs: [Seg]) -> [(Seg, Seg)] {
        var out: [(Seg, Seg)] = []
        for (i, a) in segs.enumerated() {
            for b in segs[(i + 1)...] where a.name != b.name && a.vertical == b.vertical {
                let d = a.vertical ? abs(a.p.x - b.p.x) : abs(a.p.y - b.p.y)
                let (lo1, hi1) = a.vertical ? (min(a.p.y, a.q.y), max(a.p.y, a.q.y)) : (min(a.p.x, a.q.x), max(a.p.x, a.q.x))
                let (lo2, hi2) = b.vertical ? (min(b.p.y, b.q.y), max(b.p.y, b.q.y)) : (min(b.p.x, b.q.x), max(b.p.x, b.q.x))
                if d < mergeGap && min(hi1, hi2) - max(lo1, lo2) > 6 { out.append((a, b)) }
            }
        }
        return out
    }

    /// Merges weigh most, then lines through boxes, then plain crossings.
    static func tangleScore(_ segs: [Seg], boxes: [FRectangle]) -> Int {
        var score = merges(segs).count * 1000
        for s in segs {
            let r = FRectangle(min(s.p.x, s.q.x), min(s.p.y, s.q.y), abs(s.p.x - s.q.x), abs(s.p.y - s.q.y))
            for b in boxes where r.x < b.right - 1 && b.x + 1 < r.right && r.y < b.bottom - 1 && b.y + 1 < r.bottom { score += 5000 }
        }
        for (i, a) in segs.enumerated() {
            for b in segs[(i + 1)...] where a.sector != b.sector && a.vertical != b.vertical {
                let (h, v) = a.vertical ? (b, a) : (a, b)
                if min(h.p.x, h.q.x) < v.p.x && v.p.x < max(h.p.x, h.q.x) && min(v.p.y, v.q.y) < h.p.y && h.p.y < max(v.p.y, v.q.y) { score += 10 }
            }
        }
        return score
    }

    /// Moves different arrows that run on top of each other apart. An interior bend gets a line of
    /// its own; a branch leaving a junction is dragged as a person would (the junction slides along its
    /// trunk). Every move is tried for real and undone unless the diagram gets cleaner: no merges,
    /// nothing through a box, the fewest crossings.
    func separateArrows(_ e: DiagramEditor) {
        func geometry() -> [(id: Int, name: String, pts: [FloatPoint])] {
            e.refactor.sectors.map { (id: $0.sector.elementId, name: $0.labelText, pts: $0.polyline) }
        }
        /// Two different junctions closer than a few units read as one four-way knot.
        func knots() -> Int {
            var spots: [(Int, FloatPoint)] = []
            for ps in e.refactor.sectors {
                let pts = ps.polyline
                guard let first = pts.first, let last = pts.last else { continue }
                if let c = ps.sector.start.crosspoint { spots.append((c.globalId, first)) }
                if let c = ps.sector.end.crosspoint { spots.append((c.globalId, last)) }
            }
            var n = 0
            for (i, a) in spots.enumerated() {
                for b in spots[(i + 1)...] where a.0 != b.0 && hypot(a.1.x - b.1.x, a.1.y - b.1.y) < 3 { n += 1 }
            }
            return n
        }
        func score() -> Int { Self.tangleScore(Self.segments(geometry()), boxes: e.renderModel.boxes.map(\.bounds)) + knots() * 1000 }
        func segment(_ id: Int, _ pin: Int) -> Seg? { Self.segments(geometry()).first { $0.sector == id && $0.pin == pin } }
        /// Ends of a first/last segment that sit on a junction (not a box side or the frame).
        func movableEnd(_ s: Seg) -> Bool {
            guard let ps = e.refactor.sectors.first(where: { $0.sector.elementId == s.sector }) else { return false }
            if s.pin == 0 && s.pin == s.last { return false }
            if s.pin == 0 { return ps.sector.start.function == nil && ps.sector.start.crosspoint != nil }
            return ps.sector.end.function == nil && ps.sector.end.crosspoint != nil
        }
        func move(_ s: Seg, to pos: Double) {
            if s.pin > 0 && s.pin < s.last {
                e.moveSegment(sectorId: s.sector, pinIndex: s.pin, to: pos)
            } else {
                let mid = FloatPoint((s.p.x + s.q.x) / 2, (s.p.y + s.q.y) / 2)
                let target = s.vertical ? FloatPoint(pos, mid.y) : FloatPoint(mid.x, pos)
                e.tool = .cursor
                e.pointerDown(mid); e.pointerDragged(target); e.pointerUp(target, clickCount: 1)
            }
        }
        var skipped = Set<String>()
        for _ in 0..<24 {
            let segs = Self.segments(geometry())
            let base = score()
            guard let (a, b) = Self.merges(segs).first(where: { !skipped.contains("\($0.0.sector).\($0.0.pin)-\($0.1.sector).\($0.1.pin)") }) else { return }
            var best: (score: Int, seg: Seg, pos: Double)?
            for s in [a, b] where (s.pin > 0 && s.pin < s.last) || movableEnd(s) {
                let here = s.vertical ? s.p.x : s.p.y
                let limit = s.vertical ? e.clientWidth : e.clientHeight
                for d in [10.0, 14, 18, 24, 30, 38, 48] {
                    for pos in [here + d, here - d] where pos > 4 && pos < limit - 4 {
                        let after = e.tryOut { () -> Int in move(s, to: pos); return score() + Int(d / 6) }
                        if best == nil || after < best!.score { best = (after, s, pos) }
                    }
                }
            }
            guard let best, best.score < base, let s = segment(best.seg.sector, best.seg.pin) else {
                skipped.insert("\(a.sector).\(a.pin)-\(b.sector).\(b.pin)"); continue
            }
            let kept = e.attempt { move(s, to: best.pos); return score() < base }
            if !kept { skipped.insert("\(a.sector).\(a.pin)-\(b.sector).\(b.pin)") }
        }
    }

    /// Re-places the labels of every named arrow on a diagram.
    public func tidyLabels(diagram: Any?) throws -> JSONObject {
        let (f, q) = try resolveFunction(diagram)
        try withEditor(f.elementId) { e in
            separateArrows(e)
            for ps in e.refactor.sectors where !ps.labelText.isEmpty { placeLabel(e, sectorId: ps.sector.elementId) }
        }
        return describe(function(f.elementId)!.0, model: q)
    }

    // MARK: - Rename / delete / style

    public func rename(_ ref: Any?, name: String) throws -> JSONObject {
        if let id = J.int(ref), function(id) == nil {
            let host = try hostDiagram(ofArrow: id)
            try withEditor(host) { e in e.setArrowName(sectorId: id, name); placeLabel(e, sectorId: id) }
            return ["renamed_arrow": id, "name": name]
        }
        let (b, _) = try resolveFunction(ref)
        if let host = (b.parent as? NFunction)?.elementId {
            try withEditor(host) { $0.rename(functionId: b.elementId, to: name) }
        } else {
            // Model root: its name is the model title.
            engine.startUserTransaction(); b.setName(name); engine.commitUserTransaction()
        }
        return ["renamed_box": b.elementId, "code": FunctionCodes.idef0Kod(b), "name": name]
    }

    public func delete(_ refs: [Any]) throws -> JSONObject {
        _ = try requireDocument()
        var deleted: [Int] = []
        for r in refs {
            if let id = J.int(r), function(id) == nil {
                let host = try hostDiagram(ofArrow: id)
                try withEditor(host) { e in e.select(sectorId: id); if e.deleteSelection() { deleted.append(id) } }
            } else {
                let (b, _) = try resolveFunction(r)
                let host = try hostDiagram(ofBox: b.elementId)
                try withEditor(host) { e in e.select(functionId: b.elementId); if e.deleteSelection() { deleted.append(b.elementId) } }
            }
        }
        return ["deleted": deleted]
    }

    public func setStyle(_ refs: [Any], fill: Any?, textColor: Any?, lineColor: Any?, fontSize: Int?, bold: Bool?) throws -> JSONObject {
        _ = try requireDocument()
        let bg = try Self.color(fill), fg = try Self.color(textColor), lc = try Self.color(lineColor)
        var done: [Int] = []
        for r in refs {
            if let id = J.int(r), function(id) == nil {
                let host = try hostDiagram(ofArrow: id)
                try withEditor(host) { e in
                    var font: DiagramFont?
                    if fontSize != nil || bold != nil {
                        font = DiagramFont(name: "Dialog", style: bold == true ? DiagramFont.bold : DiagramFont.plain, size: fontSize ?? 12)
                    }
                    e.setArrowLook(sectorId: id, color: lc ?? fg, font: font)
                }
                done.append(id)
            } else {
                let (b, _) = try resolveFunction(r)
                let host = try hostDiagram(ofBox: b.elementId)
                try withEditor(host) { e in
                    var font: DiagramFont?
                    if fontSize != nil || bold != nil {
                        let cur = b.font ?? DiagramFont.defaultFunctionFont
                        font = DiagramFont(name: cur.name, style: bold.map { $0 ? DiagramFont.bold : DiagramFont.plain } ?? cur.style,
                                           size: fontSize ?? cur.size)
                    }
                    e.setBoxLook(functionIds: [b.elementId], font: font, background: bg, foreground: fg)
                }
                done.append(b.elementId)
            }
        }
        return ["styled": done]
    }

    public func addNote(diagram: Any?, text: String, x: Double, y: Double) throws -> JSONObject {
        let (f, _) = try resolveFunction(diagram)
        let i = try withEditor(f.elementId) { $0.addText(at: FloatPoint(x, y), text: text) }
        return ["note_index": i]
    }

    public func linkItems(arrow: Int, items: [Int], remove: Bool) throws -> JSONObject {
        let host = try hostDiagram(ofArrow: arrow)
        try withEditor(host) { e in
            if remove { e.removeRows(sectorId: arrow, rowIds: items) } else { e.addRows(sectorId: arrow, rowIds: items) }
        }
        let d = try describeDiagram(host)
        return ["arrow": (d["arrows"] as? [JSONObject])?.first { J.int($0["id"]) == arrow } ?? [:]]
    }
}
