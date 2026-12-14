// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.visual.text.{TextPaintCache,TextBounds}
// (java.awt.font.LineBreakMeasurer based wrapping), com.ramussoft.pb.print.PStringBounder.
//
// Java measured and wrapped every text with `LineBreakMeasurer` at the target width; the bounds of
// a text are (max line advance, sum of ascent + descent). Label sizes stored in the file depend on
// these metrics, so the canvas must inject a `TextMeasurer` that uses the same fonts it draws with.

import Foundation

/// Font metrics provider injected by the canvas (all values in diagram units at 100 % zoom).
public protocol TextMeasurer: AnyObject {
    /// Advance width of `string` drawn on one line in `font` (Java `TextLayout.getAdvance()`).
    func advance(_ string: String, font: FontSpec) -> Double
    /// Java `TextLayout.getAscent()/getDescent()/getLeading()` of a line in `font`.
    func lineMetrics(font: FontSpec) -> (ascent: Double, descent: Double, leading: Double)
}

/// Deterministic measurer for tests and headless use: every character advances `0.6 × size`,
/// ascent `0.8 × size`, descent `0.2 × size`, leading 0. (Not Java's metrics — inject a real one.)
public final class DefaultTextMeasurer: TextMeasurer {
    public init() {}
    public func advance(_ string: String, font: FontSpec) -> Double {
        Double(string.filter { $0 != "\n" }.count) * Double(font.size) * 0.6
    }
    public func lineMetrics(font: FontSpec) -> (ascent: Double, descent: Double, leading: Double) {
        (Double(font.size) * 0.8, Double(font.size) * 0.2, 0)
    }
}

/// One laid out line.
public struct TextLine: Hashable {
    public var text: String
    /// Java `TextLayout.getAdvance()` (includes trailing whitespace).
    public var advance: Double
    public var ascent: Double
    public var descent: Double
    public var leading: Double
}

/// Java `TextBounds`: wrapped lines of a text at a width.
public struct TextBlock: Hashable {
    public var lines: [TextLine]
    /// Java `getHeight()`: Σ (ascent + descent).
    public var height: Double
    /// Java `getMaxWidth()`: the wrapping width.
    public var maxWidth: Double
    /// Java `getWidth()`: max line advance (1 for an empty text).
    public var width: Double

    public static func empty(width: Double) -> TextBlock { TextBlock(lines: [], height: 0, maxWidth: width, width: 1) }
}

/// A line placed for drawing: baseline origin in diagram coordinates.
public struct PlacedTextLine: Hashable {
    public var text: String
    /// Left end of the baseline.
    public var origin: FloatPoint
}

/// Java `TextPaintCache` / `TextBounds` without drawing.
public enum TextLayoutEngine {
    /// Java `TextPaintCache.getTextBounds(text, key)`: `LineBreakMeasurer` wrapping at `width`
    /// (rounded like Java's key), forced breaks at '\n' (the '\n' starts the next line, as in Java).
    public static func layout(_ text: String, font: FontSpec, width: Double, measurer: TextMeasurer) -> TextBlock {
        let chars = Array(text)
        if chars.isEmpty { return .empty(width: width) }
        let wrap = Double(Float(width).rounded())
        let m = measurer.lineMetrics(font: font)
        var lines: [TextLine] = []
        var position = 0
        var height = 0.0
        let end = chars.count
        while position < end {
            var index = end
            if position + 1 < end, let nl = chars[(position + 1)...].firstIndex(of: "\n") { index = nl }
            let next = nextLineEnd(chars, from: position, limit: index, wrap: wrap, font: font, measurer: measurer)
            let s = String(chars[position..<next])
            lines.append(TextLine(text: s, advance: measurer.advance(s, font: font), ascent: m.ascent,
                                  descent: m.descent, leading: m.leading))
            height += m.ascent + m.descent
            position = next
        }
        let w = lines.map { $0.advance }.max() ?? 1
        return TextBlock(lines: lines, height: Double(Float(height)), maxWidth: wrap, width: w)
    }

    private static func isSpace(_ c: Character) -> Bool { c == " " || c == "\t" || c == "\n" }

    /// `LineBreakMeasurer.nextLayout(wrappingWidth, offsetLimit, false)`: as many characters as
    /// fit (trailing whitespace may hang), breaking after whitespace or '-'; a word that does not fit
    /// on an empty line is broken between characters.
    private static func nextLineEnd(_ chars: [Character], from: Int, limit: Int, wrap: Double,
                                    font: FontSpec, measurer: TextMeasurer) -> Int {
        var breakAt = -1
        var i = from
        while i < limit {
            // extend by one "word" (non-space run + trailing '-' and spaces)
            var j = i
            while j < limit && !isSpace(chars[j]) && chars[j] != "-" { j += 1 }
            if j < limit && chars[j] == "-" { j += 1 }
            var visibleEnd = j
            while j < limit && isSpace(chars[j]) { j += 1 }
            if visibleEnd == i { visibleEnd = j } // leading whitespace run
            let visible = measurer.advance(String(chars[from..<visibleEnd]).trimmingTrailingSpaces, font: font)
            if visible > wrap {
                if breakAt < 0 {
                    // nothing fits: break inside the word (at least one character)
                    var k = from + 1
                    while k < visibleEnd && measurer.advance(String(chars[from...k]), font: font) <= wrap { k += 1 }
                    return max(from + 1, k)
                }
                return breakAt
            }
            breakAt = j
            i = j
        }
        return max(breakAt, limit)
    }

    /// Java `TextBounds.draw(g, align, pos, fRectHeight)`: baselines of the lines drawn into `rect`
    /// (`pos`: 0 top, 1 vertically centred, 2 = start at the rectangle's bottom). Lines that do not
    /// fit are dropped like Java.
    public static func place(_ block: TextBlock, in rect: FRectangle, align: Int, pos: Int) -> [PlacedTextLine] {
        var fromY = 0.0
        if pos == 1 { fromY += rect.height / 2 - block.height / 2 } else if pos == 2 { fromY += rect.height }
        if fromY < 0 { fromY = 0 }
        var res: [PlacedTextLine] = []
        let size = block.lines.count
        for (i, l) in block.lines.enumerated() {
            var left = 0.0
            if align == TextAlign.center { left = block.maxWidth / 2 - l.advance / 2 }
            else if align == TextAlign.right { left = block.maxWidth - l.advance }
            fromY += l.ascent
            if fromY >= rect.height && i + 1 < size { break }
            // A line after a forced break starts with its '\n' (Java's TextLayout draws nothing for
            // it); drawing it would push the visible text one line down onto the next line.
            res.append(PlacedTextLine(text: l.text.replacingOccurrences(of: "\n", with: ""),
                                      origin: FloatPoint(rect.x + left, rect.y + fromY)))
            if fromY + l.ascent + l.descent >= rect.height && i + 1 < size { break }
            fromY += l.descent + l.leading
        }
        return res
    }
}

extension String {
    var trimmingTrailingSpaces: String {
        var s = self
        while let c = s.last, c == " " || c == "\t" || c == "\n" { s.removeLast() }
        return s
    }
}

/// A text block ready for the canvas.
public struct RenderText: Hashable {
    public var text: String
    public var font: FontSpec
    public var color: RGBA
    /// Rectangle the text is laid out in (Java `getTextBounds()`).
    public var rect: FRectangle
    public var align: Int
    public var lines: [PlacedTextLine]
}

#if canImport(CoreText)
import CoreText

/// `TextMeasurer` backed by CoreText. Java logical font names are mapped like the JDK on macOS
/// ("Dialog"/"SansSerif"/"DialogInput" → Lucida Grande, "Serif" → Times, "Monospaced" → Courier).
public final class CoreTextMeasurer: TextMeasurer {
    private var cache: [FontSpec: CTFont] = [:]
    public init() {}

    public static func postScriptName(_ font: FontSpec) -> String {
        let base: String
        switch font.name {
        case "Dialog", "SansSerif", "DialogInput": base = "LucidaGrande"
        case "Serif": base = "Times-Roman"
        case "Monospaced": base = "Courier"
        case "Arial": base = "ArialMT"
        default: base = font.name
        }
        if font.isBold {
            if base == "LucidaGrande" { return "LucidaGrande-Bold" }
            if base == "ArialMT" { return "Arial-BoldMT" }
        }
        return base
    }

    public func ctFont(_ font: FontSpec) -> CTFont {
        if let f = cache[font] { return f }
        let f = CTFontCreateWithName(CoreTextMeasurer.postScriptName(font) as CFString, CGFloat(font.size), nil)
        cache[font] = f
        return f
    }

    public func advance(_ string: String, font: FontSpec) -> Double {
        let attr = NSAttributedString(string: string.replacingOccurrences(of: "\n", with: ""),
                                      attributes: [NSAttributedString.Key(kCTFontAttributeName as String): ctFont(font)])
        let line = CTLineCreateWithAttributedString(attr)
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    public func lineMetrics(font: FontSpec) -> (ascent: Double, descent: Double, leading: Double) {
        let f = ctFont(font)
        return (Double(CTFontGetAscent(f)), Double(CTFontGetDescent(f)), Double(CTFontGetLeading(f)))
    }
}
#endif
