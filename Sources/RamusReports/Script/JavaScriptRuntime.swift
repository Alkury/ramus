// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.ScriptFunctionsHolder (javax.script "JavaScript" engine) on
// JavaScriptCore, plugged into RamusEval's `ScriptRuntime` seam: functions defined by the
// script modules of a model ("/script/..." streams) become formula functions. Also a
// non-GUI replacement for the Rhino shell of the "JavaScript Console" action
// (com.ramussoft.script.ScriptPlugin).

import Foundation
import JavaScriptCore
import RamusCore
import RamusEval

/// Java `ScriptFunctionsHolder` on JavaScriptCore: one evaluated script.
public final class JavaScriptFunctionsHolder: ScriptFunctionsHolder {
    public let context: JSContext
    let bridge: ScriptBridge
    private var lastException: JSValue?

    /// Evaluates `script`; throws its first error (Java: `ScriptException`).
    public init(script: String, timeLimit: TimeInterval = JSSPReportEngine.timeLimit) throws {
        context = JSContext()!
        bridge = ScriptBridge(context: context)
        context.exceptionHandler = { [weak self] _, e in self?.lastException = e }
        ScriptTimeLimit.apply(timeLimit, to: context)
        context.evaluateScript(script)
        if let e = lastException {
            lastException = nil
            throw ScriptHostError(e.toString() ?? "Script error")
        }
    }

    /// Java `tryToInvoke`: nil if the function does not exist or failed (Java printed the
    /// stack trace). Arguments are passed as `EObject` host objects, as Java passed them.
    public func tryToInvoke(_ functionName: String, _ args: [EObject?]) -> EObject? {
        guard let f = context.objectForKeyedSubscript(functionName), !f.isUndefined, !f.isNull else { return nil }
        lastException = nil
        let result = f.call(withArguments: args.map { bridge.toJS($0) })
        if lastException != nil {
            lastException = nil
            return nil
        }
        let value = bridge.fromJS(result)
        return EObject(any: value is ScriptUndefined ? nil : value)
    }

    public func isFunctionExists(_ function: String) -> Bool {
        guard let v = context.objectForKeyedSubscript(function) else { return false }
        return !v.isUndefined && !v.isNull
    }

    /// Java `getFunctions()`: names bound in the global scope by the script.
    public var functionNames: [String] {
        let keys = context.evaluateScript("Object.keys(this)")
        return (keys?.toArray() as? [String]) ?? []
    }
}

/// `ScriptRuntime` for `RamusEval.ScriptHolders` backed by JavaScriptCore.
public final class JavaScriptRuntime: ScriptRuntime {
    public init() {}
    public func compile(script: String) throws -> ScriptFunctionsHolder {
        try JavaScriptFunctionsHolder(script: script)
    }
}

/// Non-GUI JavaScript console (Java opened the Rhino debugger/shell): evaluates lines in a
/// persistent context with `print(...)`; optionally `engine` and `data` are bound.
public final class JavaScriptConsole {
    public let context = JSContext()!
    let bridge: ScriptBridge
    /// Text printed with `print`.
    public private(set) var output = ""

    public init(engine: Engine? = nil) {
        bridge = ScriptBridge(context: context)
        let print: @convention(block) () -> Void = { [weak self] in
            guard let self else { return }
            let args = JSContext.currentArguments() as? [JSValue] ?? []
            self.output += args.map { $0.toString() ?? "" }.joined(separator: " ") + "\n"
        }
        context.setObject(print, forKeyedSubscript: "print" as NSString)
        if let engine {
            bridge.setGlobal("engine", engine)
            bridge.setGlobal("data", ReportData(engine: engine))
        }
    }

    /// Evaluates code; returns the result's string form or the error text.
    @discardableResult
    public func evaluate(_ code: String) -> String {
        var error: JSValue?
        context.exceptionHandler = { _, e in error = e }
        let r = context.evaluateScript(code)
        if let error { return error.toString() ?? "Error" }
        guard let r, !r.isUndefined else { return "" }
        if r.isObject, let o = bridge.fromJS(r), !(o is JSValue) { return HostDispatcher().javaString(o) }
        return r.toString() ?? ""
    }

    public func clearOutput() { output = "" }
}

/// Non-GUI part of com.ramussoft.script.{Constants, JSModulesEditor, NewJavaScriptDialog,
/// ScriptEditor}: JavaScript modules stored in the model as "/script/js/eval/<name>.js".
public enum ScriptModules {
    /// Java `Constants.PREFIX`.
    public static let prefix = "/script/js/eval/"

    public enum ModuleError: Error, Equatable {
        /// Java "ModuleWrongName": only letters and '_' are allowed.
        case wrongName(String)
        /// Java "ModuleAlreadyExists".
        case alreadyExists(String)
    }

    /// Module stream paths, sorted by name.
    public static func modules(_ engine: Engine) -> [String] {
        engine.streamNames().filter { $0.hasPrefix(prefix) }.sorted()
    }

    /// Display name of a module path ("Utils.js").
    public static func displayName(_ path: String) -> String { String(path.dropFirst(prefix.count)) }

    /// Java `NewJavaScriptDialog.onOk` + "Add module": creates an empty module `name` + ".js".
    @discardableResult
    public static func create(_ engine: Engine, name: String) throws -> String {
        let inner = name + ".js"
        for c in name.unicodeScalars where !(c == "_" || (c >= "A" && c <= "Z") || (c >= "a" && c <= "z")) {
            throw ModuleError.wrongName(inner)
        }
        let path = prefix + inner
        if engine.stream(path: path) != nil { throw ModuleError.alreadyExists(inner) }
        engine.setStream(path: path, data: Data())
        return path
    }

    /// Module source (UTF-8).
    public static func source(_ engine: Engine, path: String) -> String {
        String(decoding: engine.stream(path: path) ?? Data(), as: UTF8.self)
    }

    /// Java `ScriptEditor.saveScript`: stores the source in one user transaction if changed.
    public static func save(_ engine: Engine, path: String, source: String) {
        let data = Data(source.utf8)
        guard engine.stream(path: path) != data else { return }
        let j = engine as? Journaled
        j?.startUserTransaction()
        engine.setStream(path: path, data: data)
        j?.commitUserTransaction()
    }

    /// Java "Remove module".
    public static func remove(_ engine: Engine, path: String) {
        engine.deleteStream(path: path)
    }

    /// Java `canUpdateStream` check of the editor.
    public static func canEdit(_ rules: AccessRules, path: String) -> Bool { rules.canUpdateStream(path: path) }
}
