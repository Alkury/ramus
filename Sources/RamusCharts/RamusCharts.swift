// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Module entry point replacing the ServiceLoader registration
// `chart-core/META-INF/services/com.ramussoft.common.PluginProvider`.

import Foundation
import RamusCore

/// RamusCharts module entry point.
public enum RamusCharts {
    /// Registers `ChartPluginProvider` (ChartPlugin, Chart.Link, Chart.TableChart) with
    /// RamusCore's `PluginRegistry`. Idempotent. Register after the standard attribute
    /// plugins: `ChartPlugin.initialize` needs the name/hierarchical attributes.
    public static func registerPlugins() {
        PluginRegistry.register(ChartPluginProvider())
    }

    /// Java `ChartGUIProvider.getUserGroups()`: groups allowed to use the chart UI.
    public static let userGroups = ["admin", "chart"]
}
