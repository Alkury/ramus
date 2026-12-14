// Part of Ramus for macOS, GPL-3.0.
// New protocol code: plugin-extensible codecs that map attribute values (`Any?` in the core
// API) to `WireValue`s. Replaces Java object serialization of attribute values.

import Foundation
import RamusCore

/// Encodes/decodes values of one attribute type (registered per `AttributeType`).
///
/// Plugins whose converters produce values that the generic coder can't represent (custom
/// structs/classes that aren't `Persistent`s) register one of these, e.g. from their module's
/// `register()`:
/// ```swift
/// ValueCodecRegistry.shared.register(MyCodec(), for: AttributeType(pluginName: "IDEF0", typeName: "X"))
/// ```
/// Without a codec the coder tries the generic encoding and then the converter fallback
/// (the value is shipped as converter rows and rebuilt by the receiver's `AttributeConverter`).
public protocol AttributeValueCodec: AnyObject {
    func encode(_ value: Any, coder: WireCoder) throws -> WireValue
    func decode(_ wire: WireValue, coder: WireCoder) throws -> Any?
}

/// Closure-backed `AttributeValueCodec`.
public final class ClosureAttributeValueCodec: AttributeValueCodec {
    private let enc: (Any, WireCoder) throws -> WireValue
    private let dec: (WireValue, WireCoder) throws -> Any?
    public init(encode: @escaping (Any, WireCoder) throws -> WireValue,
                decode: @escaping (WireValue, WireCoder) throws -> Any?) {
        enc = encode
        dec = decode
    }
    public func encode(_ value: Any, coder: WireCoder) throws -> WireValue { try enc(value, coder) }
    public func decode(_ wire: WireValue, coder: WireCoder) throws -> Any? { try dec(wire, coder) }
}

/// Process-wide registry of value codecs: per attribute type, and per Swift value type (for
/// arbitrary objects appearing inside values or remote-function arguments). Thread-safe.
public final class ValueCodecRegistry: @unchecked Sendable {
    public static let shared = ValueCodecRegistry()

    struct TypeCodec {
        let key: String
        let encode: (Any, WireCoder) throws -> WireValue
        let decode: (WireValue, WireCoder) throws -> Any
    }

    private let lock = NSLock()
    private var attributeCodecs: [AttributeType: AttributeValueCodec] = [:]
    private var typeCodecsByType: [ObjectIdentifier: TypeCodec] = [:]
    private var typeCodecsByKey: [String: TypeCodec] = [:]

    public init() {}

    /// Registers (or replaces) the codec for an attribute type.
    public func register(_ codec: AttributeValueCodec, for type: AttributeType) {
        lock.lock(); defer { lock.unlock() }
        attributeCodecs[type] = codec
    }

    public func codec(for type: AttributeType) -> AttributeValueCodec? {
        lock.lock(); defer { lock.unlock() }
        return attributeCodecs[type]
    }

    /// Registers a codec for a concrete Swift type `T`. `key` is the stable, namespaced wire
    /// name (e.g. `"IDEF0.FRectangle"`); values are sent as `ext(key, payload)`.
    public func register<T>(_ type: T.Type, key: String,
                            encode: @escaping (T, WireCoder) throws -> WireValue,
                            decode: @escaping (WireValue, WireCoder) throws -> T) {
        let c = TypeCodec(key: key,
                          encode: { v, coder in
                              guard let t = v as? T else { throw RamusNetError.encoding("expected \(T.self)") }
                              return try encode(t, coder)
                          },
                          decode: { w, coder in try decode(w, coder) })
        lock.lock(); defer { lock.unlock() }
        typeCodecsByType[ObjectIdentifier(type)] = c
        typeCodecsByKey[key] = c
    }

    func typeCodec(forValue value: Any) -> TypeCodec? {
        lock.lock(); defer { lock.unlock() }
        return typeCodecsByType[ObjectIdentifier(Swift.type(of: value))]
    }

    func typeCodec(forKey key: String) -> TypeCodec? {
        lock.lock(); defer { lock.unlock() }
        return typeCodecsByKey[key]
    }

    /// For tests.
    public func removeAll() {
        lock.lock(); defer { lock.unlock() }
        attributeCodecs.removeAll()
        typeCodecsByType.removeAll()
        typeCodecsByKey.removeAll()
    }
}

/// Unwraps `Optional<...>` hidden inside an `Any` (e.g. elements of `[String?]`).
@inline(__always)
func flattenOptional(_ value: Any?) -> Any? {
    guard let v = value else { return nil }
    let m = Mirror(reflecting: v)
    if m.displayStyle == .optional {
        guard let child = m.children.first else { return nil }
        return flattenOptional(child.value)
    }
    return v
}

/// Java `Object.equals` for attribute values held in `Any?` (used by the client cache).
public func wireValuesEqual(_ a: Any?, _ b: Any?) -> Bool {
    let a = flattenOptional(a), b = flattenOptional(b)
    switch (a, b) {
    case (nil, nil): return true
    case (nil, _), (_, nil): return false
    case let (x as AnyHashable, y as AnyHashable): return x == y
    case let (x as Persistent, y as Persistent): return x.hasSameFieldValues(as: y) && x.hasSamePrimaryKey(as: y)
    case let (x as [Any], y as [Any]):
        return x.count == y.count && zip(x, y).allSatisfy { wireValuesEqual($0, $1) }
    default:
        return String(describing: a!) == String(describing: b!)
    }
}
