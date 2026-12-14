// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Minimal replacement for the parts of the Jericho HTML parser (net.htmlparser.jericho
// Source, StartTag, Element, Attributes, OutputDocument) that the report code used:
// finding start tags by name, their attributes and matching end tags, and rewriting tags.

import Foundation

/// An attribute of a start tag (Jericho `Attribute`).
public struct HTMLAttribute: Sendable {
    public let name: String
    /// Unquoted value; nil for a bare attribute (`<td nowrap>`).
    public let value: String?
    /// Original source text (Jericho `Attribute.toString()`).
    public let source: String
}

/// A start or end tag found in an HTML text.
public struct HTMLTag: Sendable {
    public let name: String          // lower case
    public let isEnd: Bool
    /// UTF-16 offsets of the tag in the source.
    public let begin: Int
    public let end: Int
    public let attributes: [HTMLAttribute]

    public func attribute(_ name: String) -> HTMLAttribute? {
        attributes.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

/// Parsed HTML text (Jericho `Source` after `fullSequentialParse()`); returned by
/// `data.getReport(name)` and printed into another report with its styles merged.
public final class HTMLSource: CustomStringConvertible {
    public let text: String
    let utf16: [UInt16]
    /// All normal start and end tags in document order (comments, doctype, processing
    /// instructions and server tags are skipped).
    public private(set) var tags: [HTMLTag] = []

    public init(_ text: String) {
        self.text = text
        self.utf16 = Array(text.utf16)
        parse()
    }

    public convenience init(data: Data) {
        self.init(String(decoding: data, as: UTF8.self))
    }

    public var description: String { text }

    /// Source text between two UTF-16 offsets.
    public func substring(_ from: Int, _ to: Int) -> String {
        let f = max(0, min(from, utf16.count)), t = max(f, min(to, utf16.count))
        return String(decoding: utf16[f..<t], as: UTF16.self)
    }

    /// Jericho `getAllStartTags(name)` (nil = every start tag).
    public func startTags(_ name: String? = nil) -> [HTMLTag] {
        let n = name?.lowercased()
        return tags.filter { !$0.isEnd && (n == nil || $0.name == n) }
    }

    /// The end tag closing `start` (Jericho `getElement().getEndTag()`); nil if missing.
    public func endTag(for start: HTMLTag) -> HTMLTag? {
        guard let i = tags.firstIndex(where: { $0.begin == start.begin }) else { return nil }
        var depth = 0
        for t in tags[(i + 1)...] where t.name == start.name {
            if t.isEnd {
                if depth == 0 { return t }
                depth -= 1
            } else {
                depth += 1
            }
        }
        return nil
    }

    /// End offset of the element started by `start` (end of the source if unclosed).
    public func elementEnd(_ start: HTMLTag) -> Int { endTag(for: start)?.end ?? utf16.count }

    /// Begin offset of the element's end tag (end of the source if unclosed).
    public func contentEnd(_ start: HTMLTag) -> Int { endTag(for: start)?.begin ?? utf16.count }

    // MARK: Parsing

    private static let lt: UInt16 = 60, gt: UInt16 = 62, slash: UInt16 = 47, bang: UInt16 = 33
    private static let question: UInt16 = 63, percent: UInt16 = 37, dash: UInt16 = 45
    private static let quote: UInt16 = 34, apos: UInt16 = 39, eq: UInt16 = 61

    private func isNameChar(_ c: UInt16) -> Bool {
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 95 || c == 58 || c > 127
    }

    private func isSpace(_ c: UInt16) -> Bool { c == 32 || c == 9 || c == 10 || c == 13 || c == 12 }

    private func indexOf(_ pattern: String, from: Int, caseInsensitive: Bool = false) -> Int? {
        let p = Array((caseInsensitive ? pattern.lowercased() : pattern).utf16)
        guard !p.isEmpty, from >= 0 else { return nil }
        var i = from
        while i + p.count <= utf16.count {
            var ok = true
            for j in 0..<p.count {
                var c = utf16[i + j]
                if caseInsensitive, c >= 65, c <= 90 { c += 32 }
                if c != p[j] { ok = false; break }
            }
            if ok { return i }
            i += 1
        }
        return nil
    }

    private func parse() {
        let s = utf16
        var i = 0
        while i < s.count {
            guard s[i] == Self.lt, i + 1 < s.count else { i += 1; continue }
            let c = s[i + 1]
            if c == Self.bang {
                if i + 3 < s.count, s[i + 2] == Self.dash, s[i + 3] == Self.dash {
                    i = (indexOf("-->", from: i + 4).map { $0 + 3 }) ?? s.count
                } else {
                    i = (indexOf(">", from: i + 2).map { $0 + 1 }) ?? s.count
                }
                continue
            }
            if c == Self.question {
                i = (indexOf(">", from: i + 2).map { $0 + 1 }) ?? s.count
                continue
            }
            if c == Self.percent {
                i = (indexOf("%>", from: i + 2).map { $0 + 2 }) ?? s.count
                continue
            }
            let isEnd = c == Self.slash
            var j = i + (isEnd ? 2 : 1)
            let nameStart = j
            while j < s.count, isNameChar(s[j]) { j += 1 }
            if j == nameStart { i += 1; continue }
            let name = String(decoding: s[nameStart..<j], as: UTF16.self).lowercased()
            var attributes: [HTMLAttribute] = []
            // attributes
            while j < s.count {
                while j < s.count, isSpace(s[j]) || (s[j] == Self.slash && j + 1 < s.count && s[j + 1] != Self.gt) { j += 1 }
                if j >= s.count || s[j] == Self.gt { break }
                if s[j] == Self.slash { j += 1; continue }
                if s[j] == Self.lt { break }
                let aStart = j
                while j < s.count, !isSpace(s[j]), s[j] != Self.eq, s[j] != Self.gt, !(s[j] == Self.slash && j + 1 < s.count && s[j + 1] == Self.gt) { j += 1 }
                let aName = String(decoding: s[aStart..<j], as: UTF16.self)
                var k = j
                while k < s.count, isSpace(s[k]) { k += 1 }
                var value: String?
                if k < s.count, s[k] == Self.eq {
                    k += 1
                    while k < s.count, isSpace(s[k]) { k += 1 }
                    if k < s.count, s[k] == Self.quote || s[k] == Self.apos {
                        let q = s[k]
                        let vStart = k + 1
                        var e = vStart
                        while e < s.count, s[e] != q { e += 1 }
                        value = String(decoding: s[vStart..<min(e, s.count)], as: UTF16.self)
                        j = min(e + 1, s.count)
                    } else {
                        let vStart = k
                        var e = k
                        while e < s.count, !isSpace(s[e]), s[e] != Self.gt { e += 1 }
                        value = String(decoding: s[vStart..<e], as: UTF16.self)
                        j = e
                    }
                }
                if aName.isEmpty { j += 1; continue }
                attributes.append(HTMLAttribute(name: aName, value: value, source: String(decoding: s[aStart..<j], as: UTF16.self)))
            }
            let end = (j < s.count && s[j] == Self.gt) ? j + 1 : j
            tags.append(HTMLTag(name: name, isEnd: isEnd, begin: i, end: end, attributes: isEnd ? [] : attributes))
            i = end
            if !isEnd, name == "style" || name == "script" {
                // raw text element: skip to its end tag
                if let e = indexOf("</" + name, from: i, caseInsensitive: true) { i = e } else { i = s.count }
            }
        }
    }
}

/// Jericho `OutputDocument`: a source with replaced segments.
final class HTMLOutputDocument {
    private let source: HTMLSource
    private var replacements: [(begin: Int, end: Int, text: String)] = []

    init(_ source: HTMLSource) { self.source = source }

    func replace(_ begin: Int, _ end: Int, with text: String) {
        replacements.append((begin, end, text))
    }

    func insert(at position: Int, _ text: String) {
        replacements.append((position, position, text))
    }

    /// Jericho `writeTo(writer, begin, end)`.
    func text(from: Int = 0, to: Int? = nil) -> String {
        let to = to ?? source.utf16.count
        var result = ""
        var pos = from
        let sorted = replacements.enumerated().sorted { a, b in
            a.element.begin != b.element.begin ? a.element.begin < b.element.begin : a.offset < b.offset
        }.map(\.element)
        for r in sorted where r.begin >= from && r.end <= to && r.begin >= pos {
            result += source.substring(pos, r.begin)
            result += r.text
            pos = r.end
        }
        result += source.substring(pos, to)
        return result
    }
}
