// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// JavaScriptCore replacement for the Rhino/Nashorn (javax.script) bindings of Ramus:
// Swift objects are exposed to scripts as Proxy objects that dispatch Java method names
// (`rows.size()`, `row.getAttribute("Name")`, `data.getRowsByQuery("A.B")`), Java bean
// properties (`row.name`, `rows.size`), list indexing (`rows[0]`) and `toString()` — so
// scripts written for the Java version keep working.

import Foundation
import JavaScriptCore
import RamusCore

/// JavaScript `undefined` passed to a host method (Rhino printed it as "undefined").
public struct ScriptUndefined: CustomStringConvertible, Sendable {
    public init() {}
    public var description: String { "undefined" }
}

/// A Java `List` value handed to scripts (`getAttributeNames()`, `getChildren()`, ...).
public final class ScriptList: CustomStringConvertible {
    public var items: [Any?]
    public init(_ items: [Any?]) { self.items = items }
    /// Java `AbstractCollection.toString()`.
    public var description: String {
        "[" + items.map { JavaSupport.toString($0) }.joined(separator: ", ") + "]"
    }
}

/// Thrown by host methods to raise a JavaScript error.
public struct ScriptHostError: Error, CustomStringConvertible {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var description: String { message }
}

/// Bridges Swift objects into one `JSContext`.
public final class ScriptBridge {
    public let context: JSContext
    private var objects: [Int: Any] = [:]
    private var handles: [ObjectIdentifier: Int] = [:]
    private var nextHandle = 1
    private var wrapFunction: JSValue!
    /// Host calls fail after this moment (watchdog for scripts that run too long).
    public var deadline: Date?
    /// Set when a host call hit the deadline.
    public private(set) var timedOut = false
    /// Value-decoration hook used when values are printed (see `Out`).
    public var dispatcher = HostDispatcher()

    public init(context: JSContext = JSContext()) {
        self.context = context
        install()
    }

    // MARK: Installation

    private func install() {
        let call: @convention(block) (JSValue, JSValue, JSValue) -> JSValue = { [weak self] handle, name, args in
            guard let self, let ctx = JSContext.current() else { return JSValue(undefinedIn: JSContext.current()) }
            return self.nativeCall(ctx, handle, name, args)
        }
        let describe: @convention(block) (JSValue, JSValue) -> Int = { [weak self] handle, name in
            guard let self, let object = self.objects[Int(handle.toInt32())] else { return 0 }
            return self.dispatcher.describe(object, name.toString() ?? "")
        }
        let isList: @convention(block) (JSValue) -> Bool = { [weak self] handle in
            guard let self, let object = self.objects[Int(handle.toInt32())] else { return false }
            return self.dispatcher.listCount(object) != nil
        }
        let primitive: @convention(block) (JSValue, JSValue) -> JSValue = { [weak self] handle, hint in
            guard let self, let ctx = JSContext.current() else { return JSValue(undefinedIn: JSContext.current()) }
            guard let object = self.objects[Int(handle.toInt32())] else { return JSValue(object: "", in: ctx) }
            if let n = self.dispatcher.numericPrimitive(object), hint.toString() != "string" {
                return JSValue(double: n, in: ctx)
            }
            return JSValue(object: self.dispatcher.javaString(object), in: ctx)
        }
        let native = JSValue(newObjectIn: context)!
        native.setObject(call, forKeyedSubscript: "call" as NSString)
        native.setObject(describe, forKeyedSubscript: "describe" as NSString)
        native.setObject(isList, forKeyedSubscript: "isList" as NSString)
        native.setObject(primitive, forKeyedSubscript: "primitive" as NSString)

        let prelude = """
        (function(native) {
          var proxies = new Map();
          return function wrap(h) {
            var cached = proxies.get(h);
            if (cached) return cached;
            var methods = new Map();
            var list = native.isList(h);
            var handler = {
              get: function(target, prop, receiver) {
                if (prop === '__ramusHandle') return h;
                if (typeof prop === 'symbol') {
                  if (prop === Symbol.toPrimitive) return function(hint) { return native.primitive(h, hint); };
                  if (prop === Symbol.iterator && list) {
                    return function*() {
                      var n = native.call(h, 'size', []);
                      for (var i = 0; i < n; i++) yield native.call(h, 'get', [i]);
                    };
                  }
                  return undefined;
                }
                if (Object.prototype.hasOwnProperty.call(target, prop)) return target[prop];
                if (list) {
                  if (/^(0|[1-9][0-9]*)$/.test(prop)) return native.call(h, 'get', [Number(prop)]);
                  if (prop === 'length') return native.call(h, 'size', []);
                }
                var m = methods.get(prop);
                if (m) return m;
                var kind = native.describe(h, prop);
                if (kind === 1 || prop === 'toString' || prop === 'equals' || prop === 'hashCode') {
                  m = function() { return native.call(h, prop, Array.prototype.slice.call(arguments)); };
                  methods.set(prop, m);
                  return m;
                }
                if (kind === 2) return native.call(h, prop, []);
                if (prop === 'valueOf') return function() { return native.primitive(h, 'default'); };
                return undefined;
              },
              has: function(target, prop) {
                if (prop === '__ramusHandle') return true;
                if (typeof prop === 'symbol') return false;
                return Object.prototype.hasOwnProperty.call(target, prop) || native.describe(h, prop) > 0;
              },
              set: function(target, prop, value) {
                if (typeof prop !== 'symbol' && native.describe(h, prop) === 3) {
                  native.call(h, prop, [value]);
                  return true;
                }
                target[prop] = value;
                return true;
              }
            };
            var p = new Proxy({}, handler);
            proxies.set(h, p);
            return p;
          };
        })
        """
        let factory = context.evaluateScript(prelude)!
        wrapFunction = factory.call(withArguments: [native])
    }

    // MARK: Globals

    /// Java `ScriptEngine.put(name, value)`.
    public func setGlobal(_ name: String, _ value: Any?) {
        context.setObject(toJS(value), forKeyedSubscript: name as NSString)
    }

    /// Breaks the bridge <-> context links (call after the script finished).
    public func close() {
        objects = [:]
        handles = [:]
    }

    // MARK: Conversion

    /// Swift value -> JavaScript value.
    public func toJS(_ value: Any?) -> JSValue {
        guard let value else { return JSValue(nullIn: context) }
        switch value {
        case let v as JSValue: return v
        case is ScriptUndefined: return JSValue(undefinedIn: context)
        case let s as String: return JSValue(object: s, in: context)
        case let s as Substring: return JSValue(object: String(s), in: context)
        case let b as Bool: return JSValue(bool: b, in: context)
        case let d as Double: return JSValue(double: d, in: context)
        case let f as Float: return JSValue(double: Double(f), in: context)
        case let d as Date: return JSValue(object: d, in: context)
        default: break
        }
        switch value {
        case let i as Int: return JSValue(double: Double(i), in: context)
        case let i as Int64: return JSValue(double: Double(i), in: context)
        case let i as Int32: return JSValue(double: Double(i), in: context)
        case let i as Int16: return JSValue(double: Double(i), in: context)
        case let n as NSNumber: return JSValue(double: n.doubleValue, in: context)
        case let pv as PersistentValue: return toJS(HostDispatcher().persistentValue(pv))
        default: break
        }
        if let list = JavaSupport.list(value) { return wrap(ScriptList(list)) }
        if type(of: value) is AnyClass {
            return wrap(value as AnyObject)
        }
        if let d = value as? Data { return JSValue(object: String(decoding: d, as: UTF8.self), in: context) }
        return JSValue(object: JavaSupport.toString(value), in: context)
    }

    private func wrap(_ object: AnyObject) -> JSValue {
        let id = ObjectIdentifier(object)
        let handle: Int
        if let h = handles[id] {
            handle = h
        } else {
            handle = nextHandle
            nextHandle += 1
            handles[id] = handle
            objects[handle] = object
        }
        return wrapFunction.call(withArguments: [handle])
    }

    /// JavaScript value -> Swift value (host objects are unwrapped).
    public func fromJS(_ value: JSValue?) -> Any? {
        guard let value else { return nil }
        if value.isUndefined { return ScriptUndefined() }
        if value.isNull { return nil }
        if value.isBoolean { return value.toBool() }
        if value.isNumber { return value.toDouble() }
        if value.isString { return value.toString() }
        if value.isObject {
            let h = value.forProperty("__ramusHandle")
            if let h, h.isNumber, let object = objects[Int(h.toInt32())] { return object }
            if value.isDate { return value.toDate() }
            if value.isArray {
                let n = Int(value.forProperty("length")?.toInt32() ?? 0)
                return (0..<n).map { fromJS(value.atIndex($0)) }
            }
            return value
        }
        return value
    }

    // MARK: Calls

    private func nativeCall(_ ctx: JSContext, _ handleValue: JSValue, _ nameValue: JSValue, _ argsValue: JSValue) -> JSValue {
        if let deadline, Date() > deadline {
            timedOut = true
            ctx.exception = JSValue(newErrorFromMessage: JSSPReportEngine.scriptWorkedTooLong, in: ctx)
            return JSValue(undefinedIn: ctx)
        }
        let name = nameValue.toString() ?? ""
        guard let object = objects[Int(handleValue.toInt32())] else {
            ctx.exception = JSValue(newErrorFromMessage: "Unknown host object", in: ctx)
            return JSValue(undefinedIn: ctx)
        }
        var args: [Any?] = []
        if argsValue.isArray {
            let n = Int(argsValue.forProperty("length")?.toInt32() ?? 0)
            args = (0..<n).map { fromJS(argsValue.atIndex($0)) }
        }
        do {
            switch try dispatcher.call(object, name, args, bridge: self) {
            case .value(let v): return toJS(v)
            case .void: return JSValue(undefinedIn: ctx)
            case .notFound:
                let typeName = dispatcher.javaClassName(object)
                ctx.exception = JSValue(newErrorFromMessage:
                    "TypeError: Cannot find function \(name) in object \(dispatcher.javaString(object)) (\(typeName))", in: ctx)
                return JSValue(undefinedIn: ctx)
            }
        } catch let e as DataException {
            ctx.exception = JSValue(newErrorFromMessage: e.message, in: ctx)
        } catch {
            ctx.exception = JSValue(newErrorFromMessage: "\(error)", in: ctx)
        }
        return JSValue(undefinedIn: ctx)
    }
}
