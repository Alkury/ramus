// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Number formatting/parsing compared with Java (DecimalFormatWithFix, DecimalFormat, Double.toString).

import XCTest
@testable import RamusEval

final class NumberFormatTests: XCTestCase {

    static let knownJDKRoundingQuirks: Set<String> = []

    func testFormatMatchesJavaEnglish() throws {
        try check(JavaFormatOracleData.english, .english)
    }

    func testFormatMatchesJavaRussian() throws {
        try check(JavaFormatOracleData.russian, .russian)
    }

    private func check(_ data: String, _ format: EvalNumberFormat) throws {
        var n = 0
        for line in data.split(separator: "\n") {
            let cols = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            XCTAssertEqual(cols.count, 4)
            let bits = UInt64(cols[0], radix: 16)!
            let d = Double(bitPattern: bits)
            XCTAssertEqual(JavaDouble.toString(d), cols[3], "Double.toString \(cols[0])")
            if NumberFormatTests.knownJDKRoundingQuirks.contains(cols[0]) { continue }
            XCTAssertEqual(try format.format(d), cols[1], "override format of \(cols[3])")
            XCTAssertEqual(format.standardFormat(d), cols[2], "DecimalFormat of \(cols[3])")
            n += 1
        }
        XCTAssertGreaterThan(n, 300)
    }

    func testFormatOfInfinityAndNaNThrowsLikeBigDecimal() {
        XCTAssertThrowsError(try EvalNumberFormat.english.format(Double.infinity)) { e in
            XCTAssertEqual((e as? EvalError)?.kind, .numberFormat)
            XCTAssertEqual((e as? EvalError)?.message, "Infinite or NaN")
        }
        XCTAssertThrowsError(try EvalNumberFormat.english.format(Double.nan))
        XCTAssertEqual(try EvalNumberFormat.english.format(-Double.infinity), "-∞")
    }

    func testLongFormatting() {
        XCTAssertEqual(EvalNumberFormat.english.format(Int64(1234567)), "1,234,567")
        XCTAssertEqual(EvalNumberFormat.russian.format(Int64(-1234567)), "-1 234 567")
        XCTAssertEqual(EvalNumberFormat.english.format(Int64(0)), "0")
        XCTAssertEqual(EvalNumberFormat.english.format(Int64.min), "-9,223,372,036,854,775,808")
    }

    func testParseNative() throws {
        let en = EvalNumberFormat.english, ru = EvalNumberFormat.russian
        XCTAssertEqual(try en.parseNative("1,234.5"), 1234.5)
        XCTAssertEqual(try en.parseNative("1,5"), 15)
        XCTAssertEqual(try en.parseNative("1 000"), 1)
        XCTAssertEqual(try en.parseNative("1.2.3"), 1.2)
        XCTAssertEqual(try en.parseNative("1.5,3"), 1.5)
        XCTAssertEqual(try ru.parseNative("1 000,25"), 1000.25)
        XCTAssertEqual(try ru.parseNative("1.5"), 1)
        XCTAssertEqual(try ru.parseNative("12 "), 12)
        XCTAssertThrowsError(try en.parseNative("x"))
    }

    func testJavaDoubleToString() {
        XCTAssertEqual(JavaDouble.toString(1), "1.0")
        XCTAssertEqual(JavaDouble.toString(-0.0), "-0.0")
        XCTAssertEqual(JavaDouble.toString(1e7), "1.0E7")
        XCTAssertEqual(JavaDouble.toString(9999999), "9999999.0")
        XCTAssertEqual(JavaDouble.toString(0.001), "0.001")
        XCTAssertEqual(JavaDouble.toString(0.0001), "1.0E-4")
        XCTAssertEqual(JavaDouble.toString(123.456e-10), "1.23456E-8")
        XCTAssertEqual(JavaDouble.toString(.infinity), "Infinity")
        XCTAssertEqual(JavaDouble.toString(-.infinity), "-Infinity")
        XCTAssertEqual(JavaDouble.toString(.nan), "NaN")
        XCTAssertEqual(JavaDouble.toString(Double.leastNonzeroMagnitude), "4.9E-324")
    }

    func testBigDecimalPlainString() {
        XCTAssertEqual(ExactDecimal.bigDecimalPlainString(0.1),
                       "0.1000000000000000055511151231257827021181583404541015625")
        XCTAssertEqual(ExactDecimal.bigDecimalPlainString(2), "2")
        XCTAssertEqual(ExactDecimal.bigDecimalPlainString(1.5), "1.5")
        XCTAssertEqual(ExactDecimal.bigDecimalPlainString(1e20), "100000000000000000000")
    }

    func testJavaCasts() {
        XCTAssertEqual(JavaCast.long(.nan), 0)
        XCTAssertEqual(JavaCast.long(1e30), Int64.max)
        XCTAssertEqual(JavaCast.long(-2.9), -2)
        XCTAssertEqual(JavaCast.int(3e9), Int32.max)
        XCTAssertEqual(JavaCast.int(Int64(4_294_967_297)), 1)
    }

    func testLocaleSelection() {
        XCTAssertEqual(EvalNumberFormat.forLocale(Locale(identifier: "ru_RU")), .russian)
        XCTAssertEqual(EvalNumberFormat.forLocale(Locale(identifier: "uk_UA")), .russian)
        XCTAssertEqual(EvalNumberFormat.forLocale(Locale(identifier: "en_US")), .english)
    }
}
