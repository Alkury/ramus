// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.visual.MovingArea — the
// CURRENT_MOVING_AREA framework slot (processKeyBinding, processMouse, doSector, isOkForCross,
// isParent, fillOtherMovingAreaIfNeen, fillMovingArea, IDEF0Object.mouseMoved's isOkForCross):
// an arrow started (or an arrow end picked up) on one open diagram and finished on another one.
//
// Java kept the tool state (STATE) and the editor holding the pending arrow (CURRENT_MOVING_AREA)
// in the framework, shared by every open MovingArea. Here each DiagramEditor has its own state;
// `ArrowHandoff` (one per engine + model) holds the editor with the pending arrow, and any other
// editor of the same model *follows* that editor's arrow state while the arrow is pending (so a
// click there is an arrow end, as with Java's global state), restoring its own state afterwards.

import Foundation
import RamusCore

/// What kind of arrow gesture is pending in the source editor.
public enum CrossDiagramArrowKind: Hashable {
    /// Arrow tool: the start point was clicked, the end is expected (Java END_POINT_ADDING).
    case newArrow
    /// The start of an existing arrow was picked up (Java START_POINT_CHANGING[_ADD]).
    case changeStart
    /// The end of an existing arrow was picked up (Java END_POINT_CHANGING[_ADD]).
    case changeEnd
}

/// Read-only description of an arrow pending in *another* editor (for UI hints).
public struct CrossDiagramArrowStart: Hashable {
    /// The diagram (function element id) the arrow was started on.
    public var sourceFunctionId: Int
    public var kind: CrossDiagramArrowKind
    /// The arrow whose end was picked up (`changeStart` / `changeEnd`).
    public var sectorId: Int?
    /// Java `isOkForCross()`: false when this editor shows the same diagram as the source or one
    /// of its ancestors / descendants — a click here is then ignored (as in Java).
    public var canFinishHere: Bool
}

/// The shared "current moving area" of one model (Java framework key CURRENT_MOVING_AREA).
public final class ArrowHandoff {
    private struct Key: Hashable {
        let engine: ObjectIdentifier
        let model: Int
    }

    nonisolated(unsafe) private static var registry: [Key: ArrowHandoff] = [:]

    /// The handoff of `model` in `engine` (created on demand).
    public static func shared(engine: Engine, modelId: Int) -> ArrowHandoff {
        let key = Key(engine: ObjectIdentifier(engine as AnyObject), model: modelId)
        if let h = registry[key] { return h }
        let h = ArrowHandoff()
        registry[key] = h
        return h
    }

    private weak var storedSource: DiagramEditor?

    /// The editor whose arrow is pending, if it still is (a tool switch, Escape, navigation or a
    /// completed arrow end the pending state).
    public var source: DiagramEditor? {
        guard let s = storedSource, s.isCrossDiagramPending else { return nil }
        return s
    }

    /// Java `framework.put(CURRENT_MOVING_AREA, this)`.
    func register(_ editor: DiagramEditor) {
        if let old = source, old !== editor { old.cancelPendingCrossDiagram() }
        storedSource = editor
        editor.crossDiagramSavedState = nil
    }

    /// Java `framework.remove(CURRENT_MOVING_AREA)` (only if `editor` is the registered one).
    func clear(_ editor: DiagramEditor) {
        if storedSource === editor || storedSource == nil { storedSource = nil }
    }

    /// Escape / tool change in a following editor: the source drops its pending arrow (Java's
    /// state was global, so it ended there too).
    func cancel() {
        let s = source
        storedSource = nil
        s?.cancelPendingCrossDiagram()
    }
}

extension DiagramEditor {
    var crossHandoff: ArrowHandoff {
        ArrowHandoff.shared(engine: engine, modelId: dataPlugin.baseFunctionQualifier?.id ?? 0)
    }

    /// Java `getCurrentMovingArea()` (nil for headless editors, Java `panel == null`).
    var currentMovingArea: DiagramEditor? { headless ? nil : crossHandoff.source }

    /// This editor holds an arrow gesture that another diagram may finish.
    var isCrossDiagramPending: Bool {
        if headless || crossDiagramSavedState != nil { return false }
        switch stateValue {
        case .endPointAdding: return true
        case .startPointChanging, .endPointChanging, .startPointChangingAdd, .endPointChangingAdd: return drawSector != nil
        default: return false
        }
    }

    /// An arrow started on another open diagram of this model that a click here would finish
    /// (nil if none). While it is set this editor is in that arrow's state (`editorState`).
    public var pendingCrossDiagramStart: CrossDiagramArrowStart? {
        guard !headless, let src = crossHandoff.source, src !== self else { return nil }
        let kind: CrossDiagramArrowKind
        switch src.state {
        case .endPointAdding: kind = .newArrow
        case .startPointChanging: kind = .changeStart
        default: kind = .changeEnd
        }
        return CrossDiagramArrowStart(sourceFunctionId: src.functionId, kind: kind,
                                      sectorId: kind == .newArrow ? nil : src.drawSector?.sector.elementId,
                                      canFinishHere: isOkForCross(with: src))
    }

    /// Java `isOkForCross()`.
    func isOkForCross() -> Bool {
        guard let ma = currentMovingArea, ma !== self else { return true }
        return isOkForCross(with: ma)
    }

    func isOkForCross(with ma: DiagramEditor) -> Bool {
        let a = function, b = ma.function
        if a == b { return false }
        if Self.isParent(a, b) || Self.isParent(b, a) { return false }
        return true
    }

    /// Java `isParent(Function child, Function par)` (inclusive ancestor walk).
    static func isParent(_ child: NFunction, _ par: NFunction) -> Bool {
        var c: NFunction? = child
        while let x = c {
            if x == par { return true }
            c = x.parentRow as? NFunction
        }
        return false
    }

    /// Follows (or stops following) the arrow state of another editor's pending arrow; called at
    /// the start of every input event (Java's state was shared by all editors).
    func syncCrossDiagramState() {
        if headless { return }
        if let src = crossHandoff.source, src !== self {
            if crossDiagramSavedState == nil {
                crossDiagramSavedState = stateValue
                pointA = nil
                pointB = nil
                drawSector = nil
            }
            stateValue = src.stateValue
            formatPainter = nil
        } else if let saved = crossDiagramSavedState {
            crossDiagramSavedState = nil
            stateValue = saved
            pointA = nil
            pointB = nil
            drawSector = nil
        }
    }

    /// Stops following another editor's arrow (tool switch / Escape here).
    func leaveCrossDiagramFollowing(cancelSource: Bool) {
        guard let saved = crossDiagramSavedState else { return }
        crossDiagramSavedState = nil
        stateValue = saved
        pointA = nil
        pointB = nil
        drawSector = nil
        if cancelSource { crossHandoff.cancel() }
    }

    /// The pending arrow of this (source) editor is abandoned from another editor.
    func cancelPendingCrossDiagram() {
        switch stateValue {
        case .endPointAdding:
            state = .startPointAdding
        case .startPointChangingAdd, .endPointChangingAdd:
            state = .startPointAdding
            drawSector = nil
        case .startPointChanging, .endPointChanging:
            cancelAdding()
        default:
            return
        }
        changedNotify()
    }

    /// Java `fillMovingArea()` (in the source editor): the pending end goes to the frame — the
    /// right side for an arrow end, the left side for an arrow start — at the other end's y.
    func fillForCrossDiagram() {
        let pp = PerspectivePoint()
        pp.x = mousePoint?.x ?? 0
        pp.y = mousePoint?.y ?? 0
        let changing = state != .endPointAdding
        if pointChangingType == SectorRefactor.typeEnd {
            pp.borderType = IDEF0Side.right
            // Java read refactor.getPoint(TYPE_START), stale while an existing end is changed;
            // the arrow's own start is used then.
            if changing, let s = drawSector { pp.y = s.startPoint.y } else if let a = pointA { pp.y = a.py }
        } else {
            pp.borderType = IDEF0Side.left
            if changing, let s = drawSector { pp.y = s.endPoint.y } else if let b = pointB { pp.y = b.py }
        }
        pp.type = pointChangingType
        setPoint(pp)
    }

    /// Java `fillOtherMovingAreaIfNeen()` (in the editor where the arrow is finished): completes
    /// the source arrow at its frame, then makes this editor's other end a frame point sharing
    /// the source arrow's frame crosspoint. Returns false if the source arrow could not be made.
    func fillOtherEditorIfNeeded() -> Bool {
        guard let ma = currentMovingArea, ma !== self else { return true }
        let st = stateValue
        let adding = ma.stateValue == .endPointAdding
        let before = ma.drawSector
        ma.fillForCrossDiagram()
        ma.doSector()
        stateValue = st
        let maSector: PaintSector?
        if adding {
            maSector = ma.drawSector !== before ? ma.drawSector : nil
        } else {
            maSector = before
        }
        guard let s = maSector else { return false }
        let pct = pointChangingType
        let po = pct == SectorRefactor.typeEnd ? pointB : pointA
        let pp = PerspectivePoint()
        pp.x = po?.px ?? 0
        pp.y = po?.py ?? 0
        if crossPanelSide >= 0 {
            pp.borderType = crossPanelSide
        } else {
            pp.borderType = pct == SectorRefactor.typeEnd ? IDEF0Side.left : IDEF0Side.right
        }
        if pct == SectorRefactor.typeEnd {
            pp.type = SectorRefactor.typeStart
            pp.crosspoint = s.endCrosspoint
        } else {
            pp.type = SectorRefactor.typeEnd
            pp.crosspoint = s.startCrosspoint
        }
        pp.sector = s
        if let po = po {
            if pp.borderType == IDEF0Side.left || pp.borderType == IDEF0Side.right { pp.y = po.py } else { pp.x = po.px }
        }
        setPoint(pp)
        return true
    }

    /// After an arrow made across diagrams (Java removed CURRENT_MOVING_AREA after the commit).
    func finishCrossDiagram(source ma: DiagramEditor?) {
        crossDiagramSavedState = nil
        guard let ma = ma else { return }
        crossHandoff.clear(ma)
        if ma !== self { ma.changedNotify() }
    }

    /// Java `pressPanelMoveType` for a click at `p`: the side of the box under it (-1 if none or
    /// on an arrow).
    func crossSideAt(_ p: FloatPoint) -> Int {
        guard currentMovingArea.map({ $0 !== self }) ?? false else { return -1 }
        if hitPin(p) != nil { return -1 }
        guard let panel = panelAt(p), panel.isIDEF0Object, isOkForCross() else { return -1 }
        return panel.triangle(panel.convert(p))
    }
}
