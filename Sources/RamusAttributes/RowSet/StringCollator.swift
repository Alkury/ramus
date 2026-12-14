// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.StringCollator.

import Foundation

/// Java `StringCollator`: locale-aware string comparison that first compares a leading number
/// numerically when both strings start with a digit ("2 b" < "10 a").
public enum StringCollator {
    /// Java `Collator.getInstance()` equivalent (current locale, tertiary strength).
    nonisolated(unsafe) public static var locale: Locale = .current

    /// Java `compare(String, String)`: negative / 0 / positive; nil sorts first.
    public static func compare(_ o1: String?, _ o2: String?) -> Int {
        guard let o1 = o1 else { return o2 == nil ? 0 : -1 }
        guard let o2 = o2 else { return 1 }
        let a = Array(o1.utf16), b = Array(o2.utf16)
        if !a.isEmpty && !b.isEmpty && isDigit(a[0]) && isDigit(b[0]) {
            let n1 = leadingNumber(a), n2 = leadingNumber(b)
            if let n1 = n1, let n2 = n2 {
                if n1 < n2 { return -1 }
                if n1 > n2 { return 1 }
            }
        }
        switch o1.compare(o2, options: [], range: nil, locale: locale) {
        case .orderedAscending: return -1
        case .orderedDescending: return 1
        case .orderedSame: return 0
        }
    }

    /// Java `Character.isDigit` for the BMP digits Ramus data contains.
    private static func isDigit(_ c: UInt16) -> Bool {
        guard let s = Unicode.Scalar(c) else { return false }
        return s.properties.numericType == .decimal
    }

    /// Java built the run of leading digits and called `Integer.parseInt` (which overflowed with
    /// a NumberFormatException for > 10 digits; Swift falls back to the collator instead).
    private static func leadingNumber(_ s: [UInt16]) -> Int32? {
        var digits = ""
        for c in s {
            guard isDigit(c), let scalar = Unicode.Scalar(c), let v = scalar.properties.numericValue else { break }
            digits.append(String(Int(v)))
        }
        return Int32(digits)
    }
}
