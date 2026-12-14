// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.Eval: tokenizer + precedence parser + tree of the formula language.
//
// Language summary (Java behaviour, reproduced exactly, quirks included):
//  * Numbers: start with a digit and continue over digits, ',', '.' and ' ', parsed with the
//    locale number format (Eval.format) -> Double.
//  * 'text' — string literal, `\` escapes the next character.
//  * "text #{expr} text" — interpolated string (raw text, backslashes kept).
//  * Identifiers: letter or '_' then letters/digits/'_'/' '/'.' (spaces and dots are part of the
//    name!). Followed directly by '(' it is a function call, otherwise a variable.
//    PI, EXP, NULL are constants. `[ ... ]` (with `\]` escapes) is a bracketed variable name.
//  * Operators: ^ * / + - & | = < > ! ? : ; two adjacent operator chars always form one token
//    (so `2*-1` is an "Unknown operation *-").
//  * Precedence, high to low: ^ | * / | + - | ! | = < > >= => <= =< != <> | & | | | ? :
//    Within one level evaluation is left to right; consecutive operators sharing the same first
//    character are merged into one n-ary node of the first operator's kind.
//  * A leading operator is unary with a NULL left operand (`-x`, `!x`).
//  * Function arguments are separated by ';'.

import Foundation

public final class Eval: CustomStringConvertible {

    // MARK: global settings (Java statics)

    private static let settingsLock = NSLock()
    nonisolated(unsafe) private static var _format = EvalNumberFormat.forLocale(.current)
    nonisolated(unsafe) private static var _dateFormat = EvalDateFormat()
    nonisolated(unsafe) private static var _collatorLocale = Locale.current

    /// `Eval.format` (DecimalFormatWithFix for the default locale).
    public static var format: EvalNumberFormat {
        get { settingsLock.lock(); defer { settingsLock.unlock() }; return _format }
        set { settingsLock.lock(); _format = newValue; settingsLock.unlock() }
    }

    /// `Eval.dateFormat` (DateFormat.getDateInstance(SHORT)).
    public static var dateFormat: EvalDateFormat {
        get { settingsLock.lock(); defer { settingsLock.unlock() }; return _dateFormat }
        set { settingsLock.lock(); _dateFormat = newValue; settingsLock.unlock() }
    }

    /// Locale of the java.text.Collator used by `<` and `>` on strings.
    public static var collatorLocale: Locale {
        get { settingsLock.lock(); defer { settingsLock.unlock() }; return _collatorLocale }
        set { settingsLock.lock(); _collatorLocale = newValue; settingsLock.unlock() }
    }

    // MARK: grammar tables

    public static let operations = "^*/+-&|=<>!?:"
    private static let operationUnits: Set<UInt16> = Set(operations.utf16)

    private static let priorityText = "^ *x/ +x- ! =x<x>x>=x=>x<=x=<x!=x<> & | ?x:"

    private static let priorities: [String: Int] = {
        var p = 0
        var result: [String: Int] = [:]
        for word in priorityText.split(separator: " ") {
            for op in word.split(separator: "x") { result[String(op)] = p }
            p += 1
        }
        return result
    }()

    private static let levelCount: Int = priorityText.split(separator: " ").count + 1

    private static let partTypes: [String: ([EvalValue]) -> Part] = [
        "+": { PlusPart($0) }, "-": { MinusPart($0) }, "*": { MultPart($0) },
        "/": { DivPart($0) }, "^": { PowerPart($0) },
        ">": { MorePart($0) }, "<": { LessPart($0) }, "=": { EqualsPart($0) },
        "&": { AndPart($0) }, "|": { OrPart($0) }, "!": { NotPart($0) },
        "<=": { LessEqualsPart($0) }, "=<": { LessEqualsPart($0) },
        ">=": { MoreEqualsPart($0) }, "=>": { MoreEqualsPart($0) },
        "!=": { NotEqualsPart($0) }, "=!": { NotEqualsPart($0) }, "<>": { NotEqualsPart($0) },
        "?": { QuestionPart($0) }, ":": { QuestionSPart($0) },
    ]

    // token types
    private static let NUMBER = 10, OPERATION = 1, OPEN = 2, CLOSE = 3, TEXT = 4, SUPER_TEXT = 5,
        SUPER_END = 6, VALUE = 7, FUNCTION = 8, CLOSE_PARAM = 9

    private final class Pair {
        let operation: String?
        var value: EvalValue?
        init(_ operation: String?, _ value: EvalValue?) {
            self.operation = operation
            self.value = value
        }
    }

    // MARK: state

    private let function: [UInt16]
    private var value: EvalValue?
    private var position: Int
    private var type = 0
    private var childs: [Eval] = []
    private var childStrings: [String] = []
    /// Only the root Eval owns the variable/function lists (nil in `#{}` children, as in Java).
    private var values: [ValueValue]?
    private var functions: [FunctionPart]?
    private weak var parent: Eval?
    private var uniqueValues: [String]?
    private var uniqueFunctions: [String]?

    /// The source text.
    public let source: String

    /// Compiles a formula. Throws EvalError on syntax errors (with Java's messages).
    public init(_ function: String) throws {
        self.source = function
        self.function = Array(function.utf16)
        self.position = 0
        self.values = []
        self.functions = []
        self.parent = self
        try compile()
    }

    private init(source: String, units: [UInt16], position: Int, parent: Eval) throws {
        self.source = source
        self.function = units
        self.position = position
        self.parent = parent
        try compile()
    }

    // MARK: lexer

    private static func isNumber(_ c: UInt16) -> Bool { c >= 0x30 && c <= 0x39 }

    private static func isNumberSymbol(_ c: UInt16) -> Bool {
        isNumber(c) || c == 0x2C || c == 0x2E || c == 0x20
    }

    private static func generalCategory(_ c: UInt16) -> Unicode.GeneralCategory? {
        guard let s = Unicode.Scalar(c) else { return nil } // surrogate halves
        return s.properties.generalCategory
    }

    /// java.lang.Character.isLetter(char)
    static func isLetter(_ c: UInt16) -> Bool {
        switch generalCategory(c) {
        case .uppercaseLetter?, .lowercaseLetter?, .titlecaseLetter?, .modifierLetter?, .otherLetter?:
            return true
        default: return false
        }
    }

    /// java.lang.Character.isLetterOrDigit(char)
    static func isLetterOrDigit(_ c: UInt16) -> Bool {
        isLetter(c) || generalCategory(c) == .decimalNumber
    }

    /// `Eval.isLetterOrDigitOr_`: identifier continuation characters (note: includes ' ' and '.').
    public static func isLetterOrDigitOr_(_ c: Character) -> Bool {
        guard c.utf16.count == 1, let u = c.utf16.first else { return false }
        return isIdentifierPart(u)
    }

    static func isIdentifierPart(_ s: UInt16) -> Bool {
        s == 0x5F || s == 0x20 || s == 0x2E || isLetterOrDigit(s)
    }

    private func charAt(_ i: Int) throws -> UInt16 {
        guard i >= 0 && i < function.count else { throw EvalError.indexOutOfRange(i) }
        return function[i]
    }

    private func substring(_ from: Int, _ to: Int) throws -> String {
        guard from >= 0, to <= function.count, from <= to else {
            throw EvalError.indexOutOfRange(from < 0 ? from : (to > function.count ? to : to - from))
        }
        return String(decoding: function[from..<to], as: UTF16.self)
    }

    private func next() throws -> String? {
        if position >= function.count { return nil }
        var sb: [UInt16] = []
        var s = function[position]
        if Eval.isNumber(s) {
            type = Eval.NUMBER
            while Eval.isNumberSymbol(s) {
                sb.append(s)
                position += 1
                if position >= function.count { break }
                s = function[position]
            }
        } else if Eval.operationUnits.contains(s) {
            type = Eval.OPERATION
            position += 1
            if position < function.count {
                s = function[position]
                if Eval.operationUnits.contains(s) {
                    position += 1
                    return try substring(position - 2, position)
                }
            }
            return try substring(position - 1, position)
        } else if s == 0x28 { // (
            type = Eval.OPEN
            position += 1
            return "("
        } else if s == 0x29 { // )
            type = Eval.CLOSE
            position += 1
            return ")"
        } else if s == 0x3B { // ;
            type = Eval.CLOSE_PARAM
            position += 1
            return ";"
        } else if s == 0x5C { // \  (type is left unchanged, as in Java)
            position += 1
            s = try charAt(position)
            sb.append(s)
            position += 1
        } else if s == 0x27 { // '
            position += 1
            while true {
                s = try charAt(position)
                if s == 0x27 { break }
                if s == 0x5C {
                    position += 1
                    s = try charAt(position)
                }
                sb.append(s)
                position += 1
            }
            position += 1
            type = Eval.TEXT
        } else if s == 0x22 { // "
            position += 1
            var last = position
            childs.removeAll()
            childStrings.removeAll()
            while true {
                s = try charAt(position)
                if s == 0x22 { break }
                if s == 0x5C {
                    position += 1
                    s = try charAt(position)
                } else if s == 0x23, try charAt(position + 1) == 0x7B { // #{
                    childStrings.append(try substring(last, position))
                    let eval = try Eval(source: source, units: function, position: position + 2, parent: parent!)
                    childs.append(eval)
                    position = eval.position
                    last = position + 1
                }
                position += 1
            }
            childStrings.append(try substring(last, position))
            position += 1
            type = Eval.SUPER_TEXT
        } else if s == 0x7D { // }
            type = Eval.SUPER_END
        } else if Eval.isLetter(s) || s == 0x5F {
            while position < function.count {
                s = function[position]
                if !Eval.isIdentifierPart(s) { break }
                sb.append(s)
                position += 1
            }
            if position == function.count || function[position] != 0x28 {
                type = Eval.VALUE
            } else {
                position += 1
                type = Eval.FUNCTION
            }
        } else if s == 0x5B { // [
            while true {
                s = try charAt(position)
                if s == 0x5C && position < function.count {
                    sb.append(s)
                    position += 1
                    if position < function.count { sb.append(function[position]) }
                    position += 1
                    if position < function.count { s = function[position] }
                }
                sb.append(s)
                position += 1
                if position >= function.count || s == 0x5D { break }
            }
            type = Eval.VALUE
        } else {
            throw EvalError(.runtime, "Unknow character \"\(String(decoding: [s], as: UTF16.self))\"")
        }
        return String(decoding: sb, as: UTF16.self)
    }

    // MARK: parser

    private func priority(_ c: String?) throws -> Int {
        guard let c else { return Eval.levelCount - 1 }
        guard let p = Eval.priorities[c] else { throw EvalError(.runtime, "Unknown operation \(c)") }
        return p
    }

    private func compile() throws {
        var list: [Pair] = []
        var operation: String?

        while let next = try next() {
            switch type {
            case Eval.NUMBER:
                let d = try Eval.format.parseNative(next)
                list.append(Pair(operation, ConstValue(EObject(.double(d)))))
            case Eval.TEXT:
                list.append(Pair(operation, ConstValue(EObject(.string(next)))))
            case Eval.OPERATION:
                operation = next
            case Eval.OPEN:
                try compile()
                list.append(Pair(operation, ParenthesesValue(self.value)))
            case Eval.CLOSE, Eval.CLOSE_PARAM:
                try compileList(&list)
                return
            case Eval.SUPER_END:
                try compileList(&list)
                return
            case Eval.SUPER_TEXT:
                let part = WorkStringPart(evals: childs, strings: childStrings)
                list.append(Pair(operation, PartValue(part)))
            case Eval.VALUE:
                let value = ValueValue(name: next)
                if let constant = Eval.constant(next) {
                    value.value = EObject(constant)
                } else if next == "NULL" {
                    value.value = EObject(.null)
                } else {
                    guard let root = parent, root.values != nil else { throw EvalError(.nullPointer, nil) }
                    root.values!.append(value)
                }
                list.append(Pair(operation, value))
            case Eval.FUNCTION:
                var params: [EvalValue] = []
                self.value = nil
                repeat {
                    let pos = position
                    try compile()
                    if pos == position { throw EvalError(.runtime, "Function is wrong.") }
                    if let v = self.value { params.append(v) }
                } while type != Eval.CLOSE
                let functionPart = FunctionPart(params, name: next)
                list.append(Pair(operation, PartValue(functionPart)))
                if let f = FunctionFactory.function(named: functionPart.name) {
                    functionPart.function = f
                } else {
                    guard functions != nil else { throw EvalError(.nullPointer, nil) }
                    functions!.append(functionPart)
                }
            default:
                // A `\x` token keeps the previous type; with no previous token Java did nothing.
                break
            }
        }
        type = 0
        try compileList(&list)
    }

    private static func constant(_ name: String) -> EValue? {
        if name == "PI" { return .double(Double.pi) }
        if name == "EXP" { return .double(M_E) }
        return nil
    }

    private func compileList(_ list: inout [Pair]) throws {
        if list.count > 1 {
            for level in 0..<Eval.levelCount {
                var i = 1
                while i < list.count {
                    let pair = list[i]
                    if try priority(pair.operation) == level {
                        guard let op = pair.operation else { throw EvalError(.nullPointer, nil) }
                        var values: [EvalValue?] = [list[i - 1].value]
                        let j = i
                        while i < list.count {
                            let p = list[i]
                            guard let pop = p.operation else { throw EvalError(.nullPointer, nil) }
                            if pop.utf16.first != op.utf16.first { break }
                            values.append(p.value)
                            i += 1
                        }
                        i -= 1
                        let part = try createPart(op, values)
                        list[j - 1].value = PartValue(part)
                        var k = i
                        while k >= j {
                            i -= 1
                            list.remove(at: k)
                            k -= 1
                        }
                    }
                    i += 1
                }
            }
        }
        if list.count == 1 {
            let pair = list[0]
            if let op = pair.operation {
                let p = try createPart(op, [ConstValue(EObject(.null)), pair.value])
                self.value = PartValue(p)
            } else {
                self.value = pair.value
            }
            if type == Eval.CLOSE { self.value = PValue(self.value) }
        }
    }

    private func createPart(_ operation: String, _ values: [EvalValue?]) throws -> Part {
        guard let factory = Eval.partTypes[operation] else {
            // Java: partTypes.get(op) == null -> NPE inside reflection -> RuntimeException(e)
            throw EvalError(.runtime, "java.lang.NullPointerException")
        }
        // Java allowed null Values in a part (they fail with NPE when used).
        return factory(values.map { $0 ?? NullNodeValue() })
    }

    // MARK: evaluation

    /// `Eval.calculate()`. Returns nil where Java returned a null EObject (an unbound variable as
    /// the whole formula). Empty formulas yield an EObject holding null.
    public func calculateOptional() throws -> EObject? {
        guard let value else { return EObject(.null) }
        return try value.get()
    }

    /// `Eval.calculate()`, treating a null result as a NullPointerException.
    public func calculate() throws -> EObject {
        try required(calculateOptional())
    }

    // MARK: variables and functions

    /// Distinct variable names in order of first appearance (`getValues()`); constants
    /// PI, EXP and NULL are not included.
    public func getValues() -> [String] {
        if let uniqueValues { return uniqueValues }
        var result: [String] = []
        for v in values ?? [] where !result.contains(v.name) { result.append(v.name) }
        uniqueValues = result
        return result
    }

    public func setValue(_ name: String, _ value: EObject?) {
        for v in values ?? [] where v.name == name { v.value = value }
    }

    /// Names of functions that are not built in (`getFunctions()`), to be bound with `setFunction`.
    public func getFunctions() -> [String] {
        if let uniqueFunctions { return uniqueFunctions }
        var result: [String] = []
        for f in functions ?? [] where !result.contains(f.name) { result.append(f.name) }
        uniqueFunctions = result
        return result
    }

    public func setFunction(_ name: String, _ function: EvalFunction) {
        for f in functions ?? [] where f.name == name { f.function = function }
    }

    public func setValueNewName(_ oldName: String, _ newName: String) {
        for v in values ?? [] where v.name == oldName { v.name = newName }
        uniqueValues = nil
    }

    /// Renames variables; returns true if `replacement` returned a non-nil name for any of them.
    @discardableResult
    public func replaceValueNames(_ replacement: (String) throws -> String?) rethrows -> Bool {
        var res = false
        for v in values ?? [] {
            if let n = try replacement(v.name) {
                v.name = n
                res = true
            }
        }
        uniqueValues = nil
        return res
    }

    @discardableResult
    public func replaceValueNames(_ r: Replacementable) throws -> Bool {
        try replaceValueNames { try r.newName(for: $0) }
    }

    @discardableResult
    public func replaceFunctionNames(_ replacement: (String) throws -> String?) rethrows -> Bool {
        var res = false
        for f in functions ?? [] {
            if let n = try replacement(f.name) {
                f.name = n
                res = true
            }
        }
        uniqueFunctions = nil
        return res
    }

    public func setFunctionNewName(_ oldName: String, _ newName: String) {
        for f in functions ?? [] where f.name == oldName { f.name = newName }
        uniqueFunctions = nil
    }

    /// Canonical text of the (possibly renamed) formula — Java `Eval.toString()`.
    /// Throws for an empty formula (Java NPE) or unformattable constants.
    public func formulaText() throws -> String {
        var sb = ""
        try required(value).fill(&sb)
        return sb
    }

    public var description: String { (try? formulaText()) ?? source }

    public func isValuePresent(_ v: String) -> Bool { getValues().contains(v) }

    /// Binds every still-unbound variable to NULL.
    public func fillEmpty() {
        for v in values ?? [] where v.value == nil { v.value = EObject(.null) }
    }

    public func getValueHolders() -> [ValueValue] { values ?? [] }
}

/// Stand-in for a Java `null` Value inside an operator node.
private final class NullNodeValue: EvalValue {
    func get() throws -> EObject? { throw EvalError(.nullPointer, nil) }
    func fill(_ sb: inout String) throws { throw EvalError(.nullPointer, nil) }
}

/// Port of com.ramussoft.eval.Replacementable.
public protocol Replacementable {
    /// New name for `oldName`, or nil to keep it.
    func newName(for oldName: String) throws -> String?
}
