// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the model-changing commands of MovingArea
// (createFunctionalObject, removeActiveObject, setShowTilda, setTransparent, setLookForChildrens*,
// centerAdderSectors, centerAllSectors, down/up, joinArrows, arrowCopyVisual, createBlocks, copy/
// cut/paste), IDEFPanel (setFunctionType, owner menu), and the "apply" halves of the diagram dialogs
// (FunctionOptionsDialog, ArrowOptionstDialog + SectorNameEditor + SectorRowsEditor,
// ArrowTunnelDialog.tunnelIt, TextOptionsDialog, DiagramOptionsDialog, DFDObjectDialog,
// DFDSRoleOptionsDialog, VisualOptionsDialog). Every public command is one undo step.

import Foundation
import RamusCore

/// Settings of the Arrow options dialog (Java ArrowOptionstDialog + SectorNameEditor +
/// SectorRowsEditor). `nil` = leave unchanged.
public struct ArrowOptions {
    public var font: FontSpec?
    public var color: RGBA?
    public var stroke: StrokeSpec?
    /// "Show name or label".
    public var showText: Bool?
    /// "Segment name:" (alternative label text; "" clears).
    public var alternativeText: String?
    /// "Aligment" 0 left, 1 center, 2 right.
    public var textAlignment: Int?
    /// "Arrow name:" ("" = unnamed arrow showing its rows).
    public var arrowName: String?
    /// "Added rows" (element ids of classificator rows).
    public var rowIds: [Int]?
    /// "Arrow name replacement right": Safe = `.simple`, Branching = `.children`, Everywhere = `.all`.
    public var replaceType: ReplaceStreamType = .simple

    public init() {}
}

/// Choice of `ArrowTunnelDialog`.
public enum TunnelResolution: Hashable {
    /// "Resolve it to border arrow": create the counterpart border arrow on the other diagram.
    case resolveToBorderArrow
    /// "Change it to resolve rounded tunnel" (`TUNNEL_SOFT`).
    case roundTunnel
    /// "Mark it with tunnel" (`TUNNEL_SIMPLE_SOFT`).
    case simpleTunnel
}

/// "Set look properties for children" sub-menu.
public enum LookPropagation: Hashable { case all, font, background, foreground }

/// Decomposition templates of ContextMasterDialog.
public enum DecompositionTemplate {
    /// "Simple" with N boxes on a diagonal (spinner 2…20, default 4).
    case simple(count: Int)
    /// "Classic": 4 boxes chained left→right, controls/mechanisms fanned in.
    case classic
    /// "Detailed": 4 boxes, each with its own control and mechanism.
    case detailed
    /// A user template (Add Diagram Template / clipboard data).
    case user(UserTemplateData)
}

extension DiagramEditor {
    // MARK: creation

    /// Java `MovingArea.createFunctionalObject(x, y, type, parent)`.
    @discardableResult
    func createFunctionalObject(_ dX: Double, _ dY: Double, type: Int, parent: NFunction) -> NFunction? {
        guard let f = dataPlugin.createFunction(parent: parent, type: type) else { return nil }
        let b = f.bounds
        f.bounds = FRectangle(dX, dY, b.width, b.height)
        f.createDate = Date()
        f.systemRevDate = Date()
        switch type {
        case FunctionType.dataStore:
            var r = f.bounds
            r.height /= 2
            f.bounds = r
            f.font = VisualConstants.dfdObjectFont
            f.background = .white
            f.foreground = .black
        case FunctionType.externalReference:
            var r = f.bounds
            r.height = 12
            r.width = 20
            f.bounds = r
            f.font = VisualConstants.dfdObjectFont
            f.background = .white
            f.foreground = .black
        case FunctionType.dfdsRole:
            var r = f.bounds
            r.height = VisualConstants.dfdsRoleHeight
            r.width = VisualConstants.dfdsRoleWidth
            f.bounds = r
            f.font = VisualConstants.dfdObjectFont
            f.background = .white
            f.foreground = .black
        default:
            f.font = VisualConstants.newBoxFont
            f.background = IDEF0Defaults.functionalBlockColor
            f.foreground = IDEF0Defaults.functionalBlockTextColor
        }
        return f
    }

    /// Adds a box (or DFD object / role) at a point, as the Box tool does (Java
    /// `addInOutObject`). Boxes are created with type Operation like Java's tool.
    @discardableResult
    public func addObject(at p: FloatPoint, type: Int = FunctionType.operation) -> Int? {
        ensureFresh()
        if type < FunctionType.externalReference && !canAddOnContext() {
            request(.message("you_can_not_add_more_then_one_f"))
            return nil
        }
        let f = edit { createFunctionalObject(p.x, p.y, type: type, parent: function) }
        reloadPanelsAndNotify()
        return f?.elementId
    }

    /// Java `createBlocks(String[])` ("Create from text"): one box per line in a grid.
    public func createBlocks(_ names: [String]) {
        ensureFresh()
        edit {
            let fromX = 20.0, fromY = 20.0
            var x = fromX, y = fromY
            for name in names {
                guard let f = createFunctionalObject(x, y, type: FunctionType.process, parent: function) else { continue }
                x += 110
                if x + 110 + 20 > clientWidth {
                    x = fromX
                    y += 60
                }
                f.setName(name)
            }
        }
        reloadPanelsAndNotify()
    }

    /// Adds a free text (Text tool).
    @discardableResult
    public func addText(at p: FloatPoint, text: String = "") -> Int {
        ensureFresh()
        edit {
            let t = DiagramText(text: text, bounds: clampedTextBounds(FRectangle(p.x, p.y, VisualConstants.defaultPanelWidth,
                                                                                  VisualConstants.defaultPanelHeight)),
                                font: VisualConstants.defaultTextFont, color: VisualConstants.defaultTextColor)
            refactor.texts.append(t)
            refactor.lightSaveToFunction()
        }
        reloadPanelsAndNotify()
        return refactor.texts.count - 1
    }

    func reloadPanelsAndNotify() {
        if dirty { load() } else { setPanels() }
        if let a = activeObject, !isStillValid(a) { activeObject = nil }
        changedNotify()
    }

    // MARK: delete

    /// Java `removeActiveObject()` (the UI asks "Are you sure want remove active item(s)?").
    @discardableResult
    public func deleteSelection() -> Bool {
        ensureFresh()
        if isReadOnly { return false }
        var res = false
        switch activeObject {
        case .panel(let p)? where p.function != nil:
            let f = p.function!
            guard f.isRemoveable else { return false }
            edit {
                if let m = mouseSelection, m.contains(p) {
                    for g in m.functions { removeAddedSectors(g); _ = nDataPlugin.removeRow(g) }
                    mouseSelection = nil
                } else {
                    removeAddedSectors(f)
                    _ = nDataPlugin.removeRow(f)
                }
                refactor.lightSaveToFunction()
            }
            res = true
        case .pin(let pin)?:
            edit {
                pin.sector.remove()
                refactor.saveToFunction()
            }
            res = true
        case .panel(let p)?:
            if case .text(let i) = p.kind {
                edit {
                    refactor.texts.remove(at: i)
                    refactor.lightSaveToFunction()
                }
                res = true
            }
        case nil:
            if let m = mouseSelection, !m.functions.isEmpty, m.isRemoveable {
                edit {
                    for g in m.functions { removeAddedSectors(g); _ = nDataPlugin.removeRow(g) }
                    refactor.lightSaveToFunction()
                }
                mouseSelection = nil
                res = true
            }
        }
        activeObject = nil
        pressedPanel = nil
        load()
        changedNotify()
        return res
    }

    /// Java `removeAddedSectors(Function)`: removes the arrows attached to a box.
    func removeAddedSectors(_ f: NFunction) {
        var v: [PaintSector] = []
        for s in refactor.sectors {
            if f == s.sector.start.function, !v.contains(where: { $0 === s }) { v.append(s) }
            if f == s.sector.end.function, !v.contains(where: { $0 === s }) { v.append(s) }
        }
        for s in v where refactor.sectors.contains(where: { $0 === s }) { s.remove() }
    }

    // MARK: edit / rename requests

    /// Java `editActive()`.
    public func editActive() {
        switch activeObject {
        case .pin(let p)?: request(.editDialog(.arrow(sectorId: p.sector.sector.elementId)))
        case .panel(let p)?:
            switch p.kind {
            case .function(let f):
                switch p.objectKind {
                case .dfdsRole: request(.editDialog(.dfdsRole(functionId: f.elementId)))
                case .externalReference, .dataStore: request(.editDialog(.dfdObject(functionId: f.elementId)))
                default: request(.editDialog(.box(functionId: f.elementId)))
                }
            case .text(let i): request(.editDialog(.text(index: i)))
            case .label(let s): request(.editDialog(.arrow(sectorId: s.sector.elementId)))
            }
        case nil: break
        }
    }

    /// Java `renameObject()` (F2): asks the canvas for an in-place editor over the object.
    public func renameActive() {
        guard case .panel(let p)? = activeObject else { return }
        switch p.kind {
        case .function(let f):
            if (p.objectKind == .externalReference || p.objectKind == .dataStore) && !canRenameActive { return }
            request(.rename(p.objectKind == .dfdsRole ? .dfdsRole(functionId: f.elementId)
                            : (p.objectKind == .externalReference || p.objectKind == .dataStore) ? .dfdObject(functionId: f.elementId)
                            : .box(functionId: f.elementId)))
        case .text(let i): request(.rename(.text(index: i)))
        case .label: break
        }
    }

    /// Java `canRenameActive()`: DFD objects can be renamed only when linked to a row.
    public var canRenameActive: Bool {
        if case .panel(let p)? = activeObject, let f = p.function,
           p.objectKind == .externalReference || p.objectKind == .dataStore {
            return nDataPlugin.findRow(globalId: f.link) != nil
        }
        return true
    }

    /// Renames a box / DFD object / role (Java in-place editor: writes the name attribute;
    /// "short\nlong" for DFDS names).
    public func rename(functionId: Int, to name: String) {
        guard let f = childFunction(id: functionId) ?? findFunction(functionId) else { return }
        edit { f.setName(name) }
        reloadPanelsAndNotify()
    }

    /// Sets the text of a free text (Java `MovingText.stopEdit` / TextOptionsDialog).
    public func setText(index: Int, text: String, font: FontSpec? = nil, color: RGBA? = nil) {
        ensureFresh()
        guard index < refactor.texts.count else { return }
        edit {
            refactor.texts[index].text = text
            if let f = font { refactor.texts[index].font = f }
            if let c = color { refactor.texts[index].color = c }
            refactor.lightSaveToFunction()
        }
        reloadPanelsAndNotify()
    }

    public func removeText(index: Int) {
        ensureFresh()
        guard index < refactor.texts.count else { return }
        edit {
            refactor.texts.remove(at: index)
            refactor.lightSaveToFunction()
        }
        activeObject = nil
        reloadPanelsAndNotify()
    }

    // MARK: boxes

    /// Moves/resizes a box like a drag ending at `bounds` (snap, arrows follow).
    public func setBounds(functionId: Int, _ bounds: FRectangle) {
        ensureFresh()
        guard let p = panels.first(where: { $0.function?.elementId == functionId }) else { return }
        p.setBoundsClamped(bounds)
        onEndBoundsChange(p)
        reloadPanelsAndNotify()
    }

    /// Moves a free text / arrow label to `bounds`.
    public func setBounds(textIndex: Int, _ bounds: FRectangle) {
        ensureFresh()
        guard let p = panels.first(where: { if case .text(let i) = $0.kind { return i == textIndex }; return false }) else { return }
        p.setBoundsClamped(bounds)
        onEndBoundsChange(p)
        reloadPanelsAndNotify()
    }

    public func setLabelBounds(sectorId: Int, _ bounds: FRectangle) {
        ensureFresh()
        guard let ps = paintSector(id: sectorId), let p = panel(forLabelOf: ps) else { return }
        p.setBoundsClamped(bounds)
        onEndBoundsChange(p)
        reloadPanelsAndNotify()
    }

    /// Activity box options (FunctionOptionsDialog "apptype"): font / colours / type / owner.
    public func setBoxLook(functionIds: [Int], font: FontSpec? = nil, background: RGBA? = nil, foreground: RGBA? = nil) {
        ensureFresh()
        let fs = functionIds.compactMap { findFunction($0) }
        edit {
            for f in fs {
                if let v = font { f.font = v }
                if let v = background { f.background = v }
                if let v = foreground { f.foreground = v }
            }
        }
        reloadPanelsAndNotify()
    }

    /// IDEFPanel `setFunctionType(int)` (`FunctionType.processKomplex … action`).
    public func setFunctionType(functionId: Int, _ type: Int) {
        guard let f = findFunction(functionId) else { return }
        edit { f.type = type }
        reloadPanelsAndNotify()
    }

    /// Owner menu / SelectOwner: `ownerId == nil` = "Owner not selected" (inherit the parent's).
    public func setOwner(functionId: Int, ownerId: Int?) {
        guard let f = findFunction(functionId) else { return }
        edit { f.setOwner(ownerId.flatMap { nDataPlugin.findRow(globalId: $0) }) }
        reloadPanelsAndNotify()
    }

    /// Candidate owners of a box (Java `Function.getOwners()`), for the Owner sub-menu.
    public func ownerCandidates(functionId: Int) -> [(id: Int, name: String)] {
        guard let f = findFunction(functionId) else { return [] }
        return f.owners.map { ($0.elementId, $0.name) }
    }

    /// "Set look properties for children" (MovingArea.setLookForChildrens*).
    public func setLookForChildren(functionId: Int, _ what: LookPropagation) {
        guard let f = findFunction(functionId) else { return }
        edit {
            switch what {
            case .all: f.setLookForChildrens()
            case .font: f.setLookForChildrensFont()
            case .background: f.setLookForChildrensBackground()
            case .foreground: f.setLookForChildrensForeground()
            }
        }
        reloadPanelsAndNotify()
    }

    /// "Center added sectors" of one box (Java `centerAdderSectors`).
    public func centerAddedSectors(functionId: Int) {
        ensureFresh()
        guard let p = panels.first(where: { $0.function?.elementId == functionId }) else { return }
        edit {
            centerAddedSectors(p)
            for s in refactor.sectors { PaintSector.save(s, engine: engine) }
            refactor.saveToFunction()
        }
        reloadPanelsAndNotify()
    }

    /// "Center All Arrows" (Alt+C, Java `centerAllSectors`): roles first, then the other objects.
    public func centerAllSectors() {
        ensureFresh()
        edit {
            for p in panels where p.objectKind == .dfdsRole { centerAddedSectors(p) }
            for p in panels where p.isIDEF0Object && p.objectKind != .dfdsRole { centerAddedSectors(p) }
            refactor.saveToFunction()
        }
        reloadPanelsAndNotify()
    }

    /// Diagram preferences (DiagramOptionsDialog.onOk).
    public func setDiagramOptions(status: Status? = nil, author: String? = nil, createDate: Date? = nil,
                                  revDate: Date? = nil, pageSize: String? = nil) {
        let f = function
        edit {
            if let s = status { f.status = s }
            if let d = createDate, d != f.createDate { f.createDate = d }
            if let d = revDate, d != f.revDate { f.revDate = d }
            if let a = author, a != f.author { f.author = a }
            if let p = pageSize, p != f.pageSize { f.pageSize = p }
        }
        reload()
    }

    // MARK: arrows

    /// Squiggle toggle (Java `setShowTilda`).
    public func toggleTilde(sectorId: Int) {
        ensureFresh()
        guard let ps = paintSector(id: sectorId) else { return }
        edit {
            ps.setShowTilda(!ps.showTilda)
            PaintSector.save(ps, engine: engine)
            refactor.lightSaveToFunction()
        }
        reloadPanelsAndNotify()
    }

    /// Squiggle tool click: anchors the label on the arrow at `point` and shows the tilde.
    public func placeTilde(sectorId: Int, at point: FloatPoint) {
        ensureFresh()
        guard let ps = paintSector(id: sectorId) else { return }
        var best: PaintSector.Pin?
        for i in 0..<ps.pinCount where ps.pin(i).isOnMe(point.x, point.y) { best = ps.pin(i); break }
        guard let pin = best else { return }
        edit {
            for s in ps.setTildaPos(onPin: pin, x: point.x, y: point.y, connected: true) { PaintSector.save(s, engine: engine) }
            refactor.lightSaveToFunction()
        }
        reloadPanelsAndNotify()
    }

    /// "Transparent text" toggle (Java `setTransparent`).
    public func toggleTransparentText(sectorId: Int) {
        ensureFresh()
        guard let ps = paintSector(id: sectorId), ps.label != nil else { return }
        edit {
            ps.label?.isTransparent.toggle()
            PaintSector.save(ps, engine: engine)
            refactor.lightSaveToFunction()
        }
        reloadPanelsAndNotify()
    }

    /// Arrow options dialog "OK" (Java ArrowOptionstDialog.showModal after isOk).
    public func applyArrowOptions(sectorId: Int, _ o: ArrowOptions) {
        ensureFresh()
        guard let sector = paintSector(id: sectorId) else { return }
        let dp = nDataPlugin
        edit {
            if let f = o.font { sector.font = f }
            if let c = o.color { sector.color = c }
            if let s = o.stroke { sector.stroke = s }
            sector.copyVisual(SectorVisualCopy.added)
            if let b = o.showText { sector.sector.isShowText = b }
            if let t = o.alternativeText { sector.setAlternativeText(t) }
            if let a = o.textAlignment { sector.sector.textAligment = a }
            let name = o.arrowName ?? (sector.stream.map { $0.isEmptyName ? "" : $0.name } ?? "")
            let rows: [AbstractRow] = o.rowIds.map { ids in ids.compactMap { dp.findRow(globalId: $0) } } ?? (sector.stream?.added ?? [])
            // SectorRowsEditor.getStream()
            var stream: NStream? = sector.stream
            if !name.isEmpty, let r = findStream(named: name), r != stream { stream = r }
            if stream == nil {
                if !name.isEmpty {
                    if let r = findStream(named: name) {
                        stream = r
                    } else {
                        stream = dp.createRow(parent: dp.baseStream, element: true) as? NStream
                        stream?.setRows(rows)
                        stream?.setName(name)
                    }
                }
            }
            if stream == nil {
                stream = findStream(named: name) ?? (dp.createRow(parent: dp.baseStream, element: true) as? NStream)
            }
            guard var st = stream else { return }
            if !name.isEmpty, name != st.name, findStream(named: st.name) != nil {
                st = dp.createRow(parent: dp.baseStream, element: true) as! NStream
            }
            if name.isEmpty {
                if !st.isEmptyName {
                    st = dp.createRow(parent: dp.baseStream, element: true) as! NStream
                    st.setEmptyName(true)
                }
            } else {
                st.setName(name)
            }
            let added = st.added
            st.setRows(rows)
            sector.setStream(st, type: o.replaceType)
            if let s2 = sector.stream { s2.setRows(added) }
            sector.setRows(rows)
            createTexts(sector)
            var hs: [PaintSector] = []
            refactor.streamedSectors(sector, &hs)
            for sp in Set(hs.map { ObjectIdentifier($0) }).compactMap({ id in hs.first { ObjectIdentifier($0) == id } }) {
                PaintSector.save(sp, engine: engine)
            }
            PaintSector.save(sector, engine: engine)
            refactor.lightSaveToFunction()
        }
        reload()
    }

    /// Java `SectorNameEditor.findStreamByName(String)`: a *named* stream with this name.
    public func findStream(named name: String) -> NStream? {
        if name.isEmpty { return nil }
        return nDataPlugin.recChilds(of: nDataPlugin.baseStream, element: true)
            .compactMap { $0 as? NStream }.first { $0.name == name && !$0.isEmptyName }
    }

    /// Adds rows (classificator elements) to an arrow's stream (SectorRowsEditor "Add").
    public func addRows(sectorId: Int, rowIds: [Int]) {
        guard let ps = paintSector(id: sectorId) else { return }
        var o = ArrowOptions()
        var ids = (ps.stream?.added ?? []).map { $0.elementId }
        for r in rowIds where !ids.contains(r) { ids.append(r) }
        o.rowIds = ids
        applyArrowOptions(sectorId: sectorId, o)
    }

    /// Removes rows from an arrow's stream (SectorRowsEditor "Remove").
    public func removeRows(sectorId: Int, rowIds: [Int]) {
        guard let ps = paintSector(id: sectorId) else { return }
        var o = ArrowOptions()
        o.rowIds = (ps.stream?.added ?? []).map { $0.elementId }.filter { !rowIds.contains($0) }
        applyArrowOptions(sectorId: sectorId, o)
    }

    /// Names an arrow ("Arrow name:"), with the replacement right of the name editor.
    public func setArrowName(sectorId: Int, _ name: String, replace: ReplaceStreamType = .simple) {
        var o = ArrowOptions()
        o.arrowName = name
        o.replaceType = replace
        applyArrowOptions(sectorId: sectorId, o)
    }

    /// Line style / colour / font of an arrow (copied to its connected segments like Java).
    public func setArrowLook(sectorId: Int, stroke: StrokeSpec? = nil, color: RGBA? = nil, font: FontSpec? = nil) {
        var o = ArrowOptions()
        o.stroke = stroke
        o.color = color
        o.font = font
        applyArrowOptions(sectorId: sectorId, o)
    }

    /// Ends of an arrow that may be tunnelled (Java enables "Arrow Tunnel" when the selected end's
    /// tunnel type is not NONE).
    public func tunnelableEnd(sectorId: Int) -> (start: Bool, end: Bool) {
        guard let ps = paintSector(id: sectorId) else { return (false, false) }
        return (ps.startTunnelType != CrosspointConstants.tunnelNone, ps.endTunnelType != CrosspointConstants.tunnelNone)
    }

    /// Java `ArrowTunnelDialog.tunnelIt()` for the start (`atStart`) or end of an arrow.
    public func resolveTunnel(sectorId: Int, atStart: Bool, _ how: TunnelResolution) {
        ensureFresh()
        guard let ps = paintSector(id: sectorId) else { return }
        let border = atStart ? ps.sector.start! : ps.sector.end!
        edit {
            switch how {
            case .roundTunnel: border.setTunnelSoft(CrosspointConstants.tunnelSoft)
            case .simpleTunnel: border.setTunnelSoft(CrosspointConstants.tunnelSimpleSoft)
            case .resolveToBorderArrow:
                if let s = refactor.createSectorOnIn(ps, start: atStart) { SectorRefactor.fixOwners(s, nDataPlugin) }
            }
            refactor.lightSaveToFunction()
        }
        reload()
    }

    /// Changes an existing tunnel mark between round (soft) and square (hard) brackets.
    public func setTunnelKind(sectorId: Int, atStart: Bool, tunnelType: Int) {
        ensureFresh()
        guard let ps = paintSector(id: sectorId) else { return }
        let border = atStart ? ps.sector.start! : ps.sector.end!
        edit { border.setTunnelSoft(tunnelType) }
        reload()
    }

    /// "Join Arrows" (Java `joinArrows`): merges the rows of the selected labels' arrows into the
    /// first one and deletes the others.
    public func joinArrows() {
        ensureFresh()
        guard let m = mouseSelection, m.labels.count > 1 else { return }
        var rows: [AbstractRow] = []
        for l in m.labels { for r in l.sector.stream?.added ?? [] where !rows.contains(r) { rows.append(r) } }
        edit {
            for ps in m.labels.dropFirst() where refactor.sectors.contains(where: { $0 === ps }) { ps.remove() }
            let sector = m.labels[0]
            if sector.stream == nil, let st = nDataPlugin.createRow(parent: nDataPlugin.baseStream, element: true) as? NStream {
                st.setRows(rows)
                sector.setStream(st, type: .simple)
            }
            sector.setRows(rows)
            createTexts(sector)
            for sp in sector.connectedSectors() { PaintSector.save(sp, engine: engine) }
            refactor.lightSaveToFunction()
        }
        mouseSelection = nil
        reload()
    }

    /// "Copy visual options for the arrow" (Java `arrowCopyVisual`).
    public func arrowCopyVisual(sectorId: Int) {
        guard let ps = paintSector(id: sectorId), let oRows = ps.stream?.added else { return }
        let bs = ps.sector.visualAttributes
        edit {
            for f in nDataPlugin.allSectors {
                guard let rows = f.stream?.added else { continue }
                if rows.contains(where: { r in oRows.contains(r) }) { f.visualAttributes = bs }
            }
            refactor.lightSaveToFunction()
        }
        reload()
    }

    // MARK: DFD / DFDS

    /// DFDObjectDialog "Set DFD Object": links an external reference / data store to a row.
    public func setDFDObjectLink(functionId: Int, rowId: Int?) {
        guard let f = findFunction(functionId) else { return }
        edit {
            f.link = rowId ?? -1
            for s in function.sectors where s.start.function == f || s.end.function == f {
                SectorRefactor.fixOwners(s, nDataPlugin)
            }
        }
        reload()
    }

    /// DFDS role menu "Break connection with function".
    public func breakDFDSRoleConnection(functionId: Int) {
        guard let f = findFunction(functionId) else { return }
        edit { f.setOwner(nil) }
        reload()
    }

    /// DFDSRoleOptionsDialog stream/rows: sets the role's stream (Java `DFDSRole.setStream`).
    public func setDFDSRoleRows(functionId: Int, name: String, rowIds: [Int], alternativeText: String? = nil) {
        guard let f = findFunction(functionId) else { return }
        let dp = nDataPlugin
        edit {
            if let t = alternativeText { f.setNativeName(t) }
            var st = dp.findRow(globalId: f.link) as? NStream
            if st == nil { st = dp.createRow(parent: dp.baseStream, element: true) as? NStream }
            guard let stream = st else { return }
            if name.isEmpty { stream.setEmptyName(true) } else { stream.setName(name) }
            stream.setRows(rowIds.compactMap { dp.findRow(globalId: $0) })
            f.link = stream.elementId
            if let owner = f.owner as? NFunction, let par = f.parent as? NFunction {
                for s in par.sectors where s.start.function == owner || s.end.function == owner {
                    SectorRefactor.fixOwners(s, dp)
                }
            } else {
                SectorRefactor.copyOwnersFrom(f, dp)
            }
        }
        reload()
    }

    // MARK: navigation / decomposition

    /// Java `MovingArea.down()` (Go to Child Diagram / Ctrl+click on a box).
    public func down() {
        var target: NFunction?
        if function.realChildCount == 1 { target = function.realChild(at: 0) }
        else if case .panel(let p)? = activeObject { target = p.function }
        guard let f = target, f.type < FunctionType.externalReference else { return }
        if f.realChildCount == 0 {
            if isReadOnly { return }
            request(.chooseDecompositionTemplate(functionId: f.elementId))
        } else {
            setActiveFunction(f)
        }
        pressedPanel = nil
    }

    /// Java `MovingArea.up()` (Go to Parent Diagram / Ctrl+click on empty space).
    public func up() {
        guard let p = function.parent as? NFunction else { return }
        setActiveFunction(p)
    }

    /// Opens the diagram of `functionId` (Open in new tab / navigator).
    public func goTo(functionId: Int) {
        guard let f = findFunction(functionId) else { return }
        setActiveFunction(f)
    }

    /// ContextMasterDialog OK: creates the child diagram of `functionId` from a template with the
    /// chosen diagram type, then opens it. Arrows attached to the box appear on the child's frame
    /// (the stubs created with every box-bound arrow end, Java `createPartIn`).
    public func decompose(functionId: Int, template: DecompositionTemplate, diagramType: Int) {
        guard let f = findFunction(functionId) else { return }
        edit {
            f.decompositionType = diagramType
            refactor.saveToFunction()
            Templates.createChilds(template, in: f, editor: self)
            setActiveFunction(f)
            refactor.fixNoNameBug()
            refactor.saveToFunction()
        }
        reload()
    }

    // MARK: clipboard

    /// Java `copy()`: the selected boxes with the arrows between them.
    public func copySelection() -> UserTemplateData? {
        let fs = selectedFunctions()
        if fs.isEmpty { return nil }
        return UserTemplateData(function: function, refactor: refactor, functions: fs, name: "")
    }

    /// Java `cut()`.
    public func cutSelection() -> UserTemplateData? {
        guard let t = copySelection() else { return nil }
        deleteSelection()
        return t
    }

    /// Java `paste(UserTemplate)`: recreates the boxes and arrows on this diagram.
    public func paste(_ template: UserTemplateData) {
        ensureFresh()
        edit {
            template.createChilds(in: function, editor: self)
            refactor.lightSaveToFunction()
        }
        reload()
    }

    func selectedFunctions() -> [NFunction] {
        if let m = mouseSelection { return m.functions }
        if case .panel(let p)? = activeObject, let f = p.function { return [f] }
        return []
    }

    // MARK: visual options / format painter

    /// "Visual options" of the rubber-band selection (VisualOptionsDialog): only non-nil values
    /// are applied.
    public func applyVisualOptions(font: FontSpec?, background: RGBA?, foreground: RGBA?) {
        let ids = selectedFunctions().map { $0.elementId }
        setBoxLook(functionIds: ids, font: font, background: background, foreground: foreground)
    }

    /// Format painter toggle (IDEF0TabView "HandCopy"): copies the active box/text look; each
    /// object clicked next receives it until a tool is chosen.
    public func startFormatPainter() {
        guard case .panel(let p)? = activeObject else { return }
        switch p.kind {
        case .function(let f): formatPainter = CopiedLook(font: f.font, background: f.background, foreground: f.foreground)
        case .text(let i): formatPainter = CopiedLook(font: refactor.texts[i].font, background: nil, foreground: refactor.texts[i].color)
        case .label: break
        }
        changedNotify()
    }

    func applyCopiedLook(_ look: CopiedLook, to p: DiagramPanel) {
        switch p.kind {
        case .function(let f):
            edit {
                if let v = look.font { f.font = v }
                if let v = look.background { f.background = v }
                if let v = look.foreground { f.foreground = v }
            }
        case .text(let i):
            edit {
                if let v = look.font { refactor.texts[i].font = v }
                if let v = look.foreground { refactor.texts[i].color = v }
                refactor.lightSaveToFunction()
            }
        case .label: break
        }
    }

    /// Selects a box by id (Java `setSelectedFunction`).
    public func select(functionId: Int) {
        if let p = panels.first(where: { $0.function?.elementId == functionId }) {
            pressedPanel?.isFocused = false
            pressedPanel = p
            p.isFocused = true
            setActiveObject(.panel(p))
            changedNotify()
        }
    }

    /// Selects an arrow by sector id.
    public func select(sectorId: Int) {
        if let ps = paintSector(id: sectorId) {
            setActiveObject(.pin(ps.pin(0)))
            changedNotify()
        }
    }

    public func clearSelection() {
        pressedPanel?.isFocused = false
        pressedPanel = nil
        setActiveObject(nil)
        mouseSelection = nil
        changedNotify()
    }
}
