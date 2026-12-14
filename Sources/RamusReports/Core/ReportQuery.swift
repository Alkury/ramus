// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.{ReportQuery, Query, Code, SerialNumber, ReportEngine}.

import Foundation
import RamusCore

/// Java `ReportQuery`: the functional interface of `ReportPlugin`
/// (`engine.functionalInterface(ReportQuery.self)` == Java `(ReportQuery) engine`).
public protocol ReportQuery: AnyObject {
    /// Java `getHTMLReport(Element, HashMap)`: runs a report. `parameters` are exposed to
    /// JSSP scripts as global variables; key "query" may hold a `Query`.
    func htmlReport(_ element: Element, parameters: [String: Any]) throws -> String
    /// Java `getHTMLReports()`: every report element, in the reports tree order.
    func htmlReports() -> [Element]
    /// Java `getHTMLReportQuery(Element)`: the base qualifier of an XML report (to let the user
    /// pick the elements to report on), nil for script reports.
    func htmlReportQuery(_ element: Element) -> Qualifier?
}

/// Java `Query`: report parameters — the base elements chosen by the user (`elements`, nil =
/// all) and the report attributes (e.g. "ReportFunction" = model name, "BaseRow" = base
/// qualifier id, "SameBaseQualifier" = "true").
public final class Query {
    /// Java `attributes` (shared by reference with the XML engine, as in Java).
    var attributeMap: AttributeMap
    /// Java `getElements()/setElements()`.
    public var elements: [Element]?

    public init(attributes: [String: String] = [:], elements: [Element]? = nil) {
        self.attributeMap = AttributeMap(attributes)
        self.elements = elements
    }

    init(map: AttributeMap) { self.attributeMap = map }

    /// Java `getAttribute(String)`.
    public func attribute(_ name: String) -> String? { attributeMap[name] }

    /// Java `setAttribute(String, String)`.
    public func setAttribute(_ name: String, _ value: String?) { attributeMap[name] = value }

    /// All attributes.
    public var attributes: [String: String] { attributeMap.values }
}

/// A shared, mutable string map (Java `Hashtable<String,String>` passed by reference).
final class AttributeMap {
    var values: [String: String]
    init(_ values: [String: String] = [:]) { self.values = values }
    subscript(key: String) -> String? {
        get { values[key] }
        set { values[key] = newValue }
    }
}

/// Java `Code`: an element code printed in a report ("1.2", "A12"); the web server turned it
/// into a link to the element.
public final class Code: CustomStringConvertible {
    public let element: Element?
    public let code: String
    public init(element: Element?, code: String) {
        self.element = element
        self.code = code
    }
    public var description: String { code }
}

/// Java `SerialNumber`: the row number in an XML report table (filled in when the table is
/// printed, after duplicate rows were removed).
public final class SerialNumber: CustomStringConvertible {
    public var number: Int
    public init(_ number: Int) { self.number = number }
    public var description: String { String(number) }
}

/// Java `ReportEngine`: executes the report stored at `scriptPath`.
public protocol ReportEngine: AnyObject {
    func execute(scriptPath: String, parameters: [String: Any]) throws -> Data
}
