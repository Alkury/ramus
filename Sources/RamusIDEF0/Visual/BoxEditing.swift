// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.visual.IDEF0Object
// (onEndBoundsChange, onProcessEndBoundsChange, setAddedSectorPos/WC, fixCuttedStart/End,
// centerAddedSetors), MovingText/MovingLabel.onEndBoundsChange, DFDSFunction
// (onProcessEndBoundsChange, justifyRoles), DFDSRole (onProcessEndBoundsChange, replaceFunction),
// MouseSelection.onProcessEndBoundsChange (group move).

import Foundation

extension DiagramEditor {
    /// Java `MovingPanel.onEndBoundsChange()` per panel kind (end of a drag/resize).
    func onEndBoundsChange(_ p: DiagramPanel) {
        switch p.kind {
        case .function(let f):
            if f.bounds == p.bounds { return }
            startUserTransaction()
            applying += 1
            onProcessEndBoundsChange(p, notToMove: nil)
            applying -= 1
            setUndoPoint()
        case .text:
            // Java MovingText.onEndBoundsChange (anonymous subclass of createText()).
            var b = p.bounds
            b.setTransformNetBounds(VisualConstants.netLength)
            p.bounds = b
            startUserTransaction()
            setUndoPoint()
        case .label(let ps):
            resetBounds(ps)
            startUserTransaction()
            applying += 1
            if isDFDSLabel(ps) {
                var b = ps.label!.bounds
                b.setTransformNetBounds(VisualConstants.netLength)
                ps.label?.bounds = b
            }
            PaintSector.save(ps, engine: engine)
            applying -= 1
            setUndoPoint()
        }
    }

    /// Java `IDEF0Object.onProcessEndBoundsChange(List<PaintSector> notToMove)` (+ DFDS overrides).
    func onProcessEndBoundsChange(_ p: DiagramPanel, notToMove: [PaintSector]?) {
        guard let function = p.function else {
            var b = p.bounds
            b.setTransformNetBounds(VisualConstants.netLength)
            p.bounds = b
            if let ps = p.labelSector { PaintSector.save(ps, engine: engine) }
            return
        }
        let oldRec = function.bounds
        var b = p.bounds
        b.setTransformNetBounds(VisualConstants.netLength)
        p.bounds = b
        if p.objectKind == .dfdsRole {
            onProcessEndBoundsChangeRole(p, function, oldRec)
            return
        }
        function.bounds = b
        var list: [PaintSector] = []
        for sector in refactor.sectors {
            if let n = notToMove, n.contains(where: { $0.sector == sector.sector }) { continue }
            setAddedSectorPos(p, oldRec, sector, &list)
        }
        for ps in list { PaintSector.save(ps, engine: engine) }
        if p.objectKind == .dfdsFunction { setAddedRolesPos(p, oldRec, b) }
    }

    /// Java `setAddedSectorPos(oldRec, sector, list)`.
    func setAddedSectorPos(_ p: DiagramPanel, _ oldRec: FRectangle, _ sector: PaintSector, _ list: inout [PaintSector]) {
        var ordinates: [Ordinate] = []
        if setAddedSectorPosWC(p, oldRec, sector, &ordinates) {
            for o in ordinates {
                for point in o.points {
                    if let s = point.sector, !list.contains(where: { $0 === s }) { list.append(s) }
                }
            }
        }
    }

    private func addOrdinate(_ ordinates: inout [Ordinate], _ o: Ordinate) {
        if !ordinates.contains(where: { $0 === o }) { ordinates.append(o) }
    }

    private func addOrdinates(_ sector: PaintSector, _ ordinates: inout [Ordinate]) {
        for p in sector.points {
            addOrdinate(&ordinates, p.xOrdinate)
            addOrdinate(&ordinates, p.yOrdinate)
        }
    }

    /// Java `setAddedSectorPosWC(oldRec, sector, ordinates)`: moves the end points bound to the
    /// panel's function proportionally to the new bounds, re-routing when a point may not move.
    func setAddedSectorPosWC(_ panel: DiagramPanel, _ oldRec: FRectangle, _ sector: PaintSector,
                             _ ordinates: inout [Ordinate]) -> Bool {
        guard let function = panel.function else { return false }
        var res = false
        let currRec = function.bounds
        let ns = sector.sector!
        if function == ns.start.function {
            let p = sector.startPoint
            if !p.isMoveable(currRec.right, type: Ordinate.typeX) {
                sector.regeneratePoints()
                addOrdinates(sector, &ordinates)
            }
            var t = currRec.y + currRec.height * (p.y - oldRec.y) / oldRec.height
            if !p.isMoveable(t, type: Ordinate.typeY) {
                if sector.pinCount == 1 { p.setYOrdinate(Ordinate(type: Ordinate.typeY)) }
                p.y = t
                sector.regeneratePoints()
                addOrdinates(sector, &ordinates)
            } else {
                p.y = t
                addOrdinate(&ordinates, p.yOrdinate)
            }
            if ns.start.functionType == IDEF0Side.right {
                p.x = panel.sideX(t, left: false, currRec)
                addOrdinate(&ordinates, p.xOrdinate)
            } else if ns.start.functionType == IDEF0Side.left {
                p.x = panel.sideX(t, left: true, currRec)
                addOrdinate(&ordinates, p.xOrdinate)
            } else {
                t = currRec.x + currRec.width * (p.x - oldRec.x) / oldRec.width
                p.y = panel.sideY(t, top: ns.start.functionType == IDEF0Side.top, currRec)
                addOrdinate(&ordinates, p.yOrdinate)
                if !p.isMoveable(t, type: Ordinate.typeX) {
                    p.setXOrdinate(Ordinate(type: Ordinate.typeX))
                    p.x = t
                    sector.regeneratePoints()
                    addOrdinates(sector, &ordinates)
                } else {
                    p.x = t
                    addOrdinate(&ordinates, p.xOrdinate)
                }
                fixCuttedEnd(sector)
                return true
            }
            res = true
            fixCuttedEnd(sector)
        }
        if function == ns.end.function {
            let p = sector.endPoint
            if ns.end.functionType == IDEF0Side.left || ns.end.functionType == IDEF0Side.right {
                if !p.isMoveable(currRec.left, type: Ordinate.typeX) {
                    sector.regeneratePoints()
                    addOrdinates(sector, &ordinates)
                }
                let t = currRec.y + currRec.height * (p.y - oldRec.y) / oldRec.height
                p.x = panel.sideX(t, left: ns.end.functionType == IDEF0Side.left, currRec)
                addOrdinate(&ordinates, p.xOrdinate)
                if !p.isMoveable(t, type: Ordinate.typeY) {
                    if sector.pinCount == 1 { p.setYOrdinate(Ordinate(type: Ordinate.typeY)) }
                    p.y = t
                    sector.regeneratePoints()
                    addOrdinates(sector, &ordinates)
                } else {
                    p.y = t
                    addOrdinate(&ordinates, p.yOrdinate)
                }
            } else {
                let t = currRec.x + currRec.width * (p.x - oldRec.x) / oldRec.width
                if ns.end.functionType == IDEF0Side.top {
                    p.y = panel.sideY(t, top: true, currRec)
                    if !p.isMoveable(currRec.top, type: Ordinate.typeY) {
                        sector.regeneratePoints()
                        addOrdinates(sector, &ordinates)
                    } else {
                        addOrdinate(&ordinates, p.yOrdinate)
                    }
                } else {
                    p.y = panel.sideY(t, top: false, currRec)
                    if !p.isMoveable(currRec.bottom, type: Ordinate.typeY) {
                        sector.regeneratePoints()
                        addOrdinates(sector, &ordinates)
                    } else {
                        addOrdinate(&ordinates, p.yOrdinate)
                    }
                }
                if !p.isMoveable(t, type: Ordinate.typeX) {
                    p.setXOrdinate(Ordinate(type: Ordinate.typeX))
                    p.x = t
                    sector.regeneratePoints()
                    addOrdinates(sector, &ordinates)
                } else {
                    p.x = t
                    addOrdinate(&ordinates, p.xOrdinate)
                }
            }
            res = true
            fixCuttedStart(sector)
        }
        tryRemovePin(sector)
        return res
    }

    private func fixCuttedStart(_ sector: PaintSector) {
        guard sector.startCrosspoint == nil else { return }
        let L = IDEF0Defaults.partSectorLength
        switch sector.sector.end.functionType {
        case IDEF0Side.left: sector.startPoint.x = sector.endPoint.x - L
        case IDEF0Side.right: sector.startPoint.x = sector.endPoint.x + L
        case IDEF0Side.top: sector.startPoint.y = sector.endPoint.y - L
        case IDEF0Side.bottom: sector.startPoint.y = sector.endPoint.y + L
        default: break
        }
    }

    private func fixCuttedEnd(_ sector: PaintSector) {
        guard sector.endCrosspoint == nil else { return }
        let L = IDEF0Defaults.partSectorLength
        switch sector.sector.start.functionType {
        case IDEF0Side.left: sector.endPoint.x = sector.startPoint.x - L
        case IDEF0Side.right: sector.endPoint.x = sector.startPoint.x + L
        case IDEF0Side.top: sector.endPoint.y = sector.startPoint.y - L
        case IDEF0Side.bottom: sector.endPoint.y = sector.startPoint.y + L
        default: break
        }
    }

    // MARK: center added sectors

    /// Java `IDEF0Object.centerArray(double[], a, b)`.
    static func centerArray(_ ds: inout [Double], _ a: Double, _ b: Double) {
        var idx = Array(ds.indices)
        if ds.count > 1 {
            for i in 1..<ds.count {
                for j in 0..<(ds.count - i) where ds[idx[j]] > ds[idx[j + 1]] { idx.swapAt(j, j + 1) }
            }
        }
        let pl = (b - a) / Double(ds.count + 1)
        for i in 0..<ds.count { ds[idx[i]] = a + pl * Double(i + 1) }
    }

    /// Java `centerPoints(points, type, borderType)`.
    private func centerPoints(_ panel: DiagramPanel, _ points: [Point], _ type: Int, _ borderType: Int) {
        let bounds = panel.bounds
        if type == Ordinate.typeX {
            var ds = points.map { $0.x }
            DiagramEditor.centerArray(&ds, bounds.left, bounds.right)
            for (i, p) in points.enumerated() where p.isMoveable(ds[i], type: Ordinate.typeX) {
                p.x = ds[i]
                p.y = panel.sideY(ds[i], top: borderType == IDEF0Side.top, bounds)
            }
        } else {
            var ds = points.map { $0.y }
            DiagramEditor.centerArray(&ds, bounds.top, bounds.bottom)
            for (i, p) in points.enumerated() where p.isMoveable(ds[i], type: Ordinate.typeY) {
                p.y = ds[i]
                p.x = panel.sideX(ds[i], left: borderType == IDEF0Side.left, bounds)
            }
        }
    }

    /// Java `IDEF0Object.centerAddedSetors()`: spreads the arrow ends on each side of a box evenly.
    func centerAddedSectors(_ panel: DiagramPanel) {
        guard let function = panel.function else { return }
        var vectors: [[Point]] = [[], [], [], []]
        for s in refactor.sectors {
            if function == s.sector.start.function, s.sector.start.functionType >= 0 {
                vectors[s.sector.start.functionType].append(s.startPoint)
            }
            if function == s.sector.end.function, s.sector.end.functionType >= 0 {
                vectors[s.sector.end.functionType].append(s.endPoint)
            }
        }
        for i in 0..<4 {
            centerPoints(panel, vectors[i], (i == IDEF0Side.left || i == IDEF0Side.right) ? Ordinate.typeY : Ordinate.typeX, i)
        }
        for s in refactor.sectors {
            if function == s.sector.start.function { tryRemovePin(s) }
            else if function == s.sector.end.function { tryRemovePin(s) }
        }
    }

    // MARK: DFDS

    /// Java `MovingArea.getDFDSRoles(DFDSFunction)` (sorted by x).
    func dfdsRoles(of function: NFunction) -> [DiagramPanel] {
        panels.filter { p in
            guard p.objectKind == .dfdsRole, let f = p.function, let o = f.owner else { return false }
            return o.elementId == function.elementId
        }.sorted { $0.bounds.x < $1.bounds.x }
    }

    /// Java `DFDSFunction.justifyByDFDSRoles`: lays roles out in rows along the box bottom.
    func justifyRoles(_ panel: DiagramPanel) {
        guard let f = panel.function else { return }
        let bounds = panel.bounds
        let roles = dfdsRoles(of: f).filter { bounds.intersects($0.bounds) }
        var lines: [[Int]] = [[]]
        var maxHeights: [Double] = [0]
        var rects = roles.map { $0.bounds }
        var line = 0
        var x = bounds.x + 2
        let maxX = bounds.x + bounds.width
        for (i, r) in rects.enumerated() {
            if x + r.width > maxX {
                line += 1
                lines.append([])
                x = bounds.x + 2
                maxHeights.append(0)
            }
            lines[line].append(i)
            rects[i].x = x
            if r.height > maxHeights[line] { maxHeights[line] = r.height }
            x += r.width + 3
        }
        var y = bounds.bottom - maxHeights[line] - 2
        var i = line
        while i >= 0 {
            for k in lines[i] { rects[k].y = y }
            if i > 0 { y -= maxHeights[i - 1] }
            i -= 1
        }
        for (k, role) in roles.enumerated() {
            role.function?.bounds = rects[k]
            role.bounds = rects[k]
        }
    }

    private func setAddedRolesPos(_ panel: DiagramPanel, _ oldRec: FRectangle, _ bounds: FRectangle) {
        guard let f = panel.function else { return }
        if oldRec.width != bounds.width {
            justifyRoles(panel)
            return
        }
        let dx = bounds.x - oldRec.x, dy = bounds.bottom - oldRec.bottom
        for role in dfdsRoles(of: f) {
            var r = role.bounds
            if oldRec.intersects(r) {
                r.x += dx
                r.y += dy
                role.function?.bounds = r
                role.bounds = r
            }
        }
    }

    /// Java `MovingArea.findDFDSFunction(FRectangle)`.
    func findDFDSFunction(containing r: FRectangle) -> DiagramPanel? {
        panels.first { $0.objectKind == .dfdsFunction && $0.bounds.contains(r) }
    }

    /// Java `DFDSRole.onProcessEndBoundsChange()`.
    private func onProcessEndBoundsChangeRole(_ p: DiagramPanel, _ function: NFunction, _ oldRec: FRectangle) {
        var list: [PaintSector] = []
        var sectorReplaced = false
        if let dfds = findDFDSFunction(containing: p.bounds), let df = dfds.function {
            function.setOwner(df)
            for ps in refactor.sectors {
                if let f2 = ps.sector.start.function, f2 == function {
                    replaceFunction(p, ps.sector.start, ps, &list, ps.startPoint, ps.sector.start.functionType, dfds, start: true)
                }
                if let f3 = ps.sector.end.function, f3 == function {
                    replaceFunction(p, ps.sector.end, ps, &list, ps.endPoint, ps.sector.end.functionType, dfds, start: false)
                }
            }
            justifyRoles(dfds)
            sectorReplaced = true
        } else if let owner = function.owner as? NFunction, let f2 = panel(for: owner), f2.bounds.intersects(p.bounds) {
            justifyRoles(f2)
        } else {
            function.bounds = p.bounds
        }
        if !sectorReplaced {
            for s in refactor.sectors { setAddedSectorPos(p, oldRec, s, &list) }
        }
        for ps in list { PaintSector.save(ps, engine: engine) }
        if function.link >= 0, let stream = nDataPlugin.findRow(globalId: function.link) as? NStream {
            let ops = RectangleVisualOptions(bounds: function.bounds, background: function.background,
                                             foreground: function.foreground, font: function.font)
            for row in stream.added {
                if let e = row.element { IDEF0Plugin.setDefaultRectangleVisualOptions(engine, element: e, ops) }
            }
        }
    }

    private func replaceFunction(_ rolePanel: DiagramPanel, _ border: NSectorBorder, _ ps: PaintSector,
                                 _ list: inout [PaintSector], _ point: Point, _ functionType: Int,
                                 _ dfds: DiagramPanel, start: Bool) {
        guard let df = dfds.function, let role = rolePanel.function else { return }
        let bounds = dfds.bounds
        let thisBounds = role.bounds
        border.setFunctionA(df)
        border.commit()
        if !list.contains(where: { $0 === ps }) { list.append(ps) }
        var inPos = 0.0
        switch functionType {
        case IDEF0Side.left, IDEF0Side.right:
            point.x = functionType == IDEF0Side.left ? bounds.x : bounds.right
            let q = (point.y - thisBounds.y) / thisBounds.height
            point.y = bounds.y + bounds.height * q
            inPos = point.y
        case IDEF0Side.top, IDEF0Side.bottom:
            let q = (point.x - thisBounds.x) / thisBounds.width
            point.x = bounds.x + bounds.width * q
            point.y = functionType == IDEF0Side.top ? bounds.y : bounds.bottom
            inPos = point.x
        default: break
        }
        refactor.createPartIn(border.crosspoint, function: df, borderType: functionType, inPos: inPos, start: !start)
    }

    // MARK: group move (MouseSelection)

    /// Java `MouseSelection.onProcessEndBoundsChange(area, panels, diff)`.
    func groupEndBoundsChange(_ sel: MouseSelection, _ diff: FloatPoint) {
        for p in panels where p.objectKind == .dfdsRole && sel.contains(p) {
            onProcessEndBoundsChange(p, notToMove: sel.sectors)
        }
        for p in panels where p.objectKind != .dfdsRole && sel.contains(p) && p.isIDEF0Object {
            onProcessEndBoundsChange(p, notToMove: sel.sectors)
        }
        var xs: [Ordinate] = [], ys: [Ordinate] = []
        for ps in sel.sectors {
            for point in ps.points {
                if !xs.contains(where: { $0.ordinateId == point.xOrdinate.ordinateId }) { xs.append(point.xOrdinate) }
                if !ys.contains(where: { $0.ordinateId == point.yOrdinate.ordinateId }) { ys.append(point.yOrdinate) }
            }
        }
        var psrs = sel.sectors
        for o in xs {
            o.position += diff.x
            for p in o.points { if let s = p.sector, !psrs.contains(where: { $0 === s }) { psrs.append(s) } }
        }
        for o in ys {
            o.position += diff.y
            for p in o.points { if let s = p.sector, !psrs.contains(where: { $0 === s }) { psrs.append(s) } }
        }
        for ps in sel.sectors {
            if let f = ps.sector.start.function {
                let b = f.bounds
                switch ps.sector.start.functionType {
                case IDEF0Side.left: ps.startPoint.x = b.left
                case IDEF0Side.right: ps.startPoint.x = b.right
                case IDEF0Side.top: ps.startPoint.y = b.top
                case IDEF0Side.bottom: ps.startPoint.y = b.bottom
                default: break
                }
            }
            if let f = ps.sector.end.function {
                let b = f.bounds
                switch ps.sector.end.functionType {
                case IDEF0Side.left: ps.endPoint.x = b.left
                case IDEF0Side.right: ps.endPoint.x = b.right
                case IDEF0Side.top: ps.endPoint.y = b.top
                case IDEF0Side.bottom: ps.endPoint.y = b.bottom
                default: break
                }
            }
        }
        for p in panels where p.objectKind != .dfdsRole && sel.contains(p) && !p.isIDEF0Object {
            onProcessEndBoundsChange(p, notToMove: nil)
            if let s = p.labelSector { sel.labelBoundsCopy[ObjectIdentifier(s)] = p.bounds }
        }
        for ps in psrs { PaintSector.save(ps, engine: engine) }
    }
}
