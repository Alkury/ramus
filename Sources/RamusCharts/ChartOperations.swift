// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the model-changing code of com.ramussoft.chart.gui.
// {CreateChartDialog.onOk, ChartPreferencesDialog.onOk, ChartsView (create/delete/open/rename),
// ChartSetsView (create/delete/open/rename), ChartSetView (drop, move, resize, close frame),
// ChartAttributeEditor, ChartLinkAttributePlugin, TableChartAttributePlugin}.
//
// Every mutating operation runs in one user transaction (one undo step) when the engine is
// `Journaled`, exactly like the Java actions; errors roll the transaction back.

import Foundation
import RamusCore

/// Plain functions for everything the chart dialogs and views do to the model.
public enum ChartOperations {

    // MARK: Transactions

    /// Java `startUserTransaction` / `commitUserTransaction` / `rollbackUserTransaction`.
    public static func inUserTransaction<T>(_ engine: Engine, _ body: () throws -> T) rethrows -> T {
        guard let j = engine.journaled else { return try body() }
        j.startUserTransaction()
        do {
            let r = try body()
            j.commitUserTransaction()
            return r
        } catch {
            j.rollbackUserTransaction()
            throw error
        }
    }

    // MARK: Lists ("Charts" and "Chart sets" views)

    /// Elements of QUALIFIER_CHARTS (the "Charts" view rows; one column: name).
    public static func charts(engine: Engine) -> [Element] {
        engine.elements(qualifierId: ChartPlugin.chartsQualifier(engine: engine).id)
    }

    /// Elements of QUALIFIER_CHART_SETS (the "Chart sets" view rows).
    public static func chartSets(engine: Engine) -> [Element] {
        engine.elements(qualifierId: ChartPlugin.chartSetsQualifier(engine: engine).id)
    }

    // MARK: Charts

    /// Java `CreateChartDialog.onOk`: new row named `name` in the charts qualifier, then the
    /// editor writes `chart.xml`.
    @discardableResult
    public static func createChart(engine: Engine, name: String, configuration: ChartConfiguration) -> Element {
        inUserTransaction(engine) {
            let std = ChartStandardAttributesRegistry.current
            let element = std.createRow(engine: engine, qualifier: ChartPlugin.chartsQualifier(engine: engine), name: name)
            let source = ChartSource(engine: engine)
            configuration.apply(to: source)
            source.store(chart: element)
            return element
        }
    }

    /// Java `ChartPreferencesDialog.onOk`: rename + rewrite `chart.xml` (the stored source is
    /// loaded first, so unknown preferences survive).
    public static func updateChart(engine: Engine, chart: Element, name: String, configuration: ChartConfiguration) {
        inUserTransaction(engine) {
            ChartStandardAttributesRegistry.current.setName(engine: engine, element: chart, name: name)
            let source = chartSource(engine: engine, chart: chart) ?? ChartSource(engine: engine)
            configuration.apply(to: source)
            source.store(chart: chart)
        }
    }

    /// The stored definition of `chart` (nil if it has none).
    public static func chartSource(engine: Engine, chart: Element) -> ChartSource? {
        let s = ChartSource(engine: engine)
        return s.load(chart: chart) ? s : nil
    }

    /// Editor state for the "Chart Preferences" dialog.
    public static func configuration(engine: Engine, chart: Element) -> ChartConfiguration? {
        chartSource(engine: engine, chart: chart).map { ChartConfiguration(source: $0) }
    }

    /// Inline rename (F2 / slow double click in the Charts and Chart sets tables).
    public static func rename(engine: Engine, element: Element, name: String) {
        inUserTransaction(engine) {
            ChartStandardAttributesRegistry.current.setName(engine: engine, element: element, name: name)
        }
    }

    /// Java `ChartsView.deleteDiagram` (after the "DeleteActiveElementsDialog.Warning"
    /// confirmation): deletes the charts and every chart-set link to them.
    public static func deleteCharts(engine: Engine, charts: [Element]) {
        guard !charts.isEmpty else { return }
        inUserTransaction(engine) {
            for c in charts { ChartPlugin.deleteChart(engine: engine, chart: c) }
        }
    }

    /// Java `ChartView`: computes the chart to display ("Open Chart" / double click).
    /// Throws `ChartError.notSetUp` -> show `Error.chartNotSetuped` and close the view.
    public static func chartResult(engine: Engine, chart: Element) throws -> ChartResult {
        try ChartDataFramework.chartDataFramework(engine: engine).createChart(chart: chart)
    }

    /// Live preview of a configuration before saving (not in Java; same computation).
    public static func preview(engine: Engine, title: String, configuration: ChartConfiguration) throws -> ChartResult {
        let source = ChartSource(engine: engine)
        configuration.apply(to: source)
        let titleElement = Element(id: -1, qualifierId: -1, name: title)
        return try ChartDataFramework.chartDataFramework(engine: engine).createChart(title: titleElement, source: source)
    }

    // MARK: Chart sets

    /// Java `ChartSetsView` "Create Chart set": a new (unnamed) row; the UI then starts
    /// inline editing of its name.
    @discardableResult
    public static func createChartSet(engine: Engine, name: String? = nil) -> Element {
        inUserTransaction(engine) {
            ChartStandardAttributesRegistry.current.createRow(engine: engine,
                                                             qualifier: ChartPlugin.chartSetsQualifier(engine: engine),
                                                             name: name)
        }
    }

    /// Java `ChartSetsView.deleteChartSet` (after confirmation): links first, then the sets.
    public static func deleteChartSets(engine: Engine, chartSets: [Element]) {
        guard !chartSets.isEmpty else { return }
        inUserTransaction(engine) {
            for s in chartSets { ChartPlugin.deleteChartSet(engine: engine, chartSet: s) }
        }
    }

    /// Java `ChartSetView` drop of chart rows dragged from the "Charts" view: one link per
    /// chart, all at the drop point (`(10, 10)` if unknown), 340 x 300.
    @discardableResult
    public static func addCharts(engine: Engine, charts: [Element], toChartSet chartSet: Element,
                                 x: Double? = nil, y: Double? = nil,
                                 width: Double = ChartConstants.defaultChartInSetWidth,
                                 height: Double = ChartConstants.defaultChartInSetHeight) -> [Element] {
        guard !charts.isEmpty else { return [] }
        let px = (x == nil || y == nil) ? ChartConstants.defaultDropPoint.x : x!
        let py = (x == nil || y == nil) ? ChartConstants.defaultDropPoint.y : y!
        return inUserTransaction(engine) {
            charts.map { ChartPlugin.addChartLink(engine: engine, chartSet: chartSet, chart: $0,
                                                  x: px, y: py, width: width, height: height) }
        }
    }

    /// Java `ChartHolder.componentMoved`.
    public static func moveChartLink(engine: Engine, link: Element, x: Double, y: Double) {
        inUserTransaction(engine) { ChartPlugin.setChartLinkLocation(engine: engine, link: link, x: x, y: y) }
    }

    /// Java `ChartHolder.componentResized`.
    public static func resizeChartLink(engine: Engine, link: Element, width: Double, height: Double) {
        inUserTransaction(engine) { ChartPlugin.setChartLinkSize(engine: engine, link: link, width: width, height: height) }
    }

    /// Java `ChartHolder` internal frame closed: removes the chart from the set (the chart
    /// itself stays).
    public static func removeChartLink(engine: Engine, link: Element) {
        inUserTransaction(engine) { engine.deleteElement(id: link.id) }
    }

    /// Layout of an open chart set.
    public static func chartSetLayout(engine: Engine, chartSet: Element) -> ChartSetLayout {
        ChartSetLayout(chartSet: chartSet, items: ChartPlugin.chartBounds(engine: engine, chartSet: chartSet))
    }

    // MARK: Chart.Link attribute (ChartLinkAttributePlugin / ChartAttributeEditor)

    /// Value of a `Chart.Link` attribute: the linked chart.
    public static func linkedChart(engine: Engine, element: Element, attribute: Attribute) -> Element? {
        chartValueAsInt(engine.attributeValue(element: element, attribute: attribute)).flatMap { engine.element(withId: $0) }
    }

    /// `ChartAttributeEditor.getValue` applied: links `element` to `chart` (nil clears).
    public static func setLinkedChart(engine: Engine, element: Element, attribute: Attribute, chart: Element?) {
        engine.setAttributeValue(element: element, attribute: attribute, value: chart?.id)
    }

    /// `ChartLinkAttributePlugin.getValueGetter`: table cell text — the localized word
    /// "Chart" when a chart is linked, nothing otherwise.
    public static func linkCellText(value: Any?, language: String? = nil) -> String? {
        value == nil ? nil : ChartStrings.string("Chart", language: language)
    }

    // MARK: Chart.TableChart attribute (TableChartAttributePlugin)

    /// `AttributePreferenciesEditor.apply`: the chart (radio-selected in the charts tree)
    /// used by a table-chart attribute.
    public static func setTableChart(engine: Engine, attribute: Attribute, chart: Element) {
        let p = TableChartPersistent()
        p.otherElementId = chart.id
        engine.setAttributeValue(element: nil, attribute: attribute, value: p)
    }

    /// The chart configured for a table-chart attribute.
    public static func tableChart(engine: Engine, attribute: Attribute) -> Element? {
        (engine.attributeValue(element: nil, attribute: attribute) as? TableChartPersistent)
            .flatMap { engine.element(withId: $0.otherElementId) }
    }

    /// `TableChartAttributePlugin` attribute editor: the configured chart computed over the
    /// table rows of `element` (title = `element`'s name).
    public static func tableChartResult(engine: Engine, attribute: Attribute, element: Element) throws -> ChartResult {
        guard let chart = tableChart(engine: engine, attribute: attribute) else { throw ChartError.noDefinition }
        let source = ChartSource(engine: engine)
        guard source.load(chart: chart) else { throw ChartError.noDefinition }
        return try ChartDataFramework.chartDataFramework(engine: engine)
            .createChart(title: element, source: source, tableOwner: element)
    }
}

/// A rectangle (Foundation-only stand-in for CGRect in this module's API).
public struct ChartRect: Hashable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

/// Layout of a chart set (dashboard): freely placed, resizable chart windows (Java
/// `JDesktopPane` of `JInternalFrame`s; coordinates are the *frame* bounds in points,
/// title bar included, origin top-left).
public struct ChartSetLayout: Hashable {
    public var chartSet: Element
    public var items: [ChartBounds]

    public init(chartSet: Element, items: [ChartBounds]) {
        self.chartSet = chartSet
        self.items = items
    }

    /// Union of all item frames (nil when empty).
    public var boundingBox: ChartRect? {
        guard let f = items.first else { return nil }
        var minX = f.x, minY = f.y, maxX = f.maxX, maxY = f.maxY
        for b in items.dropFirst() {
            minX = min(minX, b.x); minY = min(minY, b.y)
            maxX = max(maxX, b.maxX); maxY = max(maxY, b.maxY)
        }
        return ChartRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Placement of one chart on a printed page.
    public struct PrintPlacement: Hashable {
        public var item: ChartBounds
        /// Where the chart lands on the page (page coordinates).
        public var pageRect: ChartRect
        /// Java laid the chart out at twice this size and drew it scaled by 0.5 (smaller
        /// fonts relative to the plot): render at `layoutSize`, then scale by `renderScale`.
        public var layoutWidth: Double
        public var layoutHeight: Double
        public var renderScale: Double
    }

    /// Java `ChartSetPrintable.print`: fits the bounding box into the imageable area
    /// (uniform zoom, anchored top-left, not centred), single page.
    public func printPlacements(imageable: ChartRect) -> [PrintPlacement] {
        guard let box = boundingBox, box.width > 0, box.height > 0 else { return [] }
        let zoom = min(imageable.width / box.width, imageable.height / box.height) * 2
        return items.map { b in
            let lx = (b.x - box.x) * zoom, ly = (b.y - box.y) * zoom
            let lw = b.width * zoom, lh = b.height * zoom
            return PrintPlacement(item: b,
                                  pageRect: ChartRect(x: imageable.x + lx * 0.5, y: imageable.y + ly * 0.5,
                                                      width: lw * 0.5, height: lh * 0.5),
                                  layoutWidth: lw, layoutHeight: lh, renderScale: 0.5)
        }
    }
}
