// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.DataPlugin (interface),
// com.ramussoft.pb.data.AbstractDataPlugin, com.ramussoft.pb.data.negine.NDataPlugin.
//
// Not ported (GUI / file-exchange features of the Java interface): createParalel / loadFromParalel
// (ModelParaleler + Swing dialogs), refresh(GUIFramework), exportToIDL / importFromIDL
// (IDLExporter / IDLImporter), saveToFile / loadFromFile / updateFile (no-ops in NDataPlugin),
// user management (no-ops), named-data temp-file bookkeeping (Java tmp files).

import Foundation
import RamusCore

/// Java `com.ramussoft.pb.DataPlugin` (the non-GUI part). Two implementations: the shared
/// `NDataPlugin` (one per engine) and `ModelDataPlugin` (one per IDEF0 model, Java's dynamic proxy
/// created by `NDataPluginFactory`). UI code should obtain a `ModelDataPlugin` via
/// `NDataPluginFactory.dataPlugin(baseFunction:engine:accessRules:)`.
public protocol DataPlugin: AnyObject {
    var engine: Engine { get }
    var accessRules: AccessRules { get }
    /// The shared engine-backed implementation.
    var nDataPlugin: NDataPlugin { get }

    /// Java `getChilds(Row, boolean)`.
    func childs(of parent: AbstractRow?, element: Bool) -> [AbstractRow]
    /// Java `getRecChilds(Row, boolean)`.
    func recChilds(of parent: AbstractRow?, element: Bool) -> [AbstractRow]
    /// Java `createRow(Row, boolean)`.
    func createRow(parent: AbstractRow?, element: Bool) -> AbstractRow?
    /// Java `createFunction(Function activeFunction, int type)`.
    func createFunction(parent: NFunction, type: Int) -> NFunction?
    /// Java `getBaseFunction()`: the model root (nil for the shared NDataPlugin).
    var baseFunction: NFunction? { get }
    /// Java `getBaseFunctionQualifier()`.
    var baseFunctionQualifier: Qualifier? { get }
    var baseStream: NStream { get }
    /// Java `getProjectOptions()/setProjectOptions()` (model plugins only).
    var projectOptions: ProjectOptions? { get set }
    var isReadOnly: Bool { get }
}

/// Java `AbstractDataPlugin` + `NDataPlugin`: the engine-backed pb data layer shared by all models of
/// one engine (stored as engine plugin property ("IDEF0", "DataPlugin")).
public final class NDataPlugin: DataPlugin {
    /// Java `FILE_VERSION`.
    public static let fileVersion = 26
    /// Java `AbstractDataPlugin.PROPERTIES` stream path.
    public static let propertiesPath = "/properties/idef0.xml"

    public let engine: Engine
    private var rules: AccessRules?

    public let sectorBorderStart: Attribute?
    public let sectorBorderEnd: Attribute?
    public let addedRows: Attribute?
    public let sectorAttribute: Attribute?
    public let sectorFunction: Attribute?
    public let sectorStream: Attribute?
    public let sectorPointsAttribute: Attribute?
    public let sectorPropertiesAttribute: Attribute?
    private let functionAttributes: [Attribute?]
    private let qualifierIdAttribute: Attribute?
    private let streams: Qualifier?
    private let sectorsQualifier: Qualifier?

    /// Java `crosspoints`.
    public private(set) var crosspoints: [Int: NCrosspoint] = [:]
    /// Java `sectorsRowSet` (element id -> sector).
    public private(set) var sectorHash: [Int: NSector] = [:]
    private var rowSets: [Int: HierarchicalRowSet] = [:]
    /// Java `qualifiers` row set (classificator rows), nil without the Core standard plugin.
    public private(set) var qualifiersRowSet: HierarchicalRowSet?
    public private(set) var streamsRowSet: HierarchicalRowSet!
    private var properties: [String: String]?
    /// Java `loading` flag.
    public var isLoading = false
    private var listener: SectorsListener?

    public var nDataPlugin: NDataPlugin { self }

    /// Java `NDataPlugin(Engine, AccessRules)`.
    public init(engine: Engine, accessRules: AccessRules?) {
        self.engine = engine
        self.rules = accessRules
        functionAttributes = NFunction.properties.map { IDEF0Plugin.attribute(engine, $0) }
        qualifierIdAttribute = CoreAttributesBridge.attributeQualifierId(engine)
        addedRows = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_STREAM_ADDED)
        sectorFunction = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_SECTOR_FUNCTION)
        sectorStream = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_SECTOR_STREAM)
        sectorAttribute = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_SECTOR_ATTRIBUTE)
        sectorPointsAttribute = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_SECTOR_POINTS)
        sectorPropertiesAttribute = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_SECTOR_PROPERTIES)
        sectorBorderStart = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_SECTOR_BORDER_START)
        sectorBorderEnd = IDEF0Plugin.attribute(engine, IDEF0Plugin.F_SECTOR_BORDER_END)
        sectorsQualifier = IDEF0Plugin.baseSectorQualifier(engine)
        streams = IDEF0Plugin.baseStreamQualifier(engine)

        if let q = CoreAttributesBridge.qualifiersQualifier(engine) {
            qualifiersRowSet = HierarchicalRowSet(engine: engine, qualifier: q, attributes: q.attributes,
                                                  creator: { [unowned self] element, rs, attrs, objs in
                                                      let row = NRow(dataPlugin: self, element: element, rowSet: rs,
                                                                     attributes: attrs, objects: objs)
                                                      row.isElementRow = false
                                                      return row
                                                  })
        }
        if let streams = streams {
            streamsRowSet = StreamsRowSet(engine: engine, qualifier: streams, attributes: streams.systemAttributes,
                                          dataPlugin: self)
        }
        loadSectors()
        let l = SectorsListener(self)
        listener = l
        engine.addElementListener(l, qualifier: sectorsQualifier)
        engine.addElementAttributeListener(l, qualifier: sectorsQualifier)
    }

    /// Java `getAccessRules()`.
    public var accessRules: AccessRules {
        if rules == nil { rules = AllowAllAccessRules() }
        return rules!
    }

    public var baseStream: NStream { streamsRowSet.root as! NStream }
    var baseStreamIfLoaded: NStream? { streamsRowSet?.root as? NStream }
    public var baseFunction: NFunction? { nil }
    public var baseFunctionQualifier: Qualifier? { nil }
    public var projectOptions: ProjectOptions? {
        get { nil }
        set {}
    }
    public var isReadOnly: Bool { false }

    /// Java `getFunctionAttribute(int)`.
    func functionAttribute(_ i: Int) -> Attribute? { functionAttributes[i] }

    // MARK: sectors

    private func loadSectors() {
        guard let q = sectorsQualifier else { return }
        for element in engine.elements(qualifierId: q.id).sorted(by: { $0.id < $1.id }) {
            sectorHash[element.id] = NSector(dataPlugin: self, element: element)
        }
    }

    fileprivate func sectorCreated(_ element: Element) {
        sectorHash[element.id] = NSector(dataPlugin: self, element: element)
    }

    fileprivate func sectorDeleted(_ element: Element) {
        // Java only dropped the sector from the hash; also drop it from its function's sector buffer.
        if let s = sectorHash.removeValue(forKey: element.id) { s.clearFunction() }
    }

    /// Java `crosspointsListener`.
    fileprivate func sectorAttributeChanged(_ event: AttributeEvent) {
        guard let a = event.attribute, let e = event.element else { return }
        let isStart = sectorBorderStart.map { $0 == a } ?? false
        let isEnd = sectorBorderEnd.map { $0 == a } ?? false
        guard isStart || isEnd, let sector = sectorHash[e.id],
              let sbp = event.newValue as? SectorBorderPersistent else { return }
        if isStart { sector.setStartP(sbp) } else { sector.setEndP(sbp) }
        if sbp.crosspoint < 0 { return }
        var crosspoint = crosspoints[sbp.crosspoint]
        if crosspoint == nil {
            crosspoint = NCrosspoint(dataPlugin: self, id: sbp.crosspoint)
            crosspoints[sbp.crosspoint] = crosspoint
        }
        if isStart {
            crosspoint!.addXOut(sector)
            sector.start.cachedCrosspoint = crosspoint
        } else {
            crosspoint!.addXIn(sector)
            sector.end.cachedCrosspoint = crosspoint
        }
    }

    /// Java `createSector()`.
    @discardableResult
    public func createSector() -> NSector {
        let element = engine.createElement(qualifierId: sectorsQualifier!.id)
        if let s = sectorHash[element.id] { return s }
        let s = NSector(dataPlugin: self, element: element)
        sectorHash[element.id] = s
        return s
    }

    /// Java `getSectors(Function)`: sectors drawn on `function`'s diagram (by element id).
    public func sectors(of function: NFunction) -> [NSector] {
        sectorHash.keys.sorted().compactMap { sectorHash[$0] }.filter { $0.function == function }
    }

    /// Java `getAllSectors()`.
    public var allSectors: [NSector] { sectorHash.keys.sorted().compactMap { sectorHash[$0] } }

    /// Java `findSectorByGlobalId`.
    public func findSector(globalId id: Int) -> NSector? { sectorHash[id] }
    public func findSector(globalId: GlobalId) -> NSector? { sectorHash[globalId.localId] }

    // MARK: crosspoints

    /// Java `createCrosspoint()`: next id from the crosspoint sequence.
    @discardableResult
    public func createCrosspoint() -> NCrosspoint { createCrosspoint(id: IDEF0Plugin.nextCrosspointId(engine)) }

    /// Java `createCrosspoint(long)`.
    @discardableResult
    public func createCrosspoint(id: Int) -> NCrosspoint {
        let c = NCrosspoint(dataPlugin: self, id: id)
        crosspoints[id] = c
        return c
    }

    /// Java `findCrosspointByGlobalId`.
    public func findCrosspoint(globalId: Int) -> NCrosspoint? { crosspoints[globalId] }

    /// Java `removeCrosspoint`.
    public func removeCrosspoint(_ c: NCrosspoint) { crosspoints.removeValue(forKey: c.globalId) }

    // MARK: rows

    /// Java `getRowSet(long)`: the row set of a qualifier (function row sets for IDEF0 models).
    public func rowSet(_ id: Int) -> HierarchicalRowSet? {
        if let res = rowSets[id] { return res }
        guard let qualifier = engine.qualifier(withId: id) else { return nil }
        let res: HierarchicalRowSet
        if IDEF0Plugin.isFunction(qualifier) {
            let list = qualifier.systemAttributes + qualifier.attributes
            let baseFunctions = IDEF0Plugin.baseFunctions(engine)
            res = HierarchicalRowSet(engine: engine, qualifier: qualifier, attributes: list,
                                     creator: { [unowned self] element, rs, attrs, objs in
                if let element = element {
                    let f = NFunction(dataPlugin: self, element: element, rowSet: rs, attributes: attrs, objects: objs)
                    if let bf = baseFunctions, id == bf.id {
                        f.qualifierIdProvider = { [unowned self] f in
                            f.element.flatMap { IDEF0Plugin.baseQualifierId(self.engine, element: $0) } ?? id
                        }
                    } else {
                        f.qualifierIdProvider = { _ in id }
                    }
                    return f
                }
                return NBaseFunction(dataPlugin: self, element: IDEF0Plugin.findElementForBaseFunction(id, engine: self.engine),
                                     rowSet: rs, attributes: attrs, objects: objs, model: qualifier)
            })
        } else {
            res = HierarchicalRowSet(engine: engine, qualifier: qualifier, attributes: qualifier.attributes,
                                     creator: { [unowned self] element, rs, attrs, objs in
                let row = NRow(dataPlugin: self, element: element, rowSet: rs, attributes: attrs, objects: objs)
                row.isElementRow = true
                return row
            })
        }
        rowSets[id] = res
        return res
    }

    /// Java `getNBaseFunction(long)`: the root function of model `id`.
    public func baseFunction(ofModel id: Int) -> NFunction? { rowSet(id)?.root as? NFunction }

    private func findRowSet(byRowId id: Int) -> HierarchicalRowSet? {
        if let q = qualifiersRowSet, q.findRow(id) != nil { return q }
        let qId = engine.qualifierId(forElement: id)
        if let s = streamsRowSet, qId == s.qualifier.id { return s }
        if qId >= 0 { return rowSet(qId) }
        return nil
    }

    /// Java `findRowByGlobalId(long)`.
    public func findRow(globalId elementId: Int) -> AbstractRow? {
        if elementId == -1 { return nil }
        return findRowSet(byRowId: elementId)?.findRow(elementId) as? AbstractRow
    }

    /// Java `findRowByGlobalId(GlobalId)`.
    public func findRow(globalId: GlobalId) -> AbstractRow? { findRow(globalId: globalId.localId) }

    /// Java `findRowByName(String)` (classificator rows).
    public func findRow(named name: String) -> AbstractRow? {
        qualifiersRowSet?.allRows().first { $0.name == name } as? AbstractRow
    }

    /// Java `createRow(Row parent, boolean element, GlobalId)`.
    public func createRow(parent: AbstractRow?, element: Bool) -> AbstractRow? {
        if parent is NStream { return streamsRowSet.createRow(parent: baseStream) as? AbstractRow }
        precondition(!(parent is NFunction), "Method can not be called to create functions!")
        if !element { return qualifiersRowSet?.createRow(parent: parent) as? AbstractRow }
        guard let parent = parent else { return nil }
        if let row = qualifiersRowSet?.findRow(parent.elementId), let qa = qualifierIdAttribute,
           let qId = javaInt(engine.attributeValue(element: row.element, attribute: qa)) {
            return rowSet(qId)?.createRow(parent: parent) as? AbstractRow
        }
        return findRowSet(byRowId: parent.elementId)?.createRow(parent: parent) as? AbstractRow
    }

    public func createFunction(parent: NFunction, type: Int) -> NFunction? {
        preconditionFailure("Cannot call method directly")
    }

    /// Java `createStaticRow(int)`.
    public func createStaticRow(_ id: Int) -> AbstractRow? { createRow(parent: nil, element: false) }

    /// Java `removeRow(Row)`.
    @discardableResult
    public func removeRow(_ row: AbstractRow) -> Bool { row.remove() }

    /// Java `setParent(Row, Row)`.
    public func setParent(_ row: AbstractRow, _ parent: AbstractRow) { row.setParentRow(parent) }

    private func replaceParent(_ row: AbstractRow, element: Bool) -> HierarchicalRow {
        if !row.isElement && element && !(row is NStream) && !(row is NFunction),
           let qa = qualifierIdAttribute, let id = javaInt(row.attributeValue(qa)), let rs = rowSet(id) {
            return rs.root
        }
        return row
    }

    /// Java `getChilds(Row, boolean)`.
    public func childs(of row: AbstractRow?, element: Bool) -> [AbstractRow] {
        guard let row = row else {
            guard let q = qualifiersRowSet else { return [] }
            return q.allRows().compactMap { $0 as? AbstractRow }
                .filter { $0.isElement == element && $0.parent === q.root }
        }
        let r = replaceParent(row, element: element)
        return r.children.compactMap { $0 as? AbstractRow }.filter { $0.isElement == element }
    }

    /// Java `getRecChilds(Row, boolean)`.
    public func recChilds(of parent: AbstractRow?, element: Bool) -> [AbstractRow] {
        var res: [AbstractRow] = []
        func rec(_ row: AbstractRow?) {
            for r in childs(of: row, element: element) {
                res.append(r)
                rec(r)
            }
        }
        rec(parent)
        return res
    }

    /// Java `getRecChildren(Qualifier)`.
    public func recChildren(_ qualifier: Qualifier) -> [AbstractRow] {
        rowSet(qualifier.id)?.allRows().compactMap { $0 as? AbstractRow } ?? []
    }

    /// Java `isParent(Row row, Row parent)`.
    public func isParent(_ row: AbstractRow?, _ parent: AbstractRow?) -> Bool {
        guard let row = row else { return false }
        if row is NStream && parent is NStream { return true }
        guard let parent = parent else { return true }
        if row == parent { return true }
        if parent.isElement || row is NFunction { return isParent(row.parentRow, parent) }
        guard let qa = qualifierIdAttribute,
              let qId = javaInt(engine.attributeValue(element: parent.element, attribute: qa)) else { return false }
        return qId == engine.qualifierId(forElement: row.elementId)
    }

    /// Java `getLevel(Row)`.
    public func level(of row: AbstractRow) -> Int {
        var n = 0
        var p = row.parentRow
        while let x = p, n < 10_000 {
            n += 1
            p = x.parentRow
        }
        return n
    }

    /// Java `getElementLevel(Row)`.
    public func elementLevel(of row: AbstractRow) -> Int {
        guard let p = row.parentRow else { return 0 }
        if p.isElement != row.isElement { return 0 }
        return elementLevel(of: p) + 1
    }

    /// Java `isStatic(GlobalId)` (always false).
    public func isStatic(_ id: GlobalId) -> Bool { false }
    public func registerStatic(_ id: GlobalId) {}

    /// Java `indexOfFunction(Function)`: depth-first index among real decomposed functions (page number).
    public func indexOfFunction(_ function: NFunction) -> Int {
        if function.isBase { return 0 }
        var count = 0
        func calc(_ base: NFunction) -> Bool {
            for c in base.childFunctions {
                if c.type >= FunctionType.externalReference { continue }
                if c == function {
                    count += 1
                    return true
                }
                if c.isHaveRealChilds {
                    count += 1
                    if calc(c) { return true }
                }
            }
            return false
        }
        if let base = baseFunction(of: function) { _ = calc(base) }
        return count
    }

    /// Java `getBaseFunction(Function)`: the model root above `f`.
    public func baseFunction(of f: NFunction?) -> NFunction? {
        var f = f
        while let x = f, !x.isBase { f = x.parent as? NFunction }
        return f
    }

    // MARK: properties & named data

    private func loadProperties() -> [String: String] {
        if let p = properties { return p }
        let p = engine.properties(path: NDataPlugin.propertiesPath)
        properties = p
        return p
    }

    /// Java `getProperty(String)` (stream /properties/idef0.xml).
    public func property(_ key: String) -> String? { loadProperties()[key] }

    /// Java `setProperty(String, String)`.
    public func setProperty(_ key: String, _ value: String) {
        var p = loadProperties()
        p[key] = value
        properties = p
        engine.setProperties(path: NDataPlugin.propertiesPath, p)
    }

    /// Java `getNamedData(String)`.
    public func namedData(_ name: String) -> Data? { engine.stream(path: name) }
    /// Java `setNamedData(String)` (OutputStream) — here: write the whole blob.
    public func setNamedData(_ name: String, _ data: Data) { engine.setStream(path: name, data: data) }
    /// Java `removeNamedData(String)`.
    public func removeNamedData(_ name: String) { engine.deleteStream(path: name) }
    /// Java `getNameDataNames()`.
    public func namedDataNames() -> [String] { engine.streamNames() }

    // MARK: projections

    /// Java `AbstractDataPlugin.getProjection(int, String)`: only `MatrixProjection.TYPE_IDEF0`
    /// with "LEFT|RIGHT|BOTTOM|TOP [functionType]".
    public func projection(type: Int, _ string: String) -> MatrixProjectionIDEF0? {
        guard type == MatrixProjectionType.idef0 else { return nil }
        var side = type
        var functionType = -1
        let parts = string.split(separator: " ").map(String.init)
        if let f = parts.first {
            switch f {
            case "LEFT": side = IDEF0Side.left
            case "RIGHT": side = IDEF0Side.right
            case "BOTTOM": side = IDEF0Side.bottom
            case "TOP": side = IDEF0Side.top
            default: break
            }
            if parts.count > 1 { functionType = Int(parts[1]) ?? -1 }
        }
        return MatrixProjectionIDEF0(type: side, functionType: functionType, dataPlugin: self)
    }

    // MARK: DFDS names

    /// Java `compileDFDSName(DFDSName, Function)`: expands `\role`, `\term` and `\<sector>` /
    /// `\<x>.<row>` links in the name sources.
    public func compileDFDSName(_ name: DFDSName, function: NFunction) {
        let string = function.owner?.description ?? ""
        guard var sName = name.shortNameSource, var lName = name.longNameSource else { return }
        lName = compileLinks(lName)
        sName = compileLinks(sName)
        lName = lName.replacingOccurrences(of: DFDSNamePlugin.role, with: string)
        name.longName = lName
        sName = sName.replacingOccurrences(of: DFDSNamePlugin.role, with: string)
        name.shortName = sName
        if let term = function.term, !term.trimmingCharacters(in: .whitespaces).isEmpty {
            if name.longName != nil { name.longName = lName.replacingOccurrences(of: DFDSNamePlugin.term, with: term) }
            if name.shortName != nil { name.shortName = sName.replacingOccurrences(of: DFDSNamePlugin.term, with: term) }
        }
    }

    private func compileLinks(_ source: String) -> String {
        let chars = Array(source)
        var sb = ""
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\\" {
                var code = "\\"
                i += 1
                while i < chars.count, chars[i].isNumber || chars[i] == "." {
                    code.append(chars[i])
                    i += 1
                }
                if code.hasSuffix(".") {
                    code.removeLast()
                    i -= 1
                }
                sb += dNameLink(code) ?? code
                continue
            }
            sb.append(ch)
            i += 1
        }
        return sb
    }

    private func dNameLink(_ code: String) -> String? {
        let tokens = code.split(whereSeparator: { $0 == "\\" || $0 == "." }).map(String.init)
        guard let f = tokens.first else { return nil }
        if tokens.count < 2 {
            return Int(f).flatMap { findSector(globalId: $0) }?.description
        }
        return Int(tokens[1]).flatMap { findRow(globalId: $0) }?.description
    }

    // MARK: lifecycle

    /// Java `clear()`: reloads everything from the engine.
    public func clear() {
        for rs in rowSets.values { rs.close() }
        rowSets.removeAll()
        sectorHash.removeAll()
        crosspoints.removeAll()
        loadSectors()
        qualifiersRowSet?.refresh()
    }

    /// Java `clearAll()`.
    public func clearAll() {
        streamsRowSet?.close()
        qualifiersRowSet?.close()
        crosspoints.removeAll()
    }

    /// Java `close()`: detaches from the engine.
    public func close() {
        for rs in rowSets.values { rs.close() }
        rowSets.removeAll()
        sectorHash.removeAll()
        crosspoints.removeAll()
        qualifiersRowSet?.close()
        streamsRowSet?.close()
        if let l = listener {
            engine.removeElementListener(l, qualifier: sectorsQualifier)
            engine.removeElementAttributeListener(l, qualifier: sectorsQualifier)
        }
        listener = nil
    }

    /// Java `startUserTransaction()`.
    public func startUserTransaction() { (engine as? Journaled)?.startUserTransaction() }
    public func commitUserTransaction() { (engine as? Journaled)?.commitUserTransaction() }
}

/// Java's anonymous streams `RowSet` subclass of NDataPlugin.
private final class StreamsRowSet: HierarchicalRowSet {
    unowned let dataPlugin: NDataPlugin

    init(engine: Engine, qualifier: Qualifier, attributes: [Attribute], dataPlugin: NDataPlugin) {
        self.dataPlugin = dataPlugin
        super.init(engine: engine, qualifier: qualifier, attributes: attributes, creator: { [unowned dataPlugin] element, rs, attrs, objs in
            let s = NStream(dataPlugin: dataPlugin, element: element, rowSet: rs, attributes: attrs, objects: objs)
            s.baseStreamProvider = dataPlugin
            return s
        })
    }

    override func attributeChanged(_ event: AttributeEvent) {
        super.attributeChanged(event)
        if event.isJournaled, let a = event.attribute, let added = dataPlugin.addedRows, a == added,
           let e = event.element {
            (findRow(e.id) as? NStream)?.invalidateRows()
        }
    }

    override func removedFromChildren(parent: HierarchicalRow?, row: HierarchicalRow, index: Int) {
        for sector in dataPlugin.sectorHash.values {
            if let s = sector.stream, s.elementId == row.elementId { sector.freeStreamValue() }
        }
    }
}

/// Java `listener` + `crosspointsListener` of NDataPlugin.
private final class SectorsListener: ElementListener, ElementAttributeListener {
    weak var dataPlugin: NDataPlugin?
    init(_ d: NDataPlugin) { dataPlugin = d }
    func elementCreated(_ event: ElementEvent) { if let e = event.newElement { dataPlugin?.sectorCreated(e) } }
    func elementDeleted(_ event: ElementEvent) { if let e = event.oldElement { dataPlugin?.sectorDeleted(e) } }
    func beforeElementDeleted(_ event: ElementEvent) {}
    func attributeChanged(_ event: AttributeEvent) { dataPlugin?.sectorAttributeChanged(event) }
}
