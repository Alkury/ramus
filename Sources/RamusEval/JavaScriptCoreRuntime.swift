// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// JavaScriptCore implementation of the script seam — replaces Java's JSR-223 "JavaScript"
// ScriptEngine used by com.ramussoft.eval.ScriptFunctionsHolder. Every "/script/..." stream gets
// its own context; functions it defines become callable from formulas.

import Foundation
import JavaScriptCore

/// Methods of an EObject visible to scripts (Java scripts received the EObject Java objects).
@objc protocol JSEObjectExports: JSExport {
    func doubleValue() -> Double
    func longValue() -> Double
    func intValue() -> Double
    func stringValue() -> String
    func booleanValue() -> Bool
    func isString() -> Bool
    func isBoolean() -> Bool
    func getValue() -> Any?
    func toString() -> String
    func valueOf() -> Any?
}

/// Script-side wrapper of an EObject argument.
@objc final class JSEObject: NSObject, JSEObjectExports {
    let object: EObject
    init(_ object: EObject) { self.object = object }
    func doubleValue() -> Double { (try? object.doubleValue()) ?? 0 }
    func longValue() -> Double { Double((try? object.longValue()) ?? 0) }
    func intValue() -> Double { Double((try? object.intValue()) ?? 0) }
    func stringValue() -> String { (try? object.stringValue()) ?? "" }
    func booleanValue() -> Bool { (try? object.booleanValue()) ?? false }
    func isString() -> Bool { object.isString }
    func isBoolean() -> Bool { object.isBoolean }
    func getValue() -> Any? {
        switch object.value {
        case .null: return nil
        case .double(let d): return d
        case .long(let l): return Double(l)
        case .int(let i): return Double(i)
        case .string(let s): return s
        case .date(let d): return d
        case .object: return stringValue()
        }
    }
    /// Java objects in Rhino/Nashorn convert to primitives through toString().
    func toString() -> String { stringValue() }
    func valueOf() -> Any? { stringValue() }
}

/// `ScriptRuntime` backed by JavaScriptCore.
public final class JavaScriptCoreRuntime: ScriptRuntime {
    private let vm = JSVirtualMachine()

    public init() {}

    public func compile(script: String) throws -> ScriptFunctionsHolder {
        try JavaScriptCoreHolder(script: script, vm: vm)
    }
}

final class JavaScriptCoreHolder: ScriptFunctionsHolder {
    private let context: JSContext
    let functionNames: [String]

    init(script: String, vm: JSVirtualMachine?) throws {
        guard let context = JSContext(virtualMachine: vm) else { throw EvalError(.runtime, "JavaScriptCore unavailable") }
        self.context = context
        let builtins = Set(Self.globalNames(context))
        var thrown: String?
        context.exceptionHandler = { _, exception in thrown = exception?.toString() }
        context.evaluateScript(script)
        if let thrown { throw EvalError(.runtime, thrown) }
        functionNames = Self.globalNames(context).filter { !builtins.contains($0) }
    }

    private static func globalNames(_ context: JSContext) -> [String] {
        let names = context.evaluateScript("Object.getOwnPropertyNames(this)")
        return (names?.toArray() as? [String]) ?? []
    }

    private func global(_ name: String) -> JSValue? {
        guard let v = context.globalObject.objectForKeyedSubscript(name), !v.isUndefined, !v.isNull else { return nil }
        return v
    }

    func isFunctionExists(_ function: String) -> Bool { global(function) != nil }

    func tryToInvoke(_ functionName: String, _ args: [EObject?]) -> EObject? {
        guard let f = global(functionName) else { return nil }
        var failed = false
        context.exceptionHandler = { _, exception in
            failed = true
            FileHandle.standardError.write(Data("RamusEval script \(functionName): \(exception?.toString() ?? "error")\n".utf8))
        }
        let jsArgs: [Any] = args.map { a -> Any in a.map { JSEObject($0) } ?? NSNull() }
        guard let result = f.call(withArguments: jsArgs), !failed else { return nil }
        return EObject(any: Self.toSwift(result))
    }

    /// JS result -> Java-like value (numbers are Double, booleans Boolean, Date, String).
    static func toSwift(_ v: JSValue) -> Any? {
        if v.isUndefined || v.isNull { return nil }
        if v.isBoolean { return v.toBool() }
        if v.isNumber { return v.toDouble() }
        if v.isString { return v.toString() }
        if v.isDate { return v.toDate() }
        if let o = v.toObject() as? JSEObject { return o.object.value.anyValue }
        return v.toString()
    }
}
