// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.PropertiesXml plus the reading
// side of java.util.Properties.loadFromXML.

import Foundation

/// Java XML properties format (`<!DOCTYPE properties ...><properties><entry key=..>`),
/// used for streams such as `/properties/idef0.xml`. Byte-compatible with Java's writer.
public enum PropertiesXml {
    public struct InvalidCharacter: Error { public let scalar: UInt32 }

    private static let doctype = "<!DOCTYPE properties SYSTEM \"http://java.sun.com/dtd/properties.dtd\">"

    /// Java `PropertiesXml.store(Properties, OutputStream, String)`: keys sorted, UTF-8.
    public static func store(_ properties: [String: String], comment: String?) throws -> Data {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>\n"
        s += doctype + "\n"
        s += "<properties>\n"
        if let c = comment {
            s += "<comment>" + (try escape(c)) + "</comment>\n"
        }
        // Java Collections.sort on String compares UTF-16 code units.
        for key in properties.keys.sorted(by: { Array($0.utf16).lexicographicallyPrecedes(Array($1.utf16)) }) {
            s += "<entry key=\"" + (try escape(key)) + "\">" + (try escape(properties[key]!)) + "</entry>\n"
        }
        s += "</properties>\n"
        return Data(s.utf8)
    }

    static func escape(_ value: String) throws -> String {
        var r = ""
        for u in value.unicodeScalars {
            switch u {
            case "<": r += "&lt;"
            case ">": r += "&gt;"
            case "&": r += "&amp;"
            case "\"": r += "&quot;"
            case "'": r += "&apos;"
            default:
                if u.value < 0x20 && u != "\t" && u != "\n" && u != "\r" { throw InvalidCharacter(scalar: u.value) }
                r.unicodeScalars.append(u)
            }
        }
        return r
    }

    /// Java `Properties.loadFromXML`. Returns an empty dictionary for unparsable data.
    public static func load(_ data: Data) -> [String: String] {
        var d: [String: String] = [:]
        for (k, v) in loadOrdered(data) { d[k] = v }
        return d
    }

    /// Entries in file order (a repeated key keeps its first position and last value, like
    /// a `LinkedHashMap` fed by `Properties.loadFromXML`).
    public static func loadOrdered(_ data: Data) -> [(key: String, value: String)] {
        let delegate = Loader()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        _ = parser.parse()
        return delegate.order.map { ($0, delegate.result[$0]!) }
    }

    private final class Loader: NSObject, XMLParserDelegate {
        var result: [String: String] = [:]
        var order: [String] = []
        var key: String?
        var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String] = [:]) {
            if name == "entry" { key = attributes["key"]; text = "" }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if key != nil { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "entry", let k = key {
                if result[k] == nil { order.append(k) }
                result[k] = text
                key = nil
            }
        }
    }
}
