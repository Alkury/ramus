// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Errors of the formula engine. Java threw unchecked exceptions (RuntimeException and friends);
// here they are a single error type whose `message` is what Java's getLocalizedMessage() returned —
// this is the text the engine writes into a Text result attribute when a formula fails.

import Foundation

public struct EvalError: Error, CustomStringConvertible, Sendable {
    public enum Kind: String, Sendable {
        /// java.lang.RuntimeException thrown by the engine with a message.
        case runtime
        /// java.lang.NullPointerException (unbound variable, unknown function, malformed tree...).
        case nullPointer
        /// java.lang.ClassCastException from Comparable.compareTo on values of different classes.
        case classCast
        /// java.lang.StringIndexOutOfBoundsException (unterminated literal, SUBSTRING bounds...).
        case indexOutOfBounds
        /// java.lang.NumberFormatException.
        case numberFormat
        /// java.text.ParseException wrapped into RuntimeException.
        case parse
        /// A built-in function failed. Java's FunctionFactory wrapped every failure (including
        /// arity errors) into `new RuntimeException()`, so the message is nil; `underlying` keeps
        /// the original cause for diagnostics.
        case functionInvocation
    }

    public let kind: Kind
    /// Java `getLocalizedMessage()` of the corresponding exception (may be nil, as in Java).
    public let message: String?
    /// For `.functionInvocation`: the error raised inside the function.
    public let underlying: EvalErrorBox?

    public init(_ kind: Kind, _ message: String?, underlying: Error? = nil) {
        self.kind = kind
        self.message = message
        self.underlying = underlying.map { EvalErrorBox($0) }
    }

    public var description: String {
        var s = "EvalError.\(kind.rawValue)"
        if let message { s += ": \(message)" }
        if let underlying { s += " (caused by \(underlying.description))" }
        return s
    }

    static func indexOutOfRange(_ index: Int) -> EvalError {
        EvalError(.indexOutOfBounds, "String index out of range: \(index)")
    }
}

/// Type-erased, Sendable description of an underlying error.
public struct EvalErrorBox: Sendable, CustomStringConvertible {
    public let description: String
    public let evalError: EvalErrorSnapshot?
    init(_ error: Error) {
        description = String(describing: error)
        if let e = error as? EvalError {
            evalError = EvalErrorSnapshot(kind: e.kind, message: e.message)
        } else {
            evalError = nil
        }
    }
}

public struct EvalErrorSnapshot: Sendable {
    public let kind: EvalError.Kind
    public let message: String?
}

/// Port of com.ramussoft.eval.UnknownValuesException: a name in a user formula could not be
/// resolved to an attribute/element. `values` are the offending names.
public struct UnknownValuesError: Error, CustomStringConvertible, Sendable {
    public let values: [String]
    public init(values: [String]) { self.values = values }
    /// Java's exception had no message.
    public var message: String? { nil }
    public var description: String { "UnknownValuesException\(values)" }
}

extension Error {
    /// Java `getLocalizedMessage()` equivalent for errors raised by the formula engine.
    public var evalMessage: String? {
        if let e = self as? EvalError { return e.message }
        if let e = self as? UnknownValuesError { return e.message }
        return String(describing: self)
    }
}
