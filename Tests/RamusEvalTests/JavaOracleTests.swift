// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Compares the Swift engine against results recorded from the original Java implementation
// (see JavaOracleData.swift) for ~240 formulas covering every operator, precedence level,
// built-in function, number formatting/parsing in two locales, and error paths.

import XCTest
@testable import RamusEval

final class JavaOracleTests: XCTestCase {

    override func tearDown() {
        Eval.format = .english
        Eval.collatorLocale = Locale(identifier: "en_US")
        super.tearDown()
    }

    func testEnglishLocaleMatchesJava() {
        Eval.format = .english
        Eval.collatorLocale = Locale(identifier: "en_US")
        check(JavaOracleData.english)
    }

    func testRussianLocaleMatchesJava() {
        Eval.format = .russian
        Eval.collatorLocale = Locale(identifier: "ru_RU")
        check(JavaOracleData.russian)
    }

    private func check(_ data: String, file: StaticString = #filePath, line: UInt = #line) {
        var count = 0
        for expectedLine in data.split(separator: "\n", omittingEmptySubsequences: true) {
            let expected = String(expectedLine)
            let formula = String(expected.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)[0])
            let actual = render(formula)
            if JavaOracleTests.libmDependent.contains(formula) {
                // java.lang.Math transcendental results may differ from Apple libm by 1 ulp;
                // compare everything except the raw double.
                XCTAssertEqual(maskRes(normalize(actual)), maskRes(normalize(expected)), "formula: \(formula)", file: file, line: line)
            } else {
                XCTAssertEqual(normalize(actual), normalize(expected), "formula: \(formula)", file: file, line: line)
            }
            count += 1
        }
        XCTAssertGreaterThan(count, 200)
    }

    static let libmDependent: Set<String> = ["EXP(1)"]

    private func maskRes(_ s: String) -> String {
        s.split(separator: "\t").filter { !$0.hasPrefix("RES=") }.joined(separator: "\t")
    }

    /// Same report the Java oracle printed.
    private func render(_ formula: String) -> String {
        var out = formula + "\t"
        do {
            let e = try Eval(formula)
            out += "TEXT="
            do { out += try e.formulaText() } catch { out += "TEXT!" + javaClass(error) }
            out += "\tVALUES=[" + e.getValues().joined(separator: ", ") + "]"
            out += "\tFUNCS=[" + e.getFunctions().joined(separator: ", ") + "]"
            guard let res = try e.calculateOptional() else {
                out += "\tRES=javanull"
                return out
            }
            out += "\tRES=" + describe(res.value) + (res.isBoolean ? "(bool)" : "")
            out += "\tSTR="
            do { out += try res.stringValue() } catch { out += "\tSTR!" + javaError(error) }
        } catch {
            out += "ERR=" + javaError(error)
        }
        return out
    }

    private func describe(_ v: EValue) -> String {
        switch v {
        case .null: return "null"
        case .double(let d): return "Double:" + JavaDouble.toString(d)
        case .long(let l): return "Long:\(l)"
        case .int(let i): return "Integer:\(i)"
        case .string(let s): return "String:" + s
        case .date(let d): return "Date:\(d)"
        case .object(let o): return "Object:\(o)"
        }
    }

    private func javaClass(_ error: Error) -> String {
        guard let e = error as? EvalError else { return "\(error)" }
        switch e.kind {
        case .nullPointer: return "NullPointerException"
        case .classCast: return "ClassCastException"
        case .indexOutOfBounds: return "StringIndexOutOfBoundsException"
        case .numberFormat: return "NumberFormatException"
        case .runtime, .parse, .functionInvocation: return "RuntimeException"
        }
    }

    private func javaError(_ error: Error) -> String {
        javaClass(error) + ":" + ((error as? EvalError)?.message ?? "null")
    }

    /// Masks message differences between Java 8 (the target) and the JDK 24 used to record:
    /// helpful NullPointerException texts, ClassCast and index-out-of-bounds wording.
    private func normalize(_ line: String) -> String {
        var s = line
        for cls in ["NullPointerException", "ClassCastException", "StringIndexOutOfBoundsException"] {
            while let r = s.range(of: cls + ":") {
                // drop the message up to the next tab (or end of line)
                let rest = s[r.upperBound...]
                let end = rest.firstIndex(of: "\t") ?? s.endIndex
                s.replaceSubrange(r.lowerBound..<end, with: cls)
            }
        }
        s = s.replacingOccurrences(of: "java.lang.NullPointerException: Cannot invoke \"java.lang.Class.getConstructor(java.lang.Class[])\" because \"<local3>\" is null",
                                   with: "java.lang.NullPointerException")
        return s
    }
}
