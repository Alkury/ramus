// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.visual.MovingArea (the diagram editor
// component: state machine, active object, panels, transactions, mouse dispatch), IDEFPanel's
// tool actions. The Swing component is replaced by a toolkit-neutral class: the canvas feeds
// pointer/key events in diagram coordinates and draws `renderModel`.

import Foundation
import RamusCore

/// Toolbar tools (Java `MainFrame` idef0StateToolBar / `MovingArea.*_STATE`).
public enum DiagramEditorTool: String, CaseIterable {
    /// `cursor_tool` (Z).
    case cursor
    /// `function_block_tool` (X): activity box.
    case function
    /// `arrow_tool` (C).
    case arrow
    /// `squiggle_tool` (V): tilde.
    case tilde
    /// `text_tool` (B).
    case text
    /// `external_reference_tool` (DFD only).
    case externalReference
    /// `data_store_tool` (DFD only).
    case dataStore
    /// `dfds_role_tool` (DFDS only).
    case dfdsRole
}

/// Java `MovingArea` state constants.
public enum EditorState: Int {
    case arrow = 0
    case functionAdding = 2
    case tildaAdding = 3
    case textAdding = 4
    case startPointAdding = 5
    case endPointAdding = 6
    case startPointChanging = 7
    case endPointChanging = 8
    case externalReferenceAdding = 9
    case dataStoreAdding = 10
    case startPointChangingAdd = 11
    case endPointChangingAdd = 12
    case dfdsRoleAdding = 13
}

/// Keyboard modifiers of a pointer event.
public struct PointerModifiers: OptionSet, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let shift = PointerModifiers(rawValue: 1)
    /// Java `isControlDown()` (map ⌘ or ⌃ in the canvas, Java used Ctrl).
    public static let control = PointerModifiers(rawValue: 2)
    public static let option = PointerModifiers(rawValue: 4)
}

/// Mouse button.
public enum PointerButton: Hashable {
    case primary
    /// Java BUTTON3 (context menu).
    case secondary
}

/// Cursor shape hints (Java `java.awt.Cursor` constants used by MovingArea / MovingPanel).
public enum CursorShape: Hashable {
    case `default`
    case move
    case resizeN, resizeS, resizeE, resizeW, resizeNE, resizeNW, resizeSE, resizeSW
    /// The format painter (dropper) cursor `/images/pen-cursor.png`, hotspot (0, 15).
    case formatPainter
}

/// Key commands the canvas forwards (Java `processKeyBinding` and accelerators).
public enum KeyCommand: Hashable {
    case escape
    case delete
    /// F2.
    case rename
}

/// What the editor asks the UI to do (Java opened dialogs / popups itself).
public enum EditorRequest: Hashable {
    /// Right click: show the popup of `target` at `point` (Java `showPopupMenu`).
    case contextMenu(ContextMenuTarget, at: FloatPoint)
    /// Double click / "Edit active item": open the options dialog of the target.
    case editDialog(EditTarget)
    /// In-place rename (F2, or double click with preference ON_DOUBLE_CLICK = RENAME).
    case rename(EditTarget)
    /// Go to child on a box without a diagram: ask for a template + diagram type
    /// (Java ContextMasterDialog), then call `decompose(_:template:diagramType:)`.
    case chooseDecompositionTemplate(functionId: Int)
    /// A message box (resource key of Java's JOptionPane text).
    case message(String)
    /// The active diagram changed (go to parent/child).
    case activeDiagramChanged(functionId: Int)
}

/// Popup menu kinds (see the UI description in Docs).
public enum ContextMenuTarget: Hashable {
    case box(functionId: Int)
    case arrow(sectorId: Int)
    case dfdsRole(functionId: Int)
    /// Free text or DFD external reference / data store.
    case text(index: Int)
    case dfdObject(functionId: Int)
}

/// Targets of edit dialogs.
public enum EditTarget: Hashable {
    /// Activity box options (FunctionOptionsDialog).
    case box(functionId: Int)
    /// DFD external reference / data store (DFDObjectDialog).
    case dfdObject(functionId: Int)
    /// DFDS role (DFDSRoleOptionsDialog).
    case dfdsRole(functionId: Int)
    /// Arrow options (ArrowOptionstDialog).
    case arrow(sectorId: Int)
    /// Free text (TextOptionsDialog).
    case text(index: Int)
}

/// Result of `hitTest`.
public enum HitTarget: Hashable {
    case none
    /// An arrow segment; `nearStart/nearEnd` = within the end grab zone of the arrow (Java
    /// `isSelStart/isSelEnd`).
    case arrow(sectorId: Int, pin: Int, nearStart: Bool, nearEnd: Bool)
    /// A box (or DFD object / role) with the resize/move zone under the point.
    case box(functionId: Int, zone: PanelZone)
    case arrowLabel(sectorId: Int, zone: PanelZone)
    case text(index: Int, zone: PanelZone)
    /// The frame strip (`IDEF0Side`) eligible for an arrow end with the current tool state.
    case frameBorder(side: Int)
}

/// Java `MovingPanel.STATE_*` press zones.
public enum PanelZone: Int, Hashable {
    case stop = 0, move = 1, resizeRight = 2, resizeLeft = 3, resizeTop = 4, resizeBottom = 5
    case resizeRightBottom = 6, resizeLeftTop = 7, resizeTopRight = 8, resizeBottomLeft = 9
}

/// Java `SectorRefactor.PerspectivePoint`: one end of an arrow being drawn.
public final class PerspectivePoint {
    public var pin: PaintSector.Pin?
    public var x = 0.0
    public var y = 0.0
    public var point: Point?
    public var crosspoint: NCrosspoint?
    public var functionType = -1
    public var borderType = -1
    public var function: NFunction?
    /// `SectorRefactor.typeStart/typeEnd`.
    public var type = 0
    public var sector: PaintSector?

    public init() {}

    public func setFunction(_ function: NFunction, _ functionType: Int) {
        self.function = function
        self.functionType = functionType
    }

    public var px: Double { functionType >= 0 ? point!.x : x }
    public var py: Double { functionType >= 0 ? point!.y : y }
}

/// The interactive editor of one diagram (Java `MovingArea` + the editing halves of
/// `SectorRefactor`/`PaintSector`). Not thread-safe; use it on the engine's thread.
public final class DiagramEditor {
    public let engine: Engine
    public let dataPlugin: ModelDataPlugin
    public var nDataPlugin: NDataPlugin { dataPlugin.nDataPlugin }
    /// Text metrics used for label/box text layout (inject the canvas measurer).
    public var measurer: TextMeasurer
    /// Java `zoom` (affects `isSame` and hit tolerances expressed in screen pixels).
    public var zoom: Double = 1
    /// Java `panel == null` (template / headless use): no undo points, no requests.
    public let headless: Bool
    /// Read-only model (`IDEFPanel.isReadOnly`).
    public var isReadOnly: Bool { dataPlugin.isReadOnly }
    /// Preference ON_DOUBLE_CLICK ("EDIT" or "RENAME").
    public var doubleClickRenames = false
    /// Show the grid (Java `netAction`).
    public var showNet = false

    public private(set) var functionId: Int
    public private(set) var refactor: SectorRefactor
    public internal(set) var panels: [DiagramPanel] = []
    /// Called after every change of the render model (edits, undo/redo, external changes).
    public var onChange: ((DiagramEditor) -> Void)?
    /// Requests for the UI (also returned by the input calls).
    public var onRequest: ((EditorRequest) -> Void)?
    /// Increases on every change.
    public private(set) var revision = 0

    // MARK: Java MovingArea state
    var stateValue: EditorState = .arrow
    var activeObject: ActiveObject?
    var prevActiveObject: ActiveObject?
    var drawPin: PaintSector.Pin?
    var drawPinPosition = 0.0
    var mousePin: PaintSector.Pin?
    var pressedPanel: DiagramPanel?
    var enteredPanel: DiagramPanel?
    var borderType = -1
    var mousePoint: FloatPoint?
    var mouseSelection: MouseSelection?
    var selectionPressedPosition: FloatPoint?
    var mousePinWithCtrl = false
    var mousePressed = false
    var pressPoint: FloatPoint?
    var draggedSincePress = false
    var pendingRequests: [EditorRequest] = []
    var cursorValue: CursorShape = .default
    /// Format painter (Java IDEF0TabView "HandCopy"): copied look or nil.
    public internal(set) var formatPainter: CopiedLook?

    // Arrow drawing (Java SectorRefactor.pointA/pointB/sector/type).
    var pointA: PerspectivePoint?
    var pointB: PerspectivePoint?
    var drawSector: PaintSector?
    var drawType = -1
    // Cross-diagram arrows (Java CURRENT_MOVING_AREA; see CrossDiagramArrows.swift).
    /// This editor's own state while it follows another editor's pending arrow (nil = not following).
    var crossDiagramSavedState: EditorState?
    /// Java `pressPanelMoveType`: the box side under the last click (-1 = none).
    var crossPanelSide = -1

    // Engine observation
    var applying = 0
    var dirty = false
    private var observer: EditorObserver?
    var lastNDataPlugin: NDataPlugin?
    /// Journal commands were replayed by someone else; refresh before the next use.
    var journalPending = false

    /// Opens the diagram of `function` (the decomposition shown when the box is opened).
    public init(function: NFunction, measurer: TextMeasurer = DefaultTextMeasurer(), headless: Bool = false) {
        PointBuilder.install()
        engine = function.engine
        guard let model = function.engine.qualifier(withId: function.qualifierId) else {
            preconditionFailure("function without model qualifier")
        }
        dataPlugin = IDEF0Models.dataPlugin(model, engine: engine)
        self.measurer = measurer
        self.headless = headless
        functionId = function.elementId
        refactor = SectorRefactor(dataPlugin: dataPlugin.nDataPlugin)
        load()
        if !headless {
            let o = EditorObserver(self)
            observer = o
            engine.addElementAttributeListener(o, qualifier: nil)
            engine.addElementListener(o, qualifier: nil)
            (engine as? Journaled)?.addJournalListener(o)
        }
    }

    /// Opens the context (A-0) diagram of a model.
    public convenience init?(model: Qualifier, engine: Engine, measurer: TextMeasurer = DefaultTextMeasurer()) {
        guard let root = IDEF0Models.root(model, engine: engine) else { return nil }
        self.init(function: root, measurer: measurer)
    }

    deinit { close() }

    /// Stops observing the engine.
    public func close() {
        if !headless {
            crossHandoff.clear(self)
            crossDiagramSavedState = nil
        }
        if let o = observer {
            engine.removeElementAttributeListener(o, qualifier: nil)
            engine.removeElementListener(o, qualifier: nil)
            (engine as? Journaled)?.removeJournalListener(o)
            observer = nil
        }
    }

    // MARK: active diagram

    /// The function whose decomposition is shown (re-resolved after data plugin refreshes).
    public var function: NFunction {
        if let b = dataPlugin.baseFunction, b.elementId == functionId { return b }
        if let f = nDataPlugin.findRow(globalId: functionId) as? NFunction { return f }
        return dataPlugin.baseFunction!
    }

    /// `DiagramType` of the shown diagram (-1/0 IDEF0, 1 DFD, 2 DFDS).
    public var diagramType: Int { function.decompositionType }

    public var metrics: DiagramMetrics { refactor.metrics }
    /// Java `CLIENT_WIDTH` / `getDoubleWidth()`.
    public var clientWidth: Double { metrics.clientWidth }
    /// Java `CLIENT_HEIGHT` / `getDoubleHeight()`.
    public var clientHeight: Double { metrics.clientHeight }

    /// Java `setActiveFunction` / `reloadFunction`: (re)loads the arrows, texts and panels.
    func load() {
        lastNDataPlugin = nDataPlugin
        refactor = SectorRefactor(dataPlugin: nDataPlugin)
        refactor.loadFromFunction(function, save: false)
        let fresh = placeNewLabels()
        var processed: [PaintSector] = []
        for s in refactor.sectors { resetLabelsAfterCreateTexts(s, &processed, skipping: fresh) }
        mousePin = nil
        drawPin = nil
        pressedPanel = nil
        enteredPanel = nil
        setPanels()
        dirty = false
    }

    /// Java `setActiveFunction(Function)`.
    public func setActiveFunction(_ f: NFunction) {
        let changed = f.elementId != functionId
        functionId = f.elementId
        if state == .endPointAdding { state = .startPointAdding }
        if [.endPointChanging, .startPointChanging, .functionAdding, .textAdding].contains(state) { cancelAdding() }
        load()
        activeObject = nil
        mouseSelection = nil
        if changed { request(.activeDiagramChanged(functionId: functionId)) }
        changedNotify()
    }

    /// Re-reads the diagram from the model (Java `reloadFunction`).
    public func reload() {
        load()
        if let a = activeObject, !isStillValid(a) { activeObject = nil }
        changedNotify()
    }

    // MARK: transactions & notifications

    var journaled: Journaled? { engine as? Journaled }
    var isUserTransactionStarted: Bool { journaled?.isUserTransactionStarted() ?? false }

    /// Java `startUserTransaction()` (no-op if one is open).
    func startUserTransaction() {
        if let j = journaled, !j.isUserTransactionStarted() { j.startUserTransaction() }
    }

    func commitUserTransaction() { journaled?.commitUserTransaction() }

    /// Runs `body` as one user transaction (one undo step), unless one is already open.
    @discardableResult
    func edit<T>(_ body: () -> T) -> T {
        applying += 1
        let started = isUserTransactionStarted
        if !started { startUserTransaction() }
        let r = body()
        if !started && isUserTransactionStarted { commitUserTransaction() }
        applying -= 1
        return r
    }

    /// Java `SectorRefactor.setUndoPoint()`: saves the diagram and commits the open transaction.
    func setUndoPoint() {
        if headless { return }
        applying += 1
        if isUserTransactionStarted {
            refactor.lightSaveToFunction()
            commitUserTransaction()
        } else {
            startUserTransaction()
            refactor.saveToFunction()
            commitUserTransaction()
        }
        applying -= 1
    }

    /// Java `setUndoPointSaveAll()`.
    func setUndoPointSaveAll() {
        if headless { return }
        applying += 1
        if isUserTransactionStarted {
            refactor.saveToFunction()
            commitUserTransaction()
        } else {
            startUserTransaction()
            refactor.saveToFunction()
            commitUserTransaction()
        }
        applying -= 1
    }

    func changedNotify() {
        revision += 1
        onChange?(self)
    }

    func request(_ r: EditorRequest) {
        if headless { return }
        pendingRequests.append(r)
        onRequest?(r)
    }

    func takeRequests() -> [EditorRequest] {
        let r = pendingRequests
        pendingRequests = []
        return r
    }

    /// Undo of the engine journal (one user transaction) + full refresh of the data plugin.
    public func undo() {
        guard let j = journaled, j.canUndo() else { return }
        applying += 1
        j.undoUserTransaction()
        applying -= 1
        refreshAfterJournal()
    }

    public func redo() {
        guard let j = journaled, j.canRedo() else { return }
        applying += 1
        j.redoUserTransaction()
        applying -= 1
        refreshAfterJournal()
    }

    public var canUndo: Bool { journaled?.canUndo() ?? false }
    public var canRedo: Bool { journaled?.canRedo() ?? false }

    /// Java `NDataPluginFactory.fullRefrash` + `silentRefresh`.
    func refreshAfterJournal() {
        journalPending = false
        if NDataPluginFactory.existingDataPlugin(engine) === lastNDataPlugin {
            NDataPluginFactory.fullRefresh(engine)
        }
        if findFunction(functionId) == nil, let b = dataPlugin.baseFunction { functionId = b.elementId }
        state = state == .endPointAdding ? .startPointAdding : state
        activeObject = nil
        mouseSelection = nil
        load()
        changedNotify()
    }

    func externalChange() {
        guard applying == 0 else { return }
        if !dirty {
            dirty = true
            changedNotify()
        }
    }

    /// Reloads if the model changed outside the editor.
    func ensureFresh() {
        if journalPending {
            journalPending = false
            refreshAfterJournal()
        } else if dirty {
            reload()
        }
    }

    // MARK: state (Java getState/setState/getChangingState)

    var state: EditorState {
        get {
            switch stateValue {
            case .startPointChangingAdd: return .startPointChanging
            case .endPointChangingAdd: return .endPointChanging
            default: return stateValue
            }
        }
        set { stateValue = newValue }
    }

    /// The Java state (e.g. `.endPointAdding` while an arrow waits for its end).
    public var editorState: EditorState { state }

    /// Java `getChangingState() == ARROW_CHANGING_STATE`.
    var isArrowChangingState: Bool {
        [.startPointAdding, .endPointAdding, .startPointChanging, .endPointChanging].contains(state)
    }

    /// Java `getPointChangingType()`.
    var pointChangingType: Int {
        (state == .startPointAdding || state == .startPointChanging) ? SectorRefactor.typeStart : SectorRefactor.typeEnd
    }

    /// The current tool (derived from the state like Java's toolbar group).
    public var tool: DiagramEditorTool {
        get {
            switch state {
            case .arrow: return .cursor
            case .functionAdding: return .function
            case .tildaAdding: return .tilde
            case .textAdding: return .text
            case .externalReferenceAdding: return .externalReference
            case .dataStoreAdding: return .dataStore
            case .dfdsRoleAdding: return .dfdsRole
            case .startPointChanging, .endPointChanging, .startPointChangingAdd, .endPointChangingAdd: return .cursor
            default: return .arrow
            }
        }
        set { setTool(newValue) }
    }

    /// Tools available for the shown diagram type (Java hides DFD/DFDS tools).
    public var availableTools: [DiagramEditorTool] {
        var t: [DiagramEditorTool] = [.cursor, .function, .arrow, .tilde, .text]
        if diagramType == DiagramType.dfd { t += [.externalReference, .dataStore] }
        if diagramType == DiagramType.dfds { t += [.dfdsRole] }
        return t
    }

    /// Java toolbar actions (`setArrowState`, `setArrowAddingState`, ...).
    public func setTool(_ t: DiagramEditorTool) {
        formatPainter = nil
        leaveCrossDiagramFollowing(cancelSource: true)
        switch t {
        case .cursor: state = .arrow
        case .function: state = .functionAdding
        case .arrow:
            state = .startPointAdding
            drawSector = nil
        case .tilde: state = .tildaAdding
        case .text: state = .textAdding
        case .externalReference: state = .externalReferenceAdding
        case .dataStore: state = .dataStoreAdding
        case .dfdsRole: state = .dfdsRoleAdding
        }
        changedNotify()
    }

    /// Java `cancelAdding()`.
    public func cancelAdding() {
        state = .arrow
        formatPainter = nil
    }

    /// The editor's cursor hint.
    public var cursor: CursorShape { formatPainter != nil ? .formatPainter : cursorValue }

    // MARK: active object

    enum ActiveObject {
        case pin(PaintSector.Pin)
        case panel(DiagramPanel)
    }

    func isStillValid(_ a: ActiveObject) -> Bool {
        switch a {
        case .pin(let p): return refactor.sectors.contains { $0 === p.sector }
        case .panel(let p): return panels.contains { $0 === p }
        }
    }

    var activeSector: PaintSector? {
        if case .pin(let p)? = activeObject { return p.sector }
        return nil
    }

    var activePanel: DiagramPanel? {
        if case .panel(let p)? = activeObject { return p }
        return nil
    }

    func setActiveObject(_ o: ActiveObject?) {
        prevActiveObject = activeObject
        activeObject = o
    }

    /// The selected object as a `HitTarget`-like value for the UI.
    public var selection: EditorSelection {
        var s = EditorSelection()
        switch activeObject {
        case .pin(let p)?: s.sectorId = p.sector.sector.elementId
        case .panel(let p)?:
            switch p.kind {
            case .function(let f): s.functionIds = [f.elementId]
            case .text(let i): s.textIndex = i
            case .label(let ps): s.sectorId = ps.sector.elementId
            }
        case nil: break
        }
        if let m = mouseSelection {
            for f in m.functions where !s.functionIds.contains(f.elementId) { s.functionIds.append(f.elementId) }
            s.labelSectorIds = m.labels.map { $0.sector.elementId }
        }
        return s
    }

    /// Java `setPanels()`: boxes (children), free texts, then arrow labels.
    /// Existing panel objects are kept (so selection/focus survive), boxes re-read their bounds.
    func setPanels() {
        let old = panels
        var v: [DiagramPanel] = []
        for f in function.childFunctions {
            if let p = old.first(where: { if case .function(let g) = $0.kind { return g === f }; return false }) {
                p.syncFromModel()
                v.append(p)
            } else {
                v.append(DiagramPanel(editor: self, kind: .function(f)))
            }
        }
        for i in refactor.texts.indices {
            v.append(old.first(where: { if case .text(let j) = $0.kind { return i == j }; return false })
                     ?? DiagramPanel(editor: self, kind: .text(i)))
        }
        for s in refactor.sectors where s.label != nil {
            v.append(old.first(where: { if case .label(let t) = $0.kind { return t === s }; return false })
                     ?? DiagramPanel(editor: self, kind: .label(s)))
        }
        panels = v
        if let a = activeObject, !isStillValid(a) { activeObject = nil }
        if let p = pressedPanel, !panels.contains(where: { $0 === p }) { pressedPanel = nil }
        if let p = enteredPanel, !panels.contains(where: { $0 === p }) { enteredPanel = nil }
    }

    /// Java `getIDEF0Object(Function)`.
    func panel(for f: NFunction?) -> DiagramPanel? {
        guard let f = f else { return nil }
        return panels.first { if case .function(let g) = $0.kind { return g == f }; return false }
    }

    func panel(forLabelOf ps: PaintSector) -> DiagramPanel? {
        panels.first { if case .label(let s) = $0.kind { return s === ps }; return false }
    }

    func paintSector(id: Int) -> PaintSector? { refactor.sectors.first { $0.sector.elementId == id } }
    /// A function of this model by element id (the model root resolves to the base function).
    public func findFunction(_ id: Int) -> NFunction? {
        if let b = dataPlugin.baseFunction, b.elementId == id { return b }
        return nDataPlugin.findRow(globalId: id) as? NFunction
    }

    func childFunction(id: Int) -> NFunction? { function.childFunctions.first { $0.elementId == id } }
}

/// The current selection.
public struct EditorSelection: Hashable {
    public var functionIds: [Int] = []
    public var sectorId: Int?
    public var textIndex: Int?
    /// Arrow labels in the rubber-band selection.
    public var labelSectorIds: [Int] = []
    public var isEmpty: Bool { functionIds.isEmpty && sectorId == nil && textIndex == nil && labelSectorIds.isEmpty }
}

/// Look copied by the format painter / visual options.
public struct CopiedLook: Hashable {
    public var font: FontSpec?
    public var background: RGBA?
    public var foreground: RGBA?
}

/// Java `MouseSelection`: rubber-band / shift-click multi selection.
final class MouseSelection {
    var rect: FRectangle
    var functions: [NFunction] = []
    var labels: [PaintSector] = []
    var labelBoundsCopy: [ObjectIdentifier: FRectangle] = [:]
    var dr = true
    var sectors: [PaintSector] = []

    init(x: Double, y: Double) { rect = FRectangle(x, y, 0, 0) }

    func contains(_ p: DiagramPanel) -> Bool {
        switch p.kind {
        case .function(let f): return functions.contains(f)
        case .label(let s): return labels.contains { $0 === s }
        case .text: return false
        }
    }

    func add(_ p: DiagramPanel) {
        switch p.kind {
        case .function(let f): functions.append(f)
        case .label(let s):
            labelBoundsCopy[ObjectIdentifier(s)] = s.label?.bounds
            labels.append(s)
        case .text: break
        }
    }

    func remove(_ p: DiagramPanel) {
        switch p.kind {
        case .function(let f): functions.removeAll { $0 == f }
        case .label(let s): labels.removeAll { $0 === s }
        case .text: break
        }
    }

    func clear() {
        functions.removeAll()
        labels.removeAll()
    }

    var isRemoveable: Bool { functions.allSatisfy { $0.isRemoveable } }

    /// Normalised rectangle (Java handled negative width/height when drawing).
    var normalized: FRectangle {
        var x = rect.x, y = rect.y
        if rect.width < 0 { x += rect.width }
        if rect.height < 0 { y += rect.height }
        return FRectangle(x, y, abs(rect.width), abs(rect.height))
    }
}

/// Engine observer (weak to the editor; the engine retains listeners strongly).
final class EditorObserver: ElementAttributeListener, ElementListener, JournalListener {
    weak var editor: DiagramEditor?
    init(_ e: DiagramEditor) { editor = e }
    func attributeChanged(_ event: AttributeEvent) { editor?.externalChange() }
    func elementCreated(_ event: ElementEvent) { editor?.externalChange() }
    func elementDeleted(_ event: ElementEvent) { editor?.externalChange() }
    func beforeElementDeleted(_ event: ElementEvent) {}
    func beforeStore(_ event: JournalEvent) {}
    func afterStore(_ event: JournalEvent) {}
    // Another editor (or the UI) undoes/redoes: refresh once, when the whole user transaction is
    // replayed (its Start marker for undo, End marker for redo), not after every command — a
    // refresh per command rebuilt the data plugin hundreds of times for large commands.
    func afterUndo(_ event: JournalEvent) { journalChanged(event, last: event.command is StartUserTransactionCommand) }
    func afterRedo(_ event: JournalEvent) { journalChanged(event, last: event.command is EndUserTransactionCommand) }
    private func journalChanged(_ event: JournalEvent, last: Bool) {
        guard let e = editor, e.applying == 0 else { return }
        if last {
            e.journalPending = false
            e.refreshAfterJournal()
        } else {
            e.journalPending = true
        }
    }
}
