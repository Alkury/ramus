// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.Function, FunctionFactory and StandardFunctions, plus the
// reflective registration of java.lang.Math (every public static method whose parameters are
// all `double` becomes a formula function named in upper case).

import Foundation

/// Port of interface com.ramussoft.eval.Function. Parameters are nil where Java passed null.
public protocol EvalFunction: AnyObject {
    func calculate(_ params: [EObject?]) throws -> EObject?
}

/// Closure-backed function (used for script functions and tests).
public final class ClosureFunction: EvalFunction {
    private let body: ([EObject?]) throws -> EObject?
    public init(_ body: @escaping ([EObject?]) throws -> EObject?) { self.body = body }
    public func calculate(_ params: [EObject?]) throws -> EObject? { try body(params) }
}

/// Port of com.ramussoft.eval.FunctionFactory (built-in, case-sensitive function names).
public enum FunctionFactory {
    private static let functions: [String: EvalFunction] = {
        var result: [String: EvalFunction] = [:]
        // addFunctionClass(StandardFunctions.class)
        for (name, body) in StandardFunctions.all {
            result[name] = BuiltinFunction(body)
        }
        // addNativeClass(Math.class): only names not already taken.
        for (name, spec) in JavaMath.functions where result[name] == nil {
            result[name] = MathFunction(name: name, arity: spec.arity, body: spec.body)
        }
        return result
    }()

    /// `FunctionFactory.getFunction(name)`.
    public static func function(named name: String) -> EvalFunction? { functions[name] }

    /// All built-in function names (sorted).
    public static var builtinNames: [String] { functions.keys.sorted() }
}

/// Wrapper of a StandardFunctions method invoked through reflection: any failure becomes
/// `new RuntimeException()` (no message).
private final class BuiltinFunction: EvalFunction {
    let body: ([EObject?]) throws -> EObject
    init(_ body: @escaping ([EObject?]) throws -> EObject) { self.body = body }
    func calculate(_ params: [EObject?]) throws -> EObject? {
        do { return try body(params) } catch {
            throw EvalError(.functionInvocation, nil, underlying: error)
        }
    }
}

/// Wrapper of a java.lang.Math method: checks arity, converts params with doubleValue().
/// Every failure (including the arity message) becomes `new RuntimeException()`.
private final class MathFunction: EvalFunction {
    let name: String
    let arity: Int
    let body: ([Double]) -> EValue
    init(name: String, arity: Int, body: @escaping ([Double]) -> EValue) {
        self.name = name
        self.arity = arity
        self.body = body
    }
    func calculate(_ params: [EObject?]) throws -> EObject? {
        do {
            if params.count != arity {
                throw EvalError(.runtime, "Method \(name) can have \(arity) parameter(s), got \(params.count)")
            }
            var args: [Double] = []
            for p in params { args.append(try required(p).doubleValue()) }
            return EObject(body(args))
        } catch {
            throw EvalError(.functionInvocation, nil, underlying: error)
        }
    }
}

/// Port of com.ramussoft.eval.StandardFunctions.
enum StandardFunctions {
    static let all: [(String, ([EObject?]) throws -> EObject)] = [
        ("NUMBER", NUMBER), ("STRING", STRING), ("N", NUMBER), ("S", STRING),
        ("LENGTH", LENGTH), ("SUBSTRING", SUBSTRING), ("MAX", MAX), ("NOW", NOW), ("MIN", MIN),
    ]

    static func NUMBER(_ params: [EObject?]) throws -> EObject {
        if params.count == 1 {
            return EObject(.double(try required(params[0]).doubleValue()))
        }
        if params.count == 2 {
            let p1 = try required(params[1])
            if !p1.isString {
                throw EvalError(.runtime, "Second param must be string for function NUMBER.")
            }
            let d = try p1.stringValue()
            let du = Array(d.utf16)
            if du.count != 1 {
                throw EvalError(.runtime, "Second param must has wrong format \"\(d)\"")
            }
            var sb = ""
            for c in try required(params[0]).stringValue().utf16 {
                if let scalar = Unicode.Scalar(c), scalar.properties.generalCategory == .decimalNumber {
                    sb.unicodeScalars.append(scalar)
                } else if c == du[0] {
                    sb.append(".")
                }
            }
            return EObject(.double(try javaParseDouble(sb)))
        }
        throw EvalError(.runtime, "Unknown function for \(params.count) param count for function NUMBER.")
    }

    static func STRING(_ params: [EObject?]) throws -> EObject {
        if params.count == 1 {
            return EObject(.string(try required(params[0]).stringValue()))
        }
        if params.count == 2 {
            let s = JavaDouble.toString(try required(params[0]).doubleValue())
            return EObject(.string(s.replacingOccurrences(of: ".", with: try required(params[1]).stringValue())))
        }
        throw EvalError(.runtime, "Unknown function for \(params.count) param count for function STRING.")
    }

    static func LENGTH(_ params: [EObject?]) throws -> EObject {
        if params.count == 1 {
            return EObject(.int(Int32(try required(params[0]).stringValue().utf16.count)))
        }
        throw EvalError(.runtime, "Unknown function for \(params.count) param count for function LENGTH.")
    }

    static func SUBSTRING(_ params: [EObject?]) throws -> EObject {
        if params.count == 3 {
            let units = Array(try required(params[0]).stringValue().utf16)
            let begin = Int(try required(params[1]).intValue())
            let end = Int(try required(params[2]).intValue())
            if begin < 0 { throw EvalError.indexOutOfRange(begin) }
            if end > units.count { throw EvalError.indexOutOfRange(end) }
            if begin > end { throw EvalError.indexOutOfRange(end - begin) }
            return EObject(.string(String(decoding: units[begin..<end], as: UTF16.self)))
        }
        throw EvalError(.runtime, "Unknown function for \(params.count) param count for function SUBSTRING.")
    }

    static func MAX(_ params: [EObject?]) throws -> EObject {
        var res = 0.0
        if params.count > 0 {
            res = try required(params[0]).doubleValue()
            for i in 1..<params.count {
                let p = try required(params[i]).doubleValue()
                if p > res { res = p }
            }
        }
        return EObject(.double(res))
    }

    static func NOW(_ params: [EObject?]) throws -> EObject {
        EObject(.date(Date()))
    }

    static func MIN(_ params: [EObject?]) throws -> EObject {
        var res = 0.0
        if params.count > 0 {
            res = try required(params[0]).doubleValue()
            for i in 1..<params.count {
                let p = try required(params[i]).doubleValue()
                if p < res { res = p }
            }
        }
        return EObject(.double(res))
    }

    /// java.lang.Double.parseDouble for the digit/point strings NUMBER builds.
    static func javaParseDouble(_ s: String) throws -> Double {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.isEmpty { throw EvalError(.numberFormat, "empty String") }
        let ascii = t.unicodeScalars.allSatisfy { ($0.value >= 0x30 && $0.value <= 0x39) || $0 == "." }
        if ascii, t.contains(where: { $0.isASCII && $0.isNumber }), let d = Double(t) { return d }
        throw EvalError(.numberFormat, "For input string: \"\(s)\"")
    }
}

/// java.lang.Math functions with all-double parameters (Java 8 API).
enum JavaMath {
    struct Spec {
        let arity: Int
        let body: ([Double]) -> EValue
    }

    static func d(_ f: @escaping (Double) -> Double) -> Spec { Spec(arity: 1) { .double(f($0[0])) } }
    static func d2(_ f: @escaping (Double, Double) -> Double) -> Spec { Spec(arity: 2) { .double(f($0[0], $0[1])) } }

    static let functions: [String: Spec] = [
        "ABS": d { abs($0) },
        "ACOS": d { Foundation.acos($0) },
        "ASIN": d { Foundation.asin($0) },
        "ATAN": d { Foundation.atan($0) },
        "ATAN2": d2 { Foundation.atan2($0, $1) },
        "CBRT": d { Foundation.cbrt($0) },
        "CEIL": d { Foundation.ceil($0) },
        "COPYSIGN": d2 { Double(signOf: $1, magnitudeOf: $0) },
        "COS": d { Foundation.cos($0) },
        "COSH": d { Foundation.cosh($0) },
        "EXP": d { Foundation.exp($0) },
        "EXPM1": d { Foundation.expm1($0) },
        "FLOOR": d { Foundation.floor($0) },
        "GETEXPONENT": Spec(arity: 1) { .int(getExponent($0[0])) },
        "HYPOT": d2 { Foundation.hypot($0, $1) },
        "IEEEREMAINDER": d2 { Foundation.remainder($0, $1) },
        "LOG": d { Foundation.log($0) },
        "LOG10": d { Foundation.log10($0) },
        "LOG1P": d { Foundation.log1p($0) },
        "MAX": d2 { javaMax($0, $1) },
        "MIN": d2 { javaMin($0, $1) },
        "NEXTAFTER": d2 { nextAfter($0, $1) },
        "NEXTDOWN": d { $0.isNaN ? $0 : $0.nextDown },
        "NEXTUP": d { $0.isNaN ? $0 : $0.nextUp },
        "POW": d2 { pow($0, $1) },
        "RANDOM": Spec(arity: 0) { _ in .double(Double.random(in: 0..<1)) },
        "RINT": d { $0.rounded(.toNearestOrEven) },
        "ROUND": Spec(arity: 1) { .long(round($0[0])) },
        "SIGNUM": d { ($0 == 0 || $0.isNaN) ? $0 : ($0 > 0 ? 1.0 : -1.0) },
        "SIN": d { Foundation.sin($0) },
        "SINH": d { Foundation.sinh($0) },
        "SQRT": d { $0.squareRoot() },
        "TAN": d { Foundation.tan($0) },
        "TANH": d { Foundation.tanh($0) },
        "TODEGREES": d { $0 * 180.0 / Double.pi },
        "TORADIANS": d { $0 / 180.0 * Double.pi },
        "ULP": d { ulp($0) },
    ]

    /// java.lang.Math.pow (differs from C pow for NaN exponents and |x| == 1 with infinite y).
    static func pow(_ x: Double, _ y: Double) -> Double {
        if y == 0 { return 1 }
        if y.isNaN || x.isNaN { return .nan }
        if y.isInfinite && abs(x) == 1 { return .nan }
        return Foundation.pow(x, y)
    }

    /// java.lang.Math.round(double)
    static func round(_ x: Double) -> Int64 {
        if x.isNaN { return 0 }
        let f = x.rounded(.down)
        let r = (x - f) >= 0.5 ? f + 1 : f
        return JavaCast.long(r)
    }

    static func getExponent(_ x: Double) -> Int32 { Int32(x.exponentBitPattern) - 1023 }

    static func ulp(_ x: Double) -> Double {
        if x.isNaN { return x }
        if x.isInfinite { return .infinity }
        return abs(x).ulp
    }

    static func nextAfter(_ start: Double, _ direction: Double) -> Double {
        if start.isNaN || direction.isNaN { return .nan }
        if start == direction { return direction }
        return start < direction ? start.nextUp : start.nextDown
    }

    static func javaMax(_ a: Double, _ b: Double) -> Double {
        if a.isNaN || b.isNaN { return .nan }
        if a == 0 && b == 0 { return a.sign == .minus ? b : a }
        return a >= b ? a : b
    }

    static func javaMin(_ a: Double, _ b: Double) -> Double {
        if a.isNaN || b.isNaN { return .nan }
        if a == 0 && b == 0 { return a.sign == .minus ? a : b }
        return a <= b ? a : b
    }
}
