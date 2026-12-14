// Part of Ramus for macOS, GPL-3.0.
// New protocol code: maps RamusCore model objects and `Any?` values to `WireValue` and back.

import Foundation
import RamusCore

/// Converts between engine values and `WireValue`s.
///
/// One coder per side of a connection; it needs a `PersistentRegistry` to rebuild `Persistent`
/// rows (the client uses its own `PluginFactory.persistentRegistry`, the server the session's).
public final class WireCoder {
    /// Registries searched in order when decoding a persistent by Java class name.
    public var persistentRegistries: [PersistentRegistry]
    public let codecs: ValueCodecRegistry

    public init(persistentRegistries: [PersistentRegistry] = [], codecs: ValueCodecRegistry = .shared) {
        self.persistentRegistries = persistentRegistries
        self.codecs = codecs
    }

    // MARK: - Generic values

    /// Encodes any supported value. Supported: nil, Bool, all integer types, Double/Float,
    /// String, Data, Date, Decimal, arrays, dictionaries, the core model types
    /// (`Element`, `Qualifier`, `Attribute`, `AttributeType`, `Persistent`, `Transaction`,
    /// `CalculateInfo`, `Branch`, `DeleteStatus(List)`, `FindObject`), the admin models, and
    /// any type with a codec in `ValueCodecRegistry`.
    public func encode(_ value: Any?) throws -> WireValue {
        guard let v = flattenOptional(value) else { return .null }
        if let w = v as? WireValue { return .ext("wire", w) }
        // Foundation numbers (e.g. from property lists) — before the Swift casts, which would
        // bridge an NSNumber(bool) to Int.
        if type(of: v) is NSNumber.Type, let n = v as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return .bool(n.boolValue) }
            if CFNumberIsFloatType(n) { return .double(n.doubleValue) }
            return .int(n.intValue)
        }
        // Exact Swift scalar types (avoid NSNumber bridging ambiguity).
        switch v {
        case let b as Bool where type(of: v) == Bool.self: return .bool(b)
        case let i as Int: return .int(i)
        case let i as Int8: return .int(Int(i))
        case let i as Int16: return .int(Int(i))
        case let i as Int32: return .int(Int(i))
        case let i as Int64: return .int(Int(i))
        case let i as UInt8: return .int(Int(i))
        case let i as UInt16: return .int(Int(i))
        case let i as UInt32: return .int(Int(i))
        case let i as UInt: return .int(Int(truncatingIfNeeded: i))
        case let i as UInt64: return .int(Int(truncatingIfNeeded: i))
        case let d as Double: return .double(d)
        case let f as Float: return .double(Double(f))
        case let s as String: return .string(s)
        case let s as Substring: return .string(String(s))
        case let d as Data: return .data(d)
        case let d as Date: return .date(d)
        case let d as Decimal: return .ext("Decimal", .string(d.description))
        default: break
        }
        if let s = v as? NSString { return .string(s as String) }
        if let c = codecs.typeCodec(forValue: v) { return .ext(c.key, try c.encode(v, self)) }
        switch v {
        case let e as Element: return encodeElement(e)
        case let q as Qualifier: return encodeQualifier(q)
        case let a as Attribute: return encodeAttribute(a)
        case let t as AttributeType: return encodeAttributeType(t)
        case let p as Persistent: return encodePersistent(p)
        case let t as Transaction: return encodeTransaction(t)
        case let c as CalculateInfo: return encodeCalculateInfo(c)
        case let b as Branch: return encodeBranch(b)
        case let d as DeleteStatus: return encodeDeleteStatus(d)
        case let d as DeleteStatusList: return encodeDeleteStatusList(d)
        case let f as FindObject: return try encodeFindObject(f)
        case let u as RamusUser: return encodeUser(u)
        case let g as RamusGroup: return encodeGroup(g)
        case let e as ServerLogEvent: return encodeLogEvent(e)
        case let s as SessionInfo: return encodeSessionInfo(s)
        default: break
        }
        if let a = v as? [Any] { return .array(try a.map { try encode($0) }) }
        if let d = v as? [String: Any] {
            var m: [String: WireValue] = [:]
            for (k, x) in d { m[k] = try encode(x) }
            return .map(m)
        }
        if let d = v as? [AnyHashable: Any] {
            // Non-string keys: list of [key, value] pairs.
            return .ext("pairs", .array(try d.map { .array([try encode($0.key.base), try encode($0.value)]) }))
        }
        if let s = v as? Set<AnyHashable> { return .ext("set", .array(try s.map { try encode($0.base) })) }
        throw RamusNetError.encoding("no wire codec for \(type(of: v))")
    }

    /// Decodes a value produced by `encode`.
    public func decode(_ wire: WireValue) throws -> Any? {
        switch wire {
        case .null: return nil
        case .bool(let b): return b
        case .int(let i): return i
        case .double(let d): return d
        case .string(let s): return s
        case .data(let d): return d
        case .date(let d): return d
        case .array(let a):
            let items = try a.map { try decode($0) }
            if items.contains(where: { $0 == nil }) { return items }
            return items.map { $0! }
        case .map(let m):
            var d: [String: Any] = [:]
            for (k, w) in m { if let x = try decode(w) { d[k] = x } }
            return d
        case .record(let kind, _):
            switch kind {
            case .element: return try decodeElement(wire)
            case .qualifier: return try decodeQualifier(wire)
            case .attribute: return try decodeAttribute(wire)
            case .attributeType: return try decodeAttributeType(wire)
            case .persistent: return try decodePersistent(wire)
            case .transaction: return try decodeTransaction(wire)
            case .calculateInfo: return try decodeCalculateInfo(wire)
            case .branch: return try decodeBranch(wire)
            case .deleteStatus: return try decodeDeleteStatus(wire)
            case .deleteStatusList: return try decodeDeleteStatusList(wire)
            case .findObject: return try decodeFindObject(wire)
            case .user: return try decodeUser(wire)
            case .group: return try decodeGroup(wire)
            case .logEvent: return try decodeLogEvent(wire)
            case .sessionInfo: return try decodeSessionInfo(wire)
            case .attributeRows: return try decodeRows(wire)
            case .unencodable: return nil
            }
        case .ext(let key, let payload):
            switch key {
            case "wire": return payload
            case "Decimal": return payload.stringValue.flatMap { Decimal(string: $0) }
            case "pairs":
                var d: [AnyHashable: Any] = [:]
                for p in payload.arrayValue ?? [] {
                    guard let kv = p.arrayValue, kv.count == 2, let k = try decode(kv[0]) as? AnyHashable else { continue }
                    d[k] = try decode(kv[1])
                }
                return d
            case "set":
                return Set(try (payload.arrayValue ?? []).compactMap { try decode($0) as? AnyHashable })
            default:
                if let c = codecs.typeCodec(forKey: key) { return try c.decode(payload, self) }
                if key.hasPrefix("attr:") {
                    // Attribute codec value outside attribute context: best effort.
                    return try decode(payload)
                }
                throw RamusNetError.encoding("no wire codec for ext type \(key)")
            }
        }
    }

    // MARK: - Attribute values

    /// Encodes an attribute value: registered attribute codec, else generic encoding, else
    /// converter rows (decoded by the receiver's converter). `engine`/`converter` enable the
    /// row fallback.
    public func encodeAttributeValue(_ value: Any?, attribute: Attribute, elementId: Int,
                                     engine: IEngine?, converter: AttributeConverter?) throws -> WireValue {
        guard let v = flattenOptional(value) else { return .null }
        if let c = codecs.codec(for: attribute.attributeType) {
            return .ext("attr:" + attribute.attributeType.description, try c.encode(v, coder: self))
        }
        do {
            return try encode(v)
        } catch {
            guard let converter = converter, let engine = engine else { throw error }
            let rows = converter.toPersistents(v, elementId: elementId, attributeId: attribute.id, engine: engine)
            return encodeRows(rows)
        }
    }

    /// Like `encodeAttributeValue` but never throws: unencodable values become
    /// `record(.unencodable)` (receivers then reload the value instead of trusting it).
    public func encodeAttributeValueLossy(_ value: Any?, attribute: Attribute, elementId: Int,
                                          engine: IEngine?, converter: AttributeConverter?) -> WireValue {
        do {
            return try encodeAttributeValue(value, attribute: attribute, elementId: elementId, engine: engine, converter: converter)
        } catch {
            return .record(.unencodable, [.string(String(describing: value.map { type(of: $0) }))])
        }
    }

    public func decodeAttributeValue(_ wire: WireValue, attribute: Attribute, elementId: Int,
                                     engine: IEngine?, converter: AttributeConverter?) throws -> Any? {
        switch wire {
        case .ext(let key, let payload) where key.hasPrefix("attr:"):
            guard let c = codecs.codec(for: attribute.attributeType) else {
                throw RamusNetError.encoding("no attribute codec registered for \(attribute.attributeType)")
            }
            return try c.decode(payload, coder: self)
        case .record(.attributeRows, _):
            let rows = try decodeRows(wire)
            guard let converter = converter, let engine = engine else {
                throw RamusNetError.encoding("no converter for \(attribute.attributeType)")
            }
            return converter.toObject(rows, elementId: elementId, attributeId: attribute.id, engine: engine)
        default:
            return try decode(wire)
        }
    }

    // MARK: - Model objects

    public func encodeElement(_ e: Element) -> WireValue {
        .record(.element, [.int(e.id), .int(e.qualifierId), .string(e.name)])
    }

    public func decodeElement(_ w: WireValue) throws -> Element {
        let f = try fields(w, .element, 3)
        return Element(id: try int(f[0]), qualifierId: try int(f[1]), name: f[2].stringValue)
    }

    public func encodeAttributeType(_ t: AttributeType) -> WireValue {
        .record(.attributeType, [.string(t.pluginName), .string(t.typeName), .bool(t.isComparable),
                                 .bool(t.isLight), .bool(t.isHistorySupport)])
    }

    public func decodeAttributeType(_ w: WireValue) throws -> AttributeType {
        let f = try fields(w, .attributeType, 5)
        return AttributeType(pluginName: try string(f[0]), typeName: try string(f[1]),
                             isComparable: f[2].boolValue ?? true, isLight: f[3].boolValue ?? true,
                             isHistorySupport: f[4].boolValue ?? true)
    }

    public func encodeAttribute(_ a: Attribute) -> WireValue {
        .record(.attribute, [.int(a.id), .string(a.name), encodeAttributeType(a.attributeType), .bool(a.isSystem)])
    }

    public func decodeAttribute(_ w: WireValue) throws -> Attribute {
        let f = try fields(w, .attribute, 4)
        return Attribute(id: try int(f[0]), name: f[1].stringValue ?? "", attributeType: try decodeAttributeType(f[2]),
                         isSystem: f[3].boolValue ?? false)
    }

    public func encodeQualifier(_ q: Qualifier) -> WireValue {
        .record(.qualifier, [.int(q.id), .string(q.name), .bool(q.isSystem), .int(q.attributeForName),
                             .array(q.attributes.map(encodeAttribute)), .array(q.systemAttributes.map(encodeAttribute))])
    }

    public func decodeQualifier(_ w: WireValue) throws -> Qualifier {
        let f = try fields(w, .qualifier, 6)
        let q = Qualifier(id: try int(f[0]), name: f[1].stringValue ?? "", isSystem: f[2].boolValue ?? false)
        q.attributeForName = f[3].intValue ?? -1
        q.attributes = try (f[4].arrayValue ?? []).map(decodeAttribute)
        q.systemAttributes = try (f[5].arrayValue ?? []).map(decodeAttribute)
        return q
    }

    public func encodePersistentValue(_ v: PersistentValue) -> WireValue {
        switch v {
        case .null: return .null
        case .int(let i): return .int(i)
        case .double(let d): return .double(d)
        case .text(let s): return .string(s)
        case .date(let d): return .date(d)
        case .binary(let d): return .data(d)
        }
    }

    public func decodePersistentValue(_ w: WireValue) -> PersistentValue {
        switch w {
        case .int(let i): return .int(i)
        case .double(let d): return .double(d)
        case .string(let s): return .text(s)
        case .date(let d): return .date(d)
        case .data(let d): return .binary(d)
        case .bool(let b): return .int(b ? 1 : 0)
        default: return .null
        }
    }

    public func encodePersistent(_ p: Persistent) -> WireValue {
        var m: [String: WireValue] = [:]
        for (k, v) in p.record().values { m[k] = encodePersistentValue(v) }
        return .record(.persistent, [.string(p.schema.javaClassName), .map(m)])
    }

    public func persistentType(forJavaClass name: String) -> Persistent.Type? {
        for r in persistentRegistries { if let t = r.type(forJavaClass: name) { return t } }
        return nil
    }

    public func decodePersistent(_ w: WireValue) throws -> Persistent {
        let f = try fields(w, .persistent, 2)
        let cls = try string(f[0])
        guard let type = persistentType(forJavaClass: cls) else {
            throw RamusNetError.encoding("unknown persistent class \(cls) (plugin not loaded on this side?)")
        }
        var rec = PersistentRecord()
        for (k, v) in f[1].mapValue ?? [:] { rec[k] = decodePersistentValue(v) }
        return type.init(record: rec)
    }

    /// `[[Persistent]]` (one list per table).
    public func encodePersistentLists(_ lists: [[Persistent]]) -> WireValue {
        .array(lists.map { .array($0.map(encodePersistent)) })
    }

    public func decodePersistentLists(_ w: WireValue) throws -> [[Persistent]] {
        try (w.arrayValue ?? []).map { try ($0.arrayValue ?? []).map(decodePersistent) }
    }

    func encodeRows(_ rows: [[Persistent]]) -> WireValue {
        .record(.attributeRows, [encodePersistentLists(rows)])
    }

    func decodeRows(_ w: WireValue) throws -> [[Persistent]] {
        let f = try fields(w, .attributeRows, 1)
        return try decodePersistentLists(f[0])
    }

    public func encodeTransaction(_ t: Transaction) -> WireValue {
        .record(.transaction, [.array(t.save.map(encodePersistent)), .array(t.update.map(encodePersistent)),
                               .array(t.delete.map(encodePersistent)), .array(t.oldUpdate.map(encodePersistent)),
                               .bool(t.removeBranchInfo)])
    }

    public func decodeTransaction(_ w: WireValue) throws -> Transaction {
        let f = try fields(w, .transaction, 5)
        let t = Transaction(save: try (f[0].arrayValue ?? []).map(decodePersistent),
                            update: try (f[1].arrayValue ?? []).map(decodePersistent),
                            delete: try (f[2].arrayValue ?? []).map(decodePersistent))
        t.oldUpdate = try (f[3].arrayValue ?? []).map(decodePersistent)
        t.removeBranchInfo = f[4].boolValue ?? false
        return t
    }

    public func encodeCalculateInfo(_ c: CalculateInfo) -> WireValue {
        .record(.calculateInfo, [.int(c.elementId), .int(c.attributeId), c.formula.map { .string($0) } ?? .null, .bool(c.autoRecalculate)])
    }

    public func decodeCalculateInfo(_ w: WireValue) throws -> CalculateInfo {
        let f = try fields(w, .calculateInfo, 4)
        return CalculateInfo(elementId: try int(f[0]), attributeId: try int(f[1]), formula: f[2].stringValue,
                             autoRecalculate: f[3].boolValue ?? true)
    }

    public func encodeBranch(_ b: Branch) -> WireValue {
        .record(.branch, [.int(b.branchId), .int(b.parentBranchId), opt(b.reason), opt(b.user), .int(b.type),
                          opt(b.module), .date(b.creationTime), .array(b.children.map(encodeBranch))])
    }

    public func decodeBranch(_ w: WireValue) throws -> Branch {
        let f = try fields(w, .branch, 8)
        let b = Branch(branchId: try int(f[0]), parentBranchId: f[1].intValue ?? 0, reason: f[2].stringValue,
                       type: f[4].intValue ?? 0, module: f[5].stringValue)
        b.user = f[3].stringValue
        b.creationTime = f[6].dateValue ?? Date()
        b.children = try (f[7].arrayValue ?? []).map(decodeBranch)
        return b
    }

    public func encodeDeleteStatus(_ d: DeleteStatus) -> WireValue {
        .record(.deleteStatus, [opt(d.pluginName), .string(d.delete.rawValue), opt(d.pluginAnswer)])
    }

    public func decodeDeleteStatus(_ w: WireValue) throws -> DeleteStatus {
        let f = try fields(w, .deleteStatus, 3)
        return DeleteStatus(pluginName: f[0].stringValue, delete: Delete(rawValue: f[1].stringValue ?? "") ?? .warning,
                            pluginAnswer: f[2].stringValue)
    }

    public func encodeDeleteStatusList(_ d: DeleteStatusList) -> WireValue {
        .record(.deleteStatusList, [.array(d.statuses.map(encodeDeleteStatus)), .bool(d.alwaysDenied)])
    }

    public func decodeDeleteStatusList(_ w: WireValue) throws -> DeleteStatusList {
        let f = try fields(w, .deleteStatusList, 2)
        return DeleteStatusList(try (f[0].arrayValue ?? []).map(decodeDeleteStatus), alwaysDenied: f[1].boolValue ?? false)
    }

    public func encodeFindObject(_ f: FindObject) throws -> WireValue {
        .record(.findObject, [opt(f.field), try encode(f.object)])
    }

    public func decodeFindObject(_ w: WireValue) throws -> FindObject {
        let f = try fields(w, .findObject, 2)
        return FindObject(field: f[0].stringValue, object: try decode(f[1]))
    }

    // MARK: - Admin models

    public func encodeUser(_ u: RamusUser) -> WireValue {
        .record(.user, [.string(u.login), .string(u.name), .array(u.groups.map { .string($0) })])
    }

    public func decodeUser(_ w: WireValue) throws -> RamusUser {
        let f = try fields(w, .user, 3)
        return RamusUser(login: try string(f[0]), name: f[1].stringValue ?? "",
                         groups: (f[2].arrayValue ?? []).compactMap(\.stringValue))
    }

    public func encodeGroup(_ g: RamusGroup) -> WireValue {
        .record(.group, [.string(g.name), .array(g.qualifierIds.map { .int($0) })])
    }

    public func decodeGroup(_ w: WireValue) throws -> RamusGroup {
        let f = try fields(w, .group, 2)
        return RamusGroup(name: try string(f[0]), qualifierIds: (f[1].arrayValue ?? []).compactMap(\.intValue))
    }

    public func encodeLogEvent(_ e: ServerLogEvent) -> WireValue {
        var attrs: [String: WireValue] = [:]
        if let a = e.attributeId { attrs["attribute_id"] = .int(a) }
        if let a = e.elementId { attrs["element_id"] = .int(a) }
        if let a = e.qualifierId { attrs["qualifier_id"] = .int(a) }
        return .record(.logEvent, [.int(e.id), .date(e.time), .string(e.type), opt(e.user), .int(e.changeType),
                                   opt(e.oldValue), opt(e.newValue), .map(attrs)])
    }

    public func decodeLogEvent(_ w: WireValue) throws -> ServerLogEvent {
        let f = try fields(w, .logEvent, 8)
        let attrs = f[7].mapValue ?? [:]
        return ServerLogEvent(id: try int(f[0]), time: f[1].dateValue ?? Date(), type: f[2].stringValue ?? "engine",
                              user: f[3].stringValue, changeType: f[4].intValue ?? ServerLogEvent.dataUpdated,
                              oldValue: f[5].stringValue, newValue: f[6].stringValue,
                              attributeId: attrs["attribute_id"]?.intValue, elementId: attrs["element_id"]?.intValue,
                              qualifierId: attrs["qualifier_id"]?.intValue)
    }

    public func encodeSessionInfo(_ s: SessionInfo) -> WireValue {
        .record(.sessionInfo, [.int(s.sessionId), opt(s.login), opt(s.userName), .string(s.remoteAddress),
                               .date(s.connectedAt), .bool(s.isAdmin)])
    }

    public func decodeSessionInfo(_ w: WireValue) throws -> SessionInfo {
        let f = try fields(w, .sessionInfo, 6)
        return SessionInfo(sessionId: try int(f[0]), login: f[1].stringValue, userName: f[2].stringValue,
                           remoteAddress: f[3].stringValue ?? "", connectedAt: f[4].dateValue ?? Date(),
                           isAdmin: f[5].boolValue ?? false)
    }

    // MARK: - helpers

    private func opt(_ s: String?) -> WireValue { s.map { .string($0) } ?? .null }

    func fields(_ w: WireValue, _ kind: WireRecordKind, _ count: Int) throws -> [WireValue] {
        guard case .record(let k, let f) = w, k == kind else { throw RamusNetError.malformed("expected \(kind), got \(w)") }
        guard f.count >= count else { throw RamusNetError.malformed("\(kind) needs \(count) fields, got \(f.count)") }
        return f
    }

    func int(_ w: WireValue) throws -> Int {
        guard let i = w.intValue else { throw RamusNetError.malformed("expected int, got \(w)") }
        return i
    }

    func string(_ w: WireValue) throws -> String {
        guard let s = w.stringValue else { throw RamusNetError.malformed("expected string, got \(w)") }
        return s
    }
}
