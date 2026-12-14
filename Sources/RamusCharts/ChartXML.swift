// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.{ChartSaveXMLReader,XMLElement}
// plus the JAXP DocumentBuilder / identity Transformer that ChartSource used to read and
// write `chart.xml` streams.

import Foundation

/// Minimal element tree used to read/write `chart.xml` (Java used a W3C DOM to read and a
/// SAX -> identity-Transformer pipeline to write). Only elements and attributes matter for
/// the chart format; text nodes are ignored.
public final class ChartXMLNode {
    public let name: String
    /// Attributes in document order.
    public var attributes: [(name: String, value: String)]
    public var children: [ChartXMLNode]

    public init(name: String, attributes: [(name: String, value: String)] = [], children: [ChartXMLNode] = []) {
        self.name = name
        self.attributes = attributes
        self.children = children
    }

    /// Java `node.getAttributes().getNamedItem(name).getNodeValue()`.
    public func attribute(_ name: String) -> String? {
        attributes.first { $0.name == name }?.value
    }

    public func children(named name: String) -> [ChartXMLNode] { children.filter { $0.name == name } }

    // MARK: Writing

    /// Serializes like Java's identity `Transformer` fed by `ChartSaveXMLReader`:
    /// `<?xml version="1.0" encoding="UTF-8" standalone="no"?>` followed by the tree on one
    /// line, empty elements written as `<x/>`.
    public func documentData() -> Data {
        var s = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"no\"?>"
        write(into: &s)
        return Data(s.utf8)
    }

    func write(into s: inout String) {
        s += "<" + name
        for a in attributes {
            s += " " + a.name + "=\"" + ChartXMLNode.escapeAttribute(a.value) + "\""
        }
        if children.isEmpty {
            s += "/>"
        } else {
            s += ">"
            for c in children { c.write(into: &s) }
            s += "</" + name + ">"
        }
    }

    /// Attribute escaping of the JDK serializer (`&`, `<`, `>`, `"`, line breaks and tabs as
    /// character references so they survive attribute-value normalization).
    static func escapeAttribute(_ v: String) -> String {
        var r = ""
        r.reserveCapacity(v.count)
        for u in v.unicodeScalars {
            switch u {
            case "&": r += "&amp;"
            case "<": r += "&lt;"
            case ">": r += "&gt;"
            case "\"": r += "&quot;"
            case "\n": r += "&#10;"
            case "\r": r += "&#13;"
            case "\t": r += "&#9;"
            default: r.unicodeScalars.append(u)
            }
        }
        return r
    }

    // MARK: Reading

    /// Parses a document and returns its root element (Java: `doc.getChildNodes().item(0)`).
    /// Returns nil for malformed input (Java printed the SAXException and left the source empty).
    public static func parseDocument(_ data: Data) -> ChartXMLNode? {
        let parser = XMLParser(data: data)
        let builder = Builder()
        parser.delegate = builder
        parser.shouldProcessNamespaces = false
        guard parser.parse() else { return nil }
        return builder.root
    }

    private final class Builder: NSObject, XMLParserDelegate {
        var root: ChartXMLNode?
        var stack: [ChartXMLNode] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            // XMLParser hands attributes over as a dictionary: order is not preserved, which is
            // irrelevant for the chart format (attributes are looked up by name).
            let attrs = attributeDict.keys.sorted().map { (name: $0, value: attributeDict[$0]!) }
            let node = ChartXMLNode(name: elementName, attributes: attrs)
            if let parent = stack.last {
                parent.children.append(node)
            } else if root == nil {
                root = node
            }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?) {
            _ = stack.popLast()
        }
    }
}
