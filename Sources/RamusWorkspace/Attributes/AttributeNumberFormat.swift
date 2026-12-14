// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.localefix.DecimalFormatWithFix,
// java.text.DecimalFormat (the patterns Ramus used), CurrencyAttributePlugin formats,
// DateAttributePlugin.DATE_INSTANCE, FileAttributePlugin.DATE_INSTANCE.

import Foundation

/// Exact decimal expansion of a `Double` (Java `new BigDecimal(double).toPlainString()`).
struct ExactDecimal {
    /// Digits without leading zeros of the integer part ("0" for zero integer part).
    var integerDigits: [UInt8]
    /// All fraction digits of the exact binary value (trailing zeros removed).
    var fractionDigits: [UInt8]
    var negative: Bool

    init(_ value: Double) {
        negative = value.sign == .minus && value != 0
        let v = abs(value)
        if v == 0 || !v.isFinite {
            integerDigits = [0]; fractionDigits = []
            return
        }
        // v = significand * 2^exponent with an integer significand.
        let bits = v.bitPattern
        let rawExp = Int((bits >> 52) & 0x7FF)
        var mantissa = bits & ((1 << 52) - 1)
        var exp: Int
        if rawExp == 0 { exp = -1074 } else { mantissa |= (1 << 52); exp = rawExp - 1075 }
        var big = BigUInt(UInt64(mantissa))
        if exp >= 0 {
            for _ in 0..<exp { big.multiply(by: 2) }
            integerDigits = big.decimalDigits()
            fractionDigits = []
        } else {
            // mantissa / 2^k == mantissa * 5^k / 10^k
            let k = -exp
            for _ in 0..<k { big.multiply(by: 5) }
            var digits = big.decimalDigits()
            if digits.count <= k { digits = [UInt8](repeating: 0, count: k - digits.count + 1) + digits }
            integerDigits = Array(digits[0..<(digits.count - k)])
            var frac = Array(digits[(digits.count - k)...])
            while frac.last == 0 { frac.removeLast() }
            fractionDigits = frac
            while integerDigits.count > 1 && integerDigits.first == 0 { integerDigits.removeFirst() }
        }
    }

    /// `toPlainString()` without sign.
    var plainString: String {
        var s = integerDigits.map { String($0) }.joined()
        if !fractionDigits.isEmpty { s += "." + fractionDigits.map { String($0) }.joined() }
        return s
    }
}

/// Minimal arbitrary-precision unsigned integer (base 1e9 limbs, little endian).
struct BigUInt {
    private var limbs: [UInt32]
    init(_ v: UInt64) {
        limbs = []
        var x = v
        repeat { limbs.append(UInt32(x % 1_000_000_000)); x /= 1_000_000_000 } while x > 0
    }
    mutating func multiply(by m: UInt32) {
        var carry: UInt64 = 0
        for i in 0..<limbs.count {
            let p = UInt64(limbs[i]) * UInt64(m) + carry
            limbs[i] = UInt32(p % 1_000_000_000)
            carry = p / 1_000_000_000
        }
        while carry > 0 { limbs.append(UInt32(carry % 1_000_000_000)); carry /= 1_000_000_000 }
    }
    func decimalDigits() -> [UInt8] {
        var s = String(limbs.last ?? 0)
        for limb in limbs.dropLast().reversed() {
            let part = String(limb)
            s += String(repeating: "0", count: 9 - part.count) + part
        }
        return s.utf8.map { UInt8($0 - 48) }
    }
}

/// Java `DecimalFormatSymbols` subset.
public struct NumberSymbols: Equatable, Sendable {
    public var groupingSeparator: Character
    public var decimalSeparator: Character
    public init(groupingSeparator: Character, decimalSeparator: Character) {
        self.groupingSeparator = groupingSeparator
        self.decimalSeparator = decimalSeparator
    }

    /// Java default symbols of the locale (`ru`: NBSP grouping).
    public static func javaDefault(_ language: WorkspaceLanguage) -> NumberSymbols {
        switch language {
        case .en: return NumberSymbols(groupingSeparator: ",", decimalSeparator: ".")
        case .ru, .uk: return NumberSymbols(groupingSeparator: "\u{00A0}", decimalSeparator: ",")
        }
    }

    /// Symbols set by `DecimalFormatWithFix` / the `uk` currency fix: plain space and comma.
    public static func ramusFix(_ language: WorkspaceLanguage) -> NumberSymbols {
        switch language {
        case .en: return NumberSymbols(groupingSeparator: ",", decimalSeparator: ".")
        case .ru, .uk: return NumberSymbols(groupingSeparator: " ", decimalSeparator: ",")
        }
    }
}

/// Port of the subset of `java.text.DecimalFormat` Ramus used: one positive pattern with
/// prefix/suffix, grouping, integer/fraction digit counts; HALF_EVEN rounding on the exact value.
public struct JavaDecimalFormat: Sendable {
    public var positivePrefix = ""
    public var positiveSuffix = ""
    public var negativePrefix = "-"
    public var negativeSuffix = ""
    public var minimumIntegerDigits = 1
    public var minimumFractionDigits = 0
    public var maximumFractionDigits = 3
    public var groupingSize = 3
    public var isGroupingUsed = true
    public var decimalSeparatorAlwaysShown = false
    public var symbols: NumberSymbols

    /// `new DecimalFormat()` default pattern `#,##0.###`.
    public init(symbols: NumberSymbols) { self.symbols = symbols }

    /// Parses a pattern such as `"$ ###,###.##"`, `"###,###.## UAH"`, `"#,##0.00"`.
    /// Quoted literals (`'.'`) are supported in prefix/suffix.
    public init(pattern: String, symbols: NumberSymbols) {
        self.symbols = symbols
        let chars = Array(pattern)
        var i = 0
        var prefix = ""
        func readLiteral(_ stop: (Character) -> Bool) -> String {
            var out = ""
            var quoted = false
            while i < chars.count {
                let c = chars[i]
                if c == "'" {
                    if i + 1 < chars.count && chars[i + 1] == "'" { out.append("'"); i += 2; continue }
                    quoted.toggle(); i += 1; continue
                }
                if !quoted && stop(c) { break }
                out.append(c); i += 1
            }
            return out
        }
        let isNumberChar: (Character) -> Bool = { "#0,.".contains($0) }
        prefix = readLiteral(isNumberChar)
        var intPart = "", fracPart = ""
        var inFraction = false
        while i < chars.count, isNumberChar(chars[i]) {
            let c = chars[i]
            if c == "." { inFraction = true } else if inFraction { fracPart.append(c) } else { intPart.append(c) }
            i += 1
        }
        let suffix = readLiteral { _ in false }
        positivePrefix = prefix
        positiveSuffix = suffix
        negativePrefix = "-" + prefix
        negativeSuffix = suffix
        if let comma = intPart.lastIndex(of: ",") {
            groupingSize = intPart.distance(from: comma, to: intPart.endIndex) - 1
            isGroupingUsed = groupingSize > 0
        } else {
            isGroupingUsed = false
        }
        minimumIntegerDigits = intPart.filter { $0 == "0" }.count
        minimumFractionDigits = fracPart.filter { $0 == "0" }.count
        maximumFractionDigits = fracPart.count
    }

    /// `format(double)`: HALF_EVEN on the exact binary value (JDK 8+ behaviour).
    public func format(_ value: Double) -> String {
        if value.isNaN { return "\u{FFFD}" }
        if value.isInfinite { return (value < 0 ? negativePrefix : positivePrefix) + "\u{221E}" + (value < 0 ? negativeSuffix : positiveSuffix) }
        let exact = ExactDecimal(value)
        var intDigits = exact.integerDigits
        var frac = exact.fractionDigits
        if frac.count > maximumFractionDigits {
            let rest = Array(frac[maximumFractionDigits...])
            frac = Array(frac[0..<maximumFractionDigits])
            let first = rest[0]
            var roundUp = false
            if first > 5 { roundUp = true } else if first == 5 {
                if rest.dropFirst().contains(where: { $0 != 0 }) { roundUp = true } else {
                    let last = frac.last ?? intDigits.last ?? 0
                    roundUp = last % 2 == 1
                }
            }
            if roundUp {
                var carry = true
                var k = frac.count - 1
                while carry && k >= 0 {
                    if frac[k] == 9 { frac[k] = 0; k -= 1 } else { frac[k] += 1; carry = false }
                }
                if carry {
                    var j = intDigits.count - 1
                    while carry && j >= 0 {
                        if intDigits[j] == 9 { intDigits[j] = 0; j -= 1 } else { intDigits[j] += 1; carry = false }
                    }
                    if carry { intDigits.insert(1, at: 0) }
                }
            }
        }
        while frac.count > minimumFractionDigits && frac.last == 0 { frac.removeLast() }
        while frac.count < minimumFractionDigits { frac.append(0) }
        while intDigits.count > 1 && intDigits.first == 0 { intDigits.removeFirst() }
        let isZero = !intDigits.contains(where: { $0 != 0 }) && !frac.contains(where: { $0 != 0 })
        if intDigits == [0] { intDigits = [] }
        while intDigits.count < minimumIntegerDigits { intDigits.insert(0, at: 0) }
        var body = ""
        let n = intDigits.count
        for (idx, d) in intDigits.enumerated() {
            body += String(d)
            let remaining = n - idx - 1
            if isGroupingUsed && groupingSize > 0 && remaining > 0 && remaining % groupingSize == 0 {
                body.append(symbols.groupingSeparator)
            }
        }
        if !frac.isEmpty || decimalSeparatorAlwaysShown {
            body.append(symbols.decimalSeparator)
            body += frac.map { String($0) }.joined()
        }
        if body.isEmpty { body = "0" }
        let negative = exact.negative && !isZero
        return negative ? negativePrefix + body + negativeSuffix : positivePrefix + body + positiveSuffix
    }

    /// Lenient `DecimalFormat.parse`-like parsing: strips prefix/suffix and grouping, accepts the
    /// locale decimal separator or '.'. Returns nil when the text is not a number.
    public func parse(_ text: String) -> Double? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var negative = false
        if s.hasPrefix("-") { negative = true; s.removeFirst() }
        for affix in [positivePrefix, positiveSuffix] where !affix.isEmpty {
            let t = affix.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { s = s.replacingOccurrences(of: t, with: "") }
        }
        s = s.trimmingCharacters(in: .whitespaces)
        s = s.filter { $0 != symbols.groupingSeparator && $0 != " " && $0 != "\u{00A0}" }
        if symbols.decimalSeparator != "." {
            s = s.replacingOccurrences(of: String(symbols.decimalSeparator), with: ".")
        }
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "E" || $0 == "e" || $0 == "-" || $0 == "+") }),
              let v = Double(s) else { return nil }
        return negative ? -v : v
    }
}

/// Port of `com.ramussoft.localefix.DecimalFormatWithFix` (number cells): for positive
/// fractional values it rounds by significant digits of the exact expansion, otherwise it
/// behaves like `new DecimalFormat()` (`#,##0.###`).
public struct RamusNumberFormat: Sendable {
    public var base: JavaDecimalFormat

    public init(language: WorkspaceLanguage) {
        base = JavaDecimalFormat(symbols: NumberSymbols.ramusFix(language))
    }

    public func format(_ number: Double) -> String {
        if number <= 0 { return base.format(number) }
        let res = ExactDecimal(number).plainString
        guard let index = res.firstIndex(of: ".").map({ res.distance(from: res.startIndex, to: $0) }) else {
            return base.format(number)
        }
        let chars = Array(res)
        let g = base.symbols.groupingSeparator
        let d = base.symbols.decimalSeparator
        var result: [Character] = Array(base.positivePrefix)
        var r = false
        var count = 0
        var added = 0
        var i = 0
        while i < chars.count {
            if index > i {
                if (index - i) % 3 == 0 && i > 0 { result.append(g) }
            } else {
                added += 1
                if r { count += 1 }
                if count >= 3 {
                    let c = chars[i]
                    if c >= "5" && c <= "9" {
                        var check = true
                        var k = result.count - 1
                        while k >= 0 {
                            if check {
                                let n = result[k]
                                if n >= "0" && n <= "8" {
                                    result[k] = Character(Unicode.Scalar(n.asciiValue! + 1))
                                    check = false
                                } else if n == "9" {
                                    result[k] = "0"
                                }
                            }
                            k -= 1
                        }
                    }
                    break
                }
            }
            let c = chars[i]
            if c == "." { result.append(d) } else {
                result.append(c)
                if c != "0" { r = true }
            }
            i += 1
        }
        if added > 3 {
            var k = result.count - 1
            while k >= 0 {
                let c = result[k]
                if c == g { break }
                if (c == "0" || c == d) && result.count > 1 { result.remove(at: k) } else { break }
                k -= 1
            }
            let s = String(result)
            if s == "-0" { return base.format(number) }
            return s
        }
        return base.format(number)
    }
}

/// Currency formats of `CurrencyAttributePlugin` / `PriceAttributePlugin`.
public enum RamusCurrencyFormat {
    /// ISO 4217 codes Java listed (`ht` keys), sorted by code — the Currency preferences combo.
    public static let currencyCodes: [String] = [
        "ADP", "AED", "AFA", "ALL", "AMD", "ANG", "AON", "AOR", "ARS", "ATS", "AUD", "AWG", "AZM", "BAM", "BBD",
        "BDT", "BEF", "BGL", "BGN", "BHD", "BIF", "BMD", "BND", "BRL", "BSD", "BTN", "BWP", "BYR", "BZD", "CAD",
        "CDF", "CHF", "CLF", "CLP", "CNY", "COP", "CRC", "CUP", "CVE", "CYP", "CZK", "DEM", "DJF", "DKK", "DOP",
        "DZD", "ECS", "ECV", "EEK", "EGP", "ERN", "ESP", "ETB", "EUR", "FIM", "FJD", "FKP", "FRF", "GBP", "GEL",
        "GHC", "GIP", "GMD", "GNF", "GRD", "GTQ", "GWP", "GYD", "HKD", "HNL", "HRK", "HTG", "HUF", "IDR", "IEP",
        "ILS", "INR", "IQD", "IRR", "ISK", "ITL", "JMD", "JOD", "JPY", "KES", "KGS", "KHR", "KMF", "KPW", "KRW",
        "KWD", "KYD", "KZT", "LAK", "LBP", "LKR", "LRD", "LSL", "LTL", "LUF", "LVL", "LYD", "MAD", "MDL", "MGF",
        "MKD", "MMK", "MNT", "MOP", "MRO", "MTL", "MUR", "MVR", "MWK", "MXN", "MXV", "MYR", "MZM", "NAD", "NGN",
        "NIO", "NLG", "NOK", "NPR", "NZD", "OMR", "PAB", "PEN", "PGK", "PHP", "PKR", "PLN", "PTE", "PYG", "QAR",
        "ROL", "RUB", "RUR", "RWF", "SAR", "SBD", "SCR", "SDD", "SEK", "SGD", "SHP", "SIT", "SKK", "SLL", "SOS",
        "SRG", "STD", "SVC", "SYP", "SZL", "THB", "TJR", "TJS", "TMM", "TND", "TOP", "TPE", "TRL", "TTD", "TWD",
        "TZS", "UAH", "UGX", "USD", "USN", "USS", "UYU", "UZS", "VEB", "VND", "VUV", "WST", "XAF", "XAG", "XAU",
        "XBA", "XBB", "XBC", "XBD", "XCD", "XDR", "XOF", "XPD", "XPF", "XPT", "XTS", "XXX", "YER", "YUM", "ZAL",
        "ZAR", "ZMK", "ZRN", "ZWD",
    ]

    /// Java `Currency.getDefaultFractionDigits()` (-1 for metals/funds).
    public static func defaultFractionDigits(_ code: String) -> Int {
        let zero: Set<String> = ["ADP", "BEF", "BIF", "BYR", "CLP", "DJF", "ESP", "GNF", "GRD", "ISK", "ITL", "JPY",
                                 "KMF", "KRW", "LUF", "MGF", "PTE", "PYG", "RWF", "TPE", "TRL", "UGX", "VND", "VUV",
                                 "XAF", "XOF", "XPF"]
        let three: Set<String> = ["BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND"]
        let none: Set<String> = ["XAG", "XAU", "XBA", "XBB", "XBC", "XBD", "XDR", "XPD", "XPT", "XTS", "XXX"]
        if zero.contains(code) { return 0 }
        if three.contains(code) { return 3 }
        if none.contains(code) { return -1 }
        if code == "CLF" { return 4 }
        return 2
    }

    /// Java `Currency.getSymbol()` as Ramus used it: EUR in Locale.UK, USD in Locale.US, other
    /// codes in the default locale (Java returned the code itself for foreign currencies).
    public static func symbol(_ code: String, language: WorkspaceLanguage) -> String {
        switch code {
        case "EUR": return "\u{20AC}"
        case "USD": return "$"
        case "RUB", "RUR": return language == .ru ? "\u{0440}\u{0443}\u{0431}." : code
        case "UAH": return language == .uk ? "\u{0433}\u{0440}\u{043D}." : code
        default: return code
        }
    }

    /// `CurrencyAttributePlugin.currentcyFormat`: the default (no code) currency format.
    public static func defaultFormat(language: WorkspaceLanguage) -> JavaDecimalFormat {
        switch language {
        case .uk:
            var f = JavaDecimalFormat(pattern: "###,###.## \u{0433}\u{0440}\u{043D}'.'", symbols: .ramusFix(.uk))
            f.decimalSeparatorAlwaysShown = false
            return f
        case .ru:
            return JavaDecimalFormat(pattern: "#,##0.00 '\u{0440}\u{0443}\u{0431}.'", symbols: .javaDefault(.ru))
        case .en:
            return JavaDecimalFormat(pattern: "$#,##0.00", symbols: .javaDefault(.en))
        }
    }

    /// The renderer format built for an attribute whose property sets currency `code`.
    public static func format(code: String, language: WorkspaceLanguage) -> JavaDecimalFormat {
        var format: JavaDecimalFormat
        if code == "UAH" && language == .uk {
            format = JavaDecimalFormat(pattern: "###,###.## \u{0433}\u{0440}\u{043D}'.'", symbols: .javaDefault(.uk))
        } else {
            var s = ""
            for c in symbol(code, language: language) {
                switch c {
                case ".": s += "'.'"
                case ",": s += "','"
                case "#": s += "'#'"
                default: s.append(c)
                }
            }
            let b = "###,###"
            var e = ".##"
            let digits = defaultFractionDigits(code)
            if digits > 0 { e = "." + String(repeating: "#", count: digits) } else { e = "" }
            let symbolLength = symbol(code, language: language).count
            let pattern = symbolLength == 1 ? s + " " + b + e : b + e + " " + s
            format = JavaDecimalFormat(pattern: pattern, symbols: .javaDefault(language))
        }
        if language == .uk {
            format.decimalSeparatorAlwaysShown = false
            format.symbols = .ramusFix(.uk)
        }
        return format
    }
}

/// Date formats of the attribute editors.
public enum RamusDateFormat {
    /// `DateAttributePlugin.DATE_INSTANCE` with `Metadata.CORPORATE` (true in the shipped build):
    /// `dd.MM.yyyy`, used by Date cells and Price start dates.
    public static func dateFormatter(language: WorkspaceLanguage) -> DateFormatter {
        let f = DateFormatter()
        f.locale = language.locale
        f.dateFormat = "dd.MM.yyyy"
        return f
    }

    /// `FileAttributePlugin.DATE_INSTANCE` (`DateFormat.getDateTimeInstance(MEDIUM, SHORT)`).
    public static func dateTimeFormatter(language: WorkspaceLanguage) -> DateFormatter {
        let f = DateFormatter()
        f.locale = language.locale
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }

    /// Parses dates typed as `dd.MM.yyyy`, `d.M.yy`, ISO `yyyy-MM-dd` or the medium locale style.
    public static func parse(_ text: String, language: WorkspaceLanguage) -> Date? {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for pattern in ["dd.MM.yyyy", "d.M.yyyy", "d.M.yy", "yyyy-MM-dd", "dd/MM/yyyy", "MM/dd/yyyy"] {
            let f = DateFormatter()
            f.locale = language.locale
            f.dateFormat = pattern
            f.isLenient = false
            if let d = f.date(from: s) { return d }
        }
        let f = DateFormatter()
        f.locale = language.locale
        f.dateStyle = .medium
        return f.date(from: s)
    }
}
