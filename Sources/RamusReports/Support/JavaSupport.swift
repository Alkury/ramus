// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Small helpers reproducing the Java runtime behaviour the report code relied on:
// Object.toString/equals of report values, String.split, java.text.Collator,
// com.ramussoft.database.StringCollator and generic access to persistent fields.

import Foundation
import RamusCore

/// Java-compatible helpers used across the report module.
public enum JavaSupport {

    // MARK: Strings

    /// Java `String.split(regex)` for a literal one-character separator: like Java, trailing
    /// empty strings are removed (but an empty input yields `[""]`).
    public static func split(_ string: String, separator: Character) -> [String] {
        var parts = string.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        if string.isEmpty { return [""] }
        while let last = parts.last, last.isEmpty, parts.count > 0 { parts.removeLast() }
        return parts
    }

    /// Java `java.text.Collator.getInstance().compare` (locale aware).
    public static func collatorCompare(_ a: String, _ b: String) -> Int {
        switch a.compare(b, options: [], range: nil, locale: Locale.current) {
        case .orderedAscending: return -1
        case .orderedDescending: return 1
        case .orderedSame: return 0
        }
    }

    /// Port of `com.ramussoft.database.StringCollator.compare`: leading numbers compare
    /// numerically, the rest with the collator.
    public static func stringCollatorCompare(_ o1: String?, _ o2: String?) -> Int {
        guard let o1 else { return o2 == nil ? 0 : -1 }
        guard let o2 else { return 1 }
        if let f1 = o1.first, let f2 = o2.first, f1.isNumber, f1.wholeNumberValue != nil,
           f2.isNumber, f2.wholeNumberValue != nil {
            let n1 = leadingNumber(o1), n2 = leadingNumber(o2)
            if n1 < n2 { return -1 }
            if n1 > n2 { return 1 }
        }
        return collatorCompare(o1, o2)
    }

    private static func leadingNumber(_ s: String) -> Int {
        var n = 0
        for c in s {
            guard let v = c.wholeNumberValue, c.isNumber else { break }
            let (m, o1) = n.multipliedReportingOverflow(by: 10)
            let (r, o2) = m.addingReportingOverflow(v)
            if o1 || o2 { break }
            n = r
        }
        return n
    }

    // MARK: Values

    /// Converts integer-like values (Int, Int64, Int32, NSNumber, integral Double,
    /// `PersistentValue.int`) to `Int`.
    public static func int(_ value: Any?) -> Int? {
        switch value {
        case let v as Int: return v
        case let v as Int64: return Int(v)
        case let v as Int32: return Int(v)
        case let v as Int16: return Int(v)
        case let v as UInt: return Int(v)
        case let v as Double where v.rounded() == v && abs(v) < 9.2e18: return Int(v)
        case let v as NSNumber: return v.intValue
        case let v as PersistentValue: return v.intValue
        case let v as String: return Int(v.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    /// Value of a field of a persistent object by its Java property name (for example
    /// `parentElementId` of `HierarchicalPersistent`, `otherElement` of `AnyToAnyPersistent`).
    /// Returns nil when `object` is not a persistent or has no such field.
    public static func field(_ object: Any?, _ name: String) -> PersistentValue? {
        guard let p = object as? Persistent, p.schema.field(named: name) != nil else { return nil }
        return p.value(forField: name)
    }

    public static func intField(_ object: Any?, _ name: String) -> Int? {
        field(object, name)?.intValue
    }

    public static func stringField(_ object: Any?, _ name: String) -> String? {
        guard let v = field(object, name) else { return nil }
        if case .null = v { return nil }
        return v.stringValue
    }

    /// A Java `List` value as a Swift array (nil if the value is not a list).
    public static func list(_ value: Any?) -> [Any?]? {
        switch value {
        case let v as ScriptList: return v.items
        case let v as [Any?]: return v
        case let v as [Any]: return v.map { Optional($0) }
        case let v as NSArray: return v.map { Optional($0) }
        default: return nil
        }
    }

    /// Java `String.valueOf(Object)` for report values.
    public static func toString(_ value: Any?) -> String {
        guard let value else { return "null" }
        switch value {
        case let s as String: return s
        case let s as Substring: return String(s)
        case let b as Bool: return b ? "true" : "false"
        case let d as Double: return javaDoubleString(d)
        case let p as PersistentValue: return p.description
        case let c as CustomStringConvertible: return c.description
        default: return String(describing: value)
        }
    }

    /// Java `Double.toString` for common values (`1.0`, `0.5`, `1.0E10`).
    public static func javaDoubleString(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d > 0 ? "Infinity" : "-Infinity" }
        if d == d.rounded(), abs(d) < 1e7 { return String(format: "%.1f", d) }
        return String(d)
    }

    /// Java `Object.equals` between report values: strings / numbers by value, `Unique`s by
    /// id (Java semantics), report rows by element and status, other objects by identity.
    public static func equals(_ a: Any?, _ b: Any?) -> Bool {
        switch (a, b) {
        case (nil, nil): return true
        case (nil, _), (_, nil): return false
        default: break
        }
        let a = a!, b = b!
        if let x = a as? ReportRow, let y = b as? ReportRow { return x == y }
        if let x = a as? Unique, let y = b as? Unique { return x == y }
        if let x = a as? String, let y = b as? String { return x == y }
        if let x = a as? Bool, let y = b as? Bool { return x == y }
        if let x = a as? Double, let y = b as? Double { return x == y }
        if let x = int(a), let y = int(b), !(a is Double), !(b is Double) { return x == y }
        if let x = a as? Date, let y = b as? Date { return x == y }
        if let x = list(a), let y = list(b) {
            guard x.count == y.count else { return false }
            for i in 0..<x.count where !equals(x[i], y[i]) { return false }
            return true
        }
        if type(of: a) is AnyClass, type(of: b) is AnyClass { return (a as AnyObject) === (b as AnyObject) }
        return false
    }

    /// Java `hashCode` companion of `equals` (stable within one run).
    public static func hash(_ a: Any?, into hasher: inout Hasher) {
        guard let a else { hasher.combine(0); return }
        switch a {
        case let x as ReportRow: hasher.combine(x)
        case let x as Unique: hasher.combine(x.id)
        case let x as String: hasher.combine(x)
        case let x as Bool: hasher.combine(x)
        case let x as Double: hasher.combine(x)
        case let x as Date: hasher.combine(x)
        default:
            if let i = int(a) { hasher.combine(i); return }
            if let l = list(a) { for e in l { hash(e, into: &hasher) }; return }
            if type(of: a) is AnyClass { hasher.combine(ObjectIdentifier(a as AnyObject)) }
        }
    }

    /// Reads a Java XML properties stream (`Properties.loadFromXML`).
    public static func loadXMLProperties(_ data: Data?) -> [String: String] {
        guard let data, !data.isEmpty else { return [:] }
        return PropertiesXml.load(data)
    }
}

/// Hashable box over a report value using Java `equals`/`hashCode` semantics.
struct JavaKey: Hashable {
    let value: Any?
    init(_ value: Any?) { self.value = value }
    static func == (l: JavaKey, r: JavaKey) -> Bool { JavaSupport.equals(l.value, r.value) }
    func hash(into hasher: inout Hasher) { JavaSupport.hash(value, into: &hasher) }
}
