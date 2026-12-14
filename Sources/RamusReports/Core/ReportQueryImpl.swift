// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.ReportQueryImpl (running reports) plus the non-GUI parts of
// com.ramussoft.report.ReportsView / ScriptEditorView / XMLReportEditorView (creating
// reports and reading/writing their sources).

import Foundation
import RamusCore

/// Java `ReportQueryImpl`: lists and runs the reports of a model.
open class ReportQueryImpl: ReportQuery {
    public let engine: Engine
    /// Java `createOut(OutputStream)` hook: creates the output of every report run (the web
    /// server decorated rows, codes and qualifiers as links).
    public var makeOut: () -> Out = { Out() }

    public init(engine: Engine) {
        self.engine = engine
    }

    /// Java `getHTMLReport(Element, HashMap)`.
    public func htmlReport(_ element: Element, parameters: [String: Any] = [:]) throws -> String {
        let type = reportType(element)
        switch type {
        case ReportPlugin.typeXML:
            let e = XMLReportEngine(engine: engine)
            e.makeOut = makeOut
            return String(decoding: try e.execute(scriptPath: try ReportStore.xmlReportPath(engine, element), parameters: parameters), as: UTF8.self)
        case ReportPlugin.typeJSSP, ReportPlugin.typeJSSPDocBook:
            let e = JSSPReportEngine(engine: engine, reportQuery: self, docBook: type == ReportPlugin.typeJSSPDocBook)
            e.makeOut = makeOut
            return String(decoding: try e.execute(scriptPath: try ReportStore.jsspReportPath(engine, element), parameters: parameters), as: UTF8.self)
        default:
            throw ReportError("Unknown report type \"\(type)\"")
        }
    }

    /// Like `htmlReport`, but returns the error text as the page — what the Java report
    /// editor and web server showed (`DataException` messages are localised).
    public func htmlReportOrErrorPage(_ element: Element, parameters: [String: Any] = [:]) -> String {
        do {
            return try htmlReport(element, parameters: parameters)
        } catch let e as DataException {
            return e.message + "\n"
        } catch {
            return "<pre>\n\(error)\n</pre>\n"
        }
    }

    /// Java `getReportType(Element)` (XML when unset).
    public func reportType(_ element: Element) -> String {
        guard let a = ReportPlugin.reportTypeAttribute(engine),
              let t = engine.attributeValue(element: element, attribute: a) as? String else { return ReportPlugin.typeXML }
        return t
    }

    /// Java `getHTMLReports()`: report elements in the reports tree order.
    public func htmlReports() -> [Element] {
        guard let q = try? ReportPlugin.reportsQualifier(engine) else { return [] }
        let data = ReportData(engine: engine, plugins: [])
        defer { data.close() }
        let rs = ReportRowSet(engine: engine, qualifier: q, data: data, filter: false)
        return rs.allRows().compactMap(\.element)
    }

    /// Java `getHTMLReportQuery(Element)`: the base qualifier ("BaseRow") of an XML report.
    public func htmlReportQuery(_ element: Element) -> Qualifier? {
        guard reportType(element) == ReportPlugin.typeXML,
              let value = xmlReportAttribute("BaseRow", element), let id = Int(value) else { return nil }
        return engine.qualifier(withId: id)
    }

    /// Java `getXMLReportAttribute`: a top-level `<attribute name=...>` of the XML form.
    func xmlReportAttribute(_ name: String, _ element: Element) -> String? {
        guard let path = try? ReportStore.xmlReportPath(engine, element), let bs = engine.stream(path: path), !bs.isEmpty
        else { return nil }
        return ReportDocument.formAttributes(bs)[name]
    }
}

/// Creating reports and accessing their sources (non-GUI parts of the Java report views).
public enum ReportStore {
    /// Java `getXMLReportPath`: "/elements/<id>/<name attribute id>/report.1.xml".
    public static func xmlReportPath(_ engine: Engine, _ element: Element) throws -> String {
        guard let a = ReportPlugin.reportNameAttribute(engine) else { throw ReportError("No report name attribute") }
        return "/elements/\(element.id)/\(a.id)/report.1.xml"
    }

    /// Java `getJSSPReportPath`: "/elements/<id>/<name attribute id>/report.jssp".
    public static func jsspReportPath(_ engine: Engine, _ element: Element) throws -> String {
        guard let a = ReportPlugin.reportNameAttribute(engine) else { throw ReportError("No report name attribute") }
        return "/elements/\(element.id)/\(a.id)/report.jssp"
    }

    /// The report's kind.
    public static func type(_ engine: Engine, _ element: Element) -> ReportType {
        ReportType(rawValue: ReportQueryImpl(engine: engine).reportType(element)) ?? .xml
    }

    /// Java `ReportsView` "create element": a new report as the last top-level row of the
    /// reports qualifier. Wrap in `startUserTransaction/commitUserTransaction`.
    /// `makeHierarchy` builds the "Core.Hierarchical" value (a `HierarchicalPersistent` with
    /// parent -1 and the given previous element id) — supplied by the attributes module.
    @discardableResult
    public static func createReport(_ engine: Engine, name: String, type: ReportType,
                                    makeHierarchy: ((_ previousElementId: Int) -> Any?)? = nil) throws -> Element {
        let q = try ReportPlugin.reportsQualifier(engine)
        let last = ReportQueryImpl(engine: engine).htmlReports().last
        let element = engine.createElement(qualifierId: q.id)
        if let h = engine.pluginProperty(pluginName: "Core", key: ReportRowSet.hierarchicalAttributeKey) as? Attribute,
           let value = makeHierarchy?(last?.id ?? -1) {
            engine.setAttributeValue(element: element, attribute: h, value: value)
        }
        if let a = ReportPlugin.reportTypeAttribute(engine) {
            engine.setAttributeValue(element: element, attribute: a, value: type.rawValue)
        }
        ReportPlugin.setReportName(engine, element, name)
        return element
    }

    /// The source of a report: the XML form or the JSSP page (UTF-8).
    public static func source(_ engine: Engine, _ element: Element) throws -> Data? {
        switch type(engine, element) {
        case .xml: return engine.stream(path: try xmlReportPath(engine, element))
        case .jssp, .docBook: return engine.stream(path: try jsspReportPath(engine, element))
        }
    }

    /// Stores the source of a report (Java saved the XML form with `setUndoableStream` and
    /// the JSSP page with `setStream`).
    public static func setSource(_ engine: Engine, _ element: Element, _ data: Data) throws {
        switch type(engine, element) {
        case .xml: engine.setUndoableStream(path: try xmlReportPath(engine, element), data: data)
        case .jssp, .docBook: engine.setStream(path: try jsspReportPath(engine, element), data: data)
        }
    }

    /// Loads an XML report form for editing (nil if the report is not an XML report).
    public static func loadDocument(_ engine: Engine, _ element: Element) throws -> ReportDocument? {
        guard type(engine, element) == .xml else { return nil }
        guard let data = engine.stream(path: try xmlReportPath(engine, element)), !data.isEmpty else {
            return ReportDocument()
        }
        return try ReportDocument(xml: data, engine: engine)
    }

    /// Saves an edited XML report form.
    public static func save(_ document: ReportDocument, _ engine: Engine, _ element: Element) throws {
        engine.setUndoableStream(path: try xmlReportPath(engine, element), data: document.xmlData())
    }
}
