// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Module entry point (replaces the META-INF/services files of report-core and
// idef0-report-core).

import Foundation
import RamusCore

/// RamusReports module registration.
public enum RamusReports {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var registered = false

    /// Registers `ReportPluginProvider` with `PluginRegistry`, the standard and IDEF0 report
    /// connection providers and the IDEF0 function load filter with `ServiceRegistry`.
    /// Idempotent. Call after `RamusAttributes.registerPlugins()`.
    public static func registerPlugins() {
        PluginRegistry.register(ReportPluginProvider())
        lock.lock(); defer { lock.unlock() }
        guard !registered else { return }
        registered = true
        ServiceRegistry.register(StandardConnectionPluginProvider(), as: ReportConnectionPluginProvider.self)
        ServiceRegistry.register(IDEF0ConnectionPluginProvider(), as: ReportConnectionPluginProvider.self)
        ServiceRegistry.register(IDEF0FunctionLoadFilter(), as: ReportElementLoadFilter.self)
    }

    /// The report functional interface of an engine (`ReportQueryImpl` when the engine stack
    /// does not expose it).
    public static func reportQuery(_ engine: Engine) -> ReportQuery {
        engine.functionalInterface(ReportQuery.self) ?? ReportQueryImpl(engine: engine)
    }
}
