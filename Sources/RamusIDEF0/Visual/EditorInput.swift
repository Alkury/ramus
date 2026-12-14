// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: MovingArea's MouseListener (mousePressed/pressNew,
// selectionPressed, mouseReleased, mouseClicked/clickNew), MouseMotionListener (mouseMoved,
// syncMouseDragged), processMouse, processKeyBinding, addToSelection.
//
// All coordinates are diagram units (screen pixels / zoom). The canvas calls
// `pointerDown` → `pointerDragged`* → `pointerUp` (with the click count) and `pointerMoved`.

import Foundation

extension DiagramEditor {
    // MARK: hit testing

    /// What is under `p` (arrows first, then DFDS roles, then other panels top-most first, then the
    /// frame strip for the arrow tool). Does not change the selection.
    public func hitTest(_ p: FloatPoint) -> HitTarget {
        ensureFresh()
        syncCrossDiagramState()
        let saved = refactor.sectors.map { ($0.selStart, $0.selEnd) }
        defer { for (i, s) in refactor.sectors.enumerated() where i < saved.count { (s.selStart, s.selEnd) = saved[i] } }
        if let pin = hitPin(p) {
            return .arrow(sectorId: pin.sector.sector.elementId, pin: pin.startPoint,
                          nearStart: pin.sector.selStart, nearEnd: pin.sector.selEnd)
        }
        if let panel = panelAt(p) {
            let zone = panel.isIDEF0Object && isArrowChangingState ? .stop : panel.pressTypeNoSide(panel.convert(p))
            switch panel.kind {
            case .function(let f): return .box(functionId: f.elementId, zone: zone)
            case .text(let i): return .text(index: i, zone: zone)
            case .label(let s): return .arrowLabel(sectorId: s.sector.elementId, zone: zone)
            }
        }
        if isArrowChangingState {
            let saveMp = mousePin
            mousePin = nil
            let b = borderTypeAt(p)
            mousePin = saveMp
            if b >= 0 { return .frameBorder(side: b) }
        }
        return .none
    }

    /// Java's two loops: DFDS roles first, then the others, top-most (last) first.
    func panelAt(_ p: FloatPoint) -> DiagramPanel? {
        for panel in panels.reversed() where panel.objectKind == .dfdsRole && panel.contains(p) { return panel }
        for panel in panels.reversed() where panel.objectKind != .dfdsRole && panel.contains(p) { return panel }
        return nil
    }

    // MARK: pointer events

    /// Java `mousePressed`. Returns the requests raised (context menu, ...).
    @discardableResult
    public func pointerDown(_ p: FloatPoint, modifiers: PointerModifiers = [], button: PointerButton = .primary) -> [EditorRequest] {
        ensureFresh()
        syncCrossDiagramState()
        mousePressed = true
        pressPoint = p
        draggedSincePress = false
        let old = pressedPanel
        pressNew(p, modifiers, button)
        if modifiers.contains(.shift), let pp = pressedPanel, pp.objectKind != .text {
            if mouseSelection == nil || !mouseSelection!.contains(pp) {
                if let o = old { addPressed(o) }
                addPressed(pp)
            } else {
                mouseSelection?.remove(pp)
            }
        }
        changedNotify()
        return takeRequests()
    }

    private func addPressed(_ p: DiagramPanel) {
        if mouseSelection == nil {
            let m = MouseSelection(x: -1, y: -1)
            m.dr = false
            mouseSelection = m
        }
        if !mouseSelection!.contains(p) { mouseSelection!.add(p) }
    }

    private func pressNew(_ p: FloatPoint, _ modifiers: PointerModifiers, _ button: PointerButton) {
        let cObject = activeObject
        activeObject = nil
        defer {
            if activeObject == nil {
                activeObject = cObject
                setActiveObject(nil)
            }
        }
        drawPin = hitPin(p)
        if let dp = drawPin {
            setActiveObject(.pin(dp))
            drawPinPosition = dp.ordinate.position
        }
        if button == .secondary { showPopup(p) }
        if isReadOnly { drawPin = nil }
        if drawPin != nil {
            mousePinWithCtrl = modifiers.contains(.control)
            return
        }
        for pass in 0..<2 {
            for panel in panels.reversed() {
                let isRole = panel.objectKind == .dfdsRole
                guard (pass == 0) == isRole, panel.contains(p) else { continue }
                panel.mousePressed(panel.convert(p))
                if let pp = pressedPanel { pp.isFocused = false }
                pressedPanel = panel
                focusGained(panel)
                if button == .secondary {
                    showPopup(p)
                } else if panel.objectKind == .box || panel.objectKind == .dfdFunction || panel.objectKind == .dfdsFunction {
                    if modifiers.contains(.control) { down() }
                }
                if isReadOnly { pressedPanel = nil } else { selectionPressed(p) }
                return
            }
        }
        if let pp = pressedPanel {
            focusLost(pp)
            pressedPanel = nil
        }
        if modifiers.contains(.control) {
            up()
            return
        }
        if pressedPanel == nil && drawPin == nil {
            mouseSelection = MouseSelection(x: p.x, y: p.y)
        }
    }

    /// Java `focusGained` overrides of the panels created by `addIDEF0Object` / labels / texts.
    func focusGained(_ panel: DiagramPanel) {
        panel.isFocused = true
        switch panel.kind {
        case .label(let s): setActiveObject(.pin(s.pin(0)))
        default: setActiveObject(.panel(panel))
        }
        if let look = formatPainter { applyCopiedLook(look, to: panel) }
    }

    func focusLost(_ panel: DiagramPanel) {
        panel.isFocused = false
        switch panel.kind {
        case .label: setActiveObject(nil)
        default: if case .panel(let p)? = activeObject, p === panel { setActiveObject(nil) }
        }
    }

    private func selectionPressed(_ p: FloatPoint) {
        guard let m = mouseSelection, let pressed = pressedPanel, pressed.objectKind != .text, m.contains(pressed) else { return }
        let n = VisualConstants.netLength
        selectionPressedPosition = FloatPoint(FRectangle.transform(p.x, n), FRectangle.transform(p.y, n))
        pressed.mousePressed(pressed.convert(p))
        let st = pressed.state
        for t in panels where t !== pressed {
            t.mousePressed(t.convert(p))
            t.state = st
        }
    }

    private func showPopup(_ p: FloatPoint) {
        switch activeObject {
        case .pin(let pin)?: request(.contextMenu(.arrow(sectorId: pin.sector.sector.elementId), at: p))
        case .panel(let panel)?:
            switch panel.kind {
            case .function(let f):
                switch panel.objectKind {
                case .dfdsRole: request(.contextMenu(.dfdsRole(functionId: f.elementId), at: p))
                case .externalReference, .dataStore: request(.contextMenu(.dfdObject(functionId: f.elementId), at: p))
                default: request(.contextMenu(.box(functionId: f.elementId), at: p))
                }
            case .text(let i): request(.contextMenu(.text(index: i), at: p))
            case .label(let s): request(.contextMenu(.arrow(sectorId: s.sector.elementId), at: p))
            }
        case nil: break
        }
    }

    /// Java `syncMouseDragged`.
    public func pointerDragged(_ pIn: FloatPoint) {
        guard mousePressed else { return }
        if let pp = pressPoint, pp != pIn { draggedSincePress = true }
        var p = pIn
        mousePoint = p
        if let pin = drawPin {
            p.x = min(max(p.x, 0), clientWidth)
            p.y = min(max(p.y, 0), clientHeight)
            movePin(pin, p.x, p.y)
        } else if let pressed = pressedPanel {
            if mouseSelection == nil || !mouseSelection!.contains(pressed) {
                pressed.mouseDragged(pressed.convert(p))
            } else {
                let tp = p.transform(VisualConstants.netLength)
                for t in panels where mouseSelection!.contains(t) {
                    t.xt = pressed.xt
                    t.yt = pressed.yt
                    t.mouseDragged(t.convert(tp))
                }
            }
        } else if let m = mouseSelection {
            m.rect.width = p.x - m.rect.x
            m.rect.height = p.y - m.rect.y
            addToSelection(m)
        }
        changedNotify()
    }

    /// Java `addToSelection(MouseSelection)`: panels fully inside the rectangle.
    func addToSelection(_ m: MouseSelection) {
        m.clear()
        let r = m.normalized
        for t in panels where r.contains(t.bounds) { m.add(t) }
    }

    /// Java `mouseReleased` + `mouseClicked` (when the pointer did not move, Swing's click).
    @discardableResult
    public func pointerUp(_ p: FloatPoint, modifiers: PointerModifiers = [], button: PointerButton = .primary,
                          clickCount: Int = 1) -> [EditorRequest] {
        guard mousePressed else { return [] }
        mousePressed = false
        if let m = mouseSelection, m.dr {
            m.dr = false
            m.sectors = refactor.sectors
            UserTemplateData.clearSectors(&m.sectors, functions: m.functions)
        }
        if let pin = drawPin {
            if tryRemovePin(pin.sector) { mousePin = nil }
            let position = pin.ordinate.position
            if position != drawPinPosition {
                var srs: [PaintSector] = []
                for point in pin.ordinate.points { if let s = point.sector, !srs.contains(where: { $0 === s }) { srs.append(s) } }
                if !srs.contains(where: { $0 === pin.sector }) { srs.append(pin.sector) }
                startUserTransaction()
                applying += 1
                onEndMove(pin)
                for ps in srs { PaintSector.save(ps, engine: engine) }
                applying -= 1
                setUndoPoint()
            }
        }
        drawPin = nil
        if let pressed = pressedPanel, button != .secondary {
            if let m = mouseSelection, m.contains(pressed) {
                startUserTransaction()
                applying += 1
                let n = VisualConstants.netLength
                var fp = FloatPoint(0, 0)
                if let sp = selectionPressedPosition {
                    fp = FloatPoint(FRectangle.transform(p.x, n), FRectangle.transform(p.y, n)).minus(sp)
                }
                groupEndBoundsChange(m, fp)
                applying -= 1
                setUndoPoint()
            } else {
                pressed.mouseReleased()
            }
            setPanels()
        }
        if !draggedSincePress { clicked(p, modifiers: modifiers, button: button, clickCount: clickCount) }
        changedNotify()
        return takeRequests()
    }

    /// Java `mouseClicked` → `clickNew`.
    private func clicked(_ p: FloatPoint, modifiers: PointerModifiers, button: PointerButton, clickCount: Int) {
        clickNew(p, button: button, clickCount: clickCount)
        if !modifiers.contains(.shift) { mouseSelection = nil }
    }

    private func clickNew(_ p: FloatPoint, button: PointerButton, clickCount: Int) {
        if isReadOnly { return }
        if clickCount > 1 {
            if case .panel(let panel)? = activeObject, panel.labelSector == nil {
                if doubleClickRenames { renameActive() } else { editActive() }
            } else {
                if case .pin? = activeObject, let fix = hitPin(p) { activeObject = .pin(fix) }
                editActive()
            }
            return
        }
        let oldL = panels.count
        crossPanelSide = crossSideAt(p)
        processMouse(p, button: button)
        if hitPin(p) != nil { return }
        if oldL != panels.count { return }
        for pass in 0..<2 {
            for panel in panels.reversed() {
                let isRole = panel.objectKind == .dfdsRole
                guard (pass == 0) == isRole, panel.contains(p) else { continue }
                panelClickedForArrow(panel, panel.convert(p))
                return
            }
        }
        if button == .secondary { cancelAdding() }
    }

    private func isOut(_ pos: Double, _ startW: Double, _ bW: Double) -> Bool { !(pos > startW && bW > pos - startW) }

    /// Java `processMouse(MouseEvent)`.
    private func processMouse(_ p: FloatPoint, button: PointerButton) {
        if button == .secondary { return }
        let dX = p.x, dY = p.y
        let addingStates: [EditorState: Int] = [.functionAdding: FunctionType.operation,
                                                 .externalReferenceAdding: FunctionType.externalReference,
                                                 .dataStoreAdding: FunctionType.dataStore,
                                                 .dfdsRoleAdding: FunctionType.dfdsRole]
        if let type = addingStates[state], activeObject == nil {
            if isOut(dX, 0, clientWidth) || isOut(dY, 0, clientHeight) { return }
            if state == .functionAdding && !canAddOnContext() {
                request(.message("you_can_not_add_more_then_one_f"))
                return
            }
            edit { _ = createFunctionalObject(dX, dY, type: type, parent: function) }
            setPanels()
        } else if isArrowChangingState {
            let activePin = hitPin(p)
            guard let ap = activePin else {
                addArrowToArea(dX, dY)
                return
            }
            let sector = ap.sector
            if sector.isPart && (sector.selEnd || sector.selStart) {
                if case .pin(let pin)? = activeObject, pin.sector.selEnd || pin.sector.selStart {
                    setActiveObject(nil)
                    drawSector = pin.sector
                    stateValue = pin.sector.selEnd ? .endPointChangingAdd : .startPointChangingAdd
                    if !headless { crossHandoff.register(self) }
                }
            } else {
                if pointChangingType == SectorRefactor.typeStart {
                    if sector.isPart && ap.sector.startCrosspoint == nil { return }
                } else {
                    if ap.sector.isPart && ap.sector.endCrosspoint == nil { return }
                }
                let pp = PerspectivePoint()
                pp.type = pointChangingType
                pp.pin = ap
                pp.x = dX
                pp.y = dY
                setPoint(pp)
                doSector()
            }
        } else if state == .tildaAdding {
            if let ap = hitPin(p) {
                edit {
                    let ps = ap.sector.setTildaPos(onPin: ap, x: dX, y: dY, connected: true)
                    for s in ps { PaintSector.save(s, engine: engine) }
                    refactor.lightSaveToFunction()
                }
                setPanels()
            }
        } else if state == .textAdding {
            cancelAdding()
            edit {
                var t = DiagramText(text: "", bounds: FRectangle(dX, dY, VisualConstants.defaultPanelWidth,
                                                                   VisualConstants.defaultPanelHeight),
                                    font: VisualConstants.defaultTextFont, color: VisualConstants.defaultTextColor)
                t.bounds = clampedTextBounds(t.bounds)
                refactor.texts.append(t)
                refactor.lightSaveToFunction()
            }
            setPanels()
        } else {
            if case .pin(let pin)? = activeObject, pin.sector.selEnd || pin.sector.selStart {
                setActiveObject(nil)
                drawSector = pin.sector
                state = pin.sector.selEnd ? .endPointChanging : .startPointChanging
                if !headless { crossHandoff.register(self) }
            }
        }
    }

    func clampedTextBounds(_ r: FRectangle) -> FRectangle {
        var b = r
        if b.x < 0 { b.x = 0 }
        if b.y < 0 { b.y = 0 }
        if b.right > clientWidth { b.x = clientWidth - b.width }
        if b.bottom > clientHeight { b.y = clientHeight - b.height }
        return b
    }

    /// Java `canAddOnContext()`: the context (A-0) diagram of an IDEF0 model holds one box.
    func canAddOnContext() -> Bool {
        let t = function.decompositionType
        if t == DiagramType.dfd || t == DiagramType.dfds { return true }
        if function == dataPlugin.baseFunction {
            for c in function.childFunctions where c.type < FunctionType.externalReference { return false }
        }
        return true
    }

    /// Java `mouseMoved`: hover state (cursor, highlighted segment, frame strip, side triangles).
    public func pointerMoved(_ p: FloatPoint) {
        ensureFresh()
        syncCrossDiagramState()
        mousePoint = p
        let pin = hitPin(p)
        var rep = isArrowChangingState
        if pin != mousePin {
            mousePin = pin
            if let pin = pin {
                if state == .arrow || state == .functionAdding || state == .textAdding {
                    cursorValue = pin.type == PaintSector.pinTypeX ? .resizeN : .resizeW
                }
            } else {
                cursorValue = .default
            }
            rep = true
        }
        let tmp = borderTypeAt(p)
        if tmp != borderType {
            borderType = tmp
            rep = true
        }
        if mousePin == nil {
            var entered: DiagramPanel?
            for pass in 0..<2 where entered == nil {
                for panel in panels.reversed() {
                    let isRole = panel.objectKind == .dfdsRole
                    guard (pass == 0) == !isRole, panel.contains(p) else { continue }
                    entered = panel
                    break
                }
            }
            if let e = entered {
                if enteredPanel !== e {
                    enteredPanel?.paintTriangle = -1
                    enteredPanel?.mouseType = .stop
                    enteredPanel = e
                }
                let local = e.convert(p)
                let type = e.pressTypeNoSide(local)
                e.mouseType = type
                cursorValue = DiagramPanel.cursor(for: type)
                e.paintTriangle = (isArrowChangingState && e.isIDEF0Object && isOkForCross()) ? e.triangle(local) : -1
                rep = true
            } else if let e = enteredPanel {
                e.paintTriangle = -1
                e.mouseType = .stop
                enteredPanel = nil
                cursorValue = .default
                rep = true
            }
        }
        if rep { changedNotify() }
    }

    /// Pointer left the canvas (Java `mouseExited`).
    public func pointerExited() {
        enteredPanel?.paintTriangle = -1
        enteredPanel = nil
        borderType = -1
        mousePoint = nil
        mousePin = nil
        cursorValue = .default
        changedNotify()
    }

    /// Java `processKeyBinding` + Delete / F2 accelerators.
    @discardableResult
    public func keyCommand(_ k: KeyCommand) -> [EditorRequest] {
        ensureFresh()
        syncCrossDiagramState()
        switch k {
        case .rename:
            renameActive()
        case .escape:
            if crossDiagramSavedState != nil {
                // Following another diagram's pending arrow: drop it there, keep this tool.
                leaveCrossDiagramFollowing(cancelSource: true)
            } else if state == .endPointAdding {
                state = .startPointAdding
                crossHandoff.clear(self)
            } else if isArrowChangingState {
                crossHandoff.clear(self)
                cancelAdding()
            }
        case .delete:
            _ = deleteSelection()
        }
        changedNotify()
        return takeRequests()
    }
}

extension DiagramPanel {
    /// `getPressType` without the IDEF0Object triangle short-cut (hover cursors).
    func pressTypeNoSide(_ p: FloatPoint) -> PanelZone {
        let t = paintTriangle
        paintTriangle = -1
        defer { paintTriangle = t }
        return pressType(p)
    }
}
