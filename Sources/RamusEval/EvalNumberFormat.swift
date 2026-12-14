// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.localefix.DecimalFormatWithFix as used by com.ramussoft.eval.Eval.format:
// a java.text.DecimalFormat with the default pattern "#,##0.###" (HALF_EVEN), whose double
// formatting is overridden to keep ~3 significant fraction digits, and whose parse() evaluates
// the text as a formula.

import Foundation

public struct EvalNumberFormat: Sendable, Equatable {
    public var groupingSeparator: Character
    public var decimalSeparator: Character

    public init(groupingSeparator: Character, decimalSeparator: Character) {
        self.groupingSeparator = groupingSeparator
        self.decimalSeparator = decimalSeparator
    }

    /// Symbols of java.util.Locale.US.
    public static let english = EvalNumberFormat(groupingSeparator: ",", decimalSeparator: ".")
    /// Symbols forced by DecimalFormatWithFix for "ru" and "uk" (grouping is an ASCII space).
    public static let russian = EvalNumberFormat(groupingSeparator: " ", decimalSeparator: ",")

    /// Equivalent of `new DecimalFormatWithFix()` for the given locale.
    public static func forLocale(_ locale: Locale) -> EvalNumberFormat {
        let lang = locale.language.languageCode?.identifier ?? ""
        if lang == "ru" || lang == "uk" { return .russian }
        let g = locale.groupingSeparator?.first ?? ","
        let d = locale.decimalSeparator?.first ?? "."
        return EvalNumberFormat(groupingSeparator: g, decimalSeparator: d)
    }

    // MARK: format

    /// `format.format(Long/Integer)`: DecimalFormat "#,##0".
    public func format(_ value: Int64) -> String {
        let negative = value < 0
        let magnitude = String(value.magnitude)
        return (negative ? "-" : "") + group(magnitude)
    }

    /// `format.format(Double)` — DecimalFormatWithFix.format(double, ...).
    public func format(_ number: Double) throws -> String {
        if number <= 0 {
            return standardFormat(number)
        }
        if number.isNaN || number.isInfinite {
            // new BigDecimal(NaN/Infinity) throws NumberFormatException("Infinite or NaN").
            throw EvalError(.numberFormat, "Infinite or NaN")
        }
        let res = ExactDecimal.bigDecimalPlainString(number)
        let g = groupingSeparator
        let d = decimalSeparator
        let chars = Array(res)
        guard let index = chars.firstIndex(of: ".") else {
            return standardFormat(number)
        }
        var result: [Character] = [] // positive prefix is ""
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
                        var sb: [Character] = []
                        var check = true
                        for k in stride(from: result.count - 1, through: 0, by: -1) {
                            var n = result[k]
                            if check {
                                if n >= "0" && n <= "8" {
                                    n = Character(Unicode.Scalar(n.unicodeScalars.first!.value + 1)!)
                                    check = false
                                } else if n == "9" {
                                    n = "0"
                                }
                            }
                            sb.append(n)
                        }
                        result = sb.reversed()
                    }
                    break
                }
            }
            let c = chars[i]
            if c == "." {
                result.append(d)
            } else {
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
                if (c == "0" || c == d) && result.count > 1 {
                    result.remove(at: k)
                } else {
                    break
                }
                k -= 1
            }
            let s = String(result)
            if s == "-0" { return standardFormat(number) }
            return s
        }
        return standardFormat(number)
    }

    /// Plain java.text.DecimalFormat("#,##0.###").format(double), HALF_EVEN. Like
    /// java.text.DigitList it rounds the shortest round-trip digits of the double (so at most
    /// 17 significant digits are ever shown), using the exactness flags to break ties.
    public func standardFormat(_ number: Double) -> String {
        if number.isNaN { return "NaN" }
        let negative = number < 0 || (number == 0 && number.sign == .minus)
        let sign = negative ? "-" : ""
        if number.isInfinite { return sign + "∞" }
        let maxFraction = 3
        var digits: [Character] = []
        var decimalAt = 0
        if number != 0 {
            let a = abs(number)
            let shortest = JavaDouble.shortestDigits(a)
            digits = shortest.digits
            decimalAt = shortest.pointPosition
            let (alreadyRounded, exact) = EvalNumberFormat.roundingFlags(a, digits, decimalAt)
            if -decimalAt > maxFraction {
                digits = []
            } else if -decimalAt == maxFraction {
                // Observed JDK behaviour (DecimalFormat.format(double, StringBuffer, ...)): a lone
                // digit 5 at this position (e.g. 5.0E-4) is treated as an exact tie -> rounds to 0.
                let loneFive = digits == ["5"]
                if !loneFive && EvalNumberFormat.shouldRoundUp(digits, 0, alreadyRounded, exact) {
                    digits = ["1"]
                    decimalAt += 1
                } else {
                    digits = []
                }
            } else {
                let keep = decimalAt + maxFraction
                if keep < digits.count {
                    if EvalNumberFormat.shouldRoundUp(digits, keep, alreadyRounded, exact) {
                        var m = keep
                        while true {
                            m -= 1
                            if m < 0 {
                                digits[0] = "1"
                                decimalAt += 1
                                m = 0
                                break
                            }
                            let v = digits[m].wholeNumberValue! + 1
                            if v <= 9 {
                                digits[m] = Character(String(v))
                                break
                            }
                            digits[m] = "0"
                        }
                        digits = Array(digits[0...m])
                    } else {
                        digits = Array(digits[0..<keep])
                    }
                }
            }
            while digits.last == "0" { digits.removeLast() }
        }
        var intDigits = ""
        var frac = ""
        if digits.isEmpty {
            intDigits = "0"
        } else if decimalAt <= 0 {
            intDigits = "0"
            frac = String(repeating: "0", count: -decimalAt) + String(digits)
        } else {
            for (i, c) in digits.enumerated() {
                if i < decimalAt { intDigits.append(c) } else { frac.append(c) }
            }
            if digits.count < decimalAt { intDigits += String(repeating: "0", count: decimalAt - digits.count) }
        }
        var s = sign + group(intDigits)
        if !frac.isEmpty { s += String(decimalSeparator) + frac }
        return s
    }

    /// FloatingDecimal flags: did the shortest digits round the exact value up, and are they exact.
    static func roundingFlags(_ a: Double, _ digits: [Character], _ decimalAt: Int) -> (roundedUp: Bool, exact: Bool) {
        let (intPart, fracPart) = ExactDecimal.expand(a)
        // exact value as digit string aligned to the same decimalAt
        var exactDigits = Array(intPart == "0" ? "" : intPart) + Array(fracPart)
        var exactAt = intPart == "0" ? 0 : intPart.count
        while exactDigits.first == "0" {
            exactDigits.removeFirst()
            exactAt -= 1
        }
        guard exactAt == decimalAt else { return (decimalAt > exactAt, false) }
        let n = max(exactDigits.count, digits.count)
        for i in 0..<n {
            let s = i < digits.count ? digits[i] : "0"
            let e = i < exactDigits.count ? exactDigits[i] : "0"
            if s != e { return (s > e, false) }
        }
        return (false, true)
    }

    /// java.text.DigitList.shouldRoundUp for RoundingMode.HALF_EVEN.
    static func shouldRoundUp(_ digits: [Character], _ maximumDigits: Int, _ alreadyRounded: Bool, _ exact: Bool) -> Bool {
        guard maximumDigits < digits.count else { return false }
        let d = digits[maximumDigits]
        if d > "5" { return true }
        if d == "5" {
            if maximumDigits == digits.count - 1 {
                if alreadyRounded { return false }
                if !exact { return true }
                return maximumDigits > 0 && digits[maximumDigits - 1].wholeNumberValue! % 2 != 0
            }
            for i in (maximumDigits + 1)..<digits.count where digits[i] != "0" { return true }
        }
        return false
    }

    private func group(_ digits: String) -> String {
        let chars = Array(digits)
        var out = ""
        for (i, c) in chars.enumerated() {
            if i > 0 && (chars.count - i) % 3 == 0 { out.append(groupingSeparator) }
            out.append(c)
        }
        return out
    }

    // MARK: parse

    /// `DecimalFormatWithFix.parseNative` = java.text.DecimalFormat.parse(String): parses the longest
    /// numeric prefix (grouping separators accepted in the integer part).
    public func parseNative(_ text: String) throws -> Double {
        var digits = ""
        var sawDigit = false
        var sawDecimal = false
        for ch in text {
            if ch.unicodeScalars.count == 1,
               ch.unicodeScalars.first!.properties.generalCategory == .decimalNumber,
               let v = ch.wholeNumberValue {
                digits.append(Character(String(v)))
                sawDigit = true
            } else if ch == decimalSeparator {
                if sawDecimal { break }
                sawDecimal = true
                digits.append(".")
            } else if ch == groupingSeparator {
                if sawDecimal { break }
                continue
            } else {
                break
            }
        }
        guard sawDigit else {
            throw EvalError(.parse, "java.text.ParseException: Unparseable number: \"\(text)\"")
        }
        if digits.hasSuffix(".") { digits.removeLast() }
        if digits.hasPrefix(".") { digits = "0" + digits }
        return Double(digits) ?? 0
    }

    /// `DecimalFormatWithFix.parse(String)`: strips a leading "=" and evaluates the text as a formula,
    /// returning `numberValue()` of the result.
    public func parse(_ source: String) throws -> EValue {
        var s = source
        if s.hasPrefix("=") { s.removeFirst() }
        let eval = try Eval(s)
        guard let result = try eval.calculateOptional() else {
            throw EvalError(.nullPointer, nil)
        }
        return try result.numberValue()
    }
}

/// Date formatting of `Eval.dateFormat` (java.text.DateFormat.getDateInstance(DateFormat.SHORT)).
public final class EvalDateFormat: @unchecked Sendable {
    private let formatter: DateFormatter
    private let lock = NSLock()

    public init(locale: Locale = .current, timeZone: TimeZone = .current) {
        formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .short
        formatter.timeStyle = .none
        formatter.isLenient = true
    }

    public func format(_ date: Date) -> String {
        lock.lock(); defer { lock.unlock() }
        return formatter.string(from: date)
    }

    public func parse(_ text: String) throws -> Date {
        lock.lock(); defer { lock.unlock() }
        if let d = formatter.date(from: text) { return d }
        throw EvalError(.parse, "java.text.ParseException: Unparseable date: \"\(text)\"")
    }
}
