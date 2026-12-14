// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.core.{ChartLinkPlugin,TableChartPlugin,
// ChartPluginProvider} and com.ramussoft.core.attribute.simple.SimpleAttributeConverter.

import Foundation
import RamusCore

/// Local port of Java `SimpleAttributeConverter` (lives in core-simple-attributes; kept here
/// until RamusAttributes exports it): one table, 0 or 1 row.
open class ChartSimpleAttributeConverter: AbstractAttributeConverter {
    open override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        guard let list = persistents.first, !list.isEmpty else { return nil }
        precondition(list.count == 1, "Size of list for simple persistent object must be 1 or 0 \(list)")
        return toObject(list[0])
    }

    open override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let object = object, let p = toPersistent(object) else { return [[]] }
        return [[p]]
    }

    open func toPersistent(_ value: Any) -> Persistent? { preconditionFailure("abstract") }
    open func toObject(_ persistent: Persistent) -> Any? { preconditionFailure("abstract") }
}

/// Java `ChartLinkPlugin`: attribute type `Chart.Link` — value is the id (`Int`, Java `Long`)
/// of a chart element, stored in `chart_links.other_element_id`.
public final class ChartLinkPlugin: AbstractAttributePlugin {
    final class Converter: ChartSimpleAttributeConverter {
        override func toPersistent(_ value: Any) -> Persistent? {
            guard let id = chartValueAsInt(value) else { return nil } // Java ClassCastException
            let p = ChartLinkPersistent()
            p.otherElementId = id
            return p
        }
        override func toObject(_ persistent: Persistent) -> Any? {
            (persistent as? ChartLinkPersistent)?.otherElementId
        }
    }

    public override init() { super.init() }
    public override var name: String { ChartPlugin.pluginName }
    public override var typeName: String { "Link" }
    public override var isComparable: Bool { false }
    public override var isSystem: Bool { false }
    public override var isLight: Bool { false }
    public override var attributePersistents: [Persistent.Type] { [ChartLinkPersistent.self] }
    public override var attributeConverter: AttributeConverter { Converter() }

    public static let attributeType = AttributeType(pluginName: ChartPlugin.pluginName, typeName: "Link",
                                                    isComparable: false, isLight: false, isHistorySupport: false)
}

/// Java `TableChartPlugin`: attribute type `Chart.TableChart`. It has no per-element value;
/// its *attribute property* (read/written with `element == nil`) is a `TableChartPersistent`
/// naming the chart applied to each element's table rows. The converter hands the persistent
/// object itself through (value type: `TableChartPersistent?`).
public final class TableChartPlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            if let p = object as? Persistent { return [[p]] }
            return [[]]
        }
        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            guard let list = persistents.first, list.count == 1 else { return nil }
            return list[0]
        }
    }

    public override init() { super.init() }
    public override var name: String { ChartPlugin.pluginName }
    public override var typeName: String { "TableChart" }
    public override var isComparable: Bool { false }
    public override var isSystem: Bool { false }
    public override var attributePropertyPersistents: [Persistent.Type] { [TableChartPersistent.self] }
    public override var attributeConverter: AttributeConverter { Converter() }

    public static let attributeType = AttributeType(pluginName: ChartPlugin.pluginName, typeName: "TableChart",
                                                    isComparable: false)
}

/// Java `ChartPluginProvider` (registered through `META-INF/services/...PluginProvider`).
public final class ChartPluginProvider: PluginProvider {
    public init() {}
    public func plugins() -> [Plugin] {
        [ChartPlugin(), ChartLinkPlugin(), TableChartPlugin()]
    }
}
