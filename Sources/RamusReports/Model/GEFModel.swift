// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.reportgef.model.{Bounds, QBounds, ArrowBounds, Background, Foreground,
// Dimension2DImpl} and the geometry of com.ramussoft.reportgef.{Group, gui.Side}: the
// UI-independent model of the report form canvas. AWT types become small value types.

import Foundation

/// `java.awt.Color` (RGBA, 0...255).
public struct ReportColor: Hashable, Sendable {
    public var red: Int, green: Int, blue: Int, alpha: Int
    public init(red: Int, green: Int, blue: Int, alpha: Int = 255) {
        self.red = red; self.green = green; self.blue = blue; self.alpha = alpha
    }
    public static let white = ReportColor(red: 255, green: 255, blue: 255)
    public static let black = ReportColor(red: 0, green: 0, blue: 0)
}

/// `java.awt.Font` (name, style bits: 1 = bold, 2 = italic, size in points).
public struct ReportFont: Hashable, Sendable {
    public var name: String
    public var style: Int
    public var size: Double
    public init(name: String, style: Int = 0, size: Double) {
        self.name = name; self.style = style; self.size = size
    }
}

/// `java.awt.geom.Point2D`.
public struct ReportPoint: Hashable, Sendable {
    public var x: Double, y: Double
    public init(x: Double = 0, y: Double = 0) { self.x = x; self.y = y }
}

/// `Dimension2DImpl`.
public struct ReportSize: Hashable, Sendable {
    public var width: Double, height: Double
    public init(width: Double = 0, height: Double = 0) { self.width = width; self.height = height }
}

/// `java.awt.geom.Rectangle2D`.
public struct ReportRect: Hashable, Sendable {
    public var x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public func contains(_ p: ReportPoint) -> Bool { p.x > x && p.y > y && p.x < maxX && p.y < maxY }
}

/// Java `Background`.
public struct ReportBackground: Hashable, Sendable {
    public var color: ReportColor? = .white
    public init(color: ReportColor? = .white) { self.color = color }
}

/// Java `Foreground`.
public struct ReportForeground: Hashable, Sendable {
    public var color: ReportColor? = .black
    public var stroke: String?
    public init(color: ReportColor? = .black, stroke: String? = nil) { self.color = color; self.stroke = stroke }
}

/// Java `gui.Side`: resize handles.
public enum ReportSide: Sendable { case left, top, right, bottom }

/// Java abstract `Bounds`: placement of a component on the canvas.
open class ReportBounds: Hashable, Comparable {
    public var foreground: ReportForeground?
    public var font: ReportFont?
    public var fontColor: ReportColor?
    public var elementId: Int = 0
    public var linkElementId: Int = 0
    /// Component factory type ("Label", "Table", "TableColumn").
    public var componentType: String?
    /// Z-order / creation position (Java `position`).
    public var position: Int = 0

    public init() {}

    open var left: Double { 0 }
    open var top: Double { 0 }
    open var right: Double { 0 }
    open var bottom: Double { 0 }

    open func isEqual(to o: ReportBounds) -> Bool {
        type(of: self) == type(of: o) && componentType == o.componentType && elementId == o.elementId && font == o.font
            && fontColor == o.fontColor && foreground == o.foreground && linkElementId == o.linkElementId
            && position == o.position
    }

    open func hash(into hasher: inout Hasher) {
        hasher.combine(componentType); hasher.combine(elementId); hasher.combine(position)
    }

    public static func == (l: ReportBounds, r: ReportBounds) -> Bool { l.isEqual(to: r) }
    /// Java `compareTo`: by position.
    public static func < (l: ReportBounds, r: ReportBounds) -> Bool { l.position < r.position }
}

/// Java `QBounds`: a rectangle.
public final class ReportQBounds: ReportBounds {
    public var size: ReportSize?
    public var location: ReportPoint?
    public var rotation: Double = 0
    public var background: ReportBackground?

    public init(location: ReportPoint? = nil, size: ReportSize? = nil) {
        self.location = location
        self.size = size
        super.init()
    }

    public var rectangle: ReportRect {
        ReportRect(x: location?.x ?? 0, y: location?.y ?? 0, width: size?.width ?? 0, height: size?.height ?? 0)
    }
    public override var left: Double { location?.x ?? 0 }
    public override var top: Double { location?.y ?? 0 }
    public override var right: Double { (location?.x ?? 0) + (size?.width ?? 0) }
    public override var bottom: Double { (location?.y ?? 0) + (size?.height ?? 0) }

    public override func isEqual(to o: ReportBounds) -> Bool {
        guard super.isEqual(to: o), let q = o as? ReportQBounds else { return false }
        return background == q.background && location == q.location && rotation == q.rotation && size == q.size
    }
}

/// Java `ArrowBounds`: a polyline between two bounds (unused by the report editor itself,
/// kept for the GEF model). Java's `getRight()` used the y coordinates; kept as is.
public final class ReportArrowBounds: ReportBounds {
    public var points: [ReportPoint] = []
    public var fromBounds: Int = 0
    public var toBounds: Int = 0
    public var fromPreferences: String?
    public var toPreferences: String?

    public override var bottom: Double { points.map(\.y).max() ?? 0 }
    public override var left: Double { points.map(\.x).min() ?? 0 }
    public override var right: Double { points.map(\.y).max() ?? 0 }
    public override var top: Double { points.map(\.y).min() ?? 0 }

    public override func isEqual(to o: ReportBounds) -> Bool {
        guard super.isEqual(to: o), let a = o as? ReportArrowBounds else { return false }
        return fromBounds == a.fromBounds && toBounds == a.toBounds && points == a.points
    }
}

/// Java `Group`: the current selection and its pending move/resize.
public final class ReportGroup {
    public private(set) var bounds: [ReportBounds] = []
    public var translate = ReportPoint()
    public var addSize = ReportSize()
    private var center: ReportPoint?

    public init() {}

    /// Java `setBounds`: replaces the selection.
    public func setBounds(_ bounds: [ReportBounds]) {
        self.bounds = bounds
        clear()
    }

    public func clear() {
        translate = ReportPoint()
        center = nil
        addSize = ReportSize()
    }

    /// Java `getRectangle()`: union of the selected bounds.
    public var rectangle: ReportRect {
        guard let f = bounds.first else { return ReportRect(x: 0, y: 0, width: 0, height: 0) }
        var minX = f.left, minY = f.top, maxX = f.right, maxY = f.bottom
        for b in bounds.dropFirst() {
            minX = min(minX, b.left); minY = min(minY, b.top); maxX = max(maxX, b.right); maxY = max(maxY, b.bottom)
        }
        return ReportRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// Java `getCenter()`.
    public var centerPoint: ReportPoint {
        if let center { return center }
        let r = rectangle
        let c = ReportPoint(x: r.x + r.width / 2, y: r.y + r.height / 2)
        center = c
        return c
    }

    /// Java `setTranslate(Point2D, List<Side>, Diagram)`: a drag (no sides) or a resize.
    public func setTranslate(_ t: ReportPoint, dragSides: [ReportSide], minSize: ReportSize) {
        if dragSides.isEmpty { translate = t; return }
        let rect = rectangle
        if dragSides.contains(.right), rect.width + t.x > minSize.width { addSize.width = t.x }
        if dragSides.contains(.bottom), rect.height + t.y > minSize.height { addSize.height = t.y }
        if dragSides.contains(.top), rect.height - t.y > minSize.height {
            addSize.height = -t.y
            translate.y = t.y
        }
        if dragSides.contains(.left), rect.width - t.x > minSize.width {
            addSize.width = -t.x
            translate.x = t.x
        }
    }

    public var scaleX: Double { let r = rectangle; return r.width == 0 ? 1 : (r.width + addSize.width) / r.width }
    public var scaleY: Double { let r = rectangle; return r.height == 0 ? 1 : (r.height + addSize.height) / r.height }

    /// Java `translate(Rectangle2D)`.
    public func translate(_ r: ReportRect) -> ReportRect {
        ReportRect(x: r.x + translate.x, y: r.y + translate.y, width: r.width * scaleX, height: r.height * scaleY)
    }

    /// Java `applyTransforms()` of the generic GEF group (the report editor overrides it with
    /// `ReportDocument.move...`).
    public func applyTransforms() {
        let sx = scaleX, sy = scaleY
        for case let q as ReportQBounds in bounds {
            if let l = q.location { q.location = ReportPoint(x: l.x + translate.x, y: l.y + translate.y) }
            if let s = q.size { q.size = ReportSize(width: s.width * sx, height: s.height * sy) }
        }
        clear()
    }

    /// Java `getIndexOf(Bounds)`.
    public func index(of b: ReportBounds) -> Int { bounds.firstIndex(where: { $0 == b }) ?? -1 }
}
