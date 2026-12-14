// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.elements.SectorRefactor (loading/saving
// of a diagram's arrows and texts, stub/tunnel creation, owner fixing), MovingArea page metrics.
//
// VISUAL: the interactive arrow drawing state machine (`createNewSector`, `changeSector`,
// `PerspectivePoint`, `setPoint`, `getX/getY`, undo points) depends on mouse state of MovingArea and
// is left to the Visual engineer, as is DFDS role creation inside `createPartIn` (commented out in Java).

import Foundation
import RamusCore

/// Java MovingArea page dimensions (`initSize`, `CLIENT_WIDTH/HEIGHT`, `TOP_PART_A`, ...).
public struct DiagramMetrics: Hashable {
    /// Java `MOVING_AREA_WIDTH/HEIGHT` (page incl. frame header/footer).
    public var movingAreaWidth: Double
    public var movingAreaHeight: Double
    /// Java `hPageCountSize`.
    public var horizontalPageCount: Int

    /// Java `D_MOVING_AREA_WIDTH/HEIGHT`.
    public static let defaultWidth = 800.0
    public static let defaultHeight = 555.0

    /// Java `initSize(String)`: "A4" (default), "A3", "A4x2", "A3x3"...
    public init(pageSize: String?) {
        var w = DiagramMetrics.defaultWidth, h = DiagramMetrics.defaultHeight
        var cnt = 1
        if let size = pageSize {
            if let i = size.firstIndex(of: "x"), let c = Int(size[size.index(after: i)...]) { cnt = c }
            if size.hasPrefix("A3") {
                h *= 2
                w *= 2 * Double(cnt)
            } else {
                w *= Double(cnt)
            }
        }
        movingAreaWidth = w
        movingAreaHeight = h
        horizontalPageCount = cnt
    }

    /// Java `TOP_PART_A` (frame header height; Java computed it from the default height).
    public var topPart: Double { DiagramMetrics.defaultHeight / 5 * 0.6 }
    /// Java `BOTTOM_PART_A`.
    public var bottomPart: Double { DiagramMetrics.defaultHeight / 5 * 0.4 }
    /// Java `CLIENT_WIDTH` = `getDoubleWidth()`: drawing area width (diagram coordinates).
    public var clientWidth: Double { movingAreaWidth }
    /// Java `CLIENT_HEIGHT` = `getDoubleHeight()`.
    public var clientHeight: Double { movingAreaHeight - topPart - bottomPart }
}

/// Replaces `MovingText` (free text label of a diagram) as a value type.
public struct DiagramText: Hashable {
    public var text: String
    public var bounds: FRectangle
    public var font: FontSpec?
    public var color: RGBA?

    public init(text: String, bounds: FRectangle, font: FontSpec?, color: RGBA?) {
        self.text = text
        self.bounds = bounds
        self.font = font
        self.color = color
    }
}

/// Java `SectorRefactor`: the arrows (`PaintSector`s) and free texts of one diagram (the
/// decomposition of `function`), loaded from / saved to the model.
public final class SectorRefactor {
    /// Java `BIN_VERSION`: current format of F_VISUAL_DATA (3 = points/properties/texts in attributes).
    public static let binVersion = 3
    public static let typeStart = 0
    public static let typeEnd = 1

    public let dataPlugin: NDataPlugin
    public private(set) var function: NFunction?
    public private(set) var sectors: [PaintSector] = []
    public var texts: [DiagramText] = []
    /// Format version of the loaded F_VISUAL_DATA (Java `loadVersion`).
    public private(set) var loadVersion = 0
    public var metrics: DiagramMetrics

    public init(dataPlugin: NDataPlugin, metrics: DiagramMetrics = DiagramMetrics(pageSize: "A4")) {
        self.dataPlugin = dataPlugin
        self.metrics = metrics
    }

    // MARK: load / save

    /// Java `loadFromFunction(Function, boolean save)`.
    public func loadFromFunction(_ function: NFunction?, save: Bool = false) {
        if save, let f = self.function { saveToFunction(f) }
        sectors.removeAll()
        texts.removeAll()
        self.function = function
        guard let function = function else { return }
        metrics = DiagramMetrics(pageSize: function.pageSize)
        function.clearSectorsBuffer()
        guard let bs = function.sectorData else { return }
        let loader = DataLoader(bs)
        let memory = MemoryData()
        let ver = loader.readInteger()
        loadVersion = ver
        if ver < 2 && ver > 0 {
            let n = loader.readInteger()
            for _ in 0..<max(0, n) {
                if loader.isAtEnd { break }
                if let s = PaintSector.loadOld(loader, memory: memory, dataPlugin: dataPlugin, refactor: self) {
                    addSector(s)
                }
            }
        } else {
            for sector in function.sectors {
                let ps = PaintSector.load(from: sector, memory: memory, refactor: self)
                if sector.createState == SectorCreateState.in {
                    createInPaintPart(sector)
                } else if sector.createState == SectorCreateState.out {
                    createOutPaintPart(sector)
                } else {
                    addSector(ps)
                }
            }
        }
        if ver >= 3 {
            loadTextsFromAttribute(function)
        } else {
            loadTextsFromStream(loader, memory)
        }
        var processed: [PaintSector] = []
        for s in sectors { s.createTexts(&processed) }
    }

    private func loadTextsFromAttribute(_ function: NFunction) {
        for label in function.textLabels {
            texts.append(DiagramText(text: label.text ?? "", bounds: label.bounds, font: label.font, color: label.rgba))
        }
    }

    private func loadTextsFromStream(_ loader: DataLoader, _ memory: MemoryData) {
        if loader.isAtEnd { return }
        let n = loader.readInteger()
        for _ in 0..<max(0, n) {
            if loader.isAtEnd { break }
            let font = loader.readFont(memory)
            let color = loader.readColor(memory)
            let bounds = loader.readFRectangle()
            let text = loader.readString() ?? ""
            texts.append(DiagramText(text: text, bounds: bounds, font: font, color: color))
        }
    }

    /// Java `saveTextLabels(Function)`.
    public func saveTextLabels(_ function: NFunction) {
        var labels: [TextLabelPersistent] = []
        for (i, t) in texts.enumerated() {
            let l = TextLabelPersistent()
            l.position = i
            l.text = t.text
            l.x = t.bounds.left
            l.y = t.bounds.top
            l.width = t.bounds.width
            l.height = t.bounds.height
            if let f = t.font {
                l.fontName = f.name
                l.fontStyle = f.style
                l.fontSize = f.size
            }
            l.color = t.color?.argb
            labels.append(l)
        }
        function.textLabels = labels
    }

    /// Java `getSectorData()`: saves every sector (points/properties) and returns the version header.
    public func sectorData() -> Data {
        let saver = DataSaver()
        saver.saveInteger(SectorRefactor.binVersion)
        for s in sectors { PaintSector.save(s, engine: dataPlugin.engine) }
        return saver.data
    }

    /// Java `getLightSectorData()`.
    public func lightSectorData() -> Data {
        let saver = DataSaver()
        saver.saveInteger(SectorRefactor.binVersion)
        return saver.data
    }

    /// Java `saveToFunction()`: saves and stamps revision dates.
    public func saveToFunction() {
        guard let f = function else { return }
        saveToFunction(f)
        f.systemRevDate = Date()
        f.revDate = Date()
    }

    /// Java `lightSaveToFunction()`.
    public func lightSaveToFunction() {
        if loadVersion < 2 {
            saveToFunction()
            return
        }
        guard let f = function else { return }
        lightSaveToFunction(f)
        f.systemRevDate = Date()
        f.revDate = Date()
    }

    /// Java `saveToFunction(Function)`: converts old-format diagrams to format 3.
    public func saveToFunction(_ function: NFunction) {
        function.sectorData = sectorData()
        saveTextLabels(function)
    }

    /// Java `lightSaveToFunction(Function)`.
    public func lightSaveToFunction(_ function: NFunction) {
        let data = lightSectorData()
        saveTextLabels(function)
        if function.sectorData == data { return }
        function.sectorData = data
    }

    // MARK: sector list

    /// Java `addSector(PaintSector)`.
    public func addSector(_ ps: PaintSector) {
        if ps.sector != nil {
            ps.refactor = self
            sectors.append(ps)
        }
    }

    /// Java `removeSector(PaintSector)` (by sector element id).
    public func removeSector(_ ps: PaintSector) {
        sectors.removeAll { $0.sector.elementId == ps.sector.elementId }
    }

    /// Java `getPaintSector(Sector)`.
    public func paintSector(for sector: NSector) -> PaintSector? { sectors.first { $0.sector == sector } }

    /// Java `getPaintSectorIndex(Sector)`.
    public func paintSectorIndex(for sector: NSector) -> Int { sectors.firstIndex { $0.sector == sector } ?? -1 }

    /// Java `getOppozite(PaintSector, Crosspoint)`.
    public func opposite(_ sector: PaintSector, _ point: NCrosspoint) -> [PaintSector] {
        let ss = point.opposite(sector.sector)
        return sectors.filter { s in ss.contains(s.sector) }
    }

    /// Java `getStreamedSectors(Sector, Crosspoint, HashSet, boolean)`.
    private func streamedSectors(_ sector: NSector, _ point: NCrosspoint?, _ v: inout [PaintSector], streamed: Bool) {
        guard let point = point else { return }
        let ss = point.opposite(sector)
        for s in sectors where ss.contains(s.sector) {
            if streamed {
                guard let st = sector.stream, NSector.equalsStreams(st, s.stream) else { continue }
            }
            if !v.contains(where: { $0 === s }) && s.function == sector.function {
                v.append(s)
                streamedSectors(s, &v)
            }
        }
    }

    /// Java `getStreamedSectors(PaintSector, HashSet)`: sectors of this diagram carrying the same
    /// stream as `sector` (they share one label).
    public func streamedSectors(_ sector: PaintSector, _ v: inout [PaintSector]) {
        streamedSectors(sector.sector, sector.startCrosspoint, &v, streamed: true)
        streamedSectors(sector.sector, sector.endCrosspoint, &v, streamed: true)
        if !v.contains(where: { $0 === sector }) { v.append(sector) }
    }

    /// Java `getConnectedOnFunction(HashSet)` for `sector`.
    public func connectedOnFunction(_ sector: PaintSector) -> [PaintSector] {
        var v: [PaintSector] = []
        streamedSectors(sector.sector, sector.startCrosspoint, &v, streamed: false)
        streamedSectors(sector.sector, sector.endCrosspoint, &v, streamed: false)
        return v
    }

    // MARK: repairs

    /// Java `fixNoNameBug()`: tunnel stubs inherit the stream of their parent-diagram counterpart.
    public func fixNoNameBug() {
        for ps in sectors {
            fixNoNameBug(ps.sector.start.crosspoint, ps.sector)
            fixNoNameBug(ps.sector.end.crosspoint, ps.sector)
        }
    }

    private func fixNoNameBug(_ crosspoint: NCrosspoint?, _ sector: NSector) {
        guard let c = crosspoint, c.isDLevel else { return }
        let opp = c.opposite(sector)
        if opp.count == 1 { sector.setThisStream(opp[0].stream) }
    }

    /// Java `updatePageSize(boolean, boolean, double, Function)`: rescales a diagram after a page
    /// size change.
    public func updatePageSize(updateFonts: Bool, updateZoom: Bool, percent: Double, function: NFunction) {
        if updateZoom { function.bounds = function.bounds.zoom(percent) }
        if updateFonts, let font = function.font {
            function.font = FontSpec(name: font.name, style: font.style, size: Int(Double(font.size) * percent))
        }
        if function.childCount == 0 { return }
        guard updateZoom else { return }
        loadFromFunction(function, save: false)
        var ordinates: [Ordinate] = []
        for ps in sectors {
            for p in ps.points {
                if !ordinates.contains(where: { $0 === p.xOrdinate }) { ordinates.append(p.xOrdinate) }
                if !ordinates.contains(where: { $0 === p.yOrdinate }) { ordinates.append(p.yOrdinate) }
            }
            if var l = ps.label {
                l.bounds = l.bounds.zoom(percent)
                ps.label = l
            }
            ps.font = FontSpec(name: ps.font.name, style: ps.font.style, size: Int(Double(ps.font.size) * percent))
            ps.saveVisual()
        }
        for o in ordinates { o.position = percent * o.position }
        for ps in sectors {
            let s = ps.sector!
            if s.end.borderType == Point.bottom { ps.endPoint.yOrdinate.position = metrics.clientHeight - 7 }
            else if s.start.borderType == Point.bottom { ps.startPoint.yOrdinate.position = metrics.clientHeight - 7 }
            if s.end.borderType == Point.top { ps.endPoint.yOrdinate.position = 7 }
            else if s.start.borderType == Point.top { ps.startPoint.yOrdinate.position = 7 }
            if s.end.borderType == Point.left { ps.endPoint.xOrdinate.position = 7 }
            else if s.start.borderType == Point.left { ps.startPoint.xOrdinate.position = 7 }
            if s.end.borderType == Point.right { ps.endPoint.xOrdinate.position = metrics.clientWidth - 7 }
            else if s.start.borderType == Point.right { ps.startPoint.xOrdinate.position = metrics.clientWidth - 7 }
        }
        saveToFunction()
    }

    // MARK: streams & owners (static helpers)

    /// Java `cloneStream(Stream, DataPlugin, Sector)`: named streams are shared; empty-named ones
    /// are copied (new stream with the same added rows).
    public static func cloneStream(_ stream: NStream?, _ dataPlugin: NDataPlugin) -> NStream? {
        guard let stream = stream else { return nil }
        if !stream.isEmptyName { return stream }
        guard let res = dataPlugin.createRow(parent: dataPlugin.baseStream, element: true) as? NStream else { return nil }
        res.setRows(stream.added)
        res.setEmptyName(true)
        return res
    }

    /// Java `fixOwners()` for the current function/sector (DFDS only).
    public func fixOwners(_ sector: NSector) {
        guard function?.decompositionType == DiagramType.dfds else { return }
        SectorRefactor.fixOwners(sector, dataPlugin)
    }

    /// Java `fixOwners(Sector, DataPlugin)`: recomputes DFDS role owners along an arrow.
    public static func fixOwners(_ sector: NSector, _ dataPlugin: NDataPlugin) {
        var visited = Set<Int>()
        fixEndOwners(sector, dataPlugin, &visited)
        visited.removeAll()
        fixStartOwners(sector, dataPlugin, &visited)
    }

    private static func fixEndOwners(_ sector: NSector, _ dp: NDataPlugin, _ visited: inout Set<Int>) {
        guard visited.insert(sector.elementId).inserted else { return }
        if let f = sector.start.function, f.type == FunctionType.dfdsRole { fillFromOwners(f, dp) }
        if let c = sector.end.crosspoint { for s in c.opposite(sector) { fixEndOwners(s, dp, &visited) } }
    }

    private static func fixStartOwners(_ sector: NSector, _ dp: NDataPlugin, _ visited: inout Set<Int>) {
        guard visited.insert(sector.elementId).inserted else { return }
        if let f = sector.end.function, f.type == FunctionType.dfdsRole { fillFromOwners(f, dp) }
        if let c = sector.start.crosspoint { for s in c.opposite(sector) { fixStartOwners(s, dp, &visited) } }
    }

    private static func fillFromOwners(_ function: NFunction, _ dp: NDataPlugin) {
        guard let par = function.parent as? NFunction else { return }
        var ends: [NSector] = []
        var starts: [NSector] = []
        for sector in par.sectors {
            if let c = sector.start.crosspoint, sector.start.function == function, c.isDLevel {
                starts.append(contentsOf: c.opposite(sector))
            }
            if let c = sector.end.crosspoint, sector.end.function == function, c.isDLevel {
                ends.append(contentsOf: c.opposite(sector))
            }
        }
        if ends.isEmpty && starts.isEmpty { return }
        var owners: [AbstractRow] = []
        var hasFunctionOwners = false
        var visited = Set<Int>()
        for s in starts { fillOwners(s, start: true, &owners, dp, &hasFunctionOwners, &visited) }
        visited.removeAll()
        for s in ends { fillOwners(s, start: false, &owners, dp, &hasFunctionOwners, &visited) }
        if !hasFunctionOwners && owners.isEmpty { return }
        if let stream = dp.findRow(globalId: function.link) as? NStream {
            stream.setRows(owners)
        } else if !owners.isEmpty, let stream = dp.createRow(parent: dp.baseStream, element: true) as? NStream {
            function.link = stream.elementId
            stream.setRows(owners)
        }
    }

    /// Java `fillStartFromOwners` / `fillEndFromOwners`.
    private static func fillOwners(_ sector: NSector, start: Bool, _ owners: inout [AbstractRow], _ dp: NDataPlugin,
                                   _ hasFunctionOwners: inout Bool, _ visited: inout Set<Int>) {
        guard visited.insert(sector.elementId).inserted else { return }
        let border = start ? sector.start! : sector.end!
        if let f2 = border.function {
            if f2.type != FunctionType.dfdsRole {
                if let row = f2.owner, !owners.contains(row) {
                    owners.append(row)
                    hasFunctionOwners = true
                }
            } else if let stream = dp.findRow(globalId: f2.link) as? NStream {
                for row in stream.added where !owners.contains(row) { owners.append(row) }
            }
        }
        if let c = border.crosspoint {
            for s in c.opposite(sector) { fillOwners(s, start: start, &owners, dp, &hasFunctionOwners, &visited) }
        }
    }

    /// Java `copyOwnersFrom(Function, DataPlugin)`: copies a function's owners to the DFDS roles
    /// connected to it.
    public static func copyOwnersFrom(_ function: NFunction, _ dp: NDataPlugin) {
        guard let par = function.parent as? NFunction else { return }
        var roles: [NFunction] = []
        var visited = Set<Int>()
        for sector in par.sectors {
            if sector.start.function == function || sector.end.function == function {
                visited.removeAll()
                self.roles(sector, towardEnd: true, &roles, &visited)
                visited.removeAll()
                self.roles(sector, towardEnd: false, &roles, &visited)
            }
        }
        let owners = (dp.findRow(globalId: function.link) as? NStream)?.added ?? []
        for f2 in roles {
            if let stream = dp.findRow(globalId: f2.link) as? NStream {
                stream.setRows(owners)
            } else if !owners.isEmpty, let stream = dp.createRow(parent: dp.baseStream, element: true) as? NStream {
                f2.link = stream.elementId
                stream.setRows(owners)
            }
        }
    }

    /// Java `getEndRoles` / `getStartRoles`.
    private static func roles(_ sector: NSector, towardEnd: Bool, _ roles: inout [NFunction], _ visited: inout Set<Int>) {
        guard visited.insert(sector.elementId).inserted else { return }
        for f in [sector.end.function, sector.start.function] {
            if let f = f, f.type == FunctionType.dfdsRole, !roles.contains(f) { roles.append(f) }
        }
        if let c = towardEnd ? sector.end.crosspoint : sector.start.crosspoint {
            for s in c.opposite(sector) { self.roles(s, towardEnd: towardEnd, &roles, &visited) }
        }
    }

    // MARK: tunnels / decomposition stubs

    /// Java `createSectorOnIn(PaintSector, boolean)`: creates the counterpart stub of a boundary or
    /// box-bound arrow end on the child (box side) or parent (frame side) diagram.
    @discardableResult
    public func createSectorOnIn(_ sector: PaintSector, start: Bool) -> NSector? {
        start ? createSectorOnIn(sector.startCrosspoint, sector.sector.start, sector, start: true)
              : createSectorOnIn(sector.endCrosspoint, sector.sector.end, sector, start: false)
    }

    /// Java `createSectorOnIn(Crosspoint, SectorBorder, PaintSector, boolean)`.
    @discardableResult
    public func createSectorOnIn(_ point: NCrosspoint?, _ border: NSectorBorder, _ sector: PaintSector, start: Bool) -> NSector? {
        var function = border.function
        var borderType = border.borderType
        if let f = function, f.type == FunctionType.dfdsRole {
            function = nil
            borderType = IDEF0Side.opposite(border.functionType)
        }
        let bPoint = start ? sector.startPoint : sector.endPoint
        // Java: pos is mapped through the bounds of the sector's function (`par`), as in Java.
        let pb = sector.function?.bounds ?? FRectangle()
        let s: NSector?
        if let function = function {
            let pos = (border.functionType == IDEF0Side.right || border.functionType == IDEF0Side.left)
                ? bPoint.y / metrics.clientHeight * pb.height + pb.y
                : bPoint.x / metrics.clientWidth * pb.width + pb.x
            s = createPartIn(point, function: function, borderType: border.functionType, inPos: pos, start: !start)
        } else {
            guard let f = self.function else { return nil }
            let pos = (borderType == IDEF0Side.right || borderType == IDEF0Side.left)
                ? bPoint.y / metrics.clientHeight * pb.height + pb.y
                : sector.startPoint.x / metrics.clientWidth * pb.width + pb.x
            s = createPartOut(point, function: f, functionType: borderType, outPos: pos, start: !start)
        }
        if let s = s {
            s.setStream(SectorRefactor.cloneStream(sector.sector.stream, dataPlugin), type: .children)
            s.storeData()
            s.visualAttributes = s.visualAttributes
        }
        return s
    }

    /// Java `createPartOut(...)`: a stub on the *parent* diagram leaving/entering box `function`.
    private func createPartOut(_ point: NCrosspoint?, function: NFunction, functionType: Int, outPos: Double, start: Bool) -> NSector? {
        guard functionType >= 0, let par = function.parent as? NFunction else { return nil }
        let sector = dataPlugin.createSector()
        sector.setFunction(par)
        let op = dataPlugin.createCrosspoint()
        if start {
            sector.start.setCrosspointA(point)
            sector.start.setFunctionA(function)
            sector.start.setFunctionTypeA(functionType)
            sector.end.setCrosspointA(op)
            sector.end.setBorderTypeA(functionType)
        } else {
            sector.end.setCrosspointA(point)
            sector.end.setFunctionA(function)
            sector.end.setFunctionTypeA(functionType)
            sector.start.setCrosspointA(op)
            sector.start.setBorderTypeA(functionType)
        }
        sector.start.commit()
        sector.end.commit()
        let parentMetrics = DiagramMetrics(pageSize: par.pageSize)
        PaintSector.save(outPaintPart(sector, pos: outPos, metrics: parentMetrics), engine: dataPlugin.engine)
        return sector
    }

    /// Java `createPartIn(...)`: a stub (create state IN) on the *child* diagram of `function`.
    @discardableResult
    public func createPartIn(_ point: NCrosspoint?, function: NFunction, borderType: Int, inPos: Double, start: Bool) -> NSector {
        let sector = dataPlugin.createSector()
        sector.setCreateState(SectorCreateState.in, pos: inPos)
        if start {
            sector.start.setBorderTypeA(borderType)
            sector.start.setCrosspointA(point)
            sector.start.commit()
        } else {
            sector.end.setBorderTypeA(borderType)
            sector.end.setCrosspointA(point)
            sector.end.commit()
        }
        sector.setFunction(function)
        PaintSector.save(inPaintPart(sector, position: inPos, metrics: DiagramMetrics(pageSize: function.pageSize)),
                         engine: dataPlugin.engine)
        return sector
    }

    /// Two collinear points of a frame stub (Java `createInPaintPart(Sector, double)` geometry).
    private func stubPoints(side: Int, position: Double, towardsFrame: Bool, metrics m: DiagramMetrics) -> (Point, Point) {
        let a = Point(), b = Point()
        let len = IDEF0Defaults.partSectorLength, space = IDEF0Defaults.partSpace
        var frame = 0.0, inner = 0.0
        switch side {
        case IDEF0Side.top:
            frame = space; inner = space + len
        case IDEF0Side.bottom:
            frame = m.clientHeight - space; inner = m.clientHeight - space - len
        case IDEF0Side.right:
            frame = m.clientWidth - space; inner = m.clientWidth - space - len
        default:
            frame = space; inner = space + len
        }
        if side == IDEF0Side.top || side == IDEF0Side.bottom {
            let o = Ordinate(type: Ordinate.typeX)
            o.position = position
            a.setXOrdinate(o); b.setXOrdinate(o)
            a.setYOrdinate(Ordinate(type: Ordinate.typeY)); b.setYOrdinate(Ordinate(type: Ordinate.typeY))
            a.y = towardsFrame ? inner : frame
            b.y = towardsFrame ? frame : inner
        } else {
            let o = Ordinate(type: Ordinate.typeY)
            o.position = position
            a.setYOrdinate(o); b.setYOrdinate(o)
            a.setXOrdinate(Ordinate(type: Ordinate.typeX)); b.setXOrdinate(Ordinate(type: Ordinate.typeX))
            a.x = towardsFrame ? inner : frame
            b.x = towardsFrame ? frame : inner
        }
        return (a, b)
    }

    /// Java `createInPaintPart(Sector, double)`.
    private func inPaintPart(_ sector: NSector, position: Double, metrics m: DiagramMetrics) -> PaintSector {
        let (a, b): (Point, Point)
        if sector.start.crosspoint == nil {
            (a, b) = stubPoints(side: sector.end.borderType, position: position, towardsFrame: true, metrics: m)
        } else {
            (a, b) = stubPoints(side: sector.start.borderType, position: position, towardsFrame: false, metrics: m)
        }
        return PaintSector(sector: sector, a: a, b: b, refactor: nil)
    }

    /// Java `getOutCoordinate(Function, FloatPoint, int)`.
    private func outCoordinate(_ function: NFunction?, _ inPoint: FloatPoint, _ side: Int, _ m: DiagramMetrics) -> FloatPoint {
        guard let b = function?.bounds else { return inPoint }
        func outPos(_ inPos: Double, _ outWidth: Double, _ outPos: Double, _ inWidth: Double) -> Double {
            outPos + outWidth * inPos / inWidth
        }
        switch side {
        case IDEF0Side.left: return FloatPoint(b.left, outPos(inPoint.y, b.height, b.top, m.clientHeight))
        case IDEF0Side.right: return FloatPoint(b.right, outPos(inPoint.y, b.height, b.top, m.clientHeight))
        case IDEF0Side.top: return FloatPoint(outPos(inPoint.x, b.width, b.left, m.clientWidth), b.top)
        default: return FloatPoint(outPos(inPoint.x, b.width, b.left, m.clientWidth), b.bottom)
        }
    }

    /// Java `createOutPaintPart(Sector, double)`: frame -> box (or box -> frame) straight stub.
    private func outPaintPart(_ sector: NSector, pos: Double, metrics m: DiagramMetrics) -> PaintSector {
        let a = Point(), b = Point()
        let space = IDEF0Defaults.partSpace
        let fromBorder = sector.start.type == SectorBorderType.border
        let side = fromBorder ? sector.start.borderType : sector.end.borderType
        let fn = fromBorder ? sector.end.function : sector.start.function
        let horizontalSide = side == IDEF0Side.left || side == IDEF0Side.right || (fromBorder && side != IDEF0Side.top && side != IDEF0Side.bottom)
        let effSide = (fromBorder && side != IDEF0Side.top && side != IDEF0Side.bottom && side != IDEF0Side.left) ? IDEF0Side.right : side
        let inP = horizontalSide ? FloatPoint(0, pos) : FloatPoint(pos, 0)
        let st = outCoordinate(fn, inP, effSide, m)
        let frame: Double
        switch effSide {
        case IDEF0Side.top: frame = space
        case IDEF0Side.bottom: frame = m.clientHeight - space
        case IDEF0Side.left: frame = space
        default: frame = m.clientWidth - space
        }
        let (framePoint, boxPoint) = fromBorder ? (a, b) : (b, a)
        if horizontalSide {
            let o = Ordinate(type: Ordinate.typeY)
            o.position = st.y
            a.setYOrdinate(o); b.setYOrdinate(o)
            a.setXOrdinate(Ordinate(type: Ordinate.typeX)); b.setXOrdinate(Ordinate(type: Ordinate.typeX))
            framePoint.x = frame
            boxPoint.x = st.x
        } else {
            let o = Ordinate(type: Ordinate.typeX)
            o.position = st.x
            a.setXOrdinate(o); b.setXOrdinate(o)
            a.setYOrdinate(Ordinate(type: Ordinate.typeY)); b.setYOrdinate(Ordinate(type: Ordinate.typeY))
            framePoint.y = frame
            boxPoint.y = st.y
        }
        return PaintSector(sector: sector, a: a, b: b, refactor: nil)
    }

    /// Java `createInPaintPart(Sector)` (load of a create-state IN sector).
    private func createInPaintPart(_ sector: NSector) {
        let opps = (sector.start.crosspoint == nil ? sector.end.crosspoint : sector.start.crosspoint)?.opposite(sector) ?? []
        if opps.isEmpty { return }
        addSector(inPaintPart(sector, position: sector.createPos, metrics: metrics))
    }

    /// Java `createOutPaintPart(Sector)` (load of a create-state OUT sector).
    private func createOutPaintPart(_ sector: NSector) {
        addSector(outPaintPart(sector, pos: sector.createPos, metrics: metrics))
    }
}
