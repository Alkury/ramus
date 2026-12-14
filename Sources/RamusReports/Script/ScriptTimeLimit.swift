// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Execution time limit for scripts. Java ran report scripts on a separate thread and stopped
// it after 50 s (300 s in the corporate edition). JavaScriptCore can interrupt a running
// script through JSContextGroupSetExecutionTimeLimit, which the framework exports but does
// not declare publicly; it is looked up at run time. Without it, only host calls
// (`doc.print`, `data....`) check the deadline.

import Foundation
import JavaScriptCore

enum ScriptTimeLimit {
    private typealias ShouldTerminate = @convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool
    private typealias SetLimit = @convention(c) (JSContextGroupRef?, Double, ShouldTerminate?, UnsafeMutableRawPointer?) -> Void
    private typealias ClearLimit = @convention(c) (JSContextGroupRef?) -> Void

    private static let handle = dlopen("/System/Library/Frameworks/JavaScriptCore.framework/JavaScriptCore", RTLD_NOW)

    private static let setLimit: SetLimit? = {
        guard let sym = dlsym(handle, "JSContextGroupSetExecutionTimeLimit") else { return nil }
        return unsafeBitCast(sym, to: SetLimit.self)
    }()

    private static let clearLimit: ClearLimit? = {
        guard let sym = dlsym(handle, "JSContextGroupClearExecutionTimeLimit") else { return nil }
        return unsafeBitCast(sym, to: ClearLimit.self)
    }()

    /// True if scripts can be interrupted while they run pure JavaScript.
    static var isSupported: Bool { setLimit != nil }

    /// Limits the execution time of scripts evaluated in `context` (seconds).
    static func apply(_ seconds: Double, to context: JSContext) {
        guard let setLimit, let ref = context.jsGlobalContextRef else { return }
        setLimit(JSContextGetGroup(ref), seconds, nil, nil)
    }

    static func clear(_ context: JSContext) {
        guard let clearLimit, let ref = context.jsGlobalContextRef else { return }
        clearLimit(JSContextGetGroup(ref))
    }
}
