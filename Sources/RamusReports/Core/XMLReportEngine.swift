// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.XMLReportEngine: executes a "Standard" (XML form) report —
// the form stream "/elements/<report id>/<name attribute id>/report.1.xml" — once per row
// of the report's base qualifier.

import Foundation
import RamusCore

/// Java `XMLReportEngine`.
open class XMLReportEngine: ReportEngine {
    /// Java `XMLReportEngine.KEYWORDS`.
    public static let keywords = ReportKeywords.report

    public let engine: Engine
    /// Creates the output object (override to decorate printed values).
    public var makeOut: () -> Out = { Out() }

    public init(engine: Engine) {
        self.engine = engine
    }

    /// Runs the XML form stored at `scriptPath`; returns UTF-8 HTML.
    public func execute(scriptPath: String, parameters: [String: Any]) throws -> Data {
        guard let bytes = engine.stream(path: scriptPath) else {
            throw DataException("Error.reportEmpty", "Report's form is empty")
        }
        let html = try execute(form: bytes, query: parameters["query"] as? Query)
        return Data(html.utf8)
    }

    /// Runs an XML report form given as bytes.
    public func execute(form bytes: Data, query: Query?) throws -> String {
        let out = makeOut()
        let data = ReportData(engine: engine, query: query)
        defer { data.close() }
        let state = State(data: data, out: out)
        // The form is parsed once into SAX events which are replayed for every base row:
        // connection plugins may parse XML themselves and XMLParser is not reentrant.
        let recorder = EventRecorder()
        let parser = XMLParser(data: bytes)
        parser.delegate = recorder
        parser.shouldProcessNamespaces = false
        if !parser.parse() {
            throw DataException(wrapping: parser.parserError ?? ReportError("Malformed report form"))
        }
        let dummy = XMLParser(data: Data())
        repeat {
            let handler = ReportHandler(state: state)
            for event in recorder.events {
                switch event {
                case .start(let name, let attrs):
                    handler.parser(dummy, didStartElement: name, namespaceURI: nil, qualifiedName: nil, attributes: attrs)
                case .end(let name):
                    handler.parser(dummy, didEndElement: name, namespaceURI: nil, qualifiedName: nil)
                case .text(let t):
                    handler.parser(dummy, foundCharacters: t)
                }
                if handler.error != nil { break }
            }
            if let error = handler.error {
                if error is NoRowsException { break }
                throw error
            }
            guard let baseRows = data.baseRows else { break }
            state.connectedLabels.removeAll()
            if data.isSameBaseQualifier { break }
            if baseRows.next() == nil { break }
        } while true
        return out.realWrite()
    }

    /// Parser state kept across the passes over the form (Java engine fields).
    final class State {
        let data: ReportData
        let out: Out
        var attributes = AttributeMap()
        var tableAttributes: AttributeMap?
        var tableHeaderAttributes: AttributeMap?
        var tableBodyAttributes: AttributeMap?
        var columnHeaders: [ColumnHeader] = []
        var columnBodies: [ColumnBody] = []
        var connectedLabels: [LabelPrint] = []
        var reportElement = true
        var processReportAttributes = true
        init(data: ReportData, out: Out) {
            self.data = data
            self.out = out
        }
    }

    /// Records the SAX events of a form.
    final class EventRecorder: NSObject, XMLParserDelegate {
        enum Event {
            case start(String, [String: String])
            case end(String)
            case text(String)
        }
        var events: [Event] = []
        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            events.append(.start(name, attributes))
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            events.append(.end(name))
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if case .text(let t) = events.last { events[events.count - 1] = .text(t + string) } else { events.append(.text(string)) }
        }
    }

    /// Java `XMLReportEngine.ReportHandler` (SAX handler).
    final class ReportHandler: NSObject, XMLParserDelegate {
        let state: State
        var error: Error?
        var completed = false
        private var text = ""
        private var currentAttributes: [String: String] = [:]

        init(state: State) { self.state = state }

        private func fail(_ parser: XMLParser, _ e: Error) {
            if error == nil { error = e }
            parser.abortParsing()
        }

        func parser(_ parser: XMLParser, didStartElement qName: String, namespaceURI: String?,
                    qualifiedName: String?, attributes attributeDict: [String: String] = [:]) {
            guard error == nil else { return }
            currentAttributes = attributeDict
            let s = state
            if s.reportElement && qName != "Report" {
                s.reportElement = false
                // Java: the query shares the engine's current attribute map (report attributes).
                s.data.query.attributeMap = s.attributes
            }
            switch qName {
            case "Table":
                checkReportAttributes()
                s.tableAttributes = s.attributes
                s.columnHeaders = []
                s.columnBodies = []
            case "TitleElement":
                s.attributes = AttributeMap()
                s.tableHeaderAttributes = s.attributes
            case "BodyElement":
                s.attributes = AttributeMap()
                s.tableBodyAttributes = s.attributes
            case "Label":
                checkReportAttributes()
            default:
                break
            }
            text = ""
        }

        func parser(_ parser: XMLParser, didEndElement qName: String, namespaceURI: String?, qualifiedName: String?) {
            guard error == nil else { return }
            let s = state
            do {
                switch qName {
                case "attribute":
                    if let name = currentAttributes["name"] { s.attributes[name] = text }
                case "Label":
                    let label = try ParagraphPrint(attributes: s.attributes, data: s.data)
                    if s.attributes["ConnectWithNextTable"] == "true" {
                        s.connectedLabels.append(label)
                    } else {
                        try label.print(s.out, s.data)
                    }
                    s.attributes = AttributeMap()
                case "Table":
                    let table = try TablePrint(attributes: s.tableAttributes ?? AttributeMap(),
                                               columnHeaders: s.columnHeaders, columnBodies: s.columnBodies,
                                               data: s.data)
                    table.onNext = { [state = s] in
                        for label in state.connectedLabels { try label.print(state.out, state.data) }
                        state.connectedLabels.removeAll()
                    }
                    try table.print(s.out, s.data)
                    s.attributes = AttributeMap()
                case "TitleElement":
                    s.columnHeaders.append(try ColumnHeader(attributes: s.tableHeaderAttributes ?? AttributeMap(), data: s.data))
                    s.attributes = AttributeMap()
                case "BodyElement":
                    s.columnBodies.append(ColumnBody(s.tableBodyAttributes ?? AttributeMap()))
                    s.attributes = AttributeMap()
                default:
                    break
                }
            } catch {
                fail(parser, error)
            }
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parserDidEndDocument(_ parser: XMLParser) { completed = true }

        /// Java `checkReportAttributes()`: drops a "BaseRow" pointing to a missing qualifier.
        private func checkReportAttributes() {
            let s = state
            guard s.processReportAttributes else { return }
            s.processReportAttributes = false
            if let br = s.attributes["BaseRow"], let id = Int(br), s.data.qualifier(withId: id) == nil {
                s.attributes["BaseRow"] = nil
            }
        }
    }

    /// Java `getStaticAttribute(Row, Rows, String)`: the keyword attributes of a row.
    public static func staticAttribute(row: ReportRow, rows: Rows?, connectionName: String) throws -> Any? {
        if keywords.hasName("Name", connectionName) { return row }
        if keywords.hasName("Code", connectionName) { return Code(element: row.element, code: row.code) }
        if keywords.hasName("SerialNumber", connectionName) {
            guard let rows else {
                throw DataException("Error.noRowsFoundForRows",
                                    "Cannot get serial number for row\(row.name), please use rows.getAttribute method!!!",
                                    row.name)
            }
            return SerialNumber(rows.number)
        }
        if keywords.hasName("CodeIDEF0\t", connectionName) {
            return Code(element: row.element, code: ReportRow.idef0Code(row))
        }
        if keywords.hasName("QualifierName", connectionName) { return row.qualifier }
        return nil
    }
}
