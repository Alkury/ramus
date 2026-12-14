// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.format.PersistentCodec.
//
// Converts persistent rows to YAML values and back. Contextual columns (`elementId`,
// `attributeId`, `valueBranchId`) are left out: the position in the tree says them.
// With an engine, columns that reference elements / qualifiers / attributes are written
// as stable ids (`-1` when the target does not exist). A persistent with a single
// non-contextual column is written as that column's bare value.

import Foundation

public final class PersistentCodec {
    public static let element = "element"
    public static let qualifier = "qualifier"
    public static let attribute = "attribute"

    /// Java `REFERENCE_EXCEPTIONS`: `@Long` columns that actually hold element ids.
    static let referenceExceptions: [String: String] = {
        let simple = "com.ramussoft.core.attribute.simple."
        return [
            simple + "HierarchicalPersistent#parentElementId": element,
            simple + "HierarchicalPersistent#previousElementId": element,
            simple + "OtherElementPersistent#otherElement": element,
            "com.ramussoft.idef0.attribute.SectorBorderPersistent#function": element,
            "com.ramussoft.idef0.attribute.AnyToAnyPersistent#otherElement": element,
            "com.ramussoft.chart.core.ChartLinkPersistent#otherElementId": element,
            "com.ramussoft.chart.core.TableChartPersistent#otherElementId": element,
        ]
    }()

    private let engine: IEngine?
    private var exists: [String: Bool] = [:]

    public init(engine: IEngine? = nil) {
        self.engine = engine
    }

    static func isContextual(_ field: String) -> Bool {
        field == "elementId" || field == "attributeId" || field == "valueBranchId"
    }

    /// Non-contextual fields in Java `PersistentWrapper.getFields()` order (sorted by name).
    static func fields(_ type: Persistent.Type) -> [PersistentFieldDescriptor] {
        type.schema.fields
            .filter { !isContextual($0.name) }
            .sorted { JavaChars.less($0.name, $1.name) }
    }

    /// Java `toMap(Persistent)`.
    public func toMap(_ persistent: Persistent) -> YamlMap {
        let type = Swift.type(of: persistent)
        var result = YamlMap()
        for f in PersistentCodec.fields(type) {
            let value = f.get(persistent)
            if value.isNull { continue }
            if let kind = referenceKind(type, f) {
                result[f.name] = encodeReference(kind, value)
            } else {
                result[f.name] = PersistentCodec.encode(f.type, value)
            }
        }
        return result
    }

    /// Java `toValue(Persistent)`.
    public func toValue(_ persistent: Persistent) -> YamlValue {
        let map = toMap(persistent)
        if let single = singleField(Swift.type(of: persistent)), map.count == 1, let v = map[single] {
            return v
        }
        return .map(map)
    }

    /// Java `singleField(Class)`.
    public func singleField(_ type: Persistent.Type) -> String? {
        let f = PersistentCodec.fields(type)
        return f.count == 1 ? f[0].name : nil
    }

    /// Java `fromValue(Class, Object)`.
    public func fromValue(_ type: Persistent.Type, _ value: YamlValue) throws -> Persistent {
        if case .map(let m) = value { return try fromMap(type, m) }
        guard let single = singleField(type) else {
            throw FormatError.invalid("Type \(type.schema.javaClassName) has several fields, expected a map, not \(value)")
        }
        return try fromMap(type, YamlMap([(single, value)]))
    }

    /// Java `fromMap(Class, Map)`.
    public func fromMap(_ type: Persistent.Type, _ values: YamlMap) throws -> Persistent {
        let persistent = type.init()
        for f in PersistentCodec.fields(type) {
            guard let raw = values[f.name], !raw.isNull else {
                // Java: boxed fields become null, primitives keep their constructor value.
                let old = f.get(persistent)
                f.set(persistent, .null)
                if !f.get(persistent).isNull { f.set(persistent, old) }
                continue
            }
            if let kind = referenceKind(type, f) {
                f.set(persistent, .int(try PersistentCodec.decodeReference(kind, raw)))
            } else {
                f.set(persistent, try PersistentCodec.decode(f.type, raw))
            }
        }
        return persistent
    }

    private func referenceKind(_ type: Persistent.Type, _ f: PersistentFieldDescriptor) -> String? {
        guard engine != nil else { return nil }
        switch f.type {
        case .element: return PersistentCodec.element
        case .qualifier: return PersistentCodec.qualifier
        case .attribute: return PersistentCodec.attribute
        default: return PersistentCodec.referenceExceptions[type.schema.javaClassName + "#" + f.name]
        }
    }

    private func encodeReference(_ kind: String, _ value: PersistentValue) -> YamlValue {
        guard let numericId = value.intValue, numericId >= 0, exists(kind, numericId) else { return .int(-1) }
        return .string(StableIds.of(kind, numericId))
    }

    private func exists(_ kind: String, _ numericId: Int) -> Bool {
        let key = kind + "#" + String(numericId)
        if let cached = exists[key] { return cached }
        let found: Bool
        switch kind {
        case PersistentCodec.element: found = engine?.element(withId: numericId) != nil
        case PersistentCodec.qualifier: found = engine?.qualifier(withId: numericId) != nil
        default: found = engine?.attribute(withId: numericId) != nil
        }
        exists[key] = found
        return found
    }

    private static func decodeReference(_ kind: String, _ raw: YamlValue) throws -> Int {
        if let n = raw.numberAsInt { return n }
        return try StableIds.toNumericId(kind, raw.javaString ?? "")
    }

    static func encode(_ type: PersistentFieldType, _ value: PersistentValue) -> YamlValue {
        switch value {
        case .null: return .null
        case .int(let i): return type == .double ? .double(Double(i)) : .int(i)
        case .double(let d): return .double(d)
        case .text(let s): return .string(s)
        case .date(let d): return .string(XmlDates.format(d))
        case .binary(let b): return .string(b.base64EncodedString())
        }
    }

    static func decode(_ type: PersistentFieldType, _ raw: YamlValue) throws -> PersistentValue {
        switch type {
        case .binary:
            guard let s = raw.javaString, let d = Data(base64Encoded: s) else {
                throw FormatError.invalid("Illegal base64 value: \(raw)")
            }
            return .binary(d)
        case .date:
            guard let d = XmlDates.parse(raw.javaString ?? "") else {
                throw FormatError.invalid("Unparsable date: \(raw)")
            }
            return .date(d)
        case .text:
            return .text(raw.javaString ?? "")
        case .double:
            return .double(try number(raw))
        case .element, .attribute, .long, .id, .qualifier, .integer, .valueBranchId:
            if case .int(let i) = raw { return .int(i) }
            let d = try number(raw)
            guard d.isFinite else { throw FormatError.invalid("Not an integer: \(raw)") }
            return .int(Int(d.rounded(.towardZero)))
        }
    }

    private static func number(_ raw: YamlValue) throws -> Double {
        switch raw {
        case .int(let i): return Double(i)
        case .double(let d): return d
        default:
            let s = raw.javaString ?? ""
            // Java `new BigDecimal(raw.toString())`.
            guard s.range(of: "^[+-]?([0-9]+\\.?[0-9]*|\\.[0-9]+)([eE][+-]?[0-9]+)?$", options: .regularExpression) != nil,
                  let d = Double(s)
            else { throw FormatError.invalid("Not a number: \(raw)") }
            return d
        }
    }
}
