// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.ChartConstants, plus the private
// string constants of com.ramussoft.chart.gui.ChartSourceSelectPanel and of the chart-common
// XML sources (they are part of the stored `chart.xml` format).

import Foundation

/// Java `ChartConstants`: keys of the `<preferences>` map of a `chart.xml` stream.
public enum ChartConstants {
    /// Pie: id of the attribute giving the slice key (label).
    public static let pieAttributeKey = "pie-attribute-key"
    /// Pie: id of the attribute giving the slice value.
    public static let pieAttributeValue = "pie-attribute-value"
    /// Bar: id of the attribute giving the category (x) key.
    public static let barAttributeKey = "bar-attribute-key"
    /// Bar: prefix of the value attributes (`bar-attribute-value-0`, `-1`, ...), one series each.
    public static let barAttributeValuePrefix = "bar-attribute-value-"
    public static let barOrientation = "bar-orientation"
    public static let barOrientationVertical = "bar-orientation-vertical"
    public static let barOrientationHorizontal = "bar-orientation-horizontal"
    public static let barCategoryAxisLabel = "bar-category-axis-label"
    public static let barValueAxisLabel = "bar-value-axis-label"

    /// `ChartSourceSelectPanel.SOURCE_TYPE` (preferences key) and its two values.
    public static let sourceType = "source-type"
    public static let sourceTypeElements = "elements"
    public static let sourceTypeTable = "table"

    /// Chart type ids (`ChartDataPlugin.getType()` / gui `ChartPlugin.getType()`), stored in
    /// the `chart-type` attribute of `<chart-source>`.
    public static let typePie = "Pie"
    public static let typeBar = "Bar"

    /// Default size of a chart dropped onto a chart set (`ChartSetView` importData).
    public static let defaultChartInSetWidth = 340.0
    public static let defaultChartInSetHeight = 300.0
    /// Drop position used when the mouse position is unknown.
    public static let defaultDropPoint = (x: 10.0, y: 10.0)

    /// Page-format option files of the Java print actions (`Options.getPageFormat`).
    public static let chartPageFormatFile = "chart-page-format.xml"
    public static let chartSetPageFormatFile = "chart-set-page-format.xml"
}

/// XML vocabulary of `chart.xml` (private constants of the Java source classes).
enum ChartXMLNames {
    static let chartSource = "chart-source"
    static let chartType = "chart-type"
    static let preferences = "preferences"
    static let property = "property"
    static let key = "key"
    static let value = "value"
    static let qualifier = "qualifier"
    static let elements = "elements"
    static let attributes = "attributes"
    static let filters = "filters"
    static let qualifierId = "qualifier-id"
    static let elementsLoadType = "elements-load-type"
    static let source = "source"
    static let attributeId = "attribute-id"
    static let elementId = "element-id"
    /// sic: Java `FilterSource.FILTER_VELUE`.
    static let filterValue = "filter-value"
}
