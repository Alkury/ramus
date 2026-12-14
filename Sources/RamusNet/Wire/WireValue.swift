// Part of Ramus for macOS, GPL-3.0.
// New protocol code (no Java origin): the tagged value model and its compact binary encoding
// used by the RamusNet RPC protocol. See `Protocol/ProtocolSpec.swift` for the full spec.

import Foundation

/// A self-describing value as it travels on the wire.
///
/// Every `Any?` the engine API can produce or accept is mapped to a `WireValue` by
/// `WireCoder` (built-in model types, primitives, collections) and by plugin codecs
/// (`ValueCodecRegistry`). The binary form is:
///
/// ```
/// value   := tag:u8 body
/// tag 0   null
/// tag 1/2 false / true
/// tag 3   int      zig-zag LEB128 varint (64-bit)
/// tag 4   double   8 bytes IEEE-754 big-endian
/// tag 5   string   varint byteCount, UTF-8 bytes
/// tag 6   data     varint byteCount, bytes
/// tag 7   date     8-byte double: seconds since 1970-01-01T00:00:00Z
/// tag 8   array    varint count, value*
/// tag 9   map      varint count, (string-body key, value)*   (keys sorted when encoding)
/// tag 10  record   kind:u8, varint count, value*             (built-in model objects)
/// tag 11  ext      string-body typeKey, value                 (plugin codecs)
/// ```
public indirect enum WireValue: Hashable, CustomStringConvertible {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case data(Data)
    case date(Date)
    case array([WireValue])
    case map([String: WireValue])
    case record(WireRecordKind, [WireValue])
    case ext(String, WireValue)

    public var description: String {
        switch self {
        case .null: return "null"
        case .bool(let b): return String(b)
        case .int(let i): return String(i)
        case .double(let d): return String(d)
        case .string(let s): return "\"\(s)\""
        case .data(let d): return "<\(d.count) bytes>"
        case .date(let d): return d.description
        case .array(let a): return "[" + a.map(\.description).joined(separator: ", ") + "]"
        case .map(let m): return "{" + m.keys.sorted().map { "\($0): \(m[$0]!)" }.joined(separator: ", ") + "}"
        case .record(let k, let f): return "\(k)(" + f.map(\.description).joined(separator: ", ") + ")"
        case .ext(let k, let v): return "ext<\(k)>(\(v))"
        }
    }

    // MARK: typed accessors (lenient; used by decoders)

    public var isNull: Bool { if case .null = self { return true }; return false }
    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(exactly: d)
        default: return nil
        }
    }
    public var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        default: return nil
        }
    }
    public var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    public var dataValue: Data? { if case .data(let d) = self { return d }; return nil }
    public var dateValue: Date? { if case .date(let d) = self { return d }; return nil }
    public var arrayValue: [WireValue]? { if case .array(let a) = self { return a }; return nil }
    public var mapValue: [String: WireValue]? { if case .map(let m) = self { return m }; return nil }
}

/// Built-in record kinds (`tag 10`). Persisted only on the wire — never renumber.
public enum WireRecordKind: UInt8, Hashable, CustomStringConvertible {
    /// `[id, qualifierId, name]`
    case element = 1
    /// `[id, name, isSystem, attributeForName, [attribute...], [systemAttribute...]]`
    case qualifier = 2
    /// `[id, name, attributeType, isSystem]`
    case attribute = 3
    /// `[pluginName, typeName, isComparable, isLight, isHistorySupport]`
    case attributeType = 4
    /// `[javaClassName, {fieldName: value}]` — a `Persistent` row (see `WireCoder`).
    case persistent = 5
    /// `[[save...], [update...], [delete...], [oldUpdate...], removeBranchInfo]`
    case transaction = 6
    /// `[elementId, attributeId, formula|null, autoRecalculate]`
    case calculateInfo = 7
    /// `[branchId, parentBranchId, reason, user, type, module, creationTime, [children...]]`
    case branch = 8
    /// `[pluginName, delete("CAN"|"CAN_NOT"|"WARNING"), pluginAnswer]`
    case deleteStatus = 9
    /// `[[deleteStatus...], alwaysDenied]`
    case deleteStatusList = 10
    /// `[field, value]`
    case findObject = 11
    /// Attribute value sent as converter rows (fallback): `[[[persistent...]...]]` — the
    /// receiver runs its own `AttributeConverter.toObject`.
    case attributeRows = 12
    /// `[login, name, [groupName...]]` — `RamusUser` (never carries a password).
    case user = 13
    /// `[name, [qualifierId...]]` — `RamusGroup`.
    case group = 14
    /// `[id, time, type, user, changeType, oldValue, newValue, {attr: int}]` — `ServerLogEvent`.
    case logEvent = 15
    /// `[sessionId, login, name, address, connectedAt, isAdmin]` — `SessionInfo`.
    case sessionInfo = 16
    /// A value the sender could not encode; receivers treat it as "unknown" (`[typeName]`).
    case unencodable = 17

    public var description: String { "R\(rawValue)" }
}

// MARK: - Binary encoding

/// Errors raised while decoding malformed wire data.
public struct WireFormatError: Error, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { "Malformed wire data: \(message)" }
}

/// Appends wire primitives to a `Data` buffer (big-endian, LEB128 varints).
public struct WireWriter {
    public var data = Data()

    public init(capacity: Int = 256) { data.reserveCapacity(capacity) }

    public mutating func writeByte(_ b: UInt8) { data.append(b) }

    public mutating func writeUInt32(_ v: UInt32) {
        data.append(UInt8(truncatingIfNeeded: v >> 24))
        data.append(UInt8(truncatingIfNeeded: v >> 16))
        data.append(UInt8(truncatingIfNeeded: v >> 8))
        data.append(UInt8(truncatingIfNeeded: v))
    }

    public mutating func writeUInt16(_ v: UInt16) {
        data.append(UInt8(truncatingIfNeeded: v >> 8))
        data.append(UInt8(truncatingIfNeeded: v))
    }

    /// Unsigned LEB128.
    public mutating func writeVarUInt(_ v: UInt64) {
        var v = v
        while v >= 0x80 {
            data.append(UInt8(truncatingIfNeeded: v) | 0x80)
            v >>= 7
        }
        data.append(UInt8(v))
    }

    /// Zig-zag signed varint.
    public mutating func writeVarInt(_ v: Int) {
        let i = Int64(v)
        writeVarUInt(UInt64(bitPattern: (i << 1) ^ (i >> 63)))
    }

    public mutating func writeDouble(_ d: Double) {
        let bits = d.bitPattern
        for shift in stride(from: 56, through: 0, by: -8) { data.append(UInt8(truncatingIfNeeded: bits >> UInt64(shift))) }
    }

    public mutating func writeBytes(_ d: Data) {
        writeVarUInt(UInt64(d.count))
        data.append(d)
    }

    public mutating func writeString(_ s: String) { writeBytes(Data(s.utf8)) }

    public mutating func write(_ value: WireValue) {
        switch value {
        case .null: writeByte(0)
        case .bool(let b): writeByte(b ? 2 : 1)
        case .int(let i): writeByte(3); writeVarInt(i)
        case .double(let d): writeByte(4); writeDouble(d)
        case .string(let s): writeByte(5); writeString(s)
        case .data(let d): writeByte(6); writeBytes(d)
        case .date(let d): writeByte(7); writeDouble(d.timeIntervalSince1970)
        case .array(let a):
            writeByte(8); writeVarUInt(UInt64(a.count))
            for v in a { write(v) }
        case .map(let m):
            writeByte(9); writeVarUInt(UInt64(m.count))
            for k in m.keys.sorted() { writeString(k); write(m[k]!) }
        case .record(let kind, let fields):
            writeByte(10); writeByte(kind.rawValue); writeVarUInt(UInt64(fields.count))
            for f in fields { write(f) }
        case .ext(let key, let v):
            writeByte(11); writeString(key); write(v)
        }
    }
}

/// Reads wire primitives from a byte buffer.
public struct WireReader {
    private let bytes: [UInt8]
    public private(set) var offset = 0
    /// Nesting guard against hostile input.
    public var maxDepth = 256

    public init(_ data: Data) { bytes = [UInt8](data) }

    public var isAtEnd: Bool { offset >= bytes.count }
    public var remaining: Int { bytes.count - offset }

    public mutating func readByte() throws -> UInt8 {
        guard offset < bytes.count else { throw WireFormatError("unexpected end of data") }
        defer { offset += 1 }
        return bytes[offset]
    }

    public mutating func readUInt16() throws -> UInt16 {
        let a = UInt16(try readByte()), b = UInt16(try readByte())
        return (a << 8) | b
    }

    public mutating func readUInt32() throws -> UInt32 {
        var v: UInt32 = 0
        for _ in 0..<4 { v = (v << 8) | UInt32(try readByte()) }
        return v
    }

    public mutating func readVarUInt() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            let b = try readByte()
            if shift >= 64 { throw WireFormatError("varint too long") }
            result |= UInt64(b & 0x7F) << shift
            if b & 0x80 == 0 { return result }
            shift += 7
        }
    }

    public mutating func readVarInt() throws -> Int {
        let u = try readVarUInt()
        let v = Int64(bitPattern: (u >> 1) ^ (0 &- (u & 1)))
        return Int(v)
    }

    public mutating func readDouble() throws -> Double {
        var bits: UInt64 = 0
        for _ in 0..<8 { bits = (bits << 8) | UInt64(try readByte()) }
        return Double(bitPattern: bits)
    }

    public mutating func readBytes() throws -> Data {
        let n = try readVarUInt()
        guard n <= UInt64(remaining) else { throw WireFormatError("length \(n) exceeds remaining \(remaining)") }
        let d = Data(bytes[offset..<(offset + Int(n))])
        offset += Int(n)
        return d
    }

    public mutating func readString() throws -> String {
        let d = try readBytes()
        guard let s = String(data: d, encoding: .utf8) else { throw WireFormatError("invalid UTF-8") }
        return s
    }

    private mutating func readCount() throws -> Int {
        let n = try readVarUInt()
        // Every element needs at least one byte; reject impossible counts early.
        guard n <= UInt64(remaining) else { throw WireFormatError("count \(n) exceeds remaining \(remaining)") }
        return Int(n)
    }

    public mutating func readValue() throws -> WireValue { try readValue(depth: 0) }

    private mutating func readValue(depth: Int) throws -> WireValue {
        guard depth < maxDepth else { throw WireFormatError("nesting too deep") }
        let tag = try readByte()
        switch tag {
        case 0: return .null
        case 1: return .bool(false)
        case 2: return .bool(true)
        case 3: return .int(try readVarInt())
        case 4: return .double(try readDouble())
        case 5: return .string(try readString())
        case 6: return .data(try readBytes())
        case 7: return .date(Date(timeIntervalSince1970: try readDouble()))
        case 8:
            let n = try readCount()
            var a: [WireValue] = []
            a.reserveCapacity(n)
            for _ in 0..<n { a.append(try readValue(depth: depth + 1)) }
            return .array(a)
        case 9:
            let n = try readCount()
            var m: [String: WireValue] = [:]
            for _ in 0..<n {
                let k = try readString()
                m[k] = try readValue(depth: depth + 1)
            }
            return .map(m)
        case 10:
            let raw = try readByte()
            guard let kind = WireRecordKind(rawValue: raw) else { throw WireFormatError("unknown record kind \(raw)") }
            let n = try readCount()
            var f: [WireValue] = []
            f.reserveCapacity(n)
            for _ in 0..<n { f.append(try readValue(depth: depth + 1)) }
            return .record(kind, f)
        case 11:
            let key = try readString()
            return .ext(key, try readValue(depth: depth + 1))
        default:
            throw WireFormatError("unknown tag \(tag)")
        }
    }
}

public extension WireValue {
    /// Binary encoding of this value.
    var encoded: Data {
        var w = WireWriter()
        w.write(self)
        return w.data
    }

    /// Decodes exactly one value occupying all of `data`.
    static func decode(_ data: Data) throws -> WireValue {
        var r = WireReader(data)
        let v = try r.readValue()
        guard r.isAtEnd else { throw WireFormatError("\(r.remaining) trailing bytes") }
        return v
    }
}
