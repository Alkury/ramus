// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the drawing state machine of
// com.ramussoft.pb.idef.elements.SectorRefactor (setPoint, getX/getY, createNewSector, createMiss,
// createBorderPoints, tryRemoveText, copyToSectorBorder, changeSector) and MovingArea.doSector /
// addArrowToArea / getBorderType, IDEF0Object/DFDObject/DFDSRole.mouseClicked (arrow ends on boxes).
// Drawing an arrow between two *different* open diagrams (Java CURRENT_MOVING_AREA) is in
// CrossDiagramArrows.swift.

import Foundation

extension DiagramEditor {
    /// Java `SectorRefactor.setPoint(PerspectivePoint)`: clamps into the client area (5 units).
    func setPoint(_ pp: PerspectivePoint) {
        if pp.x < 5 { pp.x = 5 }
        if pp.x > clientWidth - 5 { pp.x = clientWidth - 5 }
        if pp.y < 5 { pp.y = 5 }
        if pp.y > clientHeight - 5 { pp.y = clientHeight - 5 }
        if pp.type == SectorRefactor.typeStart { pointA = pp } else { pointB = pp }
        drawType = pp.type
    }

    private func lastPoint() -> PerspectivePoint? { drawType == SectorRefactor.typeStart ? pointA : pointB }

    /// Java `SectorRefactor.getX()/getY()`: origin of the rubber band.
    var rubberBandOrigin: FloatPoint? {
        if state == .endPointAdding {
            guard let last = lastPoint() else { return nil }
            if let p = last.point { return p.point }
            return FloatPoint(last.x, last.y)
        }
        guard let s = drawSector else { return nil }
        return pointChangingType == SectorRefactor.typeStart ? s.endPoint.point : s.startPoint.point
    }

    /// Java `MovingArea.getBorderType()` for the pointer position.
    func borderTypeAt(_ p: FloatPoint?) -> Int {
        guard let p = p, mousePin == nil else { return -1 }
        let x = p.x, y = p.y
        let W = VisualConstants.borderWidth
        let st = state
        let dfd = diagramType == DiagramType.dfd || diagramType == DiagramType.dfds
        if st == .startPointAdding || (st == .startPointChanging && drawSector?.sector.end.borderType == -1) {
            if x <= W && x > 0 { return IDEF0Side.left }
            if y <= W && y > 0 { return IDEF0Side.top }
            if y >= clientHeight - W && y < clientHeight { return IDEF0Side.bottom }
            // Java compared y with the *width* here.
            if dfd && x >= clientWidth - W && y < clientWidth { return IDEF0Side.right }
        } else if st == .endPointAdding || (st == .endPointChanging && drawSector?.sector.start.borderType == -1) {
            if x >= clientWidth - W && y < clientWidth { return IDEF0Side.right }
            if dfd {
                if x <= W && x > 0 { return IDEF0Side.left }
                if y <= W && y > 0 { return IDEF0Side.top }
                if y >= clientHeight - W && y < clientHeight { return IDEF0Side.bottom }
            }
        }
        return -1
    }

    /// Java `addArrowToArea(x, y)`: an arrow end on the frame strip.
    func addArrowToArea(_ x: Double, _ y: Double) {
        let type = borderTypeAt(FloatPoint(x, y))
        if type == -1 { return }
        let pp = PerspectivePoint()
        pp.x = x
        pp.y = y
        pp.borderType = type
        pp.type = pointChangingType
        setPoint(pp)
        doSector()
    }

    /// Java `MovingArea.doSector()`.
    func doSector() {
        if state != .startPointAdding && !isOkForCross() { return }
        switch state {
        case .startPointAdding:
            state = .endPointAdding
            if !headless { crossHandoff.register(self) }
        case .endPointAdding:
            let started = isUserTransactionStarted
            let ma = currentMovingArea
            edit {
                if fillOtherEditorIfNeeded() {
                    state = .startPointAdding
                    createNewSector()
                    if let s = drawSector { refactor.fixOwners(s.sector) }
                } else {
                    state = .startPointAdding
                }
            }
            if !started { finishCrossDiagram(source: ma) }
        case .startPointChanging, .endPointChanging:
            let wasAdd = stateValue == .startPointChangingAdd || stateValue == .endPointChangingAdd
            let started = isUserTransactionStarted
            let ma = currentMovingArea
            edit {
                if let m = ma, m !== self {
                    if fillOtherEditorIfNeeded() {
                        createNewSector()
                        if let s = drawSector { refactor.fixOwners(s.sector) }
                    }
                } else {
                    _ = changeSector()
                    if let s = drawSector { refactor.fixOwners(s.sector) }
                }
            }
            if !started { finishCrossDiagram(source: ma) }
            if !wasAdd { cancelAdding() } else {
                state = .startPointAdding
                drawSector = nil
            }
        default: break
        }
        setPanels()
    }

    /// Java `SectorRefactor.createNewSector()`.
    func createNewSector() {
        guard let pointA = pointA, let pointB = pointB else { return }
        var stream: NStream?
        var start = true
        var fromSector: PaintSector?
        if let pin = pointA.pin {
            fromSector = pin.sector
            if fromSector!.endCrosspoint == nil { return }
            if let pb = pointB.pin, pb.sector.sector.isConnectedOnFunction(fromSector!.sector) { return }
            stream = fromSector!.stream
        }
        if let pin = pointB.pin {
            fromSector = pin.sector
            if fromSector!.startCrosspoint == nil { return }
            if stream == nil {
                stream = fromSector!.stream
                start = false
            }
        }
        _ = start
        let s1 = createMiss(pointA)
        let s2 = createMiss(pointB)
        let s = nDataPlugin.createSector()
        s.setFunction(function)
        copyToSectorBorder(s.start, pointA)
        s.start.setCrosspointA(pointA.crosspoint)
        s.start.commit()
        copyToSectorBorder(s.end, pointB)
        s.end.setCrosspointA(pointB.crosspoint)
        s.end.commit()
        guard let a = pointA.point, let b = pointB.point else { return }
        let sector = PaintSector(sector: s, a: a, b: b, refactor: refactor)
        refactor.addSector(sector)
        sector.loadVisuals()
        let fresh = placeNewLabels()
        _ = fresh
        if let st = stream, let from = fromSector {
            s.setStream(SectorRefactor.cloneStream(st, nDataPlugin), type: .children)
            s.visualAttributes = from.sector.visualAttributes
        }
        if let from = fromSector {
            s1?.visualAttributes = from.sector.visualAttributes
            s2?.visualAttributes = from.sector.visualAttributes
        }
        if fromSector == nil && stream == nil && (pointA.sector != nil || pointB.sector != nil) {
            let ps = pointA.sector ?? pointB.sector!
            s1?.visualAttributes = ps.sector.visualAttributes
            s2?.visualAttributes = ps.sector.visualAttributes
            if let st = ps.stream { s.setStream(st, type: .children) }
        }
        tryRemovePin(sector)
        sector.savePointOrdinates(engine: engine)
        refactor.lightSaveToFunction()
        drawSector = sector
    }

    /// Java `createMiss(PerspectivePoint)`: prepares an arrow end: a stub on the child diagram of
    /// a box (returned), a branch/join on an existing arrow (splitting it), or a frame point.
    @discardableResult
    func createMiss(_ point: PerspectivePoint) -> NSector? {
        if point.functionType >= 0 {
            point.crosspoint = nDataPlugin.createCrosspoint()
            let inPos = (point.functionType == IDEF0Side.left || point.functionType == IDEF0Side.right)
                ? point.point!.y : point.point!.x
            return refactor.createPartIn(point.crosspoint, function: point.function!, borderType: point.functionType,
                                         inPos: inPos, start: point.type == SectorRefactor.typeEnd)
        } else if point.borderType == -1 {
            guard let pin = point.pin, let pointA = pointA, let pointB = pointB else { return nil }
            let x = point.x, y = point.y
            let start = point.type == SectorRefactor.typeStart
            let opX: Double, opY: Double
            if start {
                opX = pointB.px
                opY = pointB.py
            } else {
                opX = pointA.px
                opY = pointA.py
            }
            let p = Point()
            if pin.isNearStart(x, y) && pin.isFirst {
                if let c = pin.sector.startCrosspoint,
                   (c.isCanAddOut && point.type == SectorRefactor.typeStart) || (c.isCanAddIn && point.type == SectorRefactor.typeEnd) {
                    let type = pin.start.isCanConnected(opX, opY)
                    if type >= 0 {
                        p.storedType = type
                        p.setXOrdinate(pin.start.xOrdinate)
                        p.setYOrdinate(pin.start.yOrdinate)
                        point.crosspoint = c
                        point.point = p
                        return nil
                    }
                }
            } else if pin.isNearEnd(x, y) && pin.isEnd {
                if let c = pin.sector.endCrosspoint,
                   (c.isCanAddOut && point.type == SectorRefactor.typeStart) || (c.isCanAddIn && point.type == SectorRefactor.typeEnd) {
                    let type = pin.end.isCanConnected(opX, opY)
                    if type >= 0 {
                        p.storedType = type
                        p.setXOrdinate(pin.end.xOrdinate)
                        p.setYOrdinate(pin.end.yOrdinate)
                        point.crosspoint = c
                        point.point = p
                        return nil
                    }
                }
            }
            let sector = pin.sector
            let sst = sector.splitSector(pin: pin, point: FloatPoint(point.x, point.y), opX: opX, opY: opY, startPoint: start)
            let aSector = sst.paintSector
            point.crosspoint = sector.endCrosspoint
            let np = Point(xOrdinate: sector.endPoint.xOrdinate, yOrdinate: sector.endPoint.yOrdinate)
            np.storedType = sst.type
            point.point = np
            tryRemoveText(aSector)
            tryRemoveText(sector)
            refactor.addSector(aSector)
        } else {
            createBorderPoints(point)
        }
        return nil
    }

    /// Java `createBorderPoints(point, function)`.
    func createBorderPoints(_ point: PerspectivePoint) {
        let type = point.borderType
        let xO = Ordinate(type: Ordinate.typeX)
        let yO = Ordinate(type: Ordinate.typeY)
        let p = Point(xOrdinate: xO, yOrdinate: yO)
        let space = IDEF0Defaults.partSpace
        switch type {
        case IDEF0Side.right:
            xO.position = clientWidth - space
            yO.position = point.y
            p.storedType = Ordinate.typeX
        case IDEF0Side.left:
            xO.position = space
            yO.position = point.y
            p.storedType = Ordinate.typeX
        case IDEF0Side.top:
            xO.position = point.x
            yO.position = space
            p.storedType = Ordinate.typeY
        case IDEF0Side.bottom:
            xO.position = point.x
            yO.position = clientHeight - space
            p.storedType = Ordinate.typeY
        default: break
        }
        point.point = p
        if point.crosspoint == nil { point.crosspoint = nDataPlugin.createCrosspoint() }
    }

    private func isBorder(_ b: NSectorBorder) -> Bool { b.functionType >= 0 || b.borderType >= 0 }

    /// Java `tryRemoveText(PaintSector)`.
    func tryRemoveText(_ s: PaintSector) {
        guard let st = s.stream else { return }
        // Java: `getAlternativeText() != null` is always true for NSector ("" when unset).
        _ = st
        return
    }

    /// Java `copyToSectorBorder(NSectorBorder, PerspectivePoint)`.
    func copyToSectorBorder(_ border: NSectorBorder, _ point: PerspectivePoint) {
        border.setBorderTypeA(point.borderType)
        border.setFunctionA(point.function)
        border.setFunctionTypeA(point.functionType)
    }

    /// Java `SectorRefactor.changeSector()`: re-attaches the start or end of `drawSector`.
    @discardableResult
    func changeSector() -> Bool {
        guard let point = lastPoint(), var sector = drawSector else { return false }
        if point.functionType == -1 && point.borderType == -1 {
            guard let pin = point.pin else { return false }
            if pin.sector.startCrosspoint == nil || pin.sector.endCrosspoint == nil || pin.sector === sector { return false }
        }
        let inner = sector.sector!
        if let s = refactor.sectors.first(where: { $0.sector == inner }) {
            sector = s
            drawSector = s
        }
        let sb: NSectorBorder
        let crosspoint: NCrosspoint?
        if point.type == SectorRefactor.typeStart {
            sb = sector.sector.start
            crosspoint = sector.startCrosspoint
            let b = PerspectivePoint()
            b.x = sector.endPoint.x
            b.y = sector.endPoint.y
            pointB = b
        } else {
            sb = sector.sector.end
            crosspoint = sector.endCrosspoint
            let a = PerspectivePoint()
            a.x = sector.startPoint.x
            a.y = sector.startPoint.y
            pointA = a
        }
        var oldConnected: [NSector] = []
        if let c = crosspoint {
            for s in c.ins + c.outs where s != sector.sector { oldConnected.append(s) }
        }
        var s: NSector?
        var createMissFlag = true
        if let pf = point.function, let oldF = sb.function, oldF == pf {
            if function.decompositionType >= 0 || pf.type >= FunctionType.externalReference {
                createMissFlag = false
            } else {
                createMissFlag = point.functionType != sb.functionType
            }
        }
        if createMissFlag {
            s = createMiss(point)
        } else {
            point.crosspoint = sb.crosspoint
        }
        s?.visualAttributes = sector.sector.visualAttributes
        if drawType == SectorRefactor.typeStart {
            copyToSectorBorder(sb, pointA!)
            setStart(sector, point.crosspoint, point.point!, rem: createMissFlag)
            sector.sector.start.commit()
        } else {
            copyToSectorBorder(sector.sector.end, pointB!)
            setEnd(sector, point.crosspoint, point.point!, rem: createMissFlag)
            sector.sector.end.commit()
        }
        sector.setCorrectRows()
        sector.regeneratePoints()
        tryRemovePin(sector)
        for o in oldConnected where nDataPlugin.sectorHash[o.elementId] != nil {
            SectorRefactor.fixOwners(o, nDataPlugin)
        }
        refactor.saveToFunction()
        return true
    }

    /// Java `IDEF0Object.mouseClicked` / `DFDObject.mouseClicked` / `DFDSRole.mouseClicked` in an
    /// arrow state: an arrow end on a side of a box (point relative to the panel).
    func panelClickedForArrow(_ panel: DiagramPanel, _ point: FloatPoint) {
        guard let f = panel.function, isArrowChangingState else { return }
        let b = panel.bounds
        if panel.objectKind == .dfdsRole, let owner = f.owner as? NFunction, let op = self.panel(for: owner) {
            let x = Ordinate(type: Ordinate.typeX), y = Ordinate(type: Ordinate.typeY)
            let p = Point(xOrdinate: x, yOrdinate: y)
            let pp = PerspectivePoint()
            pp.point = p
            pp.setFunction(owner, IDEF0Side.bottom)
            x.position = op.bounds.x + point.x
            y.position = op.sideY(x.position, top: false, op.bounds)
            pp.type = pointChangingType
            setPoint(pp)
            doSector()
            return
        }
        let type = panel.triangle(point)
        let x = Ordinate(type: Ordinate.typeX), y = Ordinate(type: Ordinate.typeY)
        let p = Point(xOrdinate: x, yOrdinate: y)
        let pp = PerspectivePoint()
        pp.point = p
        if panel.objectKind == .box {
            if pointChangingType == SectorRefactor.typeStart {
                guard type == IDEF0Side.right else { return }
                x.position = b.right
                y.position = b.y + point.y
                pp.x = p.x
                pp.y = p.y
                pp.setFunction(f, IDEF0Side.right)
                pp.type = SectorRefactor.typeStart
            } else {
                switch type {
                case IDEF0Side.left:
                    pp.setFunction(f, IDEF0Side.left)
                    x.position = b.left
                    y.position = b.y + point.y
                case IDEF0Side.top:
                    pp.setFunction(f, IDEF0Side.top)
                    x.position = b.x + point.x
                    y.position = b.top
                case IDEF0Side.bottom:
                    pp.setFunction(f, IDEF0Side.bottom)
                    x.position = b.x + point.x
                    y.position = b.bottom
                default: return
                }
                pp.x = x.position
                pp.y = y.position
                pp.type = SectorRefactor.typeEnd
            }
        } else {
            switch type {
            case IDEF0Side.left:
                pp.setFunction(f, IDEF0Side.left)
                y.position = b.y + point.y
                x.position = panel.sideX(y.position, left: true, b)
            case IDEF0Side.top:
                pp.setFunction(f, IDEF0Side.top)
                x.position = b.x + point.x
                y.position = panel.sideY(x.position, top: true, b)
            case IDEF0Side.bottom:
                pp.setFunction(f, IDEF0Side.bottom)
                x.position = b.x + point.x
                y.position = panel.sideY(x.position, top: false, b)
            case IDEF0Side.right:
                pp.setFunction(f, IDEF0Side.right)
                y.position = b.y + point.y
                x.position = panel.sideX(y.position, left: false, b)
            default: return
            }
            pp.type = pointChangingType
        }
        setPoint(pp)
        doSector()
    }
}
