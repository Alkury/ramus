// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.format.yaml.YamlFormat
// (which configured snakeyaml-engine 2.7: block style, indent 2, no line splitting,
// strings single-quoted or literal, plain "safe" keys, JSON schema).
//
// Swift has no snakeyaml-engine, so the emitter below is a hand port of the parts of
// snakeyaml-engine's `Emitter` (state machine, indentation, scalar analysis, style choice,
// single/double-quoted and literal writers) that this dialect reaches, so that a document
// written here is byte-identical to the one Java writes. Parsing uses Yams (libyaml) for
// the syntax and resolves plain scalars with snakeyaml-engine's JSON-schema rules.

import Foundation
import Yams

// MARK: - Document model

/// A YAML value of the project format (Java: `Map<String,Object>` / `List<Object>` /
/// `String` / `Long` / `Double` / `Boolean` / `null`).
public indirect enum YamlValue: Equatable, CustomStringConvertible {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case list([YamlValue])
    case map(YamlMap)

    public var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
    public var listValue: [YamlValue]? { if case .list(let l) = self { return l } else { return nil } }
    public var mapValue: YamlMap? { if case .map(let m) = self { return m } else { return nil } }
    public var boolValue: Bool? { if case .bool(let b) = self { return b } else { return nil } }
    public var isNull: Bool { if case .null = self { return true } else { return false } }

    /// Java `instanceof Number` -> `longValue()`.
    public var numberAsInt: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return d.isFinite ? Int(d) : nil
        default: return nil
        }
    }

    /// Java `value.toString()` (used by `text(map, key)` in ProjectReader).
    public var javaString: String? {
        switch self {
        case .null: return nil
        case .bool(let b): return b ? "true" : "false"
        case .int(let i): return String(i)
        case .double(let d): return JavaNumbers.doubleToString(d)
        case .string(let s): return s
        case .list(let l): return "[" + l.map { $0.javaString ?? "null" }.joined(separator: ", ") + "]"
        case .map(let m): return "{" + m.entries.map { "\($0.key)=\($0.value.javaString ?? "null")" }.joined(separator: ", ") + "}"
        }
    }

    public var description: String { javaString ?? "null" }
}

/// Insertion-ordered string-keyed map (Java `LinkedHashMap<String,Object>`).
public struct YamlMap: Equatable {
    public private(set) var entries: [(key: String, value: YamlValue)] = []
    private var index: [String: Int] = [:]

    public init() {}

    public init(_ pairs: [(String, YamlValue)]) {
        for (k, v) in pairs { self[k] = v }
    }

    public var count: Int { entries.count }
    public var isEmpty: Bool { entries.isEmpty }
    public var keys: [String] { entries.map { $0.key } }

    public subscript(key: String) -> YamlValue? {
        get { index[key].map { entries[$0].value } }
        set {
            if let v = newValue {
                if let i = index[key] { entries[i].value = v } else {
                    index[key] = entries.count
                    entries.append((key, v))
                }
            } else if let i = index[key] {
                entries.remove(at: i)
                index = [:]
                for (j, e) in entries.enumerated() { index[e.key] = j }
            }
        }
    }

    /// Java `TreeMap<String,Object>`: a copy with keys in `String.compareTo` order.
    public func sortedByKey() -> YamlMap {
        var m = YamlMap()
        for e in entries.sorted(by: { JavaChars.less($0.key, $1.key) }) { m[e.key] = e.value }
        return m
    }

    public static func == (a: YamlMap, b: YamlMap) -> Bool {
        a.entries.count == b.entries.count
            && zip(a.entries, b.entries).allSatisfy { $0.key == $1.key && $0.value == $1.value }
    }
}

// MARK: - Public entry points

/// Java `YamlFormat`: the restricted YAML dialect of the project tree.
public enum YamlFormat {
    /// Java `YamlFormat.write(document, out)`: the UTF-8 bytes of `document`.
    public static func write(_ document: YamlMap) -> Data {
        Data(dump(document).utf8)
    }

    /// The document as text, byte-identical to snakeyaml-engine as configured by Java.
    public static func dump(_ document: YamlMap) -> String {
        let e = YamlEmitter()
        e.emitDocument(.map(document))
        return e.output
    }

    /// Java `YamlFormat.read(in)`: an empty document reads as an empty map; a non-map top
    /// level, duplicate keys or a syntax error throw.
    public static func read(_ data: Data) throws -> YamlMap {
        guard let text = String(data: data, encoding: .utf8) else {
            throw FormatError.invalid("The document is not valid UTF-8")
        }
        return try read(text)
    }

    public static func read(_ text: String) throws -> YamlMap {
        let (prepared, protect) = LibyamlCompat.prepare(text)
        let node: Node?
        do {
            node = try Yams.compose(yaml: prepared, .basic)
        } catch {
            throw FormatError.invalid("\(error)")
        }
        guard let node = node else { return YamlMap() }
        let value = try convert(node, protect)
        if value.isNull { return YamlMap() }
        guard case .map(let m) = value else {
            throw FormatError.invalid("Expected a map at the top level, not \(value)")
        }
        return m
    }

    private static func convert(_ node: Node, _ protect: LibyamlCompat) throws -> YamlValue {
        switch node {
        case .scalar(let s):
            return resolve(s, protect)
        case .sequence(let seq):
            return .list(try seq.map { try convert($0, protect) })
        case .mapping(let mapping):
            var m = YamlMap()
            for (k, v) in mapping {
                let key: String
                switch try convert(k, protect) {
                case .string(let s): key = s
                case .null: key = "null"
                case let other: key = other.javaString ?? ""
                }
                if m[key] != nil { throw FormatError.invalid("Duplicate key \"\(key)\"") }
                m[key] = try convert(v, protect)
            }
            return .map(m)
        case .alias:
            throw FormatError.invalid("Aliases are not allowed")
        }
    }

    // snakeyaml-engine 2.7 JsonScalarResolver patterns.
    private static let intPattern = try! NSRegularExpression(pattern: "^(?:-?(?:0|[1-9][0-9]*))$")
    private static let floatPattern = try! NSRegularExpression(
        pattern: "^(?:(-?(0|[1-9][0-9]*)(\\.[0-9]*)?([eE][-+]?[0-9]+)?)|(-?\\.inf)|(\\.nan))$")

    static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// Java implicit tag resolution of a plain scalar (JSON schema).
    static func implicitTag(_ s: String) -> String {
        if s.isEmpty || s == "null" { return "null" }
        if s == "true" || s == "false" { return "bool" }
        if let f = s.utf16.first, (f >= 0x30 && f <= 0x39) || f == 0x2D {
            if matches(intPattern, s) { return "int" }
        }
        if let f = s.utf16.first, (f >= 0x30 && f <= 0x39) || f == 0x2D || f == 0x2E {
            if matches(floatPattern, s) { return "float" }
        }
        return "str"
    }

    private static func resolve(_ s: Node.Scalar, _ protect: LibyamlCompat) -> YamlValue {
        let tag = s.tag.description
        let text = protect.restore(s.string)
        let kind: String
        if tag.isEmpty || tag == "?" || tag == Tag.Name.str.rawValue {
            // implicit (plain) or the implicit str tag of quoted scalars
            kind = s.style == .plain ? implicitTag(text) : "str"
        } else if tag.hasPrefix("tag:yaml.org,2002:") {
            kind = String(tag.dropFirst("tag:yaml.org,2002:".count))
        } else {
            kind = "str"
        }
        switch kind {
        case "null": return .null
        case "bool": return .bool(text == "true")
        case "int": return Int(text).map(YamlValue.int) ?? (Double(text).map(YamlValue.double) ?? .string(text))
        case "float":
            switch text {
            case ".inf": return .double(.infinity)
            case "-.inf": return .double(-.infinity)
            case ".nan": return .double(.nan)
            default: return Double(text).map(YamlValue.double) ?? .string(text)
            }
        default: return .string(text)
        }
    }
}

/// libyaml implements YAML 1.1, where U+0085, U+2028 and U+2029 break lines (and are
/// folded into spaces inside quoted scalars) and U+FEFF is not allowed inside a document.
/// snakeyaml-engine (YAML 1.2) writes all four raw. To read them back unchanged they are
/// swapped for unused private-use characters before parsing and restored afterwards.
struct LibyamlCompat {
    private var map: [Unicode.Scalar: Unicode.Scalar] = [:]
    private var back: [Unicode.Scalar: Unicode.Scalar] = [:]

    static func prepare(_ text: String) -> (String, LibyamlCompat) {
        var source = Substring(text)
        if source.unicodeScalars.first == "\u{FEFF}" { source = source.dropFirst() } // leading BOM
        var compat = LibyamlCompat()
        let risky: [Unicode.Scalar] = ["\u{85}", "\u{2028}", "\u{2029}", "\u{FEFF}"]
        let present = Set(source.unicodeScalars.filter { risky.contains($0) })
        if present.isEmpty { return (String(source), compat) }
        let used = Set(source.unicodeScalars.map { $0.value })
        var candidate: UInt32 = 0xF0000
        for r in risky where present.contains(r) {
            while used.contains(candidate) { candidate += 1 }
            let placeholder = Unicode.Scalar(candidate)!
            compat.map[r] = placeholder
            compat.back[placeholder] = r
            candidate += 1
        }
        var out = String.UnicodeScalarView()
        for u in source.unicodeScalars { out.append(compat.map[u] ?? u) }
        return (String(out), compat)
    }

    func restore(_ s: String) -> String {
        if back.isEmpty { return s }
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars { out.append(back[u] ?? u) }
        return String(out)
    }
}

// MARK: - Java number formatting

enum JavaNumbers {
    /// Java `Double.toString(double)` (JDK 19+ shortest-digits algorithm; Swift's
    /// `description` yields the same shortest digits, only the layout differs).
    static func doubleToString(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
        if d == 0 { return d.sign == .minus ? "-0.0" : "0.0" }
        var s = d.magnitude.description
        let negative = d < 0
        // Split Swift's description into significant digits and a decimal exponent.
        var exp10 = 0
        if let e = s.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            exp10 = Int(s[s.index(after: e)...])!
            s = String(s[..<e])
        }
        var intPart = s
        var fracPart = ""
        if let dot = s.firstIndex(of: ".") {
            intPart = String(s[..<dot])
            fracPart = String(s[s.index(after: dot)...])
        }
        var digits = intPart + fracPart
        var pointPos = intPart.count + exp10 // digits[0..<pointPos] is the integer part
        while digits.hasPrefix("0") && digits.count > 1 {
            digits.removeFirst()
            pointPos -= 1
        }
        while digits.hasSuffix("0") && digits.count > 1 { digits.removeLast() }
        if digits.count == 1 {
            // Java renders at least two digits ("d.d"): among the two-digit decimals that
            // round to `d` it picks the one closest to the exact binary value.
            let two = String(format: "%.1e", d.magnitude) // "4.9e-324", correctly rounded
            let e = two.firstIndex(of: "e")!
            let mantissa = two[..<e].replacingOccurrences(of: ".", with: "")
            let exponent = Int(two[two.index(after: e)...])!
            if Double(two) == d.magnitude {
                digits = mantissa.hasSuffix("0") ? String(mantissa.prefix(1)) : mantissa
                pointPos = exponent + 1
            }
        }
        // value = 0.d1d2...dn * 10^pointPos ; scientific exponent = pointPos - 1
        let sciExp = pointPos - 1
        var out = negative ? "-" : ""
        if sciExp >= -3 && sciExp < 7 {
            if pointPos <= 0 {
                out += "0." + String(repeating: "0", count: -pointPos) + digits
            } else if pointPos >= digits.count {
                out += digits + String(repeating: "0", count: pointPos - digits.count) + ".0"
            } else {
                let i = digits.index(digits.startIndex, offsetBy: pointPos)
                out += digits[..<i] + "." + digits[i...]
            }
        } else {
            let first = digits.prefix(1)
            let rest = digits.dropFirst()
            out += first + "." + (rest.isEmpty ? "0" : String(rest)) + "E" + String(sciExp)
        }
        return out
    }
}

// MARK: - Emitter (port of snakeyaml-engine 2.7 Emitter, block subset)

final class YamlEmitter {
    private(set) var output = ""

    private let bestIndent = 2
    private let maxSimpleKeyLength = 128

    private var indent: Int?
    private var indents: [Int?] = []
    private var column = 0
    private var whitespace = true
    private var indention = true
    private var openEnded = false
    private var rootContext = false
    private var mappingContext = false
    private var simpleKeyContext = false

    private enum ScalarStyle { case plain, singleQuoted, doubleQuoted, literal }

    /// A scalar event: text, the style the representer asked for, and the tag.
    private struct ScalarEvent {
        var value: String
        var requested: ScalarStyle
        /// `tag:yaml.org,2002:` suffix: str, int, float, bool, null.
        var tag: String
        /// Java `ImplicitTuple`.
        var plainImplicit: Bool
        var nonPlainImplicit: Bool
    }

    func emitDocument(_ root: YamlValue) {
        // ExpectDocumentStart (implicit, no "---") -> ExpectDocumentRoot
        expectNode(root, root: true, mapping: false, simpleKey: false)
        // ExpectDocumentEnd (implicit)
        writeIndent()
        // StreamEnd: snakeyaml-engine 2.7 writes no "..." even after a "|+" scalar.
    }

    // MARK: representer

    private func scalarEvent(for value: YamlValue, isKey: Bool) -> ScalarEvent? {
        switch value {
        case .string(let s):
            if isKey && YamlEmitter.isSafePlainKey(s) {
                return event(s, .plain, "str")
            }
            return event(s, s.utf16.contains(0x0A) ? .literal : .singleQuoted, "str")
        case .int(let i):
            return event(String(i), .plain, "int")
        case .bool(let b):
            return event(b ? "true" : "false", .plain, "bool")
        case .null:
            return event("null", .plain, "null")
        case .double(let d):
            let text: String
            if d.isNaN { text = ".nan" } else if d == .infinity { text = ".inf" } else if d == -.infinity {
                text = "-.inf"
            } else { text = JavaNumbers.doubleToString(d) }
            return event(text, .plain, "float")
        case .list, .map:
            return nil
        }
    }

    private func event(_ value: String, _ style: ScalarStyle, _ tag: String) -> ScalarEvent {
        // Serializer: ImplicitTuple(tag == resolved(value, implicit=true), tag == STR)
        ScalarEvent(value: value, requested: style, tag: tag,
                    plainImplicit: YamlFormat.implicitTag(value) == tag,
                    nonPlainImplicit: tag == "str")
    }

    /// Java `QuotingRepresenter.isSafePlainKey`.
    static func isSafePlainKey(_ key: String) -> Bool {
        let units = Array(key.utf16)
        guard let first = units.first else { return false }
        if !JavaChars.isLetter(first) && first != 0x5F { return false }
        for c in units where !JavaChars.isLetterOrDigit(c) && c != 0x5F && c != 0x2D && c != 0x2E {
            return false
        }
        return true
    }

    // MARK: states

    private func expectNode(_ value: YamlValue, root: Bool, mapping: Bool, simpleKey: Bool) {
        rootContext = root
        mappingContext = mapping
        simpleKeyContext = simpleKey
        switch value {
        case .list(let items):
            if items.isEmpty {
                writeIndicator("[", needWhitespace: true, whitespace: true, indention: false)
                increaseIndent(flow: true, indentless: false)
                indent = indents.removeLast()
                writeIndicator("]", needWhitespace: false, whitespace: false, indention: false)
            } else {
                expectBlockSequence(items)
            }
        case .map(let m):
            if m.isEmpty {
                writeIndicator("{", needWhitespace: true, whitespace: true, indention: false)
                increaseIndent(flow: true, indentless: false)
                indent = indents.removeLast()
                writeIndicator("}", needWhitespace: false, whitespace: false, indention: false)
            } else {
                expectBlockMapping(m)
            }
        default:
            expectScalar(scalarEvent(for: value, isKey: simpleKey || isKeyNode)!)
        }
    }

    /// Set while emitting a complex (`? `) key, whose representation is still a key.
    private var isKeyNode = false

    private func expectScalar(_ ev: ScalarEvent) {
        increaseIndent(flow: true, indentless: false)
        processScalar(ev)
        indent = indents.removeLast()
    }

    private func expectBlockSequence(_ items: [YamlValue]) {
        let indentless = mappingContext && !indention
        increaseIndent(flow: false, indentless: indentless)
        for item in items {
            writeIndent()
            writeIndicator("-", needWhitespace: true, whitespace: false, indention: true)
            expectNode(item, root: false, mapping: false, simpleKey: false)
        }
        indent = indents.removeLast()
    }

    private func expectBlockMapping(_ m: YamlMap) {
        increaseIndent(flow: false, indentless: false)
        for (key, value) in m.entries {
            writeIndent()
            let keyEvent = scalarEvent(for: .string(key), isKey: true)!
            if checkSimpleKey(keyEvent) {
                expectNode(.string(key), root: false, mapping: true, simpleKey: true)
                writeIndicator(":", needWhitespace: false, whitespace: false, indention: false)
            } else {
                writeIndicator("?", needWhitespace: true, whitespace: false, indention: true)
                isKeyNode = true
                expectNode(.string(key), root: false, mapping: true, simpleKey: false)
                isKeyNode = false
                writeIndent()
                writeIndicator(":", needWhitespace: true, whitespace: false, indention: true)
            }
            expectNode(value, root: false, mapping: true, simpleKey: false)
        }
        indent = indents.removeLast()
    }

    private func checkSimpleKey(_ ev: ScalarEvent) -> Bool {
        // The serializer always passes the tag; prepareTag("tag:yaml.org,2002:str") = "!!str".
        let length = ("!!" + ev.tag).utf16.count + ev.value.utf16.count
        let analysis = ScalarAnalysis(ev.value)
        return length < maxSimpleKeyLength && !analysis.empty && !analysis.multiline
    }

    private func increaseIndent(flow: Bool, indentless: Bool) {
        indents.append(indent)
        if indent == nil {
            indent = flow ? bestIndent : 0
        } else if !indentless {
            indent! += bestIndent
        }
    }

    // MARK: scalars

    private func chooseStyle(_ ev: ScalarEvent, _ a: ScalarAnalysis) -> ScalarStyle {
        if ev.requested == .doubleQuoted { return .doubleQuoted }
        if ev.requested == .plain && ev.plainImplicit {
            if !(simpleKeyContext && (a.empty || a.multiline)) && a.allowBlockPlain {
                return .plain
            }
        }
        if ev.requested == .literal {
            if !simpleKeyContext && a.allowBlock { return .literal }
        }
        if ev.requested == .plain || ev.requested == .singleQuoted {
            if a.allowSingleQuoted && !(simpleKeyContext && a.multiline) { return .singleQuoted }
        }
        return .doubleQuoted
    }

    private func processScalar(_ ev: ScalarEvent) {
        let a = ScalarAnalysis(ev.value)
        let style = chooseStyle(ev, a)
        // processTag
        let omit = (style == .plain && ev.plainImplicit) || (style != .plain && ev.nonPlainImplicit)
        if !omit {
            writeIndicator("!!" + ev.tag, needWhitespace: true, whitespace: false, indention: false)
        }
        switch style {
        case .plain: writePlain(ev.value)
        case .singleQuoted: writeSingleQuoted(ev.value)
        case .doubleQuoted: writeDoubleQuoted(ev.value)
        case .literal: writeLiteral(ev.value)
        }
    }

    // MARK: writers

    private func write(_ s: String) { output += s }

    private func writeIndicator(_ indicator: String, needWhitespace: Bool, whitespace ws: Bool, indention ind: Bool) {
        let data = (whitespace || !needWhitespace) ? indicator : " " + indicator
        whitespace = ws
        indention = indention && ind
        column += data.utf16.count
        openEnded = false
        write(data)
    }

    private func writeIndent() {
        let indentToWrite = indent ?? 0
        if !indention || column > indentToWrite || (column == indentToWrite && !whitespace) {
            writeLineBreak(nil)
        }
        writeWhitespace(indentToWrite - column)
    }

    private func writeWhitespace(_ length: Int) {
        if length <= 0 { return }
        whitespace = true
        write(String(repeating: " ", count: length))
        column += length
    }

    private func writeLineBreak(_ data: String?) {
        whitespace = true
        indention = true
        column = 0
        write(data ?? "\n")
    }

    /// snakeyaml-engine 2.7 `Constant.LINEBR` (only LF; CR always forces double quotes).
    private static func isLineBreak(_ c: UInt16) -> Bool {
        c == 0x0A
    }

    private func writePlain(_ text: String) {
        if rootContext { openEnded = true }
        if text.isEmpty { return }
        if !whitespace {
            column += 1
            write(" ")
        }
        whitespace = false
        indention = false
        // Plain scalars of this dialect never contain spaces or breaks worth splitting
        // (split == false), so the text is written as is.
        column += text.utf16.count
        write(text)
    }

    private func writeSingleQuoted(_ text: String) {
        writeIndicator("'", needWhitespace: true, whitespace: false, indention: false)
        let u = Array(text.utf16)
        var spaces = false
        var breaks = false
        var start = 0
        var end = 0
        while end <= u.count {
            let ch: UInt16 = end < u.count ? u[end] : 0
            if spaces {
                if ch == 0 || ch != 0x20 {
                    column += end - start
                    write(String(decoding: u[start..<end], as: UTF16.self))
                    start = end
                }
            } else if breaks {
                if ch == 0 || !YamlEmitter.isLineBreak(ch) {
                    if u[start] == 0x0A { writeLineBreak(nil) }
                    for br in u[start..<end] {
                        if br == 0x0A { writeLineBreak(nil) } else {
                            writeLineBreak(String(decoding: [br], as: UTF16.self))
                        }
                    }
                    writeIndent()
                    start = end
                }
            } else {
                if ch == 0 || YamlEmitter.isLineBreak(ch) || ch == 0x20 || ch == 0x27 {
                    if start < end {
                        column += end - start
                        write(String(decoding: u[start..<end], as: UTF16.self))
                        start = end
                    }
                }
            }
            if ch == 0x27 {
                column += 2
                write("''")
                start = end + 1
            }
            if ch != 0 {
                spaces = ch == 0x20
                breaks = YamlEmitter.isLineBreak(ch)
            }
            end += 1
        }
        writeIndicator("'", needWhitespace: false, whitespace: false, indention: false)
    }

    private static let escapes: [UInt16: String] = [
        0x00: "0", 0x07: "a", 0x08: "b", 0x09: "t", 0x0A: "n", 0x0B: "v", 0x0C: "f", 0x0D: "r",
        0x1B: "e", 0x22: "\"", 0x5C: "\\", 0x85: "N", 0xA0: "_", 0x2028: "L", 0x2029: "P",
    ]

    /// snakeyaml-engine `StreamReader.isPrintable(int codePoint)`.
    private static func isPrintable(_ c: UInt32) -> Bool {
        (c >= 0x20 && c <= 0x7E) || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x85
            || (c >= 0xA0 && c <= 0xD7FF) || (c >= 0xE000 && c <= 0xFFFD) || (c >= 0x10000 && c <= 0x10FFFF)
    }

    private func writeDoubleQuoted(_ text: String) {
        writeIndicator("\"", needWhitespace: true, whitespace: false, indention: false)
        let u = Array(text.utf16)
        var start = 0
        var end = 0
        while end <= u.count {
            let ch: UInt16? = end < u.count ? u[end] : nil
            let special: Bool
            if let c = ch {
                special = c == 0x22 || c == 0x5C || c == 0x85 || c == 0x2028 || c == 0x2029 || c == 0xFEFF
                    || !(c >= 0x20 && c <= 0x7E)
            } else {
                special = true
            }
            if special {
                if start < end {
                    column += end - start
                    write(String(decoding: u[start..<end], as: UTF16.self))
                    start = end
                }
                if let c = ch {
                    var data: String
                    if let e = YamlEmitter.escapes[c] {
                        data = "\\" + e
                    } else {
                        var codePoint = UInt32(c)
                        var pair = false
                        if UTF16.isLeadSurrogate(c) && end + 1 < u.count && UTF16.isTrailSurrogate(u[end + 1]) {
                            codePoint = 0x10000 + ((UInt32(c) - 0xD800) << 10) + (UInt32(u[end + 1]) - 0xDC00)
                            pair = true
                        }
                        if YamlEmitter.isPrintable(codePoint) && !(codePoint >= 0xD800 && codePoint <= 0xDFFF) {
                            data = String(Unicode.Scalar(codePoint)!)
                            if pair { end += 1 }
                        } else if c <= 0xFF {
                            let s = "0" + String(c, radix: 16)
                            data = "\\x" + s.suffix(2)
                        } else if pair {
                            end += 1
                            let s = "000" + String(codePoint, radix: 16)
                            data = "\\U" + s.suffix(8)
                        } else {
                            let s = "000" + String(c, radix: 16)
                            data = "\\u" + s.suffix(4)
                        }
                    }
                    column += data.utf16.count
                    write(data)
                    start = end + 1
                }
            }
            end += 1
        }
        writeIndicator("\"", needWhitespace: false, whitespace: false, indention: false)
    }

    private func blockHints(_ u: [UInt16]) -> String {
        var hints = ""
        if YamlEmitter.isLineBreak(u[0]) || u[0] == 0x20 { hints += String(bestIndent) }
        let last = u[u.count - 1]
        if !YamlEmitter.isLineBreak(last) {
            hints += "-"
        } else if u.count == 1 || YamlEmitter.isLineBreak(u[u.count - 2]) {
            hints += "+"
        }
        return hints
    }

    private func writeLiteral(_ text: String) {
        let u = Array(text.utf16)
        let hints = blockHints(u)
        writeIndicator("|" + hints, needWhitespace: true, whitespace: false, indention: false)
        if hints.hasSuffix("+") { openEnded = true }
        writeLineBreak(nil)
        var breaks = true
        var start = 0
        var end = 0
        while end <= u.count {
            let ch: UInt16 = end < u.count ? u[end] : 0
            let atEnd = end >= u.count
            if breaks {
                if atEnd || !YamlEmitter.isLineBreak(ch) {
                    for br in u[start..<end] {
                        if br == 0x0A { writeLineBreak(nil) } else {
                            writeLineBreak(String(decoding: [br], as: UTF16.self))
                        }
                    }
                    if !atEnd { writeIndent() }
                    start = end
                }
            } else {
                if atEnd || YamlEmitter.isLineBreak(ch) {
                    write(String(decoding: u[start..<end], as: UTF16.self))
                    if atEnd { writeLineBreak(nil) }
                    start = end
                }
            }
            if !atEnd { breaks = YamlEmitter.isLineBreak(ch) }
            end += 1
        }
    }
}

/// snakeyaml-engine `ScalarAnalysis` (Emitter.analyzeScalar), allowUnicode = true.
struct ScalarAnalysis {
    var empty = false
    var multiline = false
    var allowFlowPlain = true
    var allowBlockPlain = true
    var allowSingleQuoted = true
    var allowBlock = true

    init(_ scalar: String) {
        let u = Array(scalar.unicodeScalars.map { $0.value })
        if u.isEmpty {
            empty = true
            multiline = false
            allowFlowPlain = false
            allowBlockPlain = true
            allowSingleQuoted = true
            allowBlock = false
            return
        }
        var blockIndicators = false
        var flowIndicators = false
        var lineBreaks = false
        var specialCharacters = false
        var leadingSpace = false
        var leadingBreak = false
        var trailingSpace = false
        var trailingBreak = false
        var breakSpace = false
        var spaceBreak = false

        if scalar.hasPrefix("---") || scalar.hasPrefix("...") {
            blockIndicators = true
            flowIndicators = true
        }
        var precededByWhitespace = true
        var followedByWhitespace = u.count == 1 || ScalarAnalysis.isBlankOrBreak(u[1])
        var previousSpace = false
        var previousBreak = false
        func isBreak(_ c: UInt32) -> Bool { c == 0x0A } // Constant.LINEBR
        for index in 0..<u.count {
            let c = u[index]
            if index == 0 {
                if "#,[]{}&*!|>'\"%@`".unicodeScalars.contains(where: { $0.value == c }) {
                    flowIndicators = true
                    blockIndicators = true
                }
                if c == 0x3F || c == 0x3A { // ? :
                    flowIndicators = true
                    if followedByWhitespace { blockIndicators = true }
                }
                if c == 0x2D && followedByWhitespace { // -
                    flowIndicators = true
                    blockIndicators = true
                }
            } else {
                if ",?[]{}".unicodeScalars.contains(where: { $0.value == c }) { flowIndicators = true }
                if c == 0x3A {
                    flowIndicators = true
                    if followedByWhitespace { blockIndicators = true }
                }
                if c == 0x23 && precededByWhitespace {
                    flowIndicators = true
                    blockIndicators = true
                }
            }
            let lineBreak = isBreak(c)
            if lineBreak { lineBreaks = true }
            if !(c == 0x0A || (c >= 0x20 && c <= 0x7E)) {
                if c == 0x85 || (c >= 0xA0 && c <= 0xD7FF) || (c >= 0xE000 && c <= 0xFFFD)
                    || (c >= 0x10000 && c <= 0x10FFFF) {
                    // allowUnicode
                } else {
                    specialCharacters = true
                }
            }
            if c == 0x20 {
                if index == 0 { leadingSpace = true }
                if index == u.count - 1 { trailingSpace = true }
                if previousBreak { breakSpace = true }
                previousSpace = true
                previousBreak = false
            } else if lineBreak {
                if index == 0 { leadingBreak = true }
                if index == u.count - 1 { trailingBreak = true }
                if previousSpace { spaceBreak = true }
                previousSpace = false
                previousBreak = true
            } else {
                previousSpace = false
                previousBreak = false
            }
            precededByWhitespace = ScalarAnalysis.isBlank(c) || lineBreak
            followedByWhitespace = true
            if index + 2 < u.count {
                followedByWhitespace = ScalarAnalysis.isBlankOrBreak(u[index + 2])
            }
        }
        allowFlowPlain = true
        allowBlockPlain = true
        allowSingleQuoted = true
        allowBlock = true
        if leadingSpace || leadingBreak || trailingSpace || trailingBreak {
            allowFlowPlain = false
            allowBlockPlain = false
        }
        if trailingSpace { allowBlock = false }
        if breakSpace {
            allowFlowPlain = false
            allowBlockPlain = false
            allowSingleQuoted = false
        }
        if spaceBreak || specialCharacters {
            allowFlowPlain = false
            allowBlockPlain = false
            allowSingleQuoted = false
            allowBlock = false
        }
        if lineBreaks {
            allowFlowPlain = false
            allowBlockPlain = false
        }
        if flowIndicators { allowFlowPlain = false }
        if blockIndicators { allowBlockPlain = false }
        multiline = lineBreaks
        empty = false
    }

    /// `Constant.NULL_BL_T`: "\0 \t".
    static func isBlank(_ c: UInt32) -> Bool { c == 0 || c == 0x20 || c == 0x09 }
    /// `Constant.NULL_BL_T_LINEBR`.
    static func isBlankOrBreak(_ c: UInt32) -> Bool {
        isBlank(c) || c == 0x0A || c == 0x0D
    }
}
