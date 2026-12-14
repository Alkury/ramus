// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Renderer-independent replacement of the JFreeChart objects the
// Java chart plugins produced (`ChartFactory.createPieChart` / `createBarChart3D`), including
// the JFreeChart defaults Ramus relied on (palette, legend, tooltips).

import Foundation

/// An sRGB colour with components in 0...1 (Foundation only; convert to SwiftUI `Color`
/// in the UI layer).
public struct ChartColor: Hashable, CustomStringConvertible {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }

    /// From 0...255 components (Java `new Color(r, g, b)`).
    public init(r: Int, g: Int, b: Int) {
        self.init(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
    }

    /// `#RRGGBB`.
    public var hex: String {
        func c(_ v: Double) -> String {
            let i = max(0, min(255, Int((v * 255).rounded())))
            let s = String(i, radix: 16, uppercase: true)
            return s.count == 1 ? "0" + s : s
        }
        return "#" + c(red) + c(green) + c(blue)
    }

    public var description: String { hex }

    /// JFreeChart 1.0.x `ChartColor.createDefaultPaintArray()` — the series/section colours
    /// Java Ramus charts were drawn with (cycled when there are more series).
    public static let defaultPalette: [ChartColor] = {
        let p: [(Int, Int, Int)] = [
            (0xFF, 0x55, 0x55), (0x55, 0x55, 0xFF), (0x55, 0xFF, 0x55), (0xFF, 0xFF, 0x55),
            (0xFF, 0x55, 0xFF), (0x55, 0xFF, 0xFF),
            (255, 175, 175) /* Color.pink */, (128, 128, 128) /* Color.gray */,
            (0xC0, 0x00, 0x00), (0x00, 0x00, 0xC0), (0x00, 0xC0, 0x00), (0xC0, 0xC0, 0x00),
            (0xC0, 0x00, 0xC0), (0x00, 0xC0, 0xC0), // DARK_*
            (64, 64, 64) /* Color.darkGray */,
            (0xFF, 0x40, 0x40), (0x40, 0x40, 0xFF), (0x40, 0xFF, 0x40), (0xFF, 0xFF, 0x40),
            (0xFF, 0x40, 0xFF), (0x40, 0xFF, 0xFF), // LIGHT_*
            (192, 192, 192) /* Color.lightGray */,
            (0x80, 0x00, 0x00), (0x00, 0x00, 0x80), (0x00, 0x80, 0x00), (0x80, 0x80, 0x00),
            (0x80, 0x00, 0x80), (0x00, 0x80, 0x80), // VERY_DARK_*
            (0xFF, 0x80, 0x80), (0x80, 0x80, 0xFF), (0x80, 0xFF, 0x80), (0xFF, 0xFF, 0x80),
            (0xFF, 0x80, 0xFF), (0x80, 0xFF, 0xFF), // VERY_LIGHT_*
        ]
        return p.map { ChartColor(r: $0.0, g: $0.1, b: $0.2) }
    }()

    /// Palette colour for series/section `index` (wraps around).
    public static func palette(_ index: Int) -> ChartColor {
        defaultPalette[((index % defaultPalette.count) + defaultPalette.count) % defaultPalette.count]
    }
}

/// A fill: plain colour or a gradient (`GradientPaint`, drawn from `color` to `gradientEnd`
/// along the bar's length).
public struct ChartPaint: Hashable {
    public var color: ChartColor
    public var gradientEnd: ChartColor?

    public init(color: ChartColor, gradientEnd: ChartColor? = nil) {
        self.color = color
        self.gradientEnd = gradientEnd
    }

    /// The paint Java's `BarChartDataPlugin` forced on series 0:
    /// `GradientPaint(0,0, Color(0,0,250), 0,0, Color(136,136,255))`.
    public static let barFirstSeries = ChartPaint(color: ChartColor(r: 0, g: 0, b: 250),
                                                  gradientEnd: ChartColor(r: 136, g: 136, b: 255))
}

/// Java `PlotOrientation`.
public enum ChartOrientation: String, Hashable, CaseIterable {
    /// Bars grow upwards, categories along the x axis (default).
    case vertical
    /// Bars grow to the right, categories along the y axis.
    case horizontal

    /// Value stored in the `bar-orientation` preference.
    public var preferenceValue: String {
        self == .vertical ? ChartConstants.barOrientationVertical : ChartConstants.barOrientationHorizontal
    }

    /// Java: anything but `bar-orientation-horizontal` is vertical.
    public init(preferenceValue: String?) {
        self = preferenceValue == ChartConstants.barOrientationHorizontal ? .horizontal : .vertical
    }
}

/// Kind of chart (the `chart-type` stored in `chart.xml`).
public enum ChartKind: String, Hashable, CaseIterable {
    case pie = "Pie"
    case bar = "Bar"
}

/// Legend placement (JFreeChart `ChartFactory` legend: bottom edge).
public enum ChartLegendPosition: String, Hashable {
    case bottom, top, leading, trailing
}

public struct ChartLegend: Hashable {
    public var isVisible: Bool
    public var position: ChartLegendPosition
    public init(isVisible: Bool = true, position: ChartLegendPosition = .bottom) {
        self.isVisible = isVisible
        self.position = position
    }
}

/// One axis of a category chart.
public struct ChartAxis: Hashable {
    public enum Role: String, Hashable { case category, value }
    public var role: Role
    /// Axis label (nil/empty: no label).
    public var label: String?
    public init(role: Role, label: String?) {
        self.role = role
        self.label = label
    }
}

/// Renderer-independent description of how a chart looks (what Java passed to
/// `ChartFactory`): type, title, axes, legend and options.
public struct ChartSpec: Hashable {
    public var kind: ChartKind
    /// Chart title: the chart element's name (for table charts: the edited element's name).
    public var title: String
    /// Category axis (bar only).
    public var categoryAxis: ChartAxis?
    /// Value axis (bar only).
    public var valueAxis: ChartAxis?
    /// Bar orientation (`.vertical` for pie).
    public var orientation: ChartOrientation
    public var legend: ChartLegend
    /// Java `tooltips` flag (pie: "key: (value, percent)", bar: "(series, category) = value").
    public var showsTooltips: Bool
    /// Java `urls` flag (bar: true, pie: false) — no visual effect; kept for completeness.
    public var generatesURLs: Bool
    /// Java drew bars with `BarRenderer3D` (`createBarChart3D`); the pie was flat.
    public var isThreeDimensional: Bool
    /// Pie: section labels show the key (JFreeChart `{0}` label generator).
    public var showsSectionLabels: Bool

    public init(kind: ChartKind, title: String, categoryAxis: ChartAxis? = nil, valueAxis: ChartAxis? = nil,
                orientation: ChartOrientation = .vertical, legend: ChartLegend = ChartLegend(),
                showsTooltips: Bool = true, generatesURLs: Bool = false, isThreeDimensional: Bool = false,
                showsSectionLabels: Bool = false) {
        self.kind = kind
        self.title = title
        self.categoryAxis = categoryAxis
        self.valueAxis = valueAxis
        self.orientation = orientation
        self.legend = legend
        self.showsTooltips = showsTooltips
        self.generatesURLs = generatesURLs
        self.isThreeDimensional = isThreeDimensional
        self.showsSectionLabels = showsSectionLabels
    }
}

/// One series of a category (bar) chart; `values[i]` belongs to `ChartData.categories[i]`
/// (nil = no bar, Java `DefaultCategoryDataset` null cell).
public struct ChartSeries: Hashable {
    /// Series key (Java: the value attribute's name).
    public var name: String
    /// Id of the attribute the series was computed from (first one if several share a name).
    public var attributeId: Int?
    public var values: [Double?]
    public var paint: ChartPaint

    public init(name: String, attributeId: Int? = nil, values: [Double?], paint: ChartPaint) {
        self.name = name
        self.attributeId = attributeId
        self.values = values
        self.paint = paint
    }
}

/// One pie section.
public struct ChartSlice: Hashable {
    public var key: String
    public var value: Double
    /// `value / total of positive values` (0 if the total is 0).
    public var fraction: Double
    public var paint: ChartPaint
    /// JFreeChart draws only positive values (negative are skipped, zero gets no wedge).
    public var isDrawn: Bool { value > 0 }

    public init(key: String, value: Double, fraction: Double, paint: ChartPaint) {
        self.key = key
        self.value = value
        self.fraction = fraction
        self.paint = paint
    }
}

/// Computed chart data. Bar charts use `categories` + `series`; pie charts use `slices`
/// (and list their keys in `categories` too).
public struct ChartData: Hashable {
    public var categories: [String]
    public var series: [ChartSeries]
    public var slices: [ChartSlice]

    public init(categories: [String] = [], series: [ChartSeries] = [], slices: [ChartSlice] = []) {
        self.categories = categories
        self.series = series
        self.slices = slices
    }

    /// True when there is nothing to draw (JFreeChart showed an empty plot / "No data").
    public var isEmpty: Bool {
        slices.isEmpty && series.allSatisfy { $0.values.allSatisfy { $0 == nil } }
    }

    /// Range of all values (bar value axis; JFreeChart auto-range includes 0).
    public var valueRange: ClosedRange<Double> {
        var lo = 0.0, hi = 0.0
        for s in series { for v in s.values { if let v = v { lo = min(lo, v); hi = max(hi, v) } } }
        for s in slices { lo = min(lo, s.value); hi = max(hi, s.value) }
        return lo...hi
    }
}

/// A computed chart: what to draw (`spec`) and the numbers (`data`).
public struct ChartResult: Hashable {
    public var spec: ChartSpec
    public var data: ChartData
    public init(spec: ChartSpec, data: ChartData) {
        self.spec = spec
        self.data = data
    }
}

/// Java `ChartNotSetupedException` and the other ways producing a chart could fail.
public enum ChartError: Error, Equatable {
    /// Java `ChartNotSetupedException`: required attributes are not chosen. UI shows
    /// `ChartStrings["Error.chartNotSetuped"]` and closes the view.
    case notSetUp
    /// No `chart.xml` stream (or unreadable) for this chart element.
    case noDefinition
    /// The stored `chart-type` has no data plugin.
    case unknownType(String?)
    /// The chart plugin is not initialized on this engine.
    case pluginNotInitialized
}
