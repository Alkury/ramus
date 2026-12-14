// Part of Ramus for macOS, GPL-3.0.
// Process-wide start-up shared by the app, the MCP server and tools.

import Foundation
import RamusAttributes
import RamusCharts
import RamusCore
import RamusEval
import RamusIDEF0
import RamusReports
import RamusWorkspace

public enum RamusRuntime {
    private static var registered = false

    /// Registers every backend plugin once, in Java's load order.
    public static func registerAll() {
        guard !registered else { return }
        registered = true
        RamusAttributes.registerPlugins()
        RamusEval.registerPlugins()
        RamusIDEF0.registerPlugins()
        RamusReports.registerPlugins()
        RamusCharts.registerPlugins()
        // The Java GUI turns this on so that qualifier-level formulas have an element to live on.
        StandardAttributesPlugin.isAutocreateFromQualifiers = true
        // Rich per-type cell formatting for tables (after all editors are registered).
        AttributeFormatters.registerWithCellDisplay()
        // Java's default arrow label font (Dialog 10): labels stay smaller than box text.
        IDEF0Defaults.arrowFont = DiagramFont(name: "Dialog", style: DiagramFont.plain, size: 10)
        IDEF0Defaults.functionalBlockFont = DiagramFont(name: "Dialog", style: DiagramFont.plain, size: 12)
    }

    /// Opens a model the way the app does: strictly first, then — for files that need plugins this
    /// build lacks — preserving the unknown tables.
    public static func open(_ url: URL) throws -> (document: RamusDocument, missingPlugins: Bool) {
        registerAll()
        do {
            return (try RamusDocument.open(url: url), false)
        } catch {
            return (try RamusDocument.open(url: url, ignoreFileVersion: true), true)
        }
    }
}

// MARK: - Loose JSON helpers

/// A JSON object as produced by `JSONSerialization`.
public typealias JSONObject = [String: Any]

enum J {
    static func int(_ v: Any?) -> Int? {
        switch v {
        case let i as Int: return i
        case let d as Double: return Int(d)
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    static func double(_ v: Any?) -> Double? {
        switch v {
        case let d as Double: return d
        case let i as Int: return Double(i)
        case let n as NSNumber: return n.doubleValue
        case let s as String: return Double(s)
        default: return nil
        }
    }

    static func string(_ v: Any?) -> String? {
        switch v {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        default: return nil
        }
    }

    static func bool(_ v: Any?) -> Bool? {
        switch v {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String: return ["true", "yes", "1"].contains(s.lowercased())
        default: return nil
        }
    }

    /// Rounded to 0.1 and printed exactly (no binary noise such as 226.19999999999999).
    static func r(_ d: Double) -> NSNumber {
        let v = (d * 10).rounded() / 10
        return v == v.rounded() ? NSNumber(value: Int(v)) : NSDecimalNumber(string: String(format: "%.1f", v))
    }

    static func encode(_ value: Any, pretty: Bool = false) -> String {
        var opts: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]
        if pretty { opts.insert(.prettyPrinted) }
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: opts) else {
            return "\(value)"
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// An error reported to the agent as a failed tool call (not a protocol error).
public struct AgentError: Error, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}
