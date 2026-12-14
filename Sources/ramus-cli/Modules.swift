// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the ServiceLoader-driven plugin discovery of
// ramus-core-demo's runtime classpath (core-simple-attributes, idef0-core, report-core,
// chart-core) via MemoryDatabase.loadSuits / AdditionalPluginLoader.

import RamusAttributes
import RamusCharts
import RamusCore
import RamusEval
import RamusIDEF0
import RamusReports

/// Registers the plugin providers of every module linked into ramus-cli, in Java's order
/// (the simple attribute suit first).
enum CLIModules {
    static func register() {
        RamusAttributes.registerPlugins()
        RamusEval.registerPlugins()
        RamusIDEF0.registerPlugins()
        RamusReports.registerPlugins()
        RamusCharts.registerPlugins()
    }
}
