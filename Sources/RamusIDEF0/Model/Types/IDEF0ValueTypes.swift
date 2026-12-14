// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.dsoft.pb.types.{FRectangle,FloatPoint},
// com.dsoft.pb.idef.elements.Status, java.awt.{Color,Font} (as plain value types),
// com.ramussoft.pb.idef.visual.MovingPanel side constants, com.ramussoft.idef0.attribute.RectangleVisualOptions.
//
// No AppKit / SwiftUI / CoreGraphics types: the renderer converts these value types itself.

import Foundation

// MARK: - Colour

/// Replaces `java.awt.Color`. Stores the Java ARGB value exactly (`Color.getRGB()`).
///
/// Java `new Color(int rgb)` forces alpha to 255 (`init(rgb:)`), `new Color(int, true)` keeps the
/// alpha byte (`init(argb:)`). `argb` is the signed 32-bit Java int as stored in
/// `ColorPersistent.color` / `SectorPersistent.color` / `TextLabelPersistent.color`.
public struct RGBA: Hashable, CustomStringConvertible {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Java `new Color(int r, int g, int b)` (components are clamped to 0...255).
    public init(r: Int, g: Int, b: Int, a: Int = 255) {
        func c(_ v: Int) -> UInt8 { UInt8(max(0, min(255, v))) }
        self.init(red: c(r), green: c(g), blue: c(b), alpha: c(a))
    }

    /// Java `new Color(int rgb)`: alpha is forced to 255.
    public init(rgb: Int) {
        let v = UInt32(truncatingIfNeeded: rgb)
        self.init(red: UInt8((v >> 16) & 0xFF), green: UInt8((v >> 8) & 0xFF), blue: UInt8(v & 0xFF), alpha: 255)
    }

    /// Java `new Color(int argb, true)`.
    public init(argb: Int) {
        let v = UInt32(truncatingIfNeeded: argb)
        self.init(red: UInt8((v >> 16) & 0xFF), green: UInt8((v >> 8) & 0xFF), blue: UInt8(v & 0xFF),
                  alpha: UInt8((v >> 24) & 0xFF))
    }

    /// Java `Color.getRGB()`: ARGB packed into a **signed** 32-bit int (as Java stores it).
    public var argb: Int {
        let v = (UInt32(alpha) << 24) | (UInt32(red) << 16) | (UInt32(green) << 8) | UInt32(blue)
        return Int(Int32(bitPattern: v))
    }

    public static let white = RGBA(red: 255, green: 255, blue: 255)
    public static let black = RGBA(red: 0, green: 0, blue: 0)

    /// Normalised components (0...1) for renderers.
    public var components: (r: Double, g: Double, b: Double, a: Double) {
        (Double(red) / 255, Double(green) / 255, Double(blue) / 255, Double(alpha) / 255)
    }

    public var description: String { "RGBA(\(red),\(green),\(blue),\(alpha))" }
}

// MARK: - Font

/// Replaces `java.awt.Font`: logical/family name, Java style bits and point size.
/// Java logical names ("Dialog", "SansSerif", "Serif", "Monospaced", "DialogInput") are kept
/// verbatim — the renderer maps them to system fonts.
public struct FontSpec: Hashable, CustomStringConvertible {
    /// Java `Font.PLAIN`.
    public static let plain = 0
    /// Java `Font.BOLD`.
    public static let bold = 1
    /// Java `Font.ITALIC`.
    public static let italic = 2

    public var name: String
    /// Java style bit set (`plain`, `bold`, `italic`, `bold | italic`).
    public var style: Int
    public var size: Int

    public init(name: String, style: Int, size: Int) {
        self.name = name
        self.style = style
        self.size = size
    }

    public var isBold: Bool { style & FontSpec.bold != 0 }
    public var isItalic: Bool { style & FontSpec.italic != 0 }

    /// Java `new Font("Dialog", 0, 10)` — default functional block font.
    public static let defaultFunctionFont = FontSpec(name: "Dialog", style: plain, size: 10)
    /// Java `new Font("Dialog", 0, 12)` — default arrow font (Options "DEFAULT_ARROW_FONT").
    public static let defaultArrowFont = FontSpec(name: "Dialog", style: plain, size: 12)

    public var description: String { "\(name) \(size)" }
}

// MARK: - Geometry

/// Java `com.dsoft.pb.types.FloatPoint` (value type).
public struct FloatPoint: Hashable, CustomStringConvertible {
    public var x: Double
    public var y: Double

    public init(x: Double = 0, y: Double = 0) {
        self.x = x
        self.y = y
    }

    public init(_ x: Double, _ y: Double) {
        self.init(x: x, y: y)
    }

    public mutating func add(_ dx: Double, _ dy: Double) {
        x += dx
        y += dy
    }

    public mutating func add(_ p: FloatPoint) { add(p.x, p.y) }
    public mutating func addX(_ d: Double) { x += d }
    public mutating func addY(_ d: Double) { y += d }

    public func minus(_ m: FloatPoint) -> FloatPoint { FloatPoint(x - m.x, y - m.y) }

    /// Java `transform(int netLength)` (snap to the drawing grid).
    public func transform(_ netLength: Int) -> FloatPoint {
        FloatPoint(FRectangle.transform(x, netLength), FRectangle.transform(y, netLength))
    }

    public var description: String { "X = \(x); Y = \(y)" }
}

/// Java `com.dsoft.pb.types.FRectangle` (value type; Java was a mutable class).
public struct FRectangle: Hashable, CustomStringConvertible {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double = 0, y: Double = 0, width: Double = 0, height: Double = 0) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ x: Double, _ y: Double, _ width: Double, _ height: Double) {
        self.init(x: x, y: y, width: width, height: height)
    }

    public mutating func setBounds(_ x: Double, _ y: Double, _ width: Double, _ height: Double) {
        self = FRectangle(x, y, width, height)
    }

    public var center: FloatPoint { FloatPoint(x + width / 2, y + height / 2) }
    public var location: FloatPoint { FloatPoint(x, y) }
    public var left: Double { x }
    public var top: Double { y }
    public var right: Double { x + width }
    public var bottom: Double { y + height }
    public var leftBottom: FloatPoint { FloatPoint(left, bottom) }

    /// Java `setTransformNetBounds(int)`.
    public mutating func setTransformNetBounds(_ netLength: Int) {
        x = FRectangle.transform(x, netLength)
        y = FRectangle.transform(y, netLength)
        width = FRectangle.transform(width, netLength)
        height = FRectangle.transform(height, netLength)
    }

    /// Java `setTransformNetBoundsMax(int)`.
    public mutating func setTransformNetBoundsMax(_ netLength: Int) {
        x = FRectangle.transform(x, netLength)
        y = FRectangle.transform(y, netLength)
        width = FRectangle.transformM(width, netLength)
        height = FRectangle.transformM(height, netLength)
    }

    /// Java `FRectangle.transform(double, int)`: rounds to the nearest grid line (Java `%` semantics).
    public static func transform(_ a: Double, _ netLength: Int) -> Double {
        let d = netLength / 2
        let t = a.truncatingRemainder(dividingBy: Double(netLength))
        if t > Double(d) { return a + Double(netLength) - t }
        return a - t
    }

    private static func transformM(_ a: Double, _ netLength: Int) -> Double {
        let t = a.truncatingRemainder(dividingBy: Double(netLength))
        if t > 0 { return a + Double(netLength) - t }
        return a
    }

    /// Java `zoom(double)`.
    public func zoom(_ percent: Double) -> FRectangle {
        FRectangle(x * percent, y * percent, width * percent, height * percent)
    }

    public func contains(_ r: FRectangle) -> Bool { contains(r.x, r.y, r.width, r.height) }

    public func contains(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Bool {
        x >= self.x && y >= self.y && (x + w) <= self.x + width && (y + h) <= self.y + height
    }

    public func intersects(_ r: FRectangle) -> Bool { intersects(r.x, r.y, r.width, r.height) }

    public func intersects(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> Bool {
        x + w > self.x && y + h > self.y && x < self.x + width && y < self.y + height
    }

    public var description: String { "[\(x), \(y), \(width), \(height)]" }
}

// MARK: - Status

/// Java `com.dsoft.pb.idef.elements.Status` (functional block status, value type).
public struct Status: Hashable, CustomStringConvertible {
    public static let working = 0
    public static let draft = 1
    public static let recomended = 2
    public static let publication = 3
    public static let other = 4
    /// Java `STATUS_NAMES` (resource keys).
    public static let statusNames = ["working", "draft", "recomended", "publication", "other"]

    public var type: Int
    /// Java `getAtherName()` (sic). Never nil (Java stored "" for null).
    public var otherName: String

    public init(type: Int = Status.working, otherName: String? = "") {
        self.type = type
        self.otherName = otherName ?? ""
    }

    /// Java `typeOf(String)`.
    public static func typeOf(_ type: String) -> Int {
        statusNames.firstIndex { $0.caseInsensitiveCompare(type) == .orderedSame } ?? -1
    }

    public var description: String { "Type: \(type), ON: \(otherName)" }
}

// MARK: - Sides

/// Java `MovingPanel.RIGHT/BOTTOM/LEFT/TOP` side constants (also used as `functionType` of a
/// `SectorBorder` = the side of the box an arrow is attached to, and as `borderType` = the
/// side of the diagram frame).
public enum IDEF0Side {
    public static let right = 0
    public static let bottom = 1
    public static let left = 2
    public static let top = 3

    /// Java `MovingPanel.getOpposite(int)`: `(type + 2) % 4`.
    public static func opposite(_ type: Int) -> Int { (type + 2) % 4 }

    /// IDEF0 role of the side when an arrow *enters* a box: LEFT = input, TOP = control,
    /// BOTTOM = mechanism; RIGHT = output (arrow leaves).
    public static func name(_ type: Int) -> String {
        switch type {
        case right: return "RIGHT"
        case bottom: return "BOTTOM"
        case left: return "LEFT"
        case top: return "TOP"
        default: return "NONE"
        }
    }
}

/// Java `com.ramussoft.idef0.attribute.RectangleVisualOptions`.
public struct RectangleVisualOptions: Hashable {
    public var bounds: FRectangle?
    public var background: RGBA?
    public var foreground: RGBA?
    public var font: FontSpec?

    public init(bounds: FRectangle? = nil, background: RGBA? = nil, foreground: RGBA? = nil, font: FontSpec? = nil) {
        self.bounds = bounds
        self.background = background
        self.foreground = foreground
        self.font = font
    }
}

// MARK: - Strokes

/// Replaces `java.awt.Stroke` as used by arrows (`BasicStroke`, `WayStroke`, `ArrowedStroke`).
public enum StrokeSpec: Hashable {
    /// `java.awt.BasicStroke(width, cap, join, miterLimit, dash, dashPhase)`.
    /// cap: 0 BUTT, 1 ROUND, 2 SQUARE; join: 0 MITER, 1 ROUND, 2 BEVEL (Java constants).
    case basic(width: Double, endCap: Int, lineJoin: Int, miterLimit: Double, dash: [Double]?, dashPhase: Double)
    /// `com.ramussoft.pb.idef.visual.WayStroke` with type 0, 1, 2 (VISUAL: drawn as chevrons).
    case way(type: Int)
    /// `com.ramussoft.pb.idef.visual.ArrowedStroke` with type 0, 1, 2 (VISUAL).
    case arrowed(type: Int)

    /// Java `new BasicStroke()` (width 1, CAP_SQUARE, JOIN_MITER, miter 10).
    public static let defaultBasic = StrokeSpec.basic(width: 1, endCap: 2, lineJoin: 0, miterLimit: 10, dash: nil, dashPhase: 0)
    /// Java `ArrowPainter.THIN_STROKE = new BasicStroke(0.5f)`.
    public static let thin = StrokeSpec.basic(width: 0.5, endCap: 2, lineJoin: 0, miterLimit: 10, dash: nil, dashPhase: 0)

    /// Line width of a basic stroke (1 for the special strokes).
    public var lineWidth: Double {
        if case .basic(let w, _, _, _, _, _) = self { return w }
        return 1
    }
}
