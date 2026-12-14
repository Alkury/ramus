// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.Value and its implementations (ConstValue, OuterValue, ValueValue,
// PValue, PartValue, ParamValue, ParenthesesValue): the leaves/wrappers of the formula tree.
// `get()` returns nil where Java returned a null EObject (e.g. an unbound variable).

import Foundation

/// Port of interface com.ramussoft.eval.Value.
public protocol EvalValue: AnyObject {
    func get() throws -> EObject?
    /// Appends the formula text of this node (Java `fill(StringBuffer)`).
    func fill(_ sb: inout String) throws
}

/// Port of ConstValue: literal number/string or resolved constant.
public class ConstValue: EvalValue {
    var value: EObject?

    public init(_ value: EObject?) { self.value = value }

    public func get() throws -> EObject? { value }

    public func fill(_ sb: inout String) throws {
        guard let value else { throw EvalError(.nullPointer, nil) }
        if !value.value.isNull {
            if case .string = value.value {
                sb += "'" + (try value.stringValue()) + "'"
            } else {
                sb += try value.stringValue()
            }
        }
    }
}

/// Port of OuterValue (unused by the engine itself; kept for API parity).
public final class OuterValue: ConstValue {
    public override init(_ value: EObject?) { super.init(nil) }
    public func setValue(_ value: EObject?) { self.value = value }
    public func getValue() -> EObject? { value }
}

/// Port of ValueValue: a named variable (`A12`, `E5A12`, `[Name]`, `ELEMENT`, ...).
public final class ValueValue: EvalValue {
    public var name: String
    public var value: EObject?

    public init(name: String) { self.name = name }

    public func get() throws -> EObject? { value }

    public func fill(_ sb: inout String) throws { sb += name }
}

/// Port of PValue: transparent wrapper produced when a group is closed by ')'.
final class PValue: EvalValue {
    let parent: EvalValue?
    init(_ parent: EvalValue?) { self.parent = parent }
    func get() throws -> EObject? { try required(parent).get() }
    func fill(_ sb: inout String) throws { try required(parent).fill(&sb) }
}

/// Port of PartValue: wraps an operator/function node.
final class PartValue: EvalValue {
    let part: Part
    init(_ part: Part) { self.part = part }
    func get() throws -> EObject? { try part.calculate() }
    func fill(_ sb: inout String) throws { try part.fill(&sb) }
}

/// Port of ParamValue (unused by the engine itself; kept for API parity).
final class ParamValue: EvalValue {
    let parent: EvalValue?
    init(_ parent: EvalValue?) { self.parent = parent }
    func get() throws -> EObject? { try required(parent).get() }
    func fill(_ sb: inout String) throws {
        try required(parent).fill(&sb)
        sb += ";"
    }
}

/// Port of ParenthesesValue: an explicit `( ... )` group.
final class ParenthesesValue: EvalValue {
    let parent: EvalValue?
    init(_ parent: EvalValue?) { self.parent = parent }
    func get() throws -> EObject? { try required(parent).get() }
    func fill(_ sb: inout String) throws {
        sb += "("
        try required(parent).fill(&sb)
        sb += ")"
    }
}

/// Dereference that mimics a Java NullPointerException.
@inline(__always)
func required<T>(_ v: T?) throws -> T {
    guard let v else { throw EvalError(.nullPointer, nil) }
    return v
}
