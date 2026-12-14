// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.data.Data: the "data" object of JSSP scripts and the data
// source of XML reports (queries "Qualifier.Connection.Connection.Attribute").

import Foundation
import RamusCore

/// Java `Data`: access to qualifiers as `Rows`, query evaluation, connection plugins and
/// report-wide caches (Java `Data extends Hashtable<Object,Object>`; plugins and scripts
/// stored their caches in it — see `subscript`).
public final class ReportData {
    /// Java `QUALIFIER_DELIMETER`: separates model names in "ReportFunction".
    public static let qualifierDelimiter = "|"

    public let engine: Engine
    private var storedQuery: Query?
    let reportQuery: ReportQueryImpl?
    let plugins: [ReportConnectionPlugin]
    private var qualifierByIds: [Int: Qualifier] = [:]
    private var rowSets: [Int: ReportRowSet] = [:]
    private var rowSetsNoFilters: [Int: ReportRowSet] = [:]
    private var extraRowSets: [ReportRowSet] = []
    /// Java `getBaseRows()`.
    public private(set) var baseRows: Rows?
    private var cachedAttributes: [Attribute]?
    private var storage: [AnyHashable: Any] = [:]

    /// Java `Data(Engine[, Query[, ReportQueryImpl]])`. Connection plugins are read from
    /// `ServiceRegistry` (`ReportConnectionPluginProvider`), as Java read them with
    /// `AdditionalPluginLoader`.
    public init(engine: Engine, query: Query? = nil, reportQuery: ReportQueryImpl? = nil,
                plugins: [ReportConnectionPlugin]? = nil) {
        self.engine = engine
        self.storedQuery = query
        self.reportQuery = reportQuery
        self.plugins = plugins ?? ServiceRegistry.services(of: ReportConnectionPluginProvider.self)
            .flatMap { $0.connectionPlugins() }
    }

    // MARK: Hashtable (caches shared by plugins and scripts)

    /// Java `Data.get/put` (the `Hashtable` the class extended).
    public subscript(key: AnyHashable) -> Any? {
        get { storage[key] }
        set { storage[key] = newValue }
    }

    var storageCount: Int { storage.count }
    func clearStorage() { storage = [:] }
    var debugKeys: String { storage.keys.map { "\($0)" }.sorted().joined(separator: ", ") }

    /// Cached object of a given type, created on first use.
    public func cachedValue<T>(_ key: AnyHashable, create: () -> T) -> T {
        if let v = storage[key] as? T { return v }
        let v = create()
        storage[key] = v
        return v
    }

    // MARK: Qualifiers and row sets

    /// Java `getRows(String)`: a virtual qualifier of a connection plugin (e.g. "Streams"),
    /// otherwise all rows of the qualifier with that name.
    public func rows(_ qualifierName: String) throws -> Rows {
        for plugin in plugins {
            if let rows = try plugin.virtualQualifier(data: self, name: qualifierName) { return rows }
        }
        return rows(try qualifier(named: qualifierName))
    }

    /// Java `getRows(Qualifier)`.
    public func rows(_ qualifier: Qualifier) -> Rows {
        let rowSet = self.rowSet(qualifier)
        let rows = Rows(rowSet: rowSet, data: self)
        for r in rows.rows { for c in r.children { c.setNativeParent(r) } }
        rows.qualifierName = qualifier.name
        return rows
    }

    /// Java `getQualifier(String)`.
    public func qualifier(named name: String) throws -> Qualifier {
        guard let q = engine.qualifier(named: name) else {
            throw DataException("Error.qualifierNoFound", "Qualifier \"\(name)\" not found!!!", name)
        }
        return q
    }

    /// Java `getQualifier(long)`.
    public func qualifier(withId id: Int) -> Qualifier? {
        if let q = qualifierByIds[id] { return q }
        guard let q = engine.qualifier(withId: id) else { return nil }
        qualifierByIds[id] = q
        return q
    }

    /// Java `getRowSet(Qualifier)` (cached, element load filters applied).
    public func rowSet(_ qualifier: Qualifier) -> ReportRowSet {
        if let rs = rowSets[qualifier.id] { return rs }
        let rs = ReportRowSet(engine: engine, qualifier: qualifier, data: self)
        rowSets[qualifier.id] = rs
        return rs
    }

    /// Java `getRowSet(Qualifier, boolean filter)`.
    public func rowSet(_ qualifier: Qualifier, filter: Bool) -> ReportRowSet {
        if filter { return rowSet(qualifier) }
        if let rs = rowSetsNoFilters[qualifier.id] { return rs }
        let rs = ReportRowSet(engine: engine, qualifier: qualifier, data: self, filter: false)
        rowSetsNoFilters[qualifier.id] = rs
        return rs
    }

    /// Java `getRowSet(long)`.
    public func rowSet(qualifierId: Int) throws -> ReportRowSet {
        if let rs = rowSets[qualifierId] { return rs }
        guard let q = qualifier(withId: qualifierId) else {
            throw DataException("Error.qualifierNoFound", "Qualifier \(qualifierId) not found", qualifierId)
        }
        return rowSet(q)
    }

    /// Registers a custom row set (e.g. the IDEF0 streams row set) so `close()` releases it.
    func register(_ rowSet: ReportRowSet) { extraRowSets.append(rowSet) }

    /// Java `getAttributes()`: all non-system attributes.
    public var attributes: [Attribute] {
        if let a = cachedAttributes { return a }
        let a = engine.attributes()
        cachedAttributes = a
        return a
    }

    // MARK: Connections and queries

    /// Java `getConnection(Rows, Qualifier, String)`.
    public func connection(rows: Rows?, qualifier: Qualifier?, name: String) throws -> ReportConnection {
        for plugin in plugins {
            if let c = try plugin.connection(data: self, qualifier: qualifier, name: name) { return c }
        }
        throw DataException("Error.matrixNotFound", "Connection \(name) not found.", name)
    }

    /// Java `getConnection(Row, Qualifier, String)`.
    public func connection(row: ReportRow, qualifier: Qualifier?, name: String) throws -> Rows {
        let c = try connection(rows: nil, qualifier: qualifier, name: name)
        return try c.connected(data: self, row: row)
    }

    /// Java `getRowsByQuery(String)`: "Qualifier.Connection1.Connection2...".
    public func rows(byQuery query: String) throws -> Rows {
        let words = JavaSupport.split(query, separator: ".")
        guard !words.isEmpty else {
            throw DataException("Error.queryWordsCount",
                                "Query \(query) does not contain a qualifier's name or an attribute's name", query)
        }
        var rows = try self.rows(words[0])
        for word in words.dropFirst() {
            let rows2 = try rows.connection(word)
            rows2.parent = rows
            rows = rows2
        }
        return rows
    }

    /// Java `getRowsByQuery(Row, String)`: "Connection1.Connection2..." from a row.
    public func rows(byQuery query: String, current: ReportRow?) throws -> Rows {
        let words = JavaSupport.split(query, separator: ".")
        guard !words.isEmpty else {
            throw DataException("Error.queryWordsCount",
                                "Query \(query) does not contain a qualifier's name or an attribute's name", query)
        }
        guard let current else { throw ReportError("No current row for query \(query)") }
        var rows = try current.connection(words[0])
        for word in words.dropFirst() {
            let rows2 = try rows.connection(word)
            rows2.parent = rows
            rows = rows2
        }
        return rows
    }

    /// Java `setQuery/getQuery` (an empty query is created on demand).
    public var query: Query {
        get {
            if storedQuery == nil { storedQuery = Query() }
            return storedQuery!
        }
        set { storedQuery = newValue }
    }

    var hasQuery: Bool { storedQuery != nil }

    /// Java `getBaseRowByQualifier(String)`: the current base row of an XML report.
    public func baseRow(byQualifier baseQualifierName: String) throws -> ReportRow? {
        if let baseRows {
            if baseQualifierName != baseRows.qualifierName {
                throw DataException("Error.differentBaseQualifiers",
                                    "Report contains diffetents base qualifiers in queries",
                                    baseQualifierName, baseRows.qualifierName)
            }
        } else {
            let rows = try self.rows(baseQualifierName)
            if let elements = storedQuery?.elements {
                rows.rows = rows.rows.filter { r in elements.contains { r.element != nil && $0 == r.element! } }
            }
            baseRows = rows
            if rows.isEmpty { throw NoRowsException() }
            rows.next()
        }
        return baseRows?.current
    }

    /// Java `getBaseRowsByQuery(String)`.
    public func baseRows(byQuery query: String) throws -> Rows {
        if isSameBaseQualifier { return try rows(byQuery: query) }
        let dot = query.firstIndex(of: ".")
        let qualifierName = dot.map { String(query[..<$0]) } ?? query
        guard let base = try baseRow(byQualifier: qualifierName) else { throw ReportError("No base row") }
        guard let dot else {
            let rows = Rows(rowSet: base.rowSet, data: self, load: false)
            rows.append(base)
            return rows
        }
        return try base.rows(byQuery: String(query[query.index(after: dot)...]))
    }

    /// Java `isPrintFor(String)`: "haveChilds" / "haveNoChilds" filters on the base row.
    public func isPrintFor(_ printFor: String?) -> Bool {
        guard let r = baseRows?.current else { return true }
        if printFor == "haveChilds" { return r.childCount > 0 }
        if printFor == "haveNoChilds" { return r.childCount == 0 }
        return true
    }

    /// Java `isSameBaseQualifier()`.
    public var isSameBaseQualifier: Bool {
        guard let q = storedQuery else { return false }
        return q.attribute("SameBaseQualifier") == "true"
    }

    /// Java `getReport(String[, Query])`: runs another report (by name) and returns its HTML,
    /// to be inserted into the current one with `doc.print(...)`.
    public func report(named name: String, query: Query? = nil) throws -> HTMLSource {
        let reports = try ReportPlugin.reportsQualifier(engine)
        guard let element = engine.element(named: name, qualifierId: reports.id) else {
            throw DataException("Error.reportNotFound", "Report \(name) not found", name)
        }
        guard let reportQuery else { throw ReportError("data.getReport is only available in script reports") }
        var parameters: [String: Any] = [:]
        if let query { parameters["query"] = query }
        return HTMLSource(try reportQuery.htmlReport(element, parameters: parameters))
    }

    /// Java `setModelName(String)`: the IDEF0 model(s) used by IDEF0 connections.
    public func setModelName(_ modelName: String) {
        query.setAttribute("ReportFunction", modelName)
    }

    /// Java `findRow(long)`: copy of the row of any element.
    public func findRow(_ elementId: Int) -> ReportRow? {
        let id = engine.qualifierId(forElement: elementId)
        guard id >= 0, let q = qualifier(withId: id) else { return nil }
        return rowSet(q).findRow(elementId)
    }

    /// Java `getBranchId()`.
    public var branchId: Int { engine.activeBranch }

    /// Java `getAttribute(Row, String)`: first virtual attribute value of a plugin.
    public func attribute(row: ReportRow, name: String) throws -> Any? {
        for plugin in plugins {
            if let v = try plugin.attribute(data: self, row: row, name: name) { return v }
        }
        return nil
    }

    /// Releases the row sets (breaks row <-> row set reference cycles). Called after a report run.
    public func close() {
        for rs in rowSets.values { rs.close() }
        for rs in rowSetsNoFilters.values { rs.close() }
        for rs in extraRowSets { rs.close() }
        rowSets = [:]
        rowSetsNoFilters = [:]
        extraRowSets = []
        baseRows = nil
        storage = [:]
    }
}
