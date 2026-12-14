// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Small helpers that reproduce Java library semantics the ported code
// relied on (String.compareTo, Long.hashCode, stable Collections.sort, numeric unboxing).

import Foundation

/// Java `String` semantics.
public enum JavaString {
    /// Java `String.compareTo`: lexicographic over UTF-16 code units (negative/0/positive).
    public static func compare(_ a: String, _ b: String) -> Int {
        var i1 = a.utf16.makeIterator()
        var i2 = b.utf16.makeIterator()
        while true {
            switch (i1.next(), i2.next()) {
            case (nil, nil): return 0
            case (nil, _): return -1
            case (_, nil): return 1
            case let (c1?, c2?): if c1 != c2 { return Int(c1) - Int(c2) }
            }
        }
    }

    /// Java `String.hashCode()` (`s[0]*31^(n-1) + ...` over UTF-16, 32-bit wrapping).
    public static func hashCode(_ s: String) -> Int32 {
        var h: Int32 = 0
        for c in s.utf16 { h = h &* 31 &+ Int32(c) }
        return h
    }
}

/// Java hash codes of the boxed/model types used as `Hashtable` keys.
public enum JavaHash {
    /// Java `Long.hashCode()` / `Unique.hashCode()`: `(int)(v ^ (v >>> 32))`.
    public static func long(_ v: Int) -> Int32 {
        let u = UInt64(bitPattern: Int64(v))
        return Int32(truncatingIfNeeded: u ^ (u >> 32))
    }

    /// Java `Element.hashCode()`: `31 * Unique.hashCode() + (int)(qualifierId ^ (qualifierId >>> 32))`.
    public static func element(id: Int, qualifierId: Int) -> Int32 {
        31 &* long(id) &+ long(qualifierId)
    }
}

/// Java value coercions. Java code cast attribute values (`(Long) value`, `(Double) value`);
/// Swift callers may hand over any integer/floating type or an `NSNumber`, so the converters
/// accept all of them.
public enum JavaValue {
    public static func long(_ value: Any?) -> Int? {
        switch value {
        case let v as Int: return v
        case let v as Int64: return Int(v)
        case let v as Int32: return Int(v)
        case let v as Int16: return Int(v)
        case let v as Int8: return Int(v)
        case let v as UInt: return Int(v)
        case let v as UInt32: return Int(v)
        case let v as Double: return Int(v)
        case let v as Float: return Int(v)
        case let v as NSNumber: return v.intValue
        case let v as String: return Int(v.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    public static func double(_ value: Any?) -> Double? {
        switch value {
        case let v as Double: return v
        case let v as Float: return Double(v)
        case let v as Int: return Double(v)
        case let v as Int64: return Double(v)
        case let v as Int32: return Double(v)
        case let v as Decimal: return NSDecimalNumber(decimal: v).doubleValue
        case let v as NSNumber: return v.doubleValue
        case let v as String: return Double(v.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    public static func bool(_ value: Any?) -> Bool? {
        switch value {
        case let v as Bool: return v
        case let v as NSNumber: return v.boolValue
        default: return nil
        }
    }
}

extension Array {
    /// Stable sort (Java `Collections.sort` / `Arrays.sort(Object[])` are stable merge sorts).
    mutating func javaStableSort(by less: (Element, Element) -> Bool) {
        self = enumerated().sorted { a, b in
            if less(a.element, b.element) { return true }
            if less(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map { $0.element }
    }

    func javaStableSorted(by less: (Element, Element) -> Bool) -> [Element] {
        var copy = self
        copy.javaStableSort(by: less)
        return copy
    }
}

/// `System.err.println` replacement (debug builds only, like the core module's logging).
@inline(__always)
func javaWarning(_ message: @autoclosure () -> String) {
    #if DEBUG
    FileHandle.standardError.write(Data((message() + "\n").utf8))
    #endif
}
