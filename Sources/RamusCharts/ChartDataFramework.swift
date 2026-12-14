// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.{ChartDataPlugin,AbstractChartDataPlugin,
// PieChartDataPlugin,BarChartDataPlugin,ChartDataFramework} and
// com.ramussoft.chart.exception.ChartNotSetupedException.
//
// Java built JFreeChart objects; here the plugins return a renderer-independent `ChartResult`
// (`ChartSpec` + `ChartData`) that the UI draws with Swift Charts.

import Foundation
import RamusCore
import RamusEval

/// Java `ChartDataPlugin`: computes one chart type.
public protocol ChartDataPlugin: AnyObject {
    /// Java `getType()` (`"Pie"`, `"Bar"`).
    var type: String { get }
    /// Java `createChart(Element)`: loads the chart's `chart.xml` and computes it.
    func createChart(element: Element) throws -> ChartResult
    /// Java `createChart(Element, ChartSource)`: `element` supplies the title.
    /// - Parameter tableOwner: see `ChartSource.elements(tableOwner:)`.
    func createChart(element: Element, source: ChartSource, tableOwner: Element?) throws -> ChartResult
}

/// Java `AbstractChartDataPlugin`.
open class AbstractChartDataPlugin: ChartDataPlugin {
    public unowned let engine: Engine

    public init(engine: Engine) { self.engine = engine }

    open var type: String { preconditionFailure("\(Swift.type(of: self)).type is abstract") }

    open func createChart(element: Element) throws -> ChartResult {
        let source = ChartSource(engine: engine)
        guard source.load(chart: element) else { throw ChartError.noDefinition }
        return try createChart(element: element, source: source, tableOwner: nil)
    }

    open func createChart(element: Element, source: ChartSource, tableOwner: Element?) throws -> ChartResult {
        preconditionFailure("\(Swift.type(of: self)).createChart is abstract")
    }

    /// Java `toString(Object)`: `new EObject(value).stringValue()`.
    public static func string(_ value: Any?) -> String {
        let o = EObject(any: value)
        if let s = try? o.stringValue() { return s }
        return value.map { String(describing: $0) } ?? ""
    }

    /// Java `toDouble(Object)`: `new EObject(value).doubleValue()` (unparsable -> 0).
    public static func double(_ value: Any?) -> Double {
        (try? EObject(any: value).doubleValue()) ?? 0
    }
}

/// Java `PieChartDataPlugin`: one slice per element, key = `pie-attribute-key` value,
/// value = `pie-attribute-value` value. Elements with either value null are skipped; equal
/// keys overwrite the earlier value but keep its position (`DefaultPieDataset.setValue`).
public final class PieChartDataPlugin: AbstractChartDataPlugin {
    public override var type: String { ChartConstants.typePie }

    public override func createChart(element: Element, source: ChartSource, tableOwner: Element?) throws -> ChartResult {
        guard let key = source.attributeProperty(ChartConstants.pieAttributeKey),
              let value = source.attributeProperty(ChartConstants.pieAttributeValue) else {
            throw ChartError.notSetUp
        }
        var keys: [String] = []
        var values: [String: Double] = [:]
        for e in source.elements(tableOwner: tableOwner) {
            let v1 = engine.attributeValue(element: e, attribute: key)
            let v2 = engine.attributeValue(element: e, attribute: value)
            if v1 != nil && v2 != nil {
                let k = Self.string(v1)
                if values[k] == nil { keys.append(k) }
                values[k] = Self.double(v2)
            }
        }
        let total = keys.reduce(0.0) { acc, k in values[k]! > 0 ? acc + values[k]! : acc }
        let slices = keys.enumerated().map { i, k in
            ChartSlice(key: k, value: values[k]!, fraction: total > 0 ? values[k]! / total : 0,
                       paint: ChartPaint(color: ChartColor.palette(i)))
        }
        // ChartFactory.createPieChart(title, dataset, legend=true, tooltips=true, urls=false)
        let spec = ChartSpec(kind: .pie, title: element.name, legend: ChartLegend(isVisible: true),
                             showsTooltips: true, generatesURLs: false, isThreeDimensional: false,
                             showsSectionLabels: true)
        return ChartResult(spec: spec, data: ChartData(categories: keys, slices: slices))
    }
}

/// Java `BarChartDataPlugin`: categories = distinct `bar-attribute-key` values (first-seen
/// order), one series per `bar-attribute-value-N` attribute (keyed by the attribute's
/// *name*; equal (series, category) pairs overwrite, as `DefaultCategoryDataset.addValue`).
public final class BarChartDataPlugin: AbstractChartDataPlugin {
    public override var type: String { ChartConstants.typeBar }

    public override func createChart(element: Element, source: ChartSource, tableOwner: Element?) throws -> ChartResult {
        // Java dereferenced a null key attribute (NullPointerException); report "not set up".
        guard let key = source.attributeProperty(ChartConstants.barAttributeKey) else { throw ChartError.notSetUp }
        let attributes = source.propertyAttributes(ChartConstants.barAttributeValuePrefix)

        var categories: [String] = []
        var seriesNames: [String] = []
        var seriesAttribute: [String: Int] = [:]
        var cells: [String: [String: Double]] = [:]   // series -> category -> value

        for e in source.elements(tableOwner: tableOwner) {
            guard let keyValue = engine.attributeValue(element: e, attribute: key) else { continue }
            for attribute in attributes {
                guard let value = engine.attributeValue(element: e, attribute: attribute) else { continue }
                let v = Self.double(value)
                let row = attribute.name
                let column = Self.string(keyValue)
                if cells[row] == nil {
                    seriesNames.append(row)
                    seriesAttribute[row] = attribute.id
                    cells[row] = [:]
                }
                if !categories.contains(column) { categories.append(column) }
                cells[row]![column] = v
            }
        }

        let series = seriesNames.enumerated().map { i, name -> ChartSeries in
            // Series 0 gets the blue gradient; the renderer's drawing supplier then hands out
            // palette colours starting at index 0 to series 1, 2, ...
            let paint = i == 0 ? ChartPaint.barFirstSeries : ChartPaint(color: ChartColor.palette(i - 1))
            return ChartSeries(name: name, attributeId: seriesAttribute[name],
                               values: categories.map { cells[name]![$0] }, paint: paint)
        }

        let orientation = ChartOrientation(preferenceValue: source.property(ChartConstants.barOrientation))
        // ChartFactory.createBarChart3D(title, categoryAxisLabel, valueAxisLabel, dataset,
        //                               orientation, legend=true, tooltips=true, urls=true)
        let spec = ChartSpec(kind: .bar, title: element.name,
                             categoryAxis: ChartAxis(role: .category, label: source.property(ChartConstants.barCategoryAxisLabel)),
                             valueAxis: ChartAxis(role: .value, label: source.property(ChartConstants.barValueAxisLabel)),
                             orientation: orientation, legend: ChartLegend(isVisible: true),
                             showsTooltips: true, generatesURLs: true, isThreeDimensional: true)
        return ChartResult(spec: spec, data: ChartData(categories: categories, series: series))
    }
}

/// Java `ChartDataFramework`: per-engine registry of chart data plugins, stored as plugin
/// property `("Chart", "DataFramework")`.
public final class ChartDataFramework {
    public unowned let engine: Engine
    private var data: [String: ChartDataPlugin] = [:]

    /// Java `getChartDataFramework(engine)`.
    public static func chartDataFramework(engine: Engine) -> ChartDataFramework {
        if let res = engine.pluginProperty(pluginName: "Chart", key: "DataFramework") as? ChartDataFramework {
            return res
        }
        let res = ChartDataFramework(engine: engine)
        engine.setPluginProperty(pluginName: "Chart", key: "DataFramework", value: res)
        return res
    }

    public init(engine: Engine) {
        self.engine = engine
        addPlugin(PieChartDataPlugin(engine: engine))
        addPlugin(BarChartDataPlugin(engine: engine))
    }

    /// Registers an additional chart type (Java `addPlugin` was private; open for extension).
    public func addPlugin(_ plugin: ChartDataPlugin) { data[plugin.type] = plugin }

    /// Java `getChartDataPlugin(type)`.
    public func chartDataPlugin(type: String?) -> ChartDataPlugin? { type.flatMap { data[$0] } }

    public var types: [String] { data.keys.sorted() }

    /// Computes the chart stored in `chart` (Java `ChartView.reload`).
    public func createChart(chart: Element) throws -> ChartResult {
        let source = ChartSource(engine: engine)
        guard source.load(chart: chart) else { throw ChartError.noDefinition }
        guard let plugin = chartDataPlugin(type: source.chartType) else { throw ChartError.unknownType(source.chartType) }
        return try plugin.createChart(element: chart, source: source, tableOwner: nil)
    }

    /// Computes a chart from an in-memory source (preview in the setup dialog).
    public func createChart(title element: Element, source: ChartSource, tableOwner: Element? = nil) throws -> ChartResult {
        guard let plugin = chartDataPlugin(type: source.chartType) else { throw ChartError.unknownType(source.chartType) }
        return try plugin.createChart(element: element, source: source, tableOwner: tableOwner)
    }
}
