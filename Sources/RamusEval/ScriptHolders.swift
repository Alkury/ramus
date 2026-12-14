// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.ScriptHolders and ScriptFunctionsHolder. Java ran user scripts stored
// in project streams "/script/..." with the JSR-223 "JavaScript" engine; functions those scripts
// define are callable from formulas. The script runtime itself is a seam (`ScriptRuntime`), since
// this module is Foundation-only.

import Foundation

/// Port of ScriptFunctionsHolder: one compiled script.
public protocol ScriptFunctionsHolder: AnyObject {
    /// Invokes `functionName`; nil if the script does not define it (or invocation failed —
    /// Java printed the stack trace and returned null).
    func tryToInvoke(_ functionName: String, _ args: [EObject?]) -> EObject?
    func isFunctionExists(_ function: String) -> Bool
    /// Names bound in the script's global scope (functions and variables).
    var functionNames: [String] { get }
}

/// Factory of script holders: compiles script source (UTF-8 text of a "/script/" stream).
public protocol ScriptRuntime: AnyObject {
    func compile(script: String) throws -> ScriptFunctionsHolder
}

/// Access to project streams (stand-in for Engine.getStreamNames/getStream).
public protocol ScriptStreamSource: AnyObject {
    var streamNames: [String] { get }
    func stream(_ path: String) -> Data?
}

/// Port of ScriptHolders.
public final class ScriptHolders {
    private var holders: [String: ScriptFunctionsHolder] = [:]
    private var listeners: [FunctionsChangeListener] = []
    private let streams: ScriptStreamSource?
    private let runtime: ScriptRuntime?
    private let disabled: Bool

    /// Loads every "/script/" stream unless scripts are disabled. The wiring must forward
    /// stream updates/deletions to `streamUpdated(_:)` / `streamDeleted(_:)` (Java registered
    /// a StreamListener on the engine).
    public init(streams: ScriptStreamSource?, runtime: ScriptRuntime?, scriptsDisabled: Bool) {
        self.streams = streams
        self.runtime = runtime
        self.disabled = scriptsDisabled
        guard !scriptsDisabled, let streams, let runtime else { return }
        for s in streams.streamNames where s.hasPrefix("/script/") {
            guard let data = streams.stream(s), let text = String(data: data, encoding: .utf8) else { continue }
            if let holder = try? runtime.compile(script: text) { holders[s] = holder }
        }
    }

    public func streamDeleted(_ path: String) {
        guard !disabled, path.hasPrefix("/script/") else { return }
        holders.removeValue(forKey: path)
    }

    public func streamUpdated(_ path: String) {
        guard !disabled, path.hasPrefix("/script/"), let streams, let runtime else { return }
        guard let data = streams.stream(path), let text = String(data: data, encoding: .utf8),
              let holder = try? runtime.compile(script: text) else { return }
        holders[path] = holder
        let event = FunctionsChangeEvent(functionNames: holder.functionNames)
        for listener in listeners { listener.functionsChanged(event) }
    }

    /// Holders in a deterministic order (Java iterated a Hashtable: unspecified order).
    private var orderedHolders: [ScriptFunctionsHolder] {
        holders.keys.sorted().compactMap { holders[$0] }
    }

    /// First script that defines the function wins; EObject(null) if none does.
    public func tryInvoke(_ functionName: String, _ params: [EObject?]) -> EObject {
        for holder in orderedHolders {
            if let object = holder.tryToInvoke(functionName, params) { return object }
        }
        return EObject(.null)
    }

    public func isFunctionExists(_ function: String) -> Bool {
        orderedHolders.contains { $0.isFunctionExists(function) }
    }

    public func addFunctionsChangeListener(_ listener: FunctionsChangeListener) { listeners.append(listener) }

    public func removeFunctionsChangeListener(_ listener: FunctionsChangeListener) {
        listeners.removeAll { $0 === listener }
    }

    public var functionsChangeListeners: [FunctionsChangeListener] { listeners }
}
