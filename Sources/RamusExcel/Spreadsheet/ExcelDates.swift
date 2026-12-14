// Part of Ramus for macOS, GPL-3.0.
//
// Excel serial date conversion and number-format classification.

import Foundation

public enum ExcelDate {
    private static let gmt: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "GMT")!
        return c
    }()
    // 1899-12-30T00:00:00Z and 1904-01-01T00:00:00Z
    private static let base1900: TimeInterval = -2_209_161_600
    private static let base1904: TimeInterval = -2_082_844_800

    /// Converts a `Date` to an Excel serial number. Excel dates carry no zone, so the
    /// wall-clock time of `date` in `timeZone` is what gets stored.
    public static func serial(from date: Date, date1904: Bool = false, timeZone: TimeZone = .current) -> Double {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        let c = local.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        guard let naive = gmt.date(from: c) else { return 0 }
        let t = naive.timeIntervalSince1970
        if date1904 { return (t - base1904) / 86_400 }
        var s = (t - base1900) / 86_400
        // Excel's fictitious 1900-02-29 (serial 60): dates before March 1900 are one lower.
        if s < 61 { s -= 1 }
        return s
    }

    /// Converts an Excel serial number to a `Date` (wall-clock time interpreted in `timeZone`).
    public static func date(fromSerial serial: Double, date1904: Bool = false, timeZone: TimeZone = .current) -> Date? {
        guard serial.isFinite, serial > -1, serial < 2_958_466 else { return nil }
        var s = serial
        if !date1904 && s < 61 { s += 1 }   // undo the 1900 leap-year bug
        let base = date1904 ? base1904 : base1900
        // round to milliseconds to cancel binary noise in the fraction
        let ms = (s * 86_400_000).rounded()
        let naive = Date(timeIntervalSince1970: base + ms / 1000)
        let c = gmt.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: naive)
        var local = Calendar(identifier: .gregorian)
        local.timeZone = timeZone
        return local.date(from: c)
    }
}

/// Built-in number formats (ECMA-376 §18.8.30) and date-format detection.
public enum NumberFormats {
    /// Built-in format ids → codes (the subset that is locale-independent in Excel's tables).
    public static let builtIn: [Int: String] = [
        0: "General", 1: "0", 2: "0.00", 3: "#,##0", 4: "#,##0.00",
        5: "\"$\"#,##0_);(\"$\"#,##0)", 6: "\"$\"#,##0_);[Red](\"$\"#,##0)",
        7: "\"$\"#,##0.00_);(\"$\"#,##0.00)", 8: "\"$\"#,##0.00_);[Red](\"$\"#,##0.00)",
        9: "0%", 10: "0.00%", 11: "0.00E+00", 12: "# ?/?", 13: "# ??/??",
        14: "m/d/yy", 15: "d-mmm-yy", 16: "d-mmm", 17: "mmm-yy", 18: "h:mm AM/PM",
        19: "h:mm:ss AM/PM", 20: "h:mm", 21: "h:mm:ss", 22: "m/d/yy h:mm",
        37: "#,##0_);(#,##0)", 38: "#,##0_);[Red](#,##0)", 39: "#,##0.00_);(#,##0.00)",
        40: "#,##0.00_);[Red](#,##0.00)", 41: "_(* #,##0_);_(* (#,##0);_(* \"-\"_);_(@_)",
        42: "_(\"$\"* #,##0_);_(\"$\"* (#,##0);_(\"$\"* \"-\"_);_(@_)",
        43: "_(* #,##0.00_);_(* (#,##0.00);_(* \"-\"??_);_(@_)",
        44: "_(\"$\"* #,##0.00_);_(\"$\"* (#,##0.00);_(\"$\"* \"-\"??_);_(@_)",
        45: "mm:ss", 46: "[h]:mm:ss", 47: "mm:ss.0", 48: "##0.0E+0", 49: "@",
    ]

    /// Ids that are dates in every locale, including the East-Asian reserved ranges.
    static let builtInDateIds: Set<Int> = Set(14...22).union(27...36).union(45...47).union(50...58)

    static let builtInByCode: [String: Int] = {
        var d: [String: Int] = [:]
        for (k, v) in builtIn { d[v.lowercased()] = k }
        return d
    }()

    public static func builtInId(for code: String) -> Int? { builtInByCode[code.lowercased()] }

    public static func isDateFormat(id: Int, code: String?) -> Bool {
        if builtInDateIds.contains(id) { return true }
        if let code { return isDateFormat(code) }
        return false
    }

    /// Heuristic used by POI/openpyxl: after removing literals, escapes and
    /// bracketed colour/locale tokens, a format is a date if it uses d, m, y, h or s.
    public static func isDateFormat(_ code: String) -> Bool {
        // only the first (positive) section matters
        var section = ""
        var inQuote = false, escape = false
        for ch in code {
            if escape { escape = false; continue }
            if ch == "\\" { escape = true; continue }
            if ch == "\"" { inQuote.toggle(); continue }
            if inQuote { continue }
            if ch == ";" { break }
            section.append(ch)
        }
        // strip [..] tokens except elapsed-time ones like [h], [mm], [ss]
        var cleaned = ""
        var bracket = ""
        var inBracket = false
        for ch in section {
            if ch == "[" { inBracket = true; bracket = ""; continue }
            if ch == "]" && inBracket {
                inBracket = false
                let b = bracket.lowercased()
                if !b.isEmpty, b.allSatisfy({ "hms".contains($0) }) { cleaned += "h" }
                continue
            }
            if inBracket { bracket.append(ch) } else { cleaned.append(ch) }
        }
        let lower = cleaned.lowercased()
        if lower == "general" || lower.contains("general") { return false }
        // "_x" (padding) and "*x" (fill) consume the next char
        var prev: Character = " "
        for ch in lower {
            if prev == "_" || prev == "*" { prev = " "; continue }
            if "dmyhs".contains(ch) { return true }
            // "e" alone is scientific notation, "@" is text
            prev = ch
        }
        return false
    }
}
