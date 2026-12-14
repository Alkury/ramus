// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.data.plugin.{Connection, AbstractConnection, ConnectionPlugin,
// AbstractConnectionPlugin, ConnectionPluginProvider} and
// com.ramussoft.report.data.plugin.impl.{ProjectionConnectionPlugin, StantardPluginProvider}.

import Foundation
import RamusCore

/// Java `Connection`: a named link from a row to other rows (a matrix projection, an IDEF0
/// arrow role, ...). Query words after the first are connection names.
public protocol ReportConnection: AnyObject {
    /// Java `getConnected(Data, Row)`.
    func connected(data: ReportData, row: ReportRow) throws -> Rows
    /// Java `getOpposite(Data, Qualifier)`: qualifier of the connected rows (nil if mixed).
    func opposite(data: ReportData, qualifier: Qualifier) throws -> Qualifier?
}

/// Java `ConnectionPlugin` (+ `AbstractConnectionPlugin` defaults).
public protocol ReportConnectionPlugin: AnyObject {
    /// Java `getConnection(Data, Qualifier, String)`; nil if this plugin doesn't know `name`.
    func connection(data: ReportData, qualifier: Qualifier?, name: String) throws -> ReportConnection?
    /// Java `getVirtualQualifier(Data, String)`: rows of a virtual qualifier (e.g. "Streams").
    func virtualQualifier(data: ReportData, name: String) throws -> Rows?
    /// Java `getAttribute(Data, Row, String)`: a virtual attribute value.
    func attribute(data: ReportData, row: ReportRow, name: String) throws -> Any?
}

public extension ReportConnectionPlugin {
    func virtualQualifier(data: ReportData, name: String) throws -> Rows? { nil }
    func attribute(data: ReportData, row: ReportRow, name: String) throws -> Any? { nil }
}

/// Java `ConnectionPluginProvider`. Register with
/// `ServiceRegistry.register(provider, as: ReportConnectionPluginProvider.self)`
/// (done by `RamusReports.registerPlugins()` for the standard and IDEF0 providers).
public protocol ReportConnectionPluginProvider: AnyObject {
    func connectionPlugins() -> [ReportConnectionPlugin]
}

/// Java `StantardPluginProvider`.
public final class StandardConnectionPluginProvider: ReportConnectionPluginProvider {
    public init() {}
    public func connectionPlugins() -> [ReportConnectionPlugin] { [ProjectionConnectionPlugin()] }
}

/// Java `ProjectionConnectionPlugin`: a "Core.ElementList" attribute (matrix projection)
/// used as a connection by its name. The attribute property (`ElementListPropertyPersistent`,
/// fields `qualifier1`/`qualifier2`) gives the two qualifiers; values are lists of
/// `ElementListPersistent` (fields `element1Id`/`element2Id`).
public final class ProjectionConnectionPlugin: ReportConnectionPlugin {
    public init() {}

    public func connection(data: ReportData, qualifier: Qualifier?, name: String) throws -> ReportConnection? {
        let hash = data.cachedValue("Projections.Hash") { ProjectionCache() }
        if let c = hash.connections[name] { return c }
        if hash.nulls.contains(name) { return nil }
        var connection: ElementListConnection?
        for attribute in data.attributes where attribute.name == name
            && attribute.attributeType.description == "Core.ElementList" {
            if let property = data.engine.attributeValue(element: nil, attribute: attribute),
               let q1 = JavaSupport.intField(property, "qualifier1"),
               let q2 = JavaSupport.intField(property, "qualifier2") {
                connection = ElementListConnection(attribute: attribute, qualifier1: q1, qualifier2: q2)
            }
        }
        if let connection { hash.connections[name] = connection } else { hash.nulls.insert(name) }
        return connection
    }

    final class ProjectionCache {
        var connections: [String: ElementListConnection] = [:]
        var nulls: Set<String> = []
    }

    final class ElementListConnection: ReportConnection {
        let attribute: Attribute
        let qualifier1: Int
        let qualifier2: Int

        init(attribute: Attribute, qualifier1: Int, qualifier2: Int) {
            self.attribute = attribute
            self.qualifier1 = qualifier1
            self.qualifier2 = qualifier2
        }

        func connected(data: ReportData, row: ReportRow) throws -> Rows {
            guard let element = row.element else { return Rows(rowSet: nil, data: data, load: false) }
            let list = JavaSupport.list(data.engine.attributeValue(element: element, attribute: attribute)) ?? []
            let qualifierId = element.qualifierId
            let result: Rows
            if qualifier1 == qualifierId {
                guard let opposite = data.qualifier(withId: qualifier2) else { return Rows(rowSet: nil, data: data, load: false) }
                result = Rows(rowSet: data.rowSet(opposite), data: data, load: false)
                for p in list { if let id = JavaSupport.intField(p, "element2Id") { result.addRow(id) } }
            } else if qualifier2 == qualifierId {
                guard let opposite = data.qualifier(withId: qualifier1) else { return Rows(rowSet: nil, data: data, load: false) }
                result = Rows(rowSet: data.rowSet(opposite), data: data, load: false)
                for p in list { if let id = JavaSupport.intField(p, "element1Id") { result.addRow(id) } }
            } else {
                return Rows(rowSet: nil, data: data, load: false)
            }
            return result
        }

        func opposite(data: ReportData, qualifier: Qualifier) throws -> Qualifier? {
            if qualifier.id == qualifier1 { return data.engine.qualifier(withId: qualifier2) }
            return data.engine.qualifier(withId: qualifier1)
        }
    }
}
