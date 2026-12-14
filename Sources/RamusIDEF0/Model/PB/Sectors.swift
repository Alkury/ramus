// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.{Sector,Crosspoint} (interfaces),
// com.ramussoft.pb.data.{AbstractSector,AbstractCrosspoint,SectorBorder},
// com.ramussoft.pb.data.negine.{NSector,NSectorBorder,NCrosspoint}.
//
// Arrow topology: an IDEF0 arrow is a tree of *sectors* (segments) joined at *crosspoints*.
// Every sector belongs to one diagram (`function` = the decomposed box whose diagram it is drawn on)
// and has a `start` and an `end` border. A border is on a box side (`function` + `functionType`), on
// the diagram frame (`borderType`), and/or on a crosspoint shared with other sectors (branch/join,
// or a tunnel link between a parent and a child diagram: the same crosspoint id appears on both).

import Foundation
import RamusCore

// MARK: - Crosspoint

/// Java `AbstractCrosspoint` + `NCrosspoint`: a junction of sectors ("ins" end at it, "outs" start at it).
open class NCrosspoint: CustomStringConvertible {
    public let globalId: Int
    public private(set) var ins: [NSector] = []
    public private(set) var outs: [NSector] = []
    unowned let dataPlugin: NDataPlugin

    public init(dataPlugin: NDataPlugin, id: Int) {
        self.dataPlugin = dataPlugin
        self.globalId = id
    }

    /// Java `isCanAddOut()`.
    public var isCanAddOut: Bool {
        if ins.count == 1 && outs.count == 1 { return false }
        return type == CrosspointConstants.typeOneIn
    }

    /// Java `isCanAddIn()`.
    public var isCanAddIn: Bool {
        if ins.count == 1 && outs.count == 1 { return false }
        return type == CrosspointConstants.typeOneOut
    }

    /// Java `isDLevel()`: true if the crosspoint links sectors of *different* diagrams (a tunnel /
    /// decomposition link) or is dangling.
    public var isDLevel: Bool {
        if ins.isEmpty || outs.isEmpty { return true }
        var f: NFunction?
        for s in ins + outs {
            guard let sf = s.function else { return false }
            if f == nil || sf != f! {
                if f == nil { f = sf } else { return true }
            }
        }
        return false
    }

    /// Java `isOne(Sector)`.
    public func isOne(_ sector: NSector) -> Bool {
        isIn(sector) ? ins.count == 1 : outs.count == 1
    }

    /// Java `isRemoveable()`: a plain bend (1 in, 1 out on the same diagram) can be joined away.
    public var isRemoveable: Bool {
        guard ins.count == 1, outs.count == 1 else { return false }
        guard let a = ins[0].function, let b = outs[0].function else { return true }
        return a == b
    }

    /// Java `isChild(Sector)`.
    public func isChild(_ sector: NSector) -> Bool { isIn(sector) ? ins.count > 1 : outs.count > 1 }

    /// Java `copyVisulaToNewSector`.
    func copyVisualToNewSector(_ sector: NSector) {
        let from = outs.first ?? ins.first
        if let bs = from?.visualAttributes, !bs.isEmpty { sector.visualAttributes = bs }
    }

    /// Java `getSectors(Vector)`: ins then outs, without duplicates.
    public func sectors(into v: inout [NSector]) {
        for s in ins + outs where !v.contains(s) { v.append(s) }
    }

    public var allSectors: [NSector] {
        var v: [NSector] = []
        sectors(into: &v)
        return v
    }

    func removeData(_ sector: NSector) {
        if ins.contains(sector) { ins.removeAll { $0 == sector } }
        else if outs.contains(sector) { outs.removeAll { $0 == sector } }
    }

    /// Java `remove1(Sector)`: detaches a sector; may cascade-delete dangling tunnel stubs.
    public func remove1(_ sector: NSector) {
        let b = isDLevel
        removeData(sector)
        if b {
            if ins.isEmpty && outs.count == 1 {
                if outs[0].end.crosspoint == nil, outs[0].start.borderType >= 0 { outs[0].remove() }
            } else if ins.count == 1 && outs.isEmpty {
                if ins[0].start.crosspoint == nil {
                    if ins[0].end.borderType >= 0 {
                        ins[0].remove()
                    } else if let function = ins[0].end.function, function.type == FunctionType.dfdsRole {
                        function.remove()
                        ins[0].remove()
                    }
                }
            }
        }
        if ins.isEmpty && outs.isEmpty { dataPlugin.removeCrosspoint(self) }
    }

    /// Java `getType()`.
    public var type: Int { ins.count == 1 ? CrosspointConstants.typeOneIn : CrosspointConstants.typeOneOut }

    func addSector(_ array: [NSector], _ sector: NSector) -> [NSector] {
        if array.contains(where: { $0.elementId == sector.elementId }) { return array }
        return array + [sector]
    }

    /// Java `NCrosspoint.addXIn` (no visual copy; used while loading).
    func addXIn(_ sector: NSector) { ins = addSector(ins, sector) }
    /// Java `NCrosspoint.addXOut`.
    func addXOut(_ sector: NSector) { outs = addSector(outs, sector) }

    /// Java `NCrosspoint.addIn`.
    public func addIn(_ sector: NSector) {
        if !dataPlugin.isLoading { copyVisualToNewSector(sector) }
        ins = addSector(ins, sector)
    }

    /// Java `NCrosspoint.addOut`.
    public func addOut(_ sector: NSector) {
        if !dataPlugin.isLoading { copyVisualToNewSector(sector) }
        outs = addSector(outs, sector)
    }

    public func isIn(_ sector: NSector) -> Bool { ins.contains(sector) }
    public func isOut(_ sector: NSector) -> Bool { outs.contains(sector) }

    /// Java `getTunnelType(SectorBorderPersistent)`.
    public func tunnelType(_ sbp: SectorBorderPersistent) -> Int {
        if isDLevel {
            if !ins.isEmpty && !outs.isEmpty { return CrosspointConstants.tunnelNone }
            return sbp.tunnelSoft
        }
        return CrosspointConstants.tunnelNone
    }

    /// Java `getOppozite(Sector)`: the sectors on the other side of this crosspoint.
    public func opposite(_ sector: NSector) -> [NSector] {
        if isIn(sector) { return outs }
        if outs.contains(sector) { return ins }
        return []
    }

    /// Java `isTunnelSoft(SectorBorderPersistent)`.
    public func isTunnelSoft(_ sbp: SectorBorderPersistent) -> Bool {
        if !ins.isEmpty && !outs.isEmpty { return false }
        return sbp.tunnelSoft == CrosspointConstants.tunnelSoft || sbp.tunnelSoft == CrosspointConstants.tunnelSimpleSoft
    }

    /// Java `isOneInOut()`.
    public var isOneInOut: Bool { ins.count == 1 && outs.count == 1 }

    /// Java `NCrosspoint.getIn()/getOut()`.
    public var inSector: NSector? { ins.first }
    public var outSector: NSector? { outs.first }

    public var description: String { "ID: \(globalId) INS COUNT: \(ins.count) OUTS COUNT: \(outs.count)" }
}

// MARK: - Sector border

/// Java `NSectorBorder` (implements `SectorBorder`): one end of a sector.
public final class NSectorBorder {
    unowned let dataPlugin: NDataPlugin
    public let isStart: Bool
    public unowned let sector: NSector
    var cachedCrosspoint: NCrosspoint?
    private var cachedFunction: NFunction?

    init(dataPlugin: NDataPlugin, start: Bool, sector: NSector) {
        self.dataPlugin = dataPlugin
        self.isStart = start
        self.sector = sector
    }

    /// Java `updateCrospointInformation()` (registers the sector at its crosspoint).
    func updateCrosspointInformation() {
        cachedCrosspoint = nil
        guard let res = aCrosspoint() else { return }
        if res.isIn(sector) { return }
        if isStart { res.addXOut(sector) } else { res.addXIn(sector) }
    }

    /// Java `getType()` (`SectorBorderType`).
    public var type: Int {
        if borderType >= 0 { return SectorBorderType.border }
        if function != nil { return SectorBorderType.function }
        return SectorBorderType.spot
    }

    /// Java `getSbp()`: the stored border persistent (a fresh default one if none).
    public var sbp: SectorBorderPersistent { isStart ? sector.startP : sector.endP }

    /// Java `getBorderType()`: diagram-frame side (`IDEF0Side`) or -1.
    public var borderType: Int { sbp.borderType }
    /// Java `getFunctionType()`: side of the bound box (`IDEF0Side`) or -1.
    public var functionType: Int { sbp.functionType }
    /// Java `getTunnelSoft()`.
    public var tunnelSoft: Int { sbp.tunnelSoft }

    /// Java `setBorderTypeA` (no commit).
    public func setBorderTypeA(_ t: Int) { sbp.borderType = t }
    /// Java `setFunctionTypeA` (no commit).
    public func setFunctionTypeA(_ t: Int) { sbp.functionType = t }
    /// Java `setFunctionA` (no commit).
    public func setFunctionA(_ f: NFunction?) { sbp.function = f?.elementId ?? -1 }

    /// Java `setCrosspointA` (no commit): moves the sector from its old crosspoint to the new one.
    public func setCrosspointA(_ crosspoint: NCrosspoint?) {
        aCrosspoint()?.remove1(sector)
        if let c = crosspoint {
            if isStart { c.addOut(sector) } else { c.addIn(sector) }
        }
        sbp.crosspoint = crosspoint?.globalId ?? -1
    }

    /// Java `setTunnelSoft(int)` (commits).
    public func setTunnelSoft(_ t: Int) {
        sbp.tunnelSoft = t
        commit()
    }

    /// Java deprecated setters that commit immediately.
    public func setBorderType(_ t: Int) { setBorderTypeA(t); commit() }
    public func setFunctionType(_ t: Int) { setFunctionTypeA(t); commit() }
    public func setFunction(_ f: NFunction?) { setFunctionA(f); commit() }
    public func setCrosspoint(_ c: NCrosspoint?) { setCrosspointA(c); commit() }

    /// Java `commit()`: writes the border persistent.
    public func commit() {
        guard let a = isStart ? dataPlugin.sectorBorderStart : dataPlugin.sectorBorderEnd else { return }
        sector.setAttribute(a, sbp)
    }

    /// Java `getCrosspoint()`.
    public var crosspoint: NCrosspoint? { aCrosspoint() }

    /// Java `getFunction()`: the bound box, or nil.
    public var function: NFunction? { aFunction() }

    /// Java `getTunnelType()`.
    public var tunnelType: Int { crosspoint?.tunnelType(sbp) ?? CrosspointConstants.tunnelNone }

    func aCrosspoint() -> NCrosspoint? {
        let p = sbp
        if p.crosspoint < 0 { return nil }
        if let c = cachedCrosspoint, c.globalId == p.crosspoint { return c }
        let c = dataPlugin.findCrosspoint(globalId: p.crosspoint) ?? dataPlugin.createCrosspoint(id: p.crosspoint)
        cachedCrosspoint = c
        return c
    }

    func aFunction() -> NFunction? {
        let p = sbp
        if p.function < 0 { return nil }
        if let f = cachedFunction, f.elementId == p.function { return f }
        cachedFunction = dataPlugin.findRow(globalId: p.function) as? NFunction
        return cachedFunction
    }
}

// MARK: - Sector

/// Java `AbstractSector` + `NSector` (implements `Sector`): one arrow segment (element of F_SECTORS).
public final class NSector: Hashable, CustomStringConvertible {
    unowned let dataPlugin: NDataPlugin
    public let element: Element
    public private(set) var start: NSectorBorder!
    public private(set) var end: NSectorBorder!
    private weak var streamCache: NStream?
    private var startPCache: SectorBorderPersistent?
    private var endPCache: SectorBorderPersistent?
    private weak var functionCache: NFunction?
    private var rec = false
    private var rFP = false
    nonisolated(unsafe) private static var sRec = false

    init(dataPlugin: NDataPlugin, element: Element) {
        self.dataPlugin = dataPlugin
        self.element = element
        start = NSectorBorder(dataPlugin: dataPlugin, start: true, sector: self)
        end = NSectorBorder(dataPlugin: dataPlugin, start: false, sector: self)
        start.updateCrosspointInformation()
        end.updateCrosspointInformation()
    }

    public var engine: Engine { dataPlugin.engine }
    public var elementId: Int { element.id }
    /// Java `getGlobalId()`.
    public var globalId: GlobalId { GlobalId.create(elementId) }

    public static func == (a: NSector, b: NSector) -> Bool { a.element == b.element }
    public func hash(into hasher: inout Hasher) { hasher.combine(element) }

    // MARK: persisted state

    func attribute(_ a: Attribute?) -> Any? {
        guard let a = a else { return nil }
        return engine.attributeValue(element: element, attribute: a)
    }

    func setAttribute(_ a: Attribute?, _ value: Any?) {
        guard let a = a else { return }
        engine.setAttributeValue(element: element, attribute: a, value: value)
    }

    /// Java `getStartP()` (cached; replaced by attribute events).
    var startP: SectorBorderPersistent {
        if startPCache == nil {
            startPCache = (attribute(dataPlugin.sectorBorderStart) as? SectorBorderPersistent) ?? SectorBorderPersistent()
        }
        return startPCache!
    }

    var endP: SectorBorderPersistent {
        if endPCache == nil {
            endPCache = (attribute(dataPlugin.sectorBorderEnd) as? SectorBorderPersistent) ?? SectorBorderPersistent()
        }
        return endPCache!
    }

    func setStartP(_ p: SectorBorderPersistent) { startPCache = p }
    func setEndP(_ p: SectorBorderPersistent) { endPCache = p }

    /// Java `getSp()`: the SectorPersistent (default if none).
    var sp: SectorPersistent { (attribute(dataPlugin.sectorAttribute) as? SectorPersistent) ?? SectorPersistent() }

    /// Java `getCreateState()` (`SectorCreateState`).
    public var createState: Int { sp.createState }
    /// Java `getCreatePos()`.
    public var createPos: Double { sp.createPos }

    /// Java `setCreateState(int, double)`.
    public func setCreateState(_ state: Int, pos: Double) {
        let p = sp
        p.createState = state
        p.createPos = pos
        setAttribute(dataPlugin.sectorAttribute, p)
    }

    /// Java `getVisualAttributes()/setVisualAttributes()`: legacy stroke+font+colour blob.
    public var visualAttributes: Data {
        get { sp.visualAttributesData }
        set {
            let p = sp
            if p.visualAttributesData == newValue { return }
            p.visualAttributes = newValue
            setAttribute(dataPlugin.sectorAttribute, p)
        }
    }

    /// Java `getVisualState()`.
    public var visualState: SectorPersistent { sp }

    /// Java `setVisualState(SectorPersistent)`: copies the explicit stroke/font/colour fields and
    /// clears the legacy blob.
    public func setVisualState(_ state: SectorPersistent) {
        let p = sp
        p.strokeKind = state.strokeKind
        p.strokeWidth = state.strokeWidth
        p.strokeEndCap = state.strokeEndCap
        p.strokeLineJoin = state.strokeLineJoin
        p.strokeDashPhase = state.strokeDashPhase
        p.strokeMiterLimit = state.strokeMiterLimit
        p.strokeDash = state.strokeDash
        p.strokeType = state.strokeType
        p.fontName = state.fontName
        p.fontStyle = state.fontStyle
        p.fontSize = state.fontSize
        p.color = state.color
        p.visualAttributes = Data()
        setAttribute(dataPlugin.sectorAttribute, p)
    }

    /// Java `getAlternativeText()` ("" if none): label text overriding the stream name.
    public var alternativeText: String {
        get { sp.alternativeText ?? "" }
        set { setAlternativeText(newValue) }
    }

    /// Java `setAlternativeText(String)` (nil allowed).
    public func setAlternativeText(_ text: String?) {
        let p = sp
        p.alternativeText = text
        setAttribute(dataPlugin.sectorAttribute, p)
    }

    /// Java `isShowText()/setShowText()`.
    public var isShowText: Bool {
        get { sp.showText != 0 }
        set {
            let p = sp
            p.showText = newValue ? 1 : 0
            setAttribute(dataPlugin.sectorAttribute, p)
        }
    }

    /// Java `getTextAligment()/setTextAligment()`.
    public var textAligment: Int {
        get { sp.textAligment }
        set {
            let p = sp
            p.textAligment = newValue
            setAttribute(dataPlugin.sectorAttribute, p)
        }
    }

    /// Java `getSectorPointPersistents()/setSectorPointPersistents()` (format >= 2).
    public var sectorPointPersistents: [SectorPointPersistent] {
        get { (attribute(dataPlugin.sectorPointsAttribute) as? [SectorPointPersistent]) ?? [] }
        set { setAttribute(dataPlugin.sectorPointsAttribute, newValue) }
    }

    /// Java `getSectorProperties()/setSectorProperties()` (format >= 2).
    public var sectorProperties: SectorPropertiesPersistent {
        get { (attribute(dataPlugin.sectorPropertiesAttribute) as? SectorPropertiesPersistent) ?? SectorPropertiesPersistent() }
        set { setAttribute(dataPlugin.sectorPropertiesAttribute, newValue) }
    }

    // MARK: function / stream

    /// Java `getAFunction()`: the function whose diagram this sector is drawn on.
    func aFunction() -> NFunction? {
        guard let id = javaInt(attribute(dataPlugin.sectorFunction)) else { return nil }
        return dataPlugin.findRow(globalId: id) as? NFunction
    }

    /// Java `getFunction()`.
    public var function: NFunction? {
        if let f = functionCache { return f }
        functionCache = aFunction()
        return functionCache
    }

    /// Java `setFunction(Function)`.
    public func setFunction(_ function: NFunction) {
        aFunction()?.removeSectorFromBuffer(self)
        function.addSectorToBuffer(self)
        setAttribute(dataPlugin.sectorFunction, function.elementId)
        functionCache = function
    }

    /// Java `updateFunction()`.
    public func updateFunction() { function?.addSectorToBuffer(self) }

    /// Java `getAStream()`.
    func aStream() -> NStream? {
        guard let id = javaInt(attribute(dataPlugin.sectorStream)) else { return nil }
        if let s = streamCache, s.elementId == id { return s }
        streamCache = dataPlugin.findRow(globalId: id) as? NStream
        return streamCache
    }

    /// Java `getStream()`: the arrow name/data of this segment.
    public var stream: NStream? { aStream() }

    func setAStream(_ stream: NStream?) {
        if let s = stream {
            setAttribute(dataPlugin.sectorStream, s.elementId)
            streamCache = s
        } else {
            setAttribute(dataPlugin.sectorStream, nil)
            streamCache = nil
        }
    }

    /// Java `freeStreamValue()`.
    public func freeStreamValue() { streamCache = nil }

    /// Java `NSector.setThisStream`: sets the stream of this sector only (removing an orphaned
    /// empty-named previous stream).
    public func setThisStream(_ stream: NStream?) {
        if let old = aStream(), stream == nil || old != stream! {
            if old.isEmptyName { _ = dataPlugin.removeRow(old) }
        }
        setAStream(stream)
    }

    /// Java `getRows()`.
    public var rows: [AbstractRow] { stream?.added ?? [] }

    /// Java `getName()`: the stream name or the title of its added rows.
    public var name: String? {
        guard let s = stream else { return nil }
        return s.isEmptyName ? NStream.title(s.added) : s.name
    }

    public var description: String { aStream()?.description ?? "No stream" }

    /// Java `toDebugString()`.
    public var debugDescription: String {
        "ID: \(globalId), Start C: \(start.crosspoint.map { String($0.globalId) } ?? "null"), End C: \(end.crosspoint.map { String($0.globalId) } ?? "null")"
    }

    // MARK: removal

    /// Java `NSector.remove()`: deletes the element (events update the data plugin).
    public func remove() {
        if engine.element(withId: elementId) != nil { engine.deleteElement(id: element.id) }
    }

    /// Java `clearMe()`: detaches from crosspoints and the function's sector buffer.
    public func clearMe() {
        rMe(start)
        rMe(end)
        clearFunction()
    }

    public func clearFunction() { function?.removeSectorFromBuffer(self) }

    private func rMe(_ sb: NSectorBorder) {
        var c = sb.crosspoint
        if c == nil {
            c = sb.cachedCrosspoint
            sb.cachedCrosspoint = nil
        }
        c?.remove1(self)
    }

    /// Java `reload()` (no-op).
    public func reload() {}
    /// Java `storeData()` (no-op).
    public func storeData() {}

    // MARK: topology helpers (Java AbstractSector)

    func getChilds(_ point: NCrosspoint?, _ v: inout [NSector]) {
        guard let point = point, !point.isChild(self) else { return }
        for s in point.opposite(self) where !v.contains(s) { v.append(s) }
    }

    func getChilds(_ v: inout [NSector]) {
        getChilds(start.crosspoint, &v)
        getChilds(end.crosspoint, &v)
    }

    func getRecChilds(_ v: inout [NSector]) {
        if rec { return }
        rec = true
        let oLen = v.count
        getChilds(&v)
        let len = v.count
        for i in oLen..<len { v[i].getRecChilds(&v) }
        rec = false
    }

    func getParents(_ point: NCrosspoint?, _ v: inout [NSector]) {
        guard let point = point else { return }
        let s = point.opposite(self)
        if s.count != 1 { return }
        for e in s where !v.contains(e) { v.append(e) }
    }

    func getParents(_ v: inout [NSector]) {
        getParents(start.crosspoint, &v)
        getParents(end.crosspoint, &v)
    }

    func getRecParents(_ v: inout [NSector]) {
        if rec { return }
        rec = true
        let oLen = v.count
        getParents(&v)
        let len = v.count
        for i in oLen..<len { v[i].getRecParents(&v) }
        rec = false
    }

    private func streamedSectors(_ point: NCrosspoint?, _ v: inout [NSector]) {
        guard let point = point else { return }
        let oLen = v.count
        point.sectors(into: &v)
        var r: [NSector] = []
        for i in oLen..<v.count {
            let s = v[i]
            if s.function != function || s.stream == nil || s.stream != stream { r.append(s) }
        }
        v.removeAll { r.contains($0) }
    }

    /// Java `getStreamedSectors(Vector)`: sectors on the same diagram carrying the same stream.
    public func getStreamedSectors(_ v: inout [NSector]) {
        if rec { return }
        rec = true
        let oLen = v.count
        streamedSectors(start.crosspoint, &v)
        streamedSectors(end.crosspoint, &v)
        let len = v.count
        if oLen < len { for i in oLen..<len { v[i].getStreamedSectors(&v) } }
        rec = false
    }

    private func connected(_ point: NCrosspoint?, _ v: inout [NSector]) { point?.sectors(into: &v) }

    /// Java `getConnected(Vector)`: every sector reachable through crosspoints (all diagrams).
    public func getConnected(_ v: inout [NSector]) {
        if rec { return }
        rec = true
        let oLen = v.count
        connected(start.crosspoint, &v)
        connected(end.crosspoint, &v)
        let len = v.count
        if oLen < len { for i in oLen..<len { v[i].getConnected(&v) } }
        rec = false
    }

    private func getConnectedOnFunction(_ crosspoint: NCrosspoint?, _ v: inout [NSector]) {
        guard let crosspoint = crosspoint else { return }
        let oLen = v.count
        for s in crosspoint.allSectors where s.function == function && !v.contains(s) { v.append(s) }
        let len = v.count
        if oLen < len { for i in oLen..<len { v[i].getConnectedOnFunction(&v) } }
    }

    private func getConnectedOnFunction(_ v: inout [NSector]) {
        if rec { return }
        rec = true
        getConnectedOnFunction(start.crosspoint, &v)
        getConnectedOnFunction(end.crosspoint, &v)
        rec = false
    }

    /// Java `isConnectedOnFunction(Sector)`.
    public func isConnectedOnFunction(_ sector: NSector) -> Bool {
        var v: [NSector] = []
        getConnectedOnFunction(&v)
        return v.contains(sector)
    }

    /// Java `afterCreate()`.
    public func afterCreate() {
        var v: [NSector] = []
        getParents(&v)
        for s in v { if let st = s.stream { setStream(st, type: .children) } }
    }

    // MARK: split / join

    /// Java `splitStream(Stream)`.
    func splitStream(_ stream: NStream?) -> NStream? {
        guard let stream = stream else { return nil }
        if !stream.isEmptyName { return stream }
        let res = dataPlugin.createRow(parent: dataPlugin.baseStream, element: true) as? NStream
        res?.setRows(stream.added)
        return res
    }

    /// Java `splitSector()`: splits at the end: creates a new sector that takes over this one's end;
    /// both are joined at a new crosspoint. Returns the new (second) sector.
    public func splitSector() -> NSector {
        let sector = dataPlugin.createSector()
        sector.end.setCrosspointA(end.crosspoint)
        sector.end.setFunctionA(end.function)
        sector.end.setFunctionTypeA(end.functionType)
        sector.end.setBorderTypeA(end.borderType)
        sector.end.commit()
        end.setFunctionA(nil)
        end.setFunctionTypeA(-1)
        end.setBorderTypeA(-1)
        let crosspoint = dataPlugin.createCrosspoint()
        sector.start.setCrosspointA(crosspoint)
        sector.start.commit()
        end.setCrosspointA(crosspoint)
        end.commit()
        if let f = function { sector.setFunction(f) }
        if let my = stream { sector.setThisStream(splitStream(my)) }
        sector.visualAttributes = visualAttributes
        return sector
    }

    /// Java `joinSector(Sector)`: appends `sector` (which must start where this one ends) and
    /// deletes it.
    public func joinSector(_ sector: NSector) {
        if sector.end.crosspoint != nil {
            end.setBorderTypeA(sector.end.borderType)
            end.setFunctionA(sector.end.function)
            end.setFunctionTypeA(sector.end.functionType)
        }
        end.setCrosspointA(sector.end.crosspoint)
        end.commit()
        if !sector.alternativeText.isEmpty { setAlternativeText(sector.alternativeText) }
        isShowText = true
        if let s = sector.stream, s.isEmptyName { s.remove() }
        sector.remove()
        if let s = stream { setRows(s.added) }
    }

    /// Java `copyVisual(int)`: copies the visual blob to all connected sectors.
    public func copyVisual(_ type: Int) {
        var v: [NSector] = []
        getConnected(&v)
        let bs = visualAttributes
        for s in v { s.visualAttributes = bs }
    }

    // MARK: stream propagation (Java AbstractSector.setStream & co.)

    /// Java `setStream(Stream, ReplaceStreamType)`: assigns a stream and propagates it to the
    /// connected sectors according to `type`.
    public func setStream(_ stream: NStream?, type: ReplaceStreamType) {
        if dataPlugin.isLoading {
            setThisStream(stream)
            return
        }
        if NSector.sRec { return }
        guard !rec, let stream = stream else { return }
        NSector.sRec = true
        var v: [NSector] = []
        if !stream.isEmptyName {
            v.append(self)
            getNullStreamedSectors(&v)
            addPart(&v, start.crosspoint)
            addPart(&v, end.crosspoint)
            switch type {
            case .simple:
                getStreamChilds(&v)
                var i = v.count - 1
                while i >= 0 { v[i].getStreamChilds(&v); i -= 1 }
            case .children:
                var i = v.count - 1
                while i >= 0 { v[i].getRecEndChilds(&v); i -= 1 }
            case .all:
                var i = v.count - 1
                while i >= 0 { v[i].getConnected(&v); i -= 1 }
            }
            for s in v { s.setThisStream(stream) }
        } else {
            getStreamChilds(&v)
            addPart(&v, start.crosspoint)
            addPart(&v, end.crosspoint)
            for s in v { setPersonalStream(s, stream) }
        }
        v.removeAll()
        getConnected(&v)
        let rows = stream.added
        for s in v {
            guard let ss = s.stream else { continue }
            var rows2 = ss.added
            var changed = false
            for i in 0..<rows2.count {
                for r in rows where r.elementId == rows2[i].elementId {
                    rows2[i] = r
                    changed = true
                }
            }
            if changed {
                ss.addRows(rows2)
                ss.saveAdded()
            }
        }
        setThisStream(stream)
        NSector.sRec = false
    }

    private func getRecEndChilds(_ v: inout [NSector]) {
        if rec { return }
        rec = true
        let oLen = v.count
        getChilds(end.crosspoint, &v)
        let len = v.count
        if oLen < len { for i in oLen..<len { v[i].getRecEndChilds(&v) } }
        rec = false
    }

    private func getNullStreamedSectors(_ v: inout [NSector]) {
        if rec { return }
        rec = true
        defer { rec = false }
        if stream == nil {
            if !v.contains(self) { v.append(self) }
        } else {
            return
        }
        let oLen = v.count
        nullStreamed(start.crosspoint, &v)
        nullStreamed(end.crosspoint, &v)
        let len = v.count
        if oLen < len { for i in oLen..<len { v[i].getNullStreamedSectors(&v) } }
    }

    private func nullStreamed(_ crosspoint: NCrosspoint?, _ v: inout [NSector]) {
        guard let c = crosspoint else { return }
        for s in c.ins { s.getNullStreamedSectors(&v) }
        for s in c.outs { s.getNullStreamedSectors(&v) }
    }

    private func setPersonalStream(_ s: NSector, _ stream: NStream) {
        if let st = s.stream, st.isEmptyName {
            st.setRows(stream.added)
        } else {
            s.setThisStream(SectorRefactor.cloneStream(stream, dataPlugin))
        }
    }

    private func addPart(_ v: inout [NSector], _ crosspoint: NCrosspoint?) {
        guard let c = crosspoint else { return }
        let op = c.opposite(self)
        if op.count == 1, function != op[0].function, !v.contains(op[0]) { v.append(op[0]) }
    }

    private func getStreamChilds(_ v: inout [NSector]) {
        let stream = self.stream
        var n: [NSector] = []
        getChilds(start.crosspoint, &n)
        getChilds(end.crosspoint, &n)
        for s in n {
            if (s.stream == nil || (stream != nil && stream! == s.stream!)) && !v.contains(s) {
                v.append(s)
                s.getStreamChilds(&v)
            }
        }
    }

    /// Java `removeFromParent(Row[], boolean)`.
    func removeFromParent(_ rowsIn: [AbstractRow], start isStart: Bool) {
        var rows = rowsIn
        var v: [NSector] = []
        if isStart { getParents(start.crosspoint, &v) } else { getParents(end.crosspoint, &v) }
        for s in v {
            guard let ps = s.stream else { continue }
            var v1: [NSector] = []
            if s.start.borderType < 0 && !isStart { s.getChilds(s.start.crosspoint, &v1) }
            if s.end.borderType < 0 && isStart { s.getChilds(s.end.crosspoint, &v1) }
            for s1 in v1 where s1 != self {
                if let st = s1.stream {
                    let rs = st.added
                    rows = RowFactory.removeRows(rows, rs)
                    let add = RowFactory.removeRows(rs, ps.added)
                    if !add.isEmpty { ps.addRows(add) }
                }
            }
            if !rows.isEmpty {
                ps.removeRows(rows)
                s.removeFromParent(rows, start: isStart)
            }
        }
    }

    /// Java `removeFromParent(Row[])`.
    public func removeFromParent(_ rows: [AbstractRow]) {
        if rFP || rows.isEmpty { return }
        rFP = true
        removeFromParent(rows, start: true)
        removeFromParent(rows, start: false)
        rFP = false
    }

    /// Java `setRows(Row[])`: sets the added rows of this arrow and propagates them to the parent
    /// sectors' streams.
    public func setRows(_ rows: [AbstractRow]) {
        NSector.sRec = true
        if let s = stream {
            let dels = RowFactory.removeRows(s.added, rows)
            if !dels.isEmpty { removeFromParent(dels) }
            s.setRows(rows)
        }
        var v: [NSector] = []
        getRecParents(&v)
        var streams: [NStream] = []
        for s in v { if let st = s.stream, !streams.contains(st) { streams.append(st) } }
        for st in streams { st.addRows(rows) }
        for s in v where s.stream == nil {
            if let st = dataPlugin.createRow(parent: dataPlugin.baseStream, element: true) as? NStream {
                st.addRows(rows)
                s.setThisStream(st)
            }
        }
        NSector.sRec = false
    }

    /// Java `loadRowAttributes(Sector, boolean)` (empty in Java apart from a null check).
    public func loadRowAttributes(_ sector: NSector, start: Bool) {}

    /// Java `AbstractSector.equalsStreams(Stream, Stream)`.
    public static func equalsStreams(_ s1: NStream, _ s2: NStream?) -> Bool {
        guard let s2 = s2 else { return false }
        if s1 == s2 { return true }
        if s1.isEmptyName && s2.isEmptyName {
            return s1.added.elementsEqual(s2.added, by: { $0 == $1 })
        }
        return false
    }
}
