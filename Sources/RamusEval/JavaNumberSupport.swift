// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Java-compatible numeric helpers used by the formula engine: exact decimal expansion of doubles
// (java.math.BigDecimal(double).toPlainString()), Java Double.toString(), Java narrowing casts,
// and the locale fix-ups of com.ramussoft.localefix.DecimalFormatWithFix.

import Foundation

// MARK: - Java primitive casts

enum JavaCast {
    /// Java `(long) d`.
    static func long(_ d: Double) -> Int64 {
        if d.isNaN { return 0 }
        if d >= 9_223_372_036_854_775_807.0 { return Int64.max }
        if d <= -9_223_372_036_854_775_808.0 { return Int64.min }
        return Int64(d.rounded(.towardZero))
    }

    /// Java `(int) d`.
    static func int(_ d: Double) -> Int32 {
        if d.isNaN { return 0 }
        if d >= 2_147_483_647.0 { return Int32.max }
        if d <= -2_147_483_648.0 { return Int32.min }
        return Int32(d.rounded(.towardZero))
    }

    /// Java `(int) l` (two's complement truncation).
    static func int(_ l: Int64) -> Int32 { Int32(truncatingIfNeeded: l) }
}

// MARK: - Exact decimal expansion of a double

/// Minimal unsigned big integer in base 1e9, enough for expanding doubles exactly.
struct DecimalBigUInt {
    private(set) var limbs: [UInt32] // little-endian, base 1_000_000_000
    private static let base: UInt64 = 1_000_000_000

    init(_ v: UInt64) {
        limbs = []
        var v = v
        repeat {
            limbs.append(UInt32(v % Self.base))
            v /= Self.base
        } while v > 0
    }

    mutating func multiply(by m: UInt32) {
        var carry: UInt64 = 0
        for i in 0..<limbs.count {
            let p = UInt64(limbs[i]) * UInt64(m) + carry
            limbs[i] = UInt32(p % Self.base)
            carry = p / Self.base
        }
        while carry > 0 {
            limbs.append(UInt32(carry % Self.base))
            carry /= Self.base
        }
    }

    var decimalString: String {
        var s = String(limbs.last!)
        for limb in limbs.dropLast().reversed() {
            let part = String(limb)
            s += String(repeating: "0", count: 9 - part.count) + part
        }
        return s
    }
}

enum ExactDecimal {
    /// Exact decimal digits of a finite, non-negative double: integer part and fraction part
    /// (fraction has no trailing zeros, may be empty).
    static func expand(_ d: Double) -> (integer: String, fraction: String) {
        precondition(d.isFinite && d >= 0)
        if d == 0 { return ("0", "") }
        var significand: UInt64
        var exponent: Int
        if d.exponentBitPattern == 0 {
            significand = d.significandBitPattern
            exponent = -1074
        } else {
            significand = d.significandBitPattern | (1 << 52)
            exponent = Int(d.exponentBitPattern) - 1075
        }
        while significand & 1 == 0 {
            significand >>= 1
            exponent += 1
        }
        var big = DecimalBigUInt(significand)
        if exponent >= 0 {
            var e = exponent
            while e > 0 {
                let step = min(e, 29)
                big.multiply(by: UInt32(1) << UInt32(step))
                e -= step
            }
            return (big.decimalString, "")
        }
        let k = -exponent
        var e = k
        while e > 0 {
            let step = min(e, 13)
            var p: UInt32 = 1
            for _ in 0..<step { p *= 5 }
            big.multiply(by: p)
            e -= step
        }
        var digits = big.decimalString
        if digits.count <= k {
            digits = String(repeating: "0", count: k - digits.count + 1) + digits
        }
        let splitIndex = digits.index(digits.endIndex, offsetBy: -k)
        let integer = String(digits[..<splitIndex])
        var fraction = Substring(digits[splitIndex...])
        while fraction.last == "0" { fraction = fraction.dropLast() }
        return (integer, String(fraction))
    }

    /// `new java.math.BigDecimal(d).toPlainString()` for finite d.
    static func bigDecimalPlainString(_ d: Double) -> String {
        let negative = d < 0
        let (i, f) = expand(abs(d))
        return (negative ? "-" : "") + i + (f.isEmpty ? "" : "." + f)
    }
}

// MARK: - Java Double.toString

enum JavaDouble {
    /// Shortest round-trip decimal digits: value = 0.d1d2d3... * 10^pointPosition.
    static func shortestDigits(_ d: Double) -> (digits: [Character], pointPosition: Int) {
        let text = "\(abs(d))" // Swift prints the shortest round-trip representation
        var mantissa = Substring(text)
        var exp10 = 0
        if let e = text.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            mantissa = text[..<e]
            exp10 = Int(text[text.index(after: e)...]) ?? 0
        }
        var intPart = mantissa
        var fracPart: Substring = ""
        if let dot = mantissa.firstIndex(of: ".") {
            intPart = mantissa[..<dot]
            fracPart = mantissa[mantissa.index(after: dot)...]
        }
        var digits = Array(intPart) + Array(fracPart)
        var point = intPart.count + exp10
        while let first = digits.first, first == "0", digits.count > 1 {
            digits.removeFirst()
            point -= 1
        }
        while let last = digits.last, last == "0", digits.count > 1 { digits.removeLast() }
        if digits.count == 1 && d.exponentBitPattern == 0 && d != 0 {
            // Java (JDK 19+) renders at least two digits, choosing the 2-digit decimal closest
            // to the value when it still round-trips (e.g. Double.MIN_VALUE -> 4.9E-324).
            if let two = closestTwoDigits(abs(d)) { return two }
        }
        return (digits, point)
    }

    private static func closestTwoDigits(_ a: Double) -> (digits: [Character], pointPosition: Int)? {
        let (i, f) = ExactDecimal.expand(a)
        var all = Array(i == "0" ? "" : i) + Array(f)
        var point = i == "0" ? 0 : i.count
        while all.first == "0" { all.removeFirst(); point -= 1 }
        guard all.count >= 2 else { return nil }
        var two = Array(all[0..<2])
        let rest = all.count > 2 ? Array(all[2...]) : []
        if let r = rest.first, r > "5" || (r == "5" && rest.dropFirst().contains { $0 != "0" }) || (r == "5" && two[1].wholeNumberValue! % 2 == 1) {
            if two[1] == "9" {
                if two[0] == "9" { return nil }
                two = [Character(String(two[0].wholeNumberValue! + 1)), "0"]
            } else {
                two[1] = Character(String(two[1].wholeNumberValue! + 1))
            }
        }
        let text = "0." + String(two) + "e" + String(point)
        guard let back = Double(text), back == a else { return nil }
        var digits = two
        if digits[1] == "0" { digits.removeLast() }
        return (digits, point)
    }

    /// Java `Double.toString(d)`.
    static func toString(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
        if d == 0 { return d.sign == .minus ? "-0.0" : "0.0" }
        let sign = d < 0 ? "-" : ""
        let a = abs(d)
        let (digits, point) = shortestDigits(a)
        if a >= 1e-3 && a < 1e7 {
            if point <= 0 {
                return sign + "0." + String(repeating: "0", count: -point) + String(digits)
            }
            var intDigits = ""
            var fracDigits = ""
            for (i, c) in digits.enumerated() {
                if i < point { intDigits.append(c) } else { fracDigits.append(c) }
            }
            if digits.count < point { intDigits += String(repeating: "0", count: point - digits.count) }
            if fracDigits.isEmpty { fracDigits = "0" }
            return sign + intDigits + "." + fracDigits
        }
        let rest = digits.count > 1 ? String(digits.dropFirst()) : "0"
        return sign + String(digits[0]) + "." + rest + "E" + String(point - 1)
    }
}
