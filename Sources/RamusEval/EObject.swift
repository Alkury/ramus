// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.EObject: the dynamically typed value flowing through formulas.

import Foundation

/// The Java runtime class of an EObject value. Java distinguished Double, Long and Integer
/// (e.g. `1=1` yields Integer 1 while number literals are Double), and `Object.equals` is
/// class-sensitive, so the distinction is preserved.
public enum EValue {
    case null
    case double(Double)
    case long(Int64)
    case int(Int32)
    case string(String)
    case date(Date)
    /// Any other object (an element for `ELEMENT`, engine-specific attribute values, ...).
    case object(Any)

    public var isNull: Bool { if case .null = self { return true }; return false }

    public var isNumber: Bool {
        switch self {
        case .double, .long, .int: return true
        default: return false
        }
    }

    /// Converts a Swift value into the Java-like value class.
    public init(any: Any?) {
        guard let any else { self = .null; return }
        switch any {
        case let v as EValue: self = v
        // An EObject stored as a value stays an opaque object, as in Java (it is then read back
        // through its string form): see FormulaRecalculator.calculate.
        case let v as String: self = .string(v)
        case let v as Substring: self = .string(String(v))
        case let v as Double: self = .double(v)
        case let v as Float: self = .double(Double(v))
        case let v as Int64: self = .long(v)
        case let v as Int: self = .long(Int64(v))
        case let v as Int32: self = .int(v)
        case let v as Int16: self = .int(Int32(v))
        case let v as Int8: self = .int(Int32(v))
        case let v as Bool: self = .long(v ? 1 : 0)
        case let v as Date: self = .date(v)
        default: self = .object(any)
        }
    }

    /// Value as a plain Swift object (Double / Int64 / Int32 / String / Date / the object), nil for null.
    public var anyValue: Any? {
        switch self {
        case .null: return nil
        case .double(let d): return d
        case .long(let l): return l
        case .int(let i): return i
        case .string(let s): return s
        case .date(let d): return d
        case .object(let o): return o
        }
    }

    /// Java class simple name, used in ClassCastException messages.
    var javaClassName: String {
        switch self {
        case .null: return "null"
        case .double: return "java.lang.Double"
        case .long: return "java.lang.Long"
        case .int: return "java.lang.Integer"
        case .string: return "java.lang.String"
        case .date: return "java.util.Date"
        case .object(let o): return String(describing: type(of: o))
        }
    }

    /// Java `Object.equals` between two non-null values.
    func javaEquals(_ other: EValue) -> Bool {
        switch (self, other) {
        case (.double(let a), .double(let b)):
            // Double.equals compares doubleToLongBits: NaN == NaN, 0.0 != -0.0.
            if a.isNaN && b.isNaN { return true }
            return a.bitPattern == b.bitPattern
        case (.long(let a), .long(let b)): return a == b
        case (.int(let a), .int(let b)): return a == b
        case (.string(let a), .string(let b)): return a.utf16.elementsEqual(b.utf16)
        case (.date(let a), .date(let b)):
            return JavaCast.long(a.timeIntervalSince1970 * 1000) == JavaCast.long(b.timeIntervalSince1970 * 1000)
        case (.object(let a), .object(let b)):
            if let ea = a as? FormulaElement, let eb = b as? FormulaElement { return ea.id == eb.id }
            if let ha = a as? AnyHashable, let hb = b as? AnyHashable { return ha == hb }
            if type(of: a) is AnyClass, type(of: b) is AnyClass { return (a as AnyObject) === (b as AnyObject) }
            return false
        default:
            return false
        }
    }

    /// Whether the value class implements java.lang.Comparable.
    var isJavaComparable: Bool {
        switch self {
        case .double, .long, .int, .string, .date: return true
        case .object(let o): return o is EvalComparable
        case .null: return false
        }
    }

    /// `((Comparable) a).compareTo(b)`; throws ClassCastException for different classes.
    func javaCompare(_ other: EValue) throws -> Int {
        switch (self, other) {
        case (.double(let a), .double(let b)):
            // Double.compare: -0.0 < 0.0, NaN greater than everything, NaN == NaN.
            if a < b { return -1 }
            if a > b { return 1 }
            let canonicalNaN = Int64(0x7ff8_0000_0000_0000)
            let x = a.isNaN ? canonicalNaN : Int64(bitPattern: a.bitPattern)
            let y = b.isNaN ? canonicalNaN : Int64(bitPattern: b.bitPattern)
            return x == y ? 0 : (x < y ? -1 : 1)
        case (.long(let a), .long(let b)): return a < b ? -1 : (a == b ? 0 : 1)
        case (.int(let a), .int(let b)): return a < b ? -1 : (a == b ? 0 : 1)
        case (.string(let a), .string(let b)):
            // String.compareTo: lexicographic UTF-16 comparison.
            let ua = Array(a.utf16), ub = Array(b.utf16)
            for i in 0..<min(ua.count, ub.count) where ua[i] != ub[i] {
                return Int(ua[i]) - Int(ub[i])
            }
            return ua.count - ub.count
        case (.date(let a), .date(let b)):
            let x = JavaCast.long(a.timeIntervalSince1970 * 1000)
            let y = JavaCast.long(b.timeIntervalSince1970 * 1000)
            return x < y ? -1 : (x == y ? 0 : 1)
        case (.object(let a as EvalComparable), _):
            return try a.evalCompare(to: other)
        default:
            throw EvalError(.classCast, "\(other.javaClassName) cannot be cast to \(javaClassName)")
        }
    }
}

/// Engine-specific value classes that should behave as java.lang.Comparable in `<`/`>`.
public protocol EvalComparable {
    func evalCompare(to other: EValue) throws -> Int
}

/// Port of com.ramussoft.eval.EObject.
public final class EObject: CustomStringConvertible {
    public var value: EValue
    public private(set) var element: FormulaElement?
    public private(set) var attribute: FormulaAttribute?
    /// True when the value was created from a java.lang.Boolean (stored as Long 1/0).
    public let isBoolean: Bool

    public init(_ value: EValue) {
        self.value = value
        self.isBoolean = false
    }

    /// `new EObject(Object)`: a Bool becomes Long 1/0 with `isBoolean` set.
    public init(any: Any?) {
        if let b = any as? Bool {
            value = .long(b ? 1 : 0)
            isBoolean = true
        } else {
            value = EValue(any: any)
            isBoolean = false
        }
    }

    public convenience init(boolean: Bool) { self.init(any: boolean) }

    /// `new EObject(value, element, attribute, engine[, toUserValue])`.
    public convenience init(any raw: Any?, element: FormulaElement?, attribute: FormulaAttribute?,
                            model: FormulaModel?, toUserValue: Bool = true) {
        var v = raw
        if toUserValue, let model, let attribute, let element {
            v = model.toUserValue(attribute: attribute, element: element, value: raw)
        }
        self.init(any: v)
        self.element = element
        self.attribute = attribute
    }

    public static var null: EObject { EObject(.null) }

    // MARK: conversions (Java semantics)

    public func longValue() throws -> Int64 {
        switch value {
        case .null: return 0
        case .double(let d): return JavaCast.long(d)
        case .long(let l): return l
        case .int(let i): return Int64(i)
        default: return JavaCast.long(try doubleValue())
        }
    }

    public func intValue() throws -> Int32 {
        switch value {
        case .null: return 0
        case .double(let d): return JavaCast.int(d)
        case .long(let l): return JavaCast.int(l)
        case .int(let i): return i
        default: return JavaCast.int(try doubleValue())
        }
    }

    /// Strings are parsed with `Eval.format.parse`, which evaluates them as formulas.
    public func doubleValue() throws -> Double {
        switch value {
        case .null: return 0
        case .double(let d): return d
        case .long(let l): return Double(l)
        case .int(let i): return Double(i)
        default:
            let n = try Eval.format.parse(try stringValue())
            return EObject(n).numericDouble
        }
    }

    private var numericDouble: Double {
        switch value {
        case .double(let d): return d
        case .long(let l): return Double(l)
        case .int(let i): return Double(i)
        default: return 0
        }
    }

    public func stringValue() throws -> String {
        switch value {
        case .string(let s): return s
        case .null: return ""
        case .double(let d): return try Eval.format.format(d)
        case .long(let l): return Eval.format.format(l)
        case .int(let i): return Eval.format.format(Int64(i))
        case .date(let d): return Eval.dateFormat.format(d)
        case .object(let o):
            if let e = o as? FormulaElement { return e.name }
            if let e = o as? EObject { return try e.stringValue() }
            return String(describing: o)
        }
    }

    public func dateValue() throws -> Date {
        switch value {
        case .date(let d): return d
        case .double, .long, .int:
            return Date(timeIntervalSince1970: Double(try longValue()) / 1000)
        default:
            return try Eval.dateFormat.parse(try stringValue())
        }
    }

    public func booleanValue() throws -> Bool {
        switch value {
        case .null: return false
        case .string(let s): return !s.isEmpty
        default: return try doubleValue() != 0
        }
    }

    /// `numberValue()`: numbers are returned as-is, anything else as Double.
    public func numberValue() throws -> EValue {
        if value.isNumber { return value }
        return .double(try doubleValue())
    }

    public var isString: Bool { if case .string = value { return true }; return false }

    /// Java `getValue()` as a Swift object.
    public var anyValue: Any? { value.anyValue }

    public var description: String { (try? stringValue()) ?? "<unformattable>" }
}
