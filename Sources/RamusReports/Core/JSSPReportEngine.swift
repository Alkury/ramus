// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.JSSPReportEngine and JSSPDocBookReportEngine: runs a JSSP
// ("JavaScript Server Pages") report — the stream
// "/elements/<report id>/<name attribute id>/report.jssp" — with JavaScriptCore instead of
// Rhino. Scripts see the globals `doc`, `document`, `out` (output), `data` (ReportData) and
// every report parameter (e.g. `query`).

import Foundation
import JavaScriptCore
import RamusCore

/// Java `JSSPReportEngine` (HTML output) and, with `docBook == true`,
/// `JSSPDocBookReportEngine` (the printed text is returned as is: DocBook XML).
open class JSSPReportEngine: ReportEngine {
    /// Java `SCRIPT_WORKED_TOO_LONG`.
    public static let scriptWorkedTooLong = "Script worked too long, and was interrupted!!! (виконання сценарію тривало більше 50-ти секунд, в результаті чого виконання було перервано)"

    /// Java waited 50 s (300 s when `Metadata.CORPORATE`).
    nonisolated(unsafe) public static var timeLimit: TimeInterval = 50

    public let engine: Engine
    public let reportQuery: ReportQueryImpl?
    public let docBook: Bool
    /// Creates the output object (override to decorate printed values).
    public var makeOut: () -> Out = { Out() }

    public init(engine: Engine, reportQuery: ReportQueryImpl?, docBook: Bool = false) {
        self.engine = engine
        self.reportQuery = reportQuery
        self.docBook = docBook
    }

    public func execute(scriptPath: String, parameters: [String: Any]) throws -> Data {
        let bytes = engine.stream(path: scriptPath) ?? Data()
        let script = String(decoding: bytes, as: UTF8.self)
        return Data(run(jssp: script, parameters: parameters).utf8)
    }

    /// Runs a JSSP page; returns the report HTML (or the Java-style error page).
    public func run(jssp script: String, parameters: [String: Any]) -> String {
        let converted = JSSPToJsConverter(script).convert()
        let out = makeOut()
        let context = JSContext()!
        context.name = "JSSP"
        var exception: JSValue?
        context.exceptionHandler = { _, e in exception = e }
        let bridge = ScriptBridge(context: context)
        let data = ReportData(engine: engine, query: parameters["query"] as? Query, reportQuery: reportQuery)
        defer {
            bridge.close()
            data.close()
            ScriptTimeLimit.clear(context)
        }
        let simpleOut = SimpleOut(out)
        bridge.setGlobal("doc", simpleOut)
        bridge.setGlobal("document", simpleOut)
        bridge.setGlobal("out", simpleOut)
        bridge.setGlobal("data", data)
        for (key, value) in parameters { bridge.setGlobal(key, value) }

        let limit = Self.timeLimit
        bridge.deadline = Date().addingTimeInterval(limit)
        ScriptTimeLimit.apply(limit, to: context)
        let started = Date()
        _ = context.evaluateScript(converted, withSourceURL: nil)

        if let exception {
            let timedOut = bridge.timedOut || Date().timeIntervalSince(started) >= limit
            return Self.errorPage(script: script, exception: exception, timedOut: timedOut)
        }
        return docBook ? out.realWrite(printHeadBodyTags: false) : out.realWriteWithHTMLUpdate()
    }

    /// Java's error page: the message and the JSSP lines around the failing one.
    static func errorPage(script: String, exception: JSValue, timedOut: Bool) -> String {
        let out = Out()
        if timedOut {
            out.println("<html>")
            out.println("<body>")
            out.println("<pre>")
            out.print(scriptWorkedTooLong)
            out.println("</pre>")
            out.println("</body>")
            out.println("</html>")
            return out.realWrite()
        }
        let text = exception.toString() ?? "Error"
        let lineValue = exception.forProperty("line")
        guard let lineValue, lineValue.isNumber else {
            out.println("<html>")
            out.println("<body>")
            out.println("<pre>")
            out.println(text)
            if let stack = exception.forProperty("stack"), stack.isString { out.println(stack.toString()) }
            out.println("</pre>")
            out.println("</body>")
            out.println("</html>")
            return out.realWrite()
        }
        let number = Int(lineValue.toInt32())
        // Rhino-like message: Java took the last number of the message as the line number.
        let message = "\(text) (<Unknown source>#\(number)) in <Unknown source> at line number \(number)"
        let minus = 5, plus = 5
        let from = number > minus ? number - minus : 0
        var lines = script.components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        if script.hasSuffix("\n") { lines.removeLast() }
        out.println("<html>")
        out.println("<body>")
        out.println(message)
        out.println("<br><br><table width=\"100%\">")
        var i = from
        while i < lines.count {
            if i - plus >= number { break }
            out.println("<tr>")
            out.println("<td width=\"1%\"><font color=green>\(i + 1)</font></td>")
            var string = lines[i].replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            if i + 1 == number { string = "<font color=\"#FF0000\">" + string + "</font>" }
            out.println("<td width=\"99%\"><pre>" + string + "</pre></td>")
            out.println("</tr>")
            i += 1
        }
        out.println("</table>")
        out.println("</body>")
        out.println("</html>")
        return out.realWrite()
    }
}
