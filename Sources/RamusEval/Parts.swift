// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.Part and the operator parts: MathPart, PPart, PlusPart, MinusPart,
// MultPart, DivPart, PowerPart, EqualsPart, NotEqualsPart, LessPart, MorePart, LessEqualsPart,
// MoreEqualsPart, AndPart, OrPart, NotPart, QuestionPart, QuestionSPart.
//
// Operator nodes are n-ary: `a op b op c` (same leading operator character) becomes one node whose
// value is folded left to right: calc(calc(a, b), c). All operands are always evaluated (no
// short-circuit), exactly as in Java.

import Foundation

/// Port of abstract class Part.
class Part: CustomStringConvertible {
    var values: [EvalValue]

    init(_ values: [EvalValue]) { self.values = values }

    func calculate() throws -> EObject? { fatalError("abstract") }

    func fill(_ sb: inout String) throws {
        if values.count > 0 { try values[0].fill(&sb) }
        for i in 1..<max(values.count, 1) {
            space(&sb)
            try values[i].fill(&sb)
        }
    }

    func space(_ sb: inout String) {}

    var description: String {
        var sb = ""
        try? fill(&sb)
        return sb
    }
}

/// Port of MathPart: left fold of `calc` over the operand list.
class MathPart: Part {
    override func calculate() throws -> EObject? {
        if values.count > 0 {
            var a = try values[0].get()
            for i in 1..<values.count {
                let b = try values[i].get()
                a = try calc(a, b)
            }
            return a
        }
        return EObject(.double(0))
    }

    func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? { fatalError("abstract") }

    /// java.text.Collator.getInstance().compare
    static func collatorCompare(_ a: String, _ b: String) -> Int {
        switch a.compare(b, options: [], range: nil, locale: Eval.collatorLocale) {
        case .orderedAscending: return -1
        case .orderedSame: return 0
        case .orderedDescending: return 1
        }
    }
}

final class PPart: Part {
    override func calculate() throws -> EObject? { try values[0].get() }
    override func fill(_ sb: inout String) throws {
        sb += "("
        try super.fill(&sb)
        sb += ")"
    }
}

final class PlusPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a), b = try required(b)
        if a.isString || b.isString {
            return EObject(.string(try a.stringValue() + b.stringValue()))
        }
        return EObject(.double(try a.doubleValue() + b.doubleValue()))
    }
    override func space(_ sb: inout String) { sb += "+" }
}

final class MinusPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a), b = try required(b)
        return EObject(.double(try a.doubleValue() - b.doubleValue()))
    }
    override func space(_ sb: inout String) { sb += "-" }
}

final class MultPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a), b = try required(b)
        return EObject(.double(try a.doubleValue() * b.doubleValue()))
    }
    override func space(_ sb: inout String) { sb += "*" }
}

final class DivPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a), b = try required(b)
        return EObject(.double(try a.doubleValue() / b.doubleValue()))
    }
    override func space(_ sb: inout String) { sb += "/" }
}

final class PowerPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a), b = try required(b)
        return EObject(.double(JavaMath.pow(try a.doubleValue(), try b.doubleValue())))
    }
    override func space(_ sb: inout String) { sb += "^" }
}

final class EqualsPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        try EqualsPart.equals(a, b)
    }

    static func equals(_ a: EObject?, _ b: EObject?) throws -> EObject {
        let a = try required(a)
        if !a.value.isNull {
            if a.value.javaEquals(try required(b).value) { return EObject(.int(1)) }
        } else {
            if try required(b).value.isNull { return EObject(.int(1)) }
        }
        return EObject(.int(0))
    }

    override func space(_ sb: inout String) { sb += "=" }
}

final class NotEqualsPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        if try EqualsPart.equals(a, b).longValue() != 0 { return EObject(.int(0)) }
        return EObject(.int(1))
    }
    override func space(_ sb: inout String) { sb += "!=" }
}

final class LessPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? { try LessPart.less(a, b) }

    static func less(_ a: EObject?, _ b: EObject?) throws -> EObject {
        let a = try required(a), b = try required(b)
        if a.isString || b.isString {
            let compare = collatorCompare(try a.stringValue(), try b.stringValue())
            return EObject(.int(compare < 0 ? 1 : 0))
        }
        if a.value.isJavaComparable && b.value.isJavaComparable {
            let compare = try a.value.javaCompare(b.value)
            return EObject(.int(compare < 0 ? 1 : 0))
        }
        if a.value.isNull {
            return EObject(.int(b.value.isNull ? 0 : 1))
        }
        return EObject(.int(0))
    }

    override func space(_ sb: inout String) { sb += "<" }
}

final class MorePart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? { try MorePart.more(a, b) }

    static func more(_ a: EObject?, _ b: EObject?) throws -> EObject {
        let a = try required(a), b = try required(b)
        if a.isString || b.isString {
            let compare = collatorCompare(try a.stringValue(), try b.stringValue())
            return EObject(.int(compare > 0 ? 1 : 0))
        }
        if a.value.isJavaComparable && b.value.isJavaComparable {
            let compare = try a.value.javaCompare(b.value)
            return EObject(.int(compare > 0 ? 1 : 0))
        }
        if a.value.isNull { return EObject(.int(0)) }
        if b.value.isNull { return EObject(.int(1)) }
        return EObject(.int(0))
    }

    override func space(_ sb: inout String) { sb += ">" }
}

final class LessEqualsPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        if try EqualsPart.equals(a, b).longValue() != 0 { return EObject(.int(1)) }
        return try LessPart.less(a, b)
    }
    override func space(_ sb: inout String) { sb += "<=" }
}

final class MoreEqualsPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        if try EqualsPart.equals(a, b).longValue() != 0 { return EObject(.int(1)) }
        return try MorePart.more(a, b)
    }
    override func space(_ sb: inout String) { sb += ">=" }
}

/// Truth of an operand for `&`, `|`, `?`, `!`: strings by length, others by `longValue() != 0`
/// (so 0.5 is false).
private func truthValue(_ o: EObject) throws -> Int64 {
    if case .string(let s) = o.value { return Int64(s.utf16.count) }
    return try o.longValue()
}

final class AndPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let i1 = try truthValue(try required(a))
        let i2 = try truthValue(try required(b))
        return EObject(.int(i1 != 0 && i2 != 0 ? 1 : 0))
    }
    override func space(_ sb: inout String) { sb += "&" }
}

final class OrPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let i1 = try truthValue(try required(a))
        let i2 = try truthValue(try required(b))
        return EObject(.int(i1 != 0 || i2 != 0 ? 1 : 0))
    }
    override func space(_ sb: inout String) { sb += "|" }
}

final class NotPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a)
        if !a.value.isNull {
            throw EvalError(.runtime, "Wrong construction: " + description)
        }
        let b = try required(b)
        if case .string(let s) = b.value {
            return EObject(.int(s.isEmpty ? 1 : 0))
        }
        return EObject(.int(try b.longValue() != 0 ? 0 : 1))
    }
    override func space(_ sb: inout String) { sb += "!" }
}

/// `cond ? value` — yields `value` when cond is true, otherwise Boolean.FALSE.
final class QuestionPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a)
        if case .string(let s) = a.value {
            if !s.isEmpty { return b }
        } else {
            if try a.longValue() != 0 { return b }
        }
        return EObject(boolean: false)
    }
    override func space(_ sb: inout String) { sb += "?" }
}

/// `x : y` — yields `y` when x is Boolean.FALSE (the "else" of `?`), otherwise x.
final class QuestionSPart: MathPart {
    override func calc(_ a: EObject?, _ b: EObject?) throws -> EObject? {
        let a = try required(a)
        if try a.isBoolean && a.longValue() == 0 { return b }
        return a
    }
    override func space(_ sb: inout String) { sb += ":" }
}

/// Port of FunctionPart: `NAME(p1;p2;...)`.
final class FunctionPart: Part {
    var function: EvalFunction?
    var name: String

    init(_ values: [EvalValue], name: String) {
        self.name = name
        super.init(values)
    }

    override func calculate() throws -> EObject? {
        var params: [EObject?] = []
        params.reserveCapacity(values.count)
        for v in values { params.append(try v.get()) }
        guard let function else { throw EvalError(.nullPointer, nil) }
        return try function.calculate(params)
    }

    override func space(_ sb: inout String) { sb += ";" }

    override func fill(_ sb: inout String) throws {
        sb += name
        sb += "("
        try super.fill(&sb)
        sb += ")"
    }
}

/// Port of WorkStringPart: a double-quoted string with `#{expr}` interpolations.
final class WorkStringPart: Part {
    let evals: [Eval]
    let strings: [String]

    init(evals: [Eval], strings: [String]) {
        self.evals = evals
        self.strings = strings
        super.init([])
    }

    override func calculate() throws -> EObject? {
        var sb = ""
        for i in 0..<strings.count {
            sb += strings[i]
            if i < evals.count {
                // Java: `object instanceof Double` is never true for an EObject, so it always
                // appends object.toString() (= stringValue()), and nothing for a null result.
                if let object = try evals[i].calculateOptional() {
                    sb += try object.stringValue()
                }
            }
        }
        return EObject(.string(sb))
    }

    override func fill(_ sb: inout String) throws {
        sb += "\""
        if strings.count > 0 { sb += strings[0] }
        for i in 1..<max(strings.count, 1) {
            sb += "#{"
            sb += try evals[i - 1].formulaText()
            sb += "}"
            sb += strings[i]
        }
        sb += "\""
    }
}
