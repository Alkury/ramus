// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
//
// Reads table dumps straight out of Fixtures/*.rsf (ZIP) with /usr/bin/unzip, independent of
// the engine, so schema and hierarchy expectations don't depend on the code under test.

import Foundation
import XCTest

enum Fixtures {
    static var directory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures")
    }

    static var all: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "rsf" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func url(_ name: String) -> URL { directory.appendingPathComponent(name) }

    /// Bytes of one ZIP entry.
    static func entry(_ rsf: URL, _ path: String) throws -> Data {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", rsf.path, path]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return data
    }

    /// A table dump (`<table><fields>..</fields><data><row><f id=..>..</f></row></data></table>`)
    /// as rows keyed by upper-case column name.
    static func table(_ rsf: URL, _ path: String) throws -> [[String: String]] {
        let data = try entry(rsf, path)
        let parser = TableParser()
        let xml = XMLParser(data: data)
        xml.delegate = parser
        guard xml.parse() else { throw NSError(domain: "Fixtures", code: 1, userInfo: [NSLocalizedDescriptionKey: "bad xml \(path)"]) }
        return parser.rows
    }

    private final class TableParser: NSObject, XMLParserDelegate {
        var names: [String: String] = [:]
        var rows: [[String: String]] = []
        private var current: [String: String]?
        private var fieldId: String?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            switch name {
            case "field": if let id = attributes["id"], let n = attributes["name"] { names[id] = n.uppercased() }
            case "row": current = [:]
            case "f": fieldId = attributes["id"]; text = ""
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { if fieldId != nil { text += string } }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "f":
                if let id = fieldId, let n = names[id] { current?[n] = text }
                fieldId = nil
            case "row":
                if let c = current { rows.append(c) }
                current = nil
            default: break
            }
        }
    }
}
