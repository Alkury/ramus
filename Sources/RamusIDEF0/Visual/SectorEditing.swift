// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the interactive halves of
// com.ramussoft.pb.idef.elements.PaintSector (Pin.isOnMe / isNearStart / isNearEnd / move /
// onEndMove, isOnMe, trySetSelStart/End, setStart / setEnd / setChangeOptions, regeneratePoints,
// tryRemovePin with MovingArea.isSame, getTildaOPoint, createText placement), MovingLabel
// (resetBounds / resetBoundsX, getText) and DFDSMovingLabel.

import Foundation

// MARK: - Pin hit-testing (Java PaintSector.Pin)

extension PaintSector.Pin {
    /// Java `Pin.isBetv` (strict).
    static func isBetv(_ a: Double, _ b: Double, _ c: Double) -> Bool { (a > c && c > b) || (a < c && c < b) }

    /// Java `getMinStart()` (uses the *sector's* start point like Java).
    var minStart: FloatPoint {
        let L = PaintSector.lineSelLength
        if type == Ordinate.typeX {
            var d = sector.startPoint.x
            d += start.x > end.x ? -L : L
            return FloatPoint(d, start.y)
        }
        var d = sector.startPoint.y
        d += start.y > end.y ? -L : L
        return FloatPoint(start.x, d)
    }

    /// Java `getMinEnd()`.
    var minEnd: FloatPoint {
        let L = PaintSector.lineSelLength
        if type == Ordinate.typeX {
            var d = sector.endPoint.x
            d += start.x > end.x ? L : -L
            return FloatPoint(d, end.y)
        }
        var d = sector.endPoint.y
        d += start.y > end.y ? L : -L
        return FloatPoint(end.x, d)
    }

    /// Java `isNearStart(x, y)`.
    public func isNearStart(_ x: Double, _ y: Double) -> Bool {
        let mS = minStart, A = PaintSector.lineSelLength
        if type == PaintSector.pinTypeX {
            return Self.isBetv(start.y - A, start.y + A, y) && Self.isBetv(start.x, mS.x, x)
        }
        return Self.isBetv(start.x - A, start.x + A, x) && Self.isBetv(start.y, mS.y, y)
    }

    /// Java `isNearEnd(x, y)`.
    public func isNearEnd(_ x: Double, _ y: Double) -> Bool {
        let mS = minEnd, A = PaintSector.lineSelLength
        if type == PaintSector.pinTypeX {
            return Self.isBetv(end.y - A, end.y + A, y) && Self.isBetv(end.x, mS.x, x)
        }
        return Self.isBetv(end.x - A, end.x + A, x) && Self.isBetv(end.y, mS.y, y)
    }

    /// Java `Pin.isOnMe(x, y)`: within ±LINE_WIDTH of the segment (strictly between its ends);
    /// sets the sector's selStart/selEnd when near the arrow's ends.
    public func isOnMe(_ x: Double, _ y: Double) -> Bool {
        let W = PaintSector.lineWidth
        var res = false
        if type == PaintSector.pinTypeX {
            if Self.isBetv(start.x, end.x, x) { res = Self.isBetv(start.y - W, start.y + W, y) }
        } else {
            if Self.isBetv(start.y, end.y, y) { res = Self.isBetv(start.x - W, start.x + W, x) }
        }
        if res {
            if isFirst && isNearStart(x, y) { sector.trySetSelStart() }
            else if isNearEnd(x, y) && isEnd { sector.trySetSelEnd() }
        }
        return res
    }

    /// Java `isNearPinStart/isNearPinEnd`.
    public func isNearPinStart(_ x: Double, _ y: Double) -> Bool {
        let A = PaintSector.lineSelLength
        return type == PaintSector.pinTypeY ? Self.isBetv(start.y - A, start.y + A, y) : Self.isBetv(start.x - A, start.x + A, x)
    }

    public func isNearPinEnd(_ x: Double, _ y: Double) -> Bool {
        let A = PaintSector.lineSelLength
        return type == PaintSector.pinTypeY ? Self.isBetv(end.y - A, end.y + A, y) : Self.isBetv(end.x - A, end.x + A, x)
    }
}

extension PaintSector {
    /// Java `trySetSelStart()`.
    func trySetSelStart() {
        let c = startCrosspoint
        if c == nil || !c!.isOne(sector) || sector.start.function != nil || (sector.start.borderType >= 0 && endCrosspoint != nil) {
            selStart = true
        }
    }

    /// Java `trySetSelEnd()`.
    func trySetSelEnd() {
        let c = endCrosspoint
        if c == nil || !c!.isOne(sector) || sector.end.function != nil || (sector.end.borderType >= 0 && startCrosspoint != nil) {
            selEnd = true
        }
    }

    /// Java `PaintSector.isOnMe(x, y)`.
    public func hitPin(_ x: Double, _ y: Double) -> Pin? {
        selStart = false
        selEnd = false
        for i in 0..<pinCount where pin(i).isOnMe(x, y) { return pin(i) }
        return nil
    }

    /// Java `regeneratePoints()`: re-routes between the current end points.
    public func regeneratePoints() {
        if points.count > 2 { for i in 1..<(points.count - 1) { points[i].remove() } }
        points = PointBuilder.build(startPoint, endPoint, sector)
        setSectorPoints()
    }

    /// Java `getTildaOPoint()`: point of the label rectangle nearest to the tilde anchor.
    public var tildaOPoint: FloatPoint? {
        guard let l = label?.bounds else { return nil }
        var x = tildaPoint.x, y = tildaPoint.y
        if l.right < x { x = l.right } else if l.x > x { x = l.x }
        if l.bottom < y { y = l.bottom } else if l.y > y { y = l.y }
        return FloatPoint(x, y)
    }

    /// Java `getVectorType(type)`.
    public func vectorType(_ type: Int) -> Int { vectorType(start: type == SectorRefactor.typeStart) }
}

// MARK: - Editor-side sector operations

extension DiagramEditor {
    /// Java `MovingArea.isSame(Point, Point)` (pixels at the current zoom, ≤ NET_LENGTH apart).
    func isSame(_ a: Point, _ b: Point) -> Bool {
        let d = VisualConstants.netLength
        func i(_ v: Double) -> Int { Int(v * zoom) }
        return abs(i(a.x) - i(b.x)) <= d && abs(i(a.y) - i(b.y)) <= d
    }

    @discardableResult
    func tryRemovePin(_ ps: PaintSector) -> Bool { ps.tryRemovePin(isSame: isSame) }

    /// Java `MovingArea.getPin(x, y)`.
    func hitPin(_ p: FloatPoint) -> PaintSector.Pin? {
        for s in refactor.sectors { if let pin = s.hitPin(p.x, p.y) { return pin } }
        return nil
    }

    /// Java `setChangeOptions(Point)`.
    func setChangeOptions(_ ps: PaintSector) {
        ps.setSectorPoints()
        createTexts(ps)
        var stream: NStream?
        if let s = ps.startCrosspoint {
            for e in refactor.opposite(ps, s) where e.stream != nil { stream = e.stream; break }
        }
        // Java looked at getStart() again here (a bug kept on purpose).
        if stream == nil, ps.endCrosspoint != nil, let s = ps.startCrosspoint {
            for e in refactor.opposite(ps, s) where e.stream != nil { stream = e.stream; break }
        }
        if let st = stream, ps.sector.stream == nil { ps.setStream(st, type: .children) }
    }

    /// Java `PaintSector.setStart(Crosspoint, Point, boolean)`.
    func setStart(_ ps: PaintSector, _ crosspoint: NCrosspoint?, _ point: Point, rem: Bool) {
        let c = ps.startCrosspoint
        if rem {
            ps.sector.start.setCrosspointA(crosspoint)
            ps.removeOther(c)
        }
        for i in 0..<(ps.points.count - 1) { ps.points[i].remove() }
        ps.points = PointBuilder.build(point, ps.endPoint, ps.sector)
        setChangeOptions(ps)
        ps.setSectorPoints()
        createTexts(ps)
        ps.loadVisuals()
    }

    /// Java `PaintSector.setEnd(Crosspoint, Point, boolean)`.
    func setEnd(_ ps: PaintSector, _ crosspoint: NCrosspoint?, _ point: Point, rem: Bool) {
        let c = ps.endCrosspoint
        if rem {
            ps.sector.end.setCrosspointA(crosspoint)
            ps.removeOther(c)
        }
        for i in 1..<ps.points.count { ps.points[i].remove() }
        ps.points = PointBuilder.build(ps.startPoint, point, ps.sector)
        setChangeOptions(ps)
        ps.setSectorPoints()
        createTexts(ps)
        ps.loadVisuals()
    }

    /// `createTexts()` + Java's label placement (a new MovingLabel is 40×20 at the tilde point,
    /// existing ones run `resetBoundsX`).
    func createTexts(_ ps: PaintSector) {
        ps.createTexts()
        let fresh = placeNewLabels()
        var processed: [PaintSector] = []
        resetLabelsAfterCreateTexts(ps, &processed, skipping: fresh)
    }

    /// New labels (Model `needsLayout`): Java `text.setLocation(tildaPos.getPoint())` on a
    /// `new MovingLabel` (bounds 0, 0, 40, 20; DFDSMovingLabel is opaque).
    @discardableResult
    func placeNewLabels() -> Set<ObjectIdentifier> {
        var fresh = Set<ObjectIdentifier>()
        for ps in refactor.sectors {
            guard var l = ps.label, l.needsLayout else { continue }
            let t = ps.tildaPoint
            var r = FRectangle(0, 0, VisualConstants.defaultPanelWidth, VisualConstants.defaultPanelHeight)
            var x = t.x, y = t.y
            if x + r.width > clientWidth { x = clientWidth - r.width } else if x < 0 { x = 0 }
            if y + r.height > clientHeight { y = clientHeight - r.height } else if y < 0 { y = 0 }
            r.x = x
            r.y = y
            l.bounds = r
            l.needsLayout = false
            l.isTransparent = !isDFDSLabel(ps)
            ps.label = l
            fresh.insert(ObjectIdentifier(ps))
        }
        return fresh
    }

    /// The `resetBoundsX` part of Java `createTexts(HashSet)` for the group of `ps`.
    func resetLabelsAfterCreateTexts(_ ps: PaintSector, _ processed: inout [PaintSector],
                                     skipping fresh: Set<ObjectIdentifier> = []) {
        if processed.contains(where: { $0 === ps }) { return }
        let v = ps.connectedSectors()
        processed.append(contentsOf: v)
        for s in v where s.label != nil && !fresh.contains(ObjectIdentifier(s)) { resetBoundsX(s) }
    }

    func isDFDSLabel(_ ps: PaintSector) -> Bool { ps.function?.decompositionType == DiagramType.dfds }

    /// Java `MovingLabel.getText()` / `DFDSMovingLabel.getText()`.
    public func labelText(_ ps: PaintSector) -> String {
        var s = ps.sector.alternativeText
        if !s.isEmpty { return s }
        if isDFDSLabel(ps) {
            guard let stream = ps.sector.stream else { return s }
            if stream.isEmptyName {
                var parts: [String] = []
                for row in stream.added {
                    var p = row.name
                    if var status = row.attachedStatus {
                        if let i = status.firstIndex(of: "|") {
                            status = String(status[status.index(after: i)...])
                        }
                        if !status.trimmingCharacters(in: .whitespaces).isEmpty { p += " (" + status + ")" }
                    }
                    parts.append(p)
                }
                if !parts.isEmpty { s = parts.joined(separator: ";\n") }
                return s
            }
            return stream.name
        }
        s = ps.sector.name ?? ""
        return s
    }

    private func labelPanelMeasure(_ ps: PaintSector, width: Double) -> (width: Double, height: Double) {
        var t = labelText(ps)
        if !isDFDSLabel(ps) {
            if t.isEmpty { t = VisualConstants.emptyTextPlaceholder }
            t = t.replacingOccurrences(of: "\n", with: " ")
        }
        let b = TextLayoutEngine.layout(t, font: ps.font, width: width, measurer: measurer)
        // Layout wraps at the width rounded to whole units: a label exactly as wide as its longest
        // line (e.g. 67.4) would wrap again at 67 and clip its last word. Round up with a unit spare.
        return (b.width.rounded(.up) + 1, b.height)
    }

    /// Java `MovingPanel.setBounds` for a label (clamped into the client area).
    private func setLabelBounds(_ ps: PaintSector, _ r: FRectangle) {
        var b = r
        if b.x < 0 { b.x = 0 }
        if b.y < 0 { b.y = 0 }
        if b.x + b.width > clientWidth { b.x = clientWidth - b.width }
        if b.y + b.height > clientHeight { b.y = clientHeight - b.height }
        ps.label?.bounds = b
    }

    /// The size Ramus gives an arrow label wrapped at `width` (Java `MovingLabel` measurement):
    /// the label bounds that render its text without clipping.
    public func labelSize(sectorId: Int, width: Double) -> (width: Double, height: Double)? {
        guard let ps = paintSector(id: sectorId) else { return nil }
        return labelPanelMeasure(ps, width: width)
    }

    /// Java `MovingLabel.resetBounds()` / `DFDSMovingLabel.resetBounds()`.
    func resetBounds(_ ps: PaintSector) {
        guard let old = ps.label?.bounds else { return }
        let r = labelPanelMeasure(ps, width: old.width)
        if isDFDSLabel(ps) {
            setLabelBounds(ps, FRectangle(old.x, old.y, max(r.width, old.width), max(r.height, old.height)))
        } else {
            setLabelBounds(ps, FRectangle(old.x, old.y, r.width, r.height))
        }
    }

    /// Java `MovingLabel.resetBoundsX()`.
    func resetBoundsX(_ ps: PaintSector) {
        guard let old = ps.label?.bounds else { return }
        if isDFDSLabel(ps) {
            resetBounds(ps)
            return
        }
        var b = false
        var width = old.width, height = old.height
        if width < VisualConstants.minPanelSize {
            width = VisualConstants.minPanelSize
            b = true
        }
        let t = labelPanelMeasure(ps, width: old.width).height
        if height < t {
            height = t
            b = true
        }
        if b {
            if height > width { width = height }
            if width > clientWidth / 4 { width = clientWidth / 4 }
            var n = old
            n.width = width
            n.height = height
            setLabelBounds(ps, n)
            let r = labelPanelMeasure(ps, width: n.width)
            setLabelBounds(ps, FRectangle(old.x - (r.width - old.width) / 2, old.y - (r.height - old.height) / 2,
                                          r.width, r.height))
        } else {
            resetBounds(ps)
        }
    }

    /// Java `Pin.move(x, y)`: drags a segment perpendicular to itself; box-bound ends slide on the
    /// box side, a label not tied by a tilde follows the first segment.
    func movePin(_ pin: PaintSector.Pin, _ x: Double, _ y: Double) {
        let ps = pin.sector
        let ctrl = mousePinWithCtrl
        func moveRole(_ f: NFunction?, _ p: Point, dx: Double, dy: Double) {
            guard let panel = panel(for: f), p.isMoveableDFDSRow(f, ctrlPressed: ctrl) else { return }
            var l = panel.bounds.location
            l.add(dx, dy)
            panel.setLocation(l)
        }
        if pin.type == Ordinate.typeY {
            guard pin.start.isMoveable(x, type: Ordinate.typeX, ctrlPressed: ctrl) else { return }
            if ps.label != nil && !ps.showTilda && pin.startPoint == 0 {
                let dx = x - pin.start.x
                moveLabel(ps, dx: dx, dy: 0)
            }
            let dx = x - pin.start.x
            pin.start.x = x
            if pin.isFirst, let mf = panel(for: ps.sector.start.function) {
                pin.start.y = mf.sideY(x, top: ps.sector.start.functionType == IDEF0Side.top, mf.bounds)
                moveRole(ps.sector.start.function, pin.start, dx: dx, dy: 0)
            }
            if pin.isEnd, let mf = panel(for: ps.sector.end.function) {
                pin.end.y = mf.sideY(x, top: ps.sector.end.functionType == IDEF0Side.top, mf.bounds)
                moveRole(ps.sector.end.function, pin.end, dx: dx, dy: 0)
            }
        } else if pin.start.isMoveable(y, type: Ordinate.typeY, ctrlPressed: ctrl) {
            if ps.label != nil && !ps.showTilda && pin.startPoint == 0 {
                moveLabel(ps, dx: 0, dy: y - pin.start.y)
            }
            let dy = y - pin.start.y
            pin.start.y = y
            if pin.isFirst, let mf = panel(for: ps.sector.start.function) {
                pin.start.x = mf.sideX(y, left: ps.sector.start.functionType == IDEF0Side.left, mf.bounds)
                moveRole(ps.sector.start.function, pin.start, dx: 0, dy: dy)
            }
            if pin.isEnd, let mf = panel(for: ps.sector.end.function) {
                pin.end.x = mf.sideX(y, left: ps.sector.end.functionType == IDEF0Side.left, mf.bounds)
                moveRole(ps.sector.end.function, pin.end, dx: 0, dy: dy)
            }
        }
    }

    /// Java `text.setLocation(text.getLocation() + d)` for an arrow label.
    func moveLabel(_ ps: PaintSector, dx: Double, dy: Double) {
        guard let b = ps.label?.bounds else { return }
        var x = b.x + dx, y = b.y + dy
        if x + b.width > clientWidth { x = clientWidth - b.width } else if x < 0 { x = 0 }
        if y + b.height > clientHeight { y = clientHeight - b.height } else if y < 0 { y = 0 }
        ps.label?.bounds = FRectangle(x, y, b.width, b.height)
    }

    /// Java `Pin.onEndMove()`: snaps the moved line to the grid; an un-owned DFDS role dragged with
    /// Ctrl gets its end-of-move processing.
    func onEndMove(_ pin: PaintSector.Pin) {
        let o = pin.ordinate
        o.position = FRectangle.transform(o.position, VisualConstants.netLength)
        let ps = pin.sector
        if pin.isFirst, let f = ps.sector.start.function, let mf = panel(for: f),
           pin.start.isMoveableDFDSRow(f, ctrlPressed: mousePinWithCtrl) {
            onProcessEndBoundsChange(mf, notToMove: [ps])
        }
        if pin.isEnd, let f = ps.sector.end.function, let mf = panel(for: f),
           pin.end.isMoveableDFDSRow(f, ctrlPressed: mousePinWithCtrl) {
            onProcessEndBoundsChange(mf, notToMove: [ps])
        }
    }
}

// MARK: - Separating merged arrows

extension DiagramEditor {
    /// Moves interior segment `pinIndex` of an arrow to `position` (x of a vertical segment, y of a
    /// horizontal one). Different arrows leaving one box side share their bend lines (`Ordinate`), so
    /// they run on top of each other; the segment first gets a line of its own, so only this arrow moves.
    /// Returns false when the segment is the first or last one (its ends sit on a box or the border).
    @discardableResult
    public func moveSegment(sectorId: Int, pinIndex: Int, to position: Double) -> Bool {
        ensureFresh()
        guard let ps = paintSector(id: sectorId), pinIndex > 0, pinIndex < ps.pinCount - 1 else { return false }
        let pin = ps.pin(pinIndex)
        let horizontal = pin.type == PaintSector.pinTypeX
        edit {
            let line = Ordinate(type: horizontal ? Ordinate.typeY : Ordinate.typeX)
            line.position = position
            for p in [pin.start, pin.end] {
                if horizontal { p.setYOrdinate(line) } else { p.setXOrdinate(line) }
            }
            PaintSector.save(ps, engine: engine)
            refactor.lightSaveToFunction()
        }
        reloadPanelsAndNotify()
        return true
    }
}

extension DiagramEditor {
    /// Runs `body` and throws its changes away (journal rollback + reload), returning what it measured.
    /// For trying a move out before making it. An open transaction is committed first.
    public func tryOut<T>(_ body: () -> T) -> T {
        if isUserTransactionStarted { commitUserTransaction() }
        startUserTransaction()
        let r = body()
        applying += 1
        if isUserTransactionStarted { journaled?.rollbackUserTransaction() }
        applying -= 1
        refreshAfterJournal()
        return r
    }
}

extension DiagramEditor {
    /// Runs `body` as one transaction and keeps it only when `body` returns true.
    @discardableResult
    public func attempt(_ body: () -> Bool) -> Bool {
        if isUserTransactionStarted { commitUserTransaction() }
        startUserTransaction()
        let keep = body()
        applying += 1
        if isUserTransactionStarted {
            if keep { refactor.lightSaveToFunction(); commitUserTransaction() } else { journaled?.rollbackUserTransaction() }
        }
        applying -= 1
        if !keep { refreshAfterJournal() }
        return keep
    }
}
