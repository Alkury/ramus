// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.dsoft.pb.idef.report.{IDEF0PluginProvider, IDEF0ConnectionPlugin, IDEF0Connection,
// FastIdef0Connection, IDEF0Buffer, Stream, StreamConnection, QualifiersConnection,
// InputsControlsConnection, InputsMechanismsConnection, InputsControlsMechanismsConnection,
// OwnersConnection, RolesConnection} and com.ramussoft.idef0.IDEF0FunctionFilter.
//
// Java answered the "Streams" virtual qualifier and the owners/roles connections with SQL
// queries over the database tables; here the same joins are computed from engine values.

import Foundation
import RamusCore

/// Java `IDEF0PluginProvider`.
public final class IDEF0ConnectionPluginProvider: ReportConnectionPluginProvider {
    public init() {}
    public func connectionPlugins() -> [ReportConnectionPlugin] { [IDEF0ConnectionPlugin()] }
}

/// Java `IDEF0FunctionFilter`: function rows with a type >= 1001 (links, DFDS roles, ...) are
/// hidden from report row sets.
public final class IDEF0FunctionLoadFilter: ReportElementLoadFilter {
    public init() {}
    public func load(element: Element, rowSet: ReportRowSet) -> Bool {
        let engine = rowSet.engine
        guard let attribute = IDEF0Reports.model.functionTypeAttribute(engine),
              rowSet.qualifier.systemAttributes.contains(attribute) else { return true }
        if let type = IDEF0Values.int(engine.attributeValue(element: element, attribute: attribute)) {
            return type < 1001
        }
        return true
    }
}

enum IDEF0Values {
    /// Integer attribute values (Java `Integer`/`Long`, or a persistent with a `type`/`value`).
    static func int(_ v: Any?) -> Int? {
        if let i = JavaSupport.int(v) { return i }
        return JavaSupport.intField(v, "type") ?? JavaSupport.intField(v, "value") ?? JavaSupport.intField(v, "ounerId")
    }
}

/// Java `IDEF0ConnectionPlugin`.
public final class IDEF0ConnectionPlugin: ReportConnectionPlugin {
    public static let keywords = ReportKeywords.idef0
    var model: IDEF0ReportModel { IDEF0Reports.model }

    public init() {}

    public func connection(data: ReportData, qualifier: Qualifier?, name: String) throws -> ReportConnection? {
        let k = Self.keywords
        if k.hasName("Mechanisms", name) { return FastIDEF0Connection(type: 1, all: false) }
        if k.hasName("Inputs", name) { return FastIDEF0Connection(type: 2, all: false) }
        if k.hasName("Outputs", name) { return FastIDEF0Connection(type: 0, all: false) }
        if k.hasName("Controls", name) { return FastIDEF0Connection(type: 3, all: false) }
        if k.hasName("AllMechanisms", name) { return FastIDEF0Connection(type: 1, all: true) }
        if k.hasName("AllInputs", name) { return FastIDEF0Connection(type: 2, all: true) }
        if k.hasName("AllOutputs", name) { return FastIDEF0Connection(type: 0, all: true) }
        if k.hasName("AllControls", name) { return FastIDEF0Connection(type: 3, all: true) }
        if k.hasName("Qualifiers", name) { return QualifiersConnection() }
        if let qualifier, let streams = model.baseStreamQualifier(data.engine), qualifier == streams {
            return StreamConnection(qualifier: try data.qualifier(named: name))
        }
        if k.hasName("Owners", name) { return OwnersConnection(roles: false) }
        if k.hasName("Roles", name) { return OwnersConnection(roles: true) }
        if k.hasName("InputsControls", name) { return CombinedConnection(types: [2, 3], all: false) }
        if k.hasName("InputsMechanisms", name) { return CombinedConnection(types: [2, 1], all: false) }
        if k.hasName("InputsControlsMechanisms", name) { return CombinedConnection(types: [2, 3, 1], all: false) }
        if k.hasName("AllInputsControls", name) { return CombinedConnection(types: [2, 3], all: true) }
        if k.hasName("AllInputsMechanisms", name) { return CombinedConnection(types: [2, 1], all: true) }
        if k.hasName("AllInputsControlsMechanisms", name) { return CombinedConnection(types: [2, 3, 1], all: true) }
        return nil
    }

    public func virtualQualifier(data: ReportData, name: String) throws -> Rows? {
        if Self.keywords.hasName("Streams", name) { return streams(data, name) }
        if Self.keywords.hasName("Owners", name) || Self.keywords.hasName("Roles", name) { return owners(data, name) }
        return nil
    }

    private func owners(_ data: ReportData, _ name: String) -> Rows {
        let rows = Rows(rowSet: nil, data: data, load: false)
        rows.qualifierName = name
        for id in model.ownerQualifierIds(data.engine) {
            if let q = data.qualifier(withId: id) { rows.append(contentsOf: data.rows(q)) }
        }
        return rows
    }

    /// Java `getStreams`: streams with attached elements that are drawn on a diagram (the
    /// SQL join of any_to_any_elements, sector_borders and other_elements). Like the
    /// `SELECT DISTINCT` it replaced, a stream is listed once per distinct attached element.
    private func streams(_ data: ReportData, _ name: String) -> Rows {
        let engine = data.engine
        let rowSet = IDEF0Buffer.streamsRowSet(data)
        let rows = Rows(rowSet: rowSet, data: data, load: false)
        rows.qualifierName = name
        guard let added = model.streamAddedAttribute(engine) else { return rows }
        var drawn = Set<Int>()
        if let sectors = model.baseSectorQualifier(engine) {
            let start = model.sectorBorderStartAttribute(engine), end = model.sectorBorderEndAttribute(engine)
            let refs = [model.sectorStreamAttribute(engine), model.sectorFunctionAttribute(engine)].compactMap { $0 }
            for sector in engine.elements(qualifierId: sectors.id) {
                let borders = [start, end].compactMap { $0 }.compactMap {
                    model.sectorBorder(engine.attributeValue(element: sector, attribute: $0))
                }
                guard borders.contains(where: { $0.functionType >= 0 }) else { continue }
                for r in refs {
                    if let id = JavaSupport.int(engine.attributeValue(element: sector, attribute: r)) { drawn.insert(id) }
                }
            }
        }
        for row in rowSet.rowHash.values.sorted(by: { $0.elementId < $1.elementId }) {
            guard let element = row.element, drawn.contains(element.id) else { continue }
            let list = model.addedElements(engine.attributeValue(element: element, attribute: added))
            var seen: [Int?] = []
            for p in list {
                let other: Int? = engine.element(withId: p.otherElement) != nil ? p.otherElement : nil
                if seen.contains(where: { $0 == other }) { continue }
                seen.append(other)
                if !element.name.isEmpty || other != nil, let r = rowSet.findRow(element.id) { rows.append(r) }
            }
        }
        return rows
    }

    public func attribute(data: ReportData, row: ReportRow, name: String) throws -> Any? {
        guard Self.keywords.hasName("Text", name) else { return nil }
        guard let object = row.nameObject else { return "" }
        if let longName = model.dfdsLongName(object) { return longName ?? "" }
        return nil
    }
}

/// Java `IDEF0Connection` (common opposite rule and IDEF0 codes).
class IDEF0Connection: ReportConnection {
    var model: IDEF0ReportModel { IDEF0Reports.model }

    func connected(data: ReportData, row: ReportRow) throws -> Rows { Rows(rowSet: nil, data: data, load: false) }

    /// Java `getOpposite`: streams for a model qualifier, else the report's model qualifier.
    func opposite(data: ReportData, qualifier: Qualifier) throws -> Qualifier? {
        if model.isFunction(qualifier) { return model.baseStreamQualifier(data.engine) }
        guard let modelName = data.query.attribute("ReportFunction") else {
            throw DataException("Error.noModelProperty", "Set model attribute for report first!!!")
        }
        return try data.qualifier(named: modelName)
    }

    /// Java `getIDEF0Kod`.
    func idef0Code(_ function: ReportRow) -> String { ReportRow.idef0Code(function) }
}

/// Java `FastIdef0Connection`: functions <-> streams of one arrow side
/// (0 outputs, 1 mechanisms, 2 inputs, 3 controls); `all` also lists decomposed functions.
final class FastIDEF0Connection: IDEF0Connection {
    let type: Int
    let all: Bool

    init(type: Int, all: Bool) {
        self.type = type
        self.all = all
    }

    struct Key: Hashable {
        let all: Bool
        let modelId: Int
    }

    override func connected(data: ReportData, row: ReportRow) throws -> Rows {
        guard let modelName = data.query.attribute("ReportFunction") else {
            throw DataException("Error.noModelProperty", "Set model attribute for report first!!!")
        }
        var res: Rows?
        for model in qualifiers(data, modelName) {
            let buffers = self.buffers(Key(all: all, modelId: model.id), model, data)
            let rows: Rows
            if row.element?.qualifierId == model.id {
                rows = buffers[type].streams(of: row)
            } else {
                rows = buffers[type].functions(of: row)
            }
            if let r = res { r.append(contentsOf: rows) } else { res = rows }
        }
        guard let res else { throw DataException("Error.noModelProperty", "Set model attribute for report first!!!") }
        return res
    }

    /// Java `getQualifiers(Data, String)`: "[ALL MODELS]", model-tree names separated by "|",
    /// or a model qualifier name.
    func qualifiers(_ data: ReportData, _ modelName: String) -> [Qualifier] {
        let engine = data.engine
        var qualifiers: [Qualifier] = []
        if modelName == "[ALL MODELS]" {
            for q in engine.qualifiers() where model.isFunction(q) { qualifiers.append(q) }
            return qualifiers
        }
        if let tree = model.modelTree(engine) {
            let rowSet = ReportRowSet(engine: engine, qualifier: tree, data: data, filter: false)
            data.register(rowSet)
            let qid = model.modelTreeQualifierIdAttribute(engine)
            func add(_ row: ReportRow) {
                if let qid, let id = JavaSupport.int(row.value(of: qid)), let q = engine.qualifier(withId: id),
                   !qualifiers.contains(q) {
                    qualifiers.append(q)
                }
                for c in row.children { add(c) }
            }
            for token in modelName.split(separator: Character(ReportData.qualifierDelimiter)) {
                if let row = rowSet.allRows().first(where: { $0.name == String(token) }) { add(row) }
            }
        }
        if let q = engine.qualifier(named: modelName), !qualifiers.contains(q) { qualifiers.append(q) }
        return qualifiers
    }

    private func buffers(_ key: Key, _ modelQualifier: Qualifier, _ data: ReportData) -> [IDEF0Buffer] {
        let cacheKey = "IDEF0Buffers.\(key.all).\(key.modelId)"
        if let b = data[cacheKey] as? [IDEF0Buffer] { return b }
        let b = createBuffers(modelQualifier, data)
        data[cacheKey] = b
        return b
    }

    private func createBuffers(_ modelQualifier: Qualifier, _ data: ReportData) -> [IDEF0Buffer] {
        let engine = data.engine
        let buffers = (0..<4).map { _ in IDEF0Buffer(data: data, model: modelQualifier) }
        let modelRows = data.rowSet(modelQualifier)
        guard let sectorsQ = model.baseSectorQualifier(engine), let streamsQ = model.baseStreamQualifier(engine),
              let fun = model.sectorFunctionAttribute(engine), let st = model.sectorStreamAttribute(engine) else {
            for b in buffers { b.commit(all: all) }
            return buffers
        }
        let base = model.baseFunctions(engine).map { data.rowSet($0) }
        let end = model.sectorBorderEndAttribute(engine)
        let start = model.sectorBorderStartAttribute(engine)
        let dType = model.decompositionTypeAttribute(engine)
        let baseQualifierId = model.baseFunctionQualifierIdAttribute(engine)
        let anyToAny = model.streamAddedAttribute(engine)
        let sectors = data.rowSet(sectorsQ)
        let streams = data.rowSet(streamsQ)

        for sector in sectors.allRows() {
            guard let f = JavaSupport.int(sector.value(of: fun)), let s = JavaSupport.int(sector.value(of: st)) else { continue }
            var parentFunction = modelRows.findRow(f)
            var pFunction: ReportRow?
            if parentFunction == nil {
                pFunction = base?.findRow(f)
                if let p = pFunction, let attr = baseQualifierId,
                   JavaSupport.int(p.value(of: attr)) == modelQualifier.id {
                    parentFunction = p
                }
            }
            guard let parent = parentFunction, let stream = streams.findRow(s) else { continue }
            let decompositionType = dType.flatMap { IDEF0Values.int(parent.value(of: $0)) }
            var parentForCheck: ReportRow? = parent
            if pFunction != nil {
                parentForCheck = nil
            } else if parent.childCount == 0 {
                continue
            }
            let list = anyToAny.map { model.addedElements(stream.value(of: $0)) } ?? []
            for (attr, dfdsType) in [(start, 0), (end, 2)] {
                guard let attr, let sb = model.sectorBorder(sector.value(of: attr)), sb.functionType >= 0 else { continue }
                var type = sb.functionType
                if decompositionType == 2 { type = dfdsType } // DFDS
                guard type < buffers.count else { continue }
                let buffer = buffers[type]
                let function = buffer.addFunctionStream(functionId: sb.function, streamId: stream.elementId, parent: parentForCheck)
                for p in list {
                    buffer.addRowFunction(rowId: p.otherElement, functionId: sb.function, status: p.elementStatus,
                                          parent: parentForCheck)
                    if sb.tunnelSoft == 1, let function, function.childCount > 0 {
                        addAll(function, buffer)
                    }
                }
            }
        }
        for b in buffers { b.commit(all: all) }
        return buffers
    }

    private func addAll(_ function: ReportRow, _ buffer: IDEF0Buffer) {
        for r in function.children {
            buffer.addFunctionStream(r)
            buffer.addRowFunction(r)
            addAll(r, buffer)
        }
    }
}

/// Java `InputsControlsConnection` and friends: several arrow sides at once.
final class CombinedConnection: IDEF0Connection {
    let parts: [FastIDEF0Connection]

    init(types: [Int], all: Bool) {
        parts = types.map { FastIDEF0Connection(type: $0, all: all) }
    }

    override func connected(data: ReportData, row: ReportRow) throws -> Rows {
        let rows = try parts[0].connected(data: data, row: row)
        for p in parts.dropFirst() { rows.append(contentsOf: try p.connected(data: data, row: row)) }
        return rows
    }

    override func opposite(data: ReportData, qualifier: Qualifier) throws -> Qualifier? {
        try parts[0].opposite(data: data, qualifier: qualifier)
    }
}

/// Java `IDEF0Buffer`: functions <-> streams <-> attached rows of one arrow side of a model.
final class IDEF0Buffer {
    private var functionStreamsBuff: [ReportRow: OrderedRowSet] = [:]
    private var functionStreamsOrder: [ReportRow] = []
    private var rowFunctionsBuff: [ReportRow: OrderedRowSet] = [:]
    private var rowFunctionsOrder: [ReportRow] = []
    private var functionStreams: [ReportRow: Rows] = [:]
    private var rowFunctions: [ReportRow: Rows] = [:]
    private let data: ReportData
    private let streams: ReportRowSet
    private let functions: ReportRowSet
    private var row: ReportRow?
    private var stream: ReportRow?

    /// Insertion-ordered set of rows (Java used Hashtables; their order was unspecified).
    final class OrderedRowSet {
        var rows: [ReportRow] = []
        var set: Set<ReportRow> = []
        func insert(_ r: ReportRow) { if set.insert(r).inserted { rows.append(r) } }
        func contains(_ r: ReportRow) -> Bool { set.contains(r) }
    }

    init(data: ReportData, model: Qualifier) {
        self.data = data
        self.streams = Self.streamsRowSet(data)
        self.functions = data.rowSet(model, filter: false)
    }

    /// Java `addFunctionStream(long, long, Row parent)`.
    @discardableResult
    func addFunctionStream(functionId: Int, streamId: Int, parent: ReportRow?) -> ReportRow? {
        let function = functions.findRow(functionId)
        stream = streams.findRow(streamId)
        guard let function, let stream else { return nil }
        if let parent, function.parent == nil || function.parent! != parent { return nil }
        addFunctionStream(function, stream)
        return function
    }

    private func addFunctionStream(_ function: ReportRow, _ stream: ReportRow) {
        if functionStreamsBuff[function] == nil {
            functionStreamsBuff[function] = OrderedRowSet()
            functionStreamsOrder.append(function)
        }
        functionStreamsBuff[function]!.insert(stream)
    }

    /// Java `addRowFunction(long rowId, long functionId, String status, Row parent)`.
    func addRowFunction(rowId: Int, functionId: Int, status: String?, parent: ReportRow?) {
        guard let r = data.findRow(rowId) else { return }
        let row = r.copy()
        self.row = row
        row.elementStatus = status
        guard let function = functions.findRow(functionId) else { return }
        if let parent, function.parent == nil || function.parent! != parent { return }
        addRowFunction(row, function)
    }

    /// Java `addRowFunction(Row function)` (tunnelled arrows: the last attached row).
    func addRowFunction(_ function: ReportRow) {
        if let row { addRowFunction(row, function) }
    }

    /// Java `addFunctionStream(Row function)` (tunnelled arrows: the last stream).
    func addFunctionStream(_ function: ReportRow) {
        if let stream { addFunctionStream(function, stream) }
    }

    private func addRowFunction(_ row: ReportRow, _ function: ReportRow) {
        if rowFunctionsBuff[row] == nil {
            rowFunctionsBuff[row] = OrderedRowSet()
            rowFunctionsOrder.append(row)
        }
        rowFunctionsBuff[row]!.insert(function)
    }

    /// Java `commit(boolean all)`.
    func commit(all: Bool) {
        for key in functionStreamsOrder {
            let rows = Rows(rowSet: streams, data: data, load: false)
            rows.append(contentsOf: functionStreamsBuff[key]!.rows)
            functionStreams[key] = rows
        }
        let allFunctions = functions.allRows()
        let functionTypeAttr = IDEF0Reports.model.functionTypeAttribute(data.engine)
        for key in rowFunctionsOrder {
            let rf = rowFunctionsBuff[key]!
            let fns = Rows(rowSet: functions, data: data, load: false)
            rowFunctions[key] = fns
            for f in allFunctions where all || childCount(f, functionTypeAttr) == 0 {
                if rf.contains(f) { fns.append(f) }
            }
        }
        functionStreamsBuff = [:]
        rowFunctionsBuff = [:]
    }

    /// Children that are real function boxes (type <= 1001).
    private func childCount(_ f: ReportRow, _ attr: Attribute?) -> Int {
        guard let attr else { return 0 }
        var c = 0
        for row in f.children {
            if let t = IDEF0Values.int(row.value(of: attr)), t <= 1001 { c += 1 }
        }
        return c
    }

    /// Java `getFunctions(Row)`.
    func functions(of row: ReportRow) -> Rows {
        rowFunctions[row]?.clone() ?? Rows(rowSet: functions, data: data, load: false)
    }

    /// Java `getStreams(Row function)`.
    func streams(of function: ReportRow) -> Rows {
        functionStreams[function]?.clone() ?? Rows(rowSet: streams, data: data, load: false)
    }

    /// Java `getStreamsRowSet(Data)`: the base stream qualifier with `Stream` rows (cached in
    /// `data` under "Streams").
    static func streamsRowSet(_ data: ReportData) -> ReportRowSet {
        if let rs = data["Streams"] as? ReportRowSet { return rs }
        let engine = data.engine
        let q = IDEF0Reports.model.baseStreamQualifier(engine) ?? Qualifier(id: -1, name: "F_STREAMS", isSystem: true)
        let rs = ReportRowSet(engine: engine, qualifier: q, data: data, rowFactory: { e, rs, a, o, d in
            IDEF0StreamRow(element: e, rowSet: rs, attributes: a, objects: o, data: d)
        })
        data["Streams"] = rs
        data.register(rs)
        return rs
    }
}

/// Java `Stream`: an arrow row; its name is the arrow name or, if empty, the names of the
/// attached elements; its "Name" attribute is the list of attached element rows.
public final class IDEF0StreamRow: ReportRow {
    private var cachedAdded: [ReportRow]?
    private var cachedName = ""

    public override var baseName: String {
        if let element, !element.name.isEmpty { return element.name }
        _ = addedRows
        return cachedName
    }

    public override func attribute(_ name: String, rows: Rows?) throws -> Any? {
        if XMLReportEngine.keywords.hasName("Name", name) { return addedRows }
        return try super.attribute(name, rows: rows)
    }

    /// Java `getAddedRows()`: rows of the elements attached to the arrow, sorted by name.
    public var addedRows: [ReportRow] {
        if let cachedAdded { return cachedAdded }
        var rows: [ReportRow] = []
        let model = IDEF0Reports.model
        if let element, let attribute = model.streamAddedAttribute(engine) {
            for p in model.addedElements(engine.attributeValue(element: element, attribute: attribute)) {
                if let row = data.findRow(p.otherElement)?.copy() {
                    row.elementStatus = p.elementStatus
                    rows.append(row)
                }
            }
        }
        rows = stableSort(rows) { $0.compare(to: $1) }
        cachedName = rows.map(\.name).joined(separator: "; ")
        cachedAdded = rows
        return rows
    }

    /// Java `getRName()`.
    public var rName: String {
        _ = addedRows
        return cachedName
    }

    public override func copyState(to copy: ReportRow) {
        guard let c = copy as? IDEF0StreamRow else { return }
        c.cachedAdded = cachedAdded
        c.cachedName = cachedName
    }
}

/// Java `StreamConnection`: from a stream to its attached elements of one qualifier.
final class StreamConnection: ReportConnection {
    let qualifier: Qualifier
    init(qualifier: Qualifier) { self.qualifier = qualifier }

    func connected(data: ReportData, row: ReportRow) throws -> Rows {
        let model = IDEF0Reports.model
        let list = model.streamAddedAttribute(data.engine).map { model.addedElements(row.value(of: $0)) } ?? []
        let rows = Rows(rowSet: data.rowSet(qualifier), data: data, load: false)
        for p in list {
            if let row2 = rows.row(byId: p.otherElement) {
                row2.elementStatus = p.elementStatus
                rows.append(row2)
            }
        }
        return rows
    }

    func opposite(data: ReportData, qualifier: Qualifier) throws -> Qualifier? {
        guard let streams = IDEF0Reports.model.baseStreamQualifier(data.engine) else { return nil }
        return qualifier != streams ? streams : nil
    }
}

/// Java `QualifiersConnection` ("Classifiers"): from a stream to all attached elements.
final class QualifiersConnection: ReportConnection {
    /// Java's anonymous `Rows` whose row set is the current row's.
    final class MixedRows: Rows {
        override var rowSet: ReportRowSet? {
            get { current?.rowSet }
            set {}
        }

        override func addRow(_ elementId: Int) -> ReportRow? {
            let qId = data.engine.qualifierId(forElement: elementId)
            guard qId >= 0, let q = data.qualifier(withId: qId), let row = data.rowSet(q).findRow(elementId) else { return nil }
            append(row)
            return row
        }

        override func clone() -> Rows {
            let r = MixedRows(rowSet: nil, data: data, load: false)
            copyFields(to: r)
            return r
        }
    }

    func connected(data: ReportData, row: ReportRow) throws -> Rows {
        let model = IDEF0Reports.model
        guard let streams = model.baseStreamQualifier(data.engine), row.qualifier == streams else {
            return Rows(rowSet: nil, data: data, load: false)
        }
        let list = model.streamAddedAttribute(data.engine).map { model.addedElements(row.value(of: $0)) } ?? []
        let rows = MixedRows(rowSet: nil, data: data, load: false)
        for p in list {
            if let row2 = rows.addRow(p.otherElement) { row2.elementStatus = p.elementStatus }
        }
        return rows
    }

    func opposite(data: ReportData, qualifier: Qualifier) throws -> Qualifier? {
        guard let streams = IDEF0Reports.model.baseStreamQualifier(data.engine) else { return nil }
        return qualifier == streams ? nil : streams
    }
}

/// Java `OwnersConnection` (`roles == false`) and `RolesConnection`: the owners (DFDS
/// executors / mechanism elements of owner qualifiers) of each function, inherited by
/// sub-functions.
final class OwnersConnection: IDEF0Connection {
    let roles: Bool
    private var owners: [ReportRow: [ReportRow]] = [:]

    init(roles: Bool) { self.roles = roles }

    override func connected(data: ReportData, row: ReportRow) throws -> Rows {
        let engine = data.engine
        if let typeAttr = model.functionTypeAttribute(engine), IDEF0Values.int(row.value(of: typeAttr)) == 1003 {
            let rows = Rows(rowSet: row.rowSet, data: data, load: false)
            if let link = model.linkAttribute(engine), let id = JavaSupport.int(row.value(of: link)),
               let row2 = data.findRow(id), let added = model.streamAddedAttribute(engine) {
                for p in model.addedElements(row2.value(of: added)) {
                    if let row3 = data.findRow(p.otherElement) {
                        row3.elementStatus = p.elementStatus
                        rows.append(row3)
                    }
                }
            }
            return rows
        }
        let cacheKey = roles ? "RolesConnection" : "OunersConnection"
        if let cached = data[cacheKey] as? OwnersConnection { return cached.ownersRows(data, row) }

        var mech: [ReportRow: [ReportRow]] = [:]
        let ownerAttribute = model.functionOwnerAttribute(engine)

        func add(_ dict: inout [ReportRow: [ReportRow]], _ key: ReportRow, _ value: ReportRow) {
            var l = dict[key] ?? []
            if !l.contains(value) { l.append(value) }
            dict[key] = l
        }

        // Java mapper of the first two queries.
        func map(functionQualifier: Int, function: Int, ownerQualifier: Int, owner: Int) {
            guard let rowSet = try? data.rowSet(qualifierId: functionQualifier),
                  let frow = rowSet.findRow(function) else { return }
            if !roles, let ownerAttribute, let o = JavaSupport.int(frow.value(of: ownerAttribute)) {
                if let element = engine.element(withId: o), let ors = try? data.rowSet(qualifierId: element.qualifierId),
                   let owner = ors.findRow(o) {
                    mech[frow] = [owner]
                }
                return
            }
            guard let ors = try? data.rowSet(qualifierId: ownerQualifier), let o = ors.findRow(owner) else { return }
            add(&mech, frow, o)
        }

        let ownerIds = Set(model.ownerQualifierIds(engine))
        let added = model.streamAddedAttribute(engine)
        // Query 1: elements of owner qualifiers attached to mechanism arrows of functions.
        if !ownerIds.isEmpty, let added, let sectorsQ = model.baseSectorQualifier(engine),
           let endAttr = model.sectorBorderEndAttribute(engine) {
            let refs = [model.sectorStreamAttribute(engine), model.sectorFunctionAttribute(engine)].compactMap { $0 }
            for sector in engine.elements(qualifierId: sectorsQ.id) {
                guard let sb = model.sectorBorder(engine.attributeValue(element: sector, attribute: endAttr)),
                      sb.functionType == 1 else { continue }
                let fq = engine.qualifierId(forElement: sb.function)
                for r in refs {
                    guard let streamId = JavaSupport.int(engine.attributeValue(element: sector, attribute: r)),
                          let stream = engine.element(withId: streamId) else { continue }
                    for p in model.addedElements(engine.attributeValue(element: stream, attribute: added)) {
                        let oq = engine.qualifierId(forElement: p.otherElement)
                        if ownerIds.contains(oq) {
                            map(functionQualifier: fq, function: sb.function, ownerQualifier: oq, owner: p.otherElement)
                        }
                    }
                }
            }
        }
        // Function owner values (Java table function_ouners): element -> owner element.
        var ownerLinks: [(element: Element, owner: Int)] = []
        if let ownerAttribute {
            for q in engine.qualifiers() + engine.systemQualifiers() where q.systemAttributes.contains(ownerAttribute) {
                for e in engine.elements(qualifierId: q.id) {
                    if let o = IDEF0Values.int(engine.attributeValue(element: e, attribute: ownerAttribute)) {
                        ownerLinks.append((e, o))
                    }
                }
            }
        }
        // Query 2: streams referenced by a long attribute of an owned element: their attached
        // elements are owners of the owner element.
        if let added {
            for (e, o) in ownerLinks {
                guard let q = engine.qualifier(withId: e.qualifierId) else { continue }
                let longAttrs = (q.attributes + q.systemAttributes).filter { $0.attributeType.description == "Core.Long" }
                for la in longAttrs {
                    guard let sid = JavaSupport.int(engine.attributeValue(element: e, attribute: la)),
                          let stream = engine.element(withId: sid) else { continue }
                    let fq = engine.qualifierId(forElement: o)
                    for p in model.addedElements(engine.attributeValue(element: stream, attribute: added)) {
                        map(functionQualifier: fq, function: o, ownerQualifier: engine.qualifierId(forElement: p.otherElement),
                            owner: p.otherElement)
                    }
                }
            }
        }
        // Query 3: owners that are function boxes (type < 1001).
        let typeAttr = model.functionTypeAttribute(engine)
        for (e, o) in ownerLinks {
            guard let typeAttr, let oe = engine.element(withId: o),
                  let t = IDEF0Values.int(engine.attributeValue(element: oe, attribute: typeAttr)), t < 1001 else { continue }
            guard let rs = try? data.rowSet(qualifierId: e.qualifierId), let frow = rs.findRow(e.id),
                  let ors = try? data.rowSet(qualifierId: oe.qualifierId), let owner = ors.findRow(o) else { continue }
            if roles { add(&owners, frow, owner) } else { add(&mech, frow, owner) }
        }

        if let q = row.qualifier {
            let rowSet = data.rowSet(q)
            setRecOwners(rowSet.root, mech, nil)
        }
        data[cacheKey] = self
        return ownersRows(data, row)
    }

    private func setRecOwners(_ root: ReportRow, _ mech: [ReportRow: [ReportRow]], _ owner: [ReportRow]?) {
        for row in root.children {
            let o = owners[row]
            if o == nil {
                if let owner { owners[row] = owner } else if let value = mech[row] { owners[row] = value }
            }
            setRecOwners(row, mech, o ?? owner)
        }
    }

    private func ownersRows(_ data: ReportData, _ row: ReportRow) -> Rows {
        if let list = owners[row], let first = list.first {
            let rows = Rows(rowSet: first.rowSet, data: data, load: false)
            rows.append(contentsOf: list)
            return rows
        }
        return Rows(rowSet: nil, data: data, load: false)
    }

    /// Java: no opposite qualifier for model rows, else the report's model qualifier.
    override func opposite(data: ReportData, qualifier: Qualifier) throws -> Qualifier? {
        if model.isFunction(qualifier) { return nil }
        guard let modelName = data.query.attribute("ReportFunction") else {
            throw DataException("Error.noModelProperty", "Set model attribute for report first!!!")
        }
        return try data.qualifier(named: modelName)
    }
}
