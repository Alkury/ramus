// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Language-level tests: variables, functions, renaming, value classes and coercions, errors.
// (The Java project had no unit tests for com.ramussoft.eval; JavaOracleTests holds the
// differential tests against the original implementation.)

import XCTest
@testable import RamusEval

final class EvalLanguageTests: XCTestCase {

    override func setUp() {
        super.setUp()
        Eval.format = .english
        Eval.collatorLocale = Locale(identifier: "en_US")
        Eval.dateFormat = EvalDateFormat(locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "UTC")!)
    }

    private func eval(_ f: String, _ bind: [String: Any?] = [:]) throws -> EObject {
        let e = try Eval(f)
        for (k, v) in bind { e.setValue(k, EObject(any: v)) }
        return try e.calculate()
    }

    private func double(_ f: String, _ bind: [String: Any?] = [:]) throws -> Double {
        let r = try eval(f, bind)
        guard case .double(let d) = r.value else { XCTFail("not a double: \(r.value)"); return .nan }
        return d
    }

    private func int(_ f: String, _ bind: [String: Any?] = [:]) throws -> Int32 {
        let r = try eval(f, bind)
        guard case .int(let i) = r.value else { XCTFail("not an Integer: \(r.value)"); return -99 }
        return i
    }

    // MARK: operators and precedence

    func testArithmeticOperators() throws {
        XCTAssertEqual(try double("7+2"), 9)
        XCTAssertEqual(try double("7-2"), 5)
        XCTAssertEqual(try double("7*2"), 14)
        XCTAssertEqual(try double("7/2"), 3.5)
        XCTAssertEqual(try double("2^0.5"), 2.0.squareRoot())
        XCTAssertEqual(try double("1-2-3-4"), -8)
        XCTAssertEqual(try double("64/4/2"), 8)
        XCTAssertEqual(try double("2^3^2"), 64, "^ is left associative")
    }

    func testPrecedenceLevels() throws {
        XCTAssertEqual(try double("1+2*3^2"), 19)
        XCTAssertEqual(try double("(1+2)*3"), 9)
        XCTAssertEqual(try int("1+1=2"), 1, "= binds weaker than +")
        XCTAssertEqual(try int("1=1&2=2"), 1, "& weaker than =")
        XCTAssertEqual(try int("1|0&0"), 1, "| weaker than &")
        XCTAssertEqual(try int("(!0)&0"), 0)
        XCTAssertEqual(try int("!0&0"), 1, "a leading unary operator applies to the reduced rest (Java quirk)")
        XCTAssertEqual(try eval("1=1?'y':'n'").stringValue(), "y", "?: weakest")
        XCTAssertEqual(try double("-1+2"), -3, "a leading unary minus applies to the whole level (Java quirk)")
    }

    func testComparisonOperatorsAndAliases() throws {
        XCTAssertEqual(try int("2>1"), 1)
        XCTAssertEqual(try int("2<1"), 0)
        XCTAssertEqual(try int("2>=2"), 1)
        XCTAssertEqual(try int("2=>3"), 0)
        XCTAssertEqual(try int("2<=2"), 1)
        XCTAssertEqual(try int("2=<1"), 0)
        XCTAssertEqual(try int("2!=2"), 0)
        XCTAssertEqual(try int("2<>3"), 1)
        XCTAssertEqual(try Eval("1=<2").formulaText(), "1<=2")
        XCTAssertEqual(try Eval("1<>2").formulaText(), "1!=2")
        XCTAssertEqual(try Eval("1=>2").formulaText(), "1>=2")
    }

    func testEqualityIsClassSensitiveLikeJavaEquals() throws {
        XCTAssertEqual(try int("A=1", ["A": 1.0]), 1)
        XCTAssertEqual(try int("A=1", ["A": Int64(1)]), 0, "Long(1).equals(Double(1.0)) is false")
        XCTAssertEqual(try int("(1=1)=1"), 0, "Integer vs Double")
        XCTAssertEqual(try int("A=B", ["A": "x", "B": "x"]), 1)
        XCTAssertEqual(try int("A=B", ["A": "e\u{301}", "B": "\u{e9}"]), 0, "String.equals is UTF-16 exact")
        XCTAssertEqual(try int("A=NULL", ["A": nil]), 1)
        XCTAssertEqual(try int("A=NULL", ["A": ""]), 0)
    }

    func testOrderingOfMixedClassesThrowsClassCast() {
        XCTAssertThrowsError(try eval("A<1", ["A": Int64(1)])) { e in
            XCTAssertEqual((e as? EvalError)?.kind, .classCast)
            XCTAssertEqual((e as? EvalError)?.message, "java.lang.Double cannot be cast to java.lang.Long")
        }
    }

    func testDatesCompareAndConvert() throws {
        let d1 = Date(timeIntervalSince1970: 1000), d2 = Date(timeIntervalSince1970: 2000)
        XCTAssertEqual(try int("A<B", ["A": d1, "B": d2]), 1)
        XCTAssertEqual(try int("A=B", ["A": d1, "B": Date(timeIntervalSince1970: 1000)]), 1)
        let n = try EObject(.double(86_400_000)).dateValue()
        XCTAssertEqual(n, Date(timeIntervalSince1970: 86400))
        XCTAssertEqual(try EObject(.date(Date(timeIntervalSince1970: 0))).stringValue(), "1/1/70")
        XCTAssertThrowsError(try EObject(.string("nope")).dateValue())
    }

    func testStringsConcatenateAndCompareWithCollator() throws {
        XCTAssertEqual(try eval("'a'+1+2").stringValue(), "a12")
        XCTAssertEqual(try eval("1+2+'a'").stringValue(), "3a", "left fold: 1+2 first")
        XCTAssertEqual(try int("'a'<'B'"), 1, "collator, not code point order")
        XCTAssertEqual(try double("'3'*'4'"), 12, "strings are evaluated as formulas when used as numbers")
    }

    func testLogicalOperatorsUseLongTruth() throws {
        XCTAssertEqual(try int("0.9&1"), 0, "(long)0.9 == 0")
        XCTAssertEqual(try int("'x'|0"), 1)
        XCTAssertEqual(try int("!NULL"), 1)
        XCTAssertEqual(try int("!'x'"), 0)
    }

    func testQuestionColonUsesBooleanFalseMarker() throws {
        let r = try eval("0?5")
        XCTAssertTrue(r.isBoolean)
        XCTAssertEqual(try r.longValue(), 0)
        XCTAssertEqual(try double("0?5:6"), 6)
        XCTAssertEqual(try double("1?5:6"), 5)
        XCTAssertEqual(try double("A:7", ["A": 3.0]), 3, "':' only replaces Boolean.FALSE")
        XCTAssertEqual(try double("A:7", ["A": false]), 7)
        XCTAssertEqual(try double("0?1:0?2:3"), 3)
    }

    func testAllOperandsAreEvaluated() {
        // no short-circuit: the unused branch still fails
        XCTAssertThrowsError(try eval("1?2:FOO(1)"))
    }

    // MARK: lexer

    func testIdentifiersMayContainSpacesAndDots() throws {
        let e = try Eval("[Unit price]*Qty+a.b c")
        XCTAssertEqual(e.getValues(), ["[Unit price]", "Qty", "a.b c"])
        XCTAssertEqual(try Eval("x  ").getValues(), ["x  "])
    }

    func testStringLiterals() throws {
        XCTAssertEqual(try eval("'it\\'s'").stringValue(), "it's")
        XCTAssertEqual(try Eval("'it\\'s'").formulaText(), "'it's'", "toString does not re-escape (Java)")
        XCTAssertEqual(try eval("\"a\\\"b\"").stringValue(), "a\\\"b", "double-quoted text is raw")
        XCTAssertEqual(try eval("\"n=#{N}!\"", ["N": 2.5]).stringValue(), "n=2.5!")
        XCTAssertEqual(try eval("\"#{X}\"").stringValue(), "", "unbound interpolation is empty")
    }

    func testInterpolationVariablesBelongToRootEval() throws {
        let e = try Eval("\"#{A}-#{B+A}\"+C")
        XCTAssertEqual(e.getValues(), ["A", "B", "C"])
        e.setValue("A", EObject(.string("x")))
        e.setValue("B", EObject(.string("y")))
        e.setValue("C", EObject(.string("!")))
        XCTAssertEqual(try e.calculate().stringValue(), "x-yx!")
    }

    func testConstants() throws {
        XCTAssertEqual(try double("PI"), Double.pi)
        XCTAssertEqual(try double("EXP"), M_E)
        XCTAssertTrue(try eval("NULL").value.isNull)
        XCTAssertEqual(try Eval("PI+EXP+NULL+X").getValues(), ["X"])
    }

    func testNumbersUseLocaleFormat() throws {
        XCTAssertEqual(try double("1,000.5"), 1000.5)
        Eval.format = .russian
        XCTAssertEqual(try double("1 000,5"), 1000.5)
        XCTAssertEqual(try eval("1/4").stringValue(), "0,25")
    }

    // MARK: variables & renaming

    func testSetValueBindsAllOccurrences() throws {
        let e = try Eval("A*A+B")
        XCTAssertEqual(e.getValues(), ["A", "B"])
        XCTAssertEqual(e.getValueHolders().count, 3)
        e.setValue("A", EObject(.double(3)))
        e.setValue("B", EObject(.double(1)))
        XCTAssertEqual(try e.calculate().doubleValue(), 10)
        XCTAssertTrue(e.isValuePresent("B"))
        XCTAssertFalse(e.isValuePresent("C"))
    }

    func testUnboundVariable() throws {
        XCTAssertNil(try Eval("A").calculateOptional(), "Java returned a null EObject")
        XCTAssertThrowsError(try Eval("A+1").calculate()) { XCTAssertEqual(($0 as? EvalError)?.kind, .nullPointer) }
        let e = try Eval("A+1")
        e.fillEmpty()
        XCTAssertEqual(try e.calculate().doubleValue(), 1)
    }

    func testRenamingAndToString() throws {
        let e = try Eval("[Price]*(1+[Tax])")
        e.setValueNewName("[Price]", "A12")
        XCTAssertEqual(e.getValues(), ["A12", "[Tax]"])
        let changed = e.replaceValueNames { $0 == "[Tax]" ? "E5A7" : nil }
        XCTAssertTrue(changed)
        XCTAssertFalse(e.replaceValueNames { _ in nil })
        XCTAssertEqual(try e.formulaText(), "A12*(1+E5A7)")
        struct Upper: Replacementable { func newName(for o: String) -> String? { o.lowercased() } }
        XCTAssertTrue(try e.replaceValueNames(Upper()))
        XCTAssertEqual(try e.formulaText(), "a12*(1+e5a7)")
    }

    func testCustomFunctions() throws {
        let e = try Eval("TWICE(2)+twice(3)+MAX(1;2)")
        XCTAssertEqual(e.getFunctions(), ["TWICE", "twice"], "built-ins are not listed; names are case sensitive")
        let f = ClosureFunction { p in EObject(.double(try p[0]!.doubleValue() * 2)) }
        e.setFunction("TWICE", f)
        e.setFunction("twice", f)
        XCTAssertEqual(try e.calculate().doubleValue(), 4 + 6 + 2)
        e.setFunctionNewName("twice", "DOUBLE")
        XCTAssertEqual(e.getFunctions(), ["TWICE", "DOUBLE"])
        XCTAssertTrue(e.replaceFunctionNames { $0 == "DOUBLE" ? "D2" : nil })
        XCTAssertEqual(try e.formulaText(), "TWICE(2)+D2(3)+MAX(1;2)")
    }

    func testEmptyFormula() throws {
        let e = try Eval("")
        XCTAssertTrue(try e.calculate().value.isNull)
        XCTAssertThrowsError(try e.formulaText())
    }

    // MARK: built-in functions

    func testStandardFunctions() throws {
        XCTAssertEqual(try double("MAX(3;9;4)"), 9)
        XCTAssertEqual(try double("MIN(3;9;-4)"), -4)
        XCTAssertEqual(try double("NUMBER('1.234,5';',')"), 1234.5)
        XCTAssertEqual(try double("N('2^3')"), 8)
        XCTAssertEqual(try eval("STRING(2.5)").stringValue(), "2.5")
        XCTAssertEqual(try eval("S(2.5;',')").stringValue(), "2,5")
        XCTAssertEqual(try eval("STRING(0.0001;',')").stringValue(), "1,0E-4")
        XCTAssertEqual(try eval("LENGTH('abc')").value.anyValue as? Int32, 3)
        XCTAssertEqual(try eval("SUBSTRING('abcdef';2;4)").stringValue(), "cd")
        if case .date = try eval("NOW()").value {} else { XCTFail("NOW is a Date") }
    }

    func testMathFunctions() throws {
        XCTAssertEqual(try double("SQRT(9)"), 3)
        XCTAssertEqual(try double("POW(2;10)"), 1024)
        XCTAssertEqual(try double("ABS(-2)"), 2)
        XCTAssertEqual(try eval("ROUND(2.5)").value.anyValue as? Int64, 3)
        XCTAssertEqual(try eval("ROUND(-2.5)").value.anyValue as? Int64, -2)
        XCTAssertEqual(try eval("ROUND(0.49999999999999994)").value.anyValue as? Int64, 0)
        XCTAssertEqual(try eval("GETEXPONENT(1024)").value.anyValue as? Int32, 10)
        XCTAssertEqual(try double("SIGNUM(-0.5)"), -1)
        XCTAssertEqual(try double("TODEGREES(PI)"), 180)
        XCTAssertEqual(try double("LOG10(1000)"), 3)
        XCTAssertEqual(try double("FLOOR(-1.5)"), -2)
        XCTAssertEqual(try double("CEIL(-1.5)"), -1)
        XCTAssertEqual(try double("RINT(3.5)"), 4)
        XCTAssertEqual(try double("HYPOT(5;12)"), 13)
        XCTAssertEqual(try double("ATAN2(0;1)"), 0)
        XCTAssertEqual(try double("NEXTAFTER(1;2)"), 1.0.nextUp)
        let r = try double("RANDOM()")
        XCTAssertTrue(r >= 0 && r < 1)
        XCTAssertTrue(FunctionFactory.builtinNames.contains("IEEEREMAINDER"))
        XCTAssertEqual(FunctionFactory.builtinNames.count, 9 + 35, "9 StandardFunctions + Java 8 Math (MAX/MIN shadowed)")
        XCTAssertTrue(JavaMath.pow(1, .nan).isNaN, "Java pow(1, NaN) is NaN unlike C")
    }

    func testFunctionErrorsHaveNoMessageLikeJava() {
        for f in ["SQRT(1;2)", "NUMBER(1;2)", "SUBSTRING('a';0;5)", "LENGTH()"] {
            XCTAssertThrowsError(try eval(f), f) { e in
                let err = e as? EvalError
                XCTAssertEqual(err?.kind, .functionInvocation)
                XCTAssertNil(err?.message)
                XCTAssertNotNil(err?.underlying)
            }
        }
        XCTAssertThrowsError(try eval("NUMBER(1;2)")) { e in
            XCTAssertEqual((e as? EvalError)?.underlying?.evalError?.message,
                           "Second param must be string for function NUMBER.")
        }
        XCTAssertThrowsError(try eval("SQRT(1;2)")) { e in
            XCTAssertEqual((e as? EvalError)?.underlying?.evalError?.message, "Method SQRT can have 1 parameter(s), got 2")
        }
    }

    // MARK: syntax errors

    func testSyntaxErrorMessages() {
        func message(_ f: String) -> String? {
            do { _ = try Eval(f); return "no error" } catch { return (error as? EvalError)?.message }
        }
        XCTAssertEqual(message("1 + 2"), "Unknow character \" \"")
        XCTAssertEqual(message("1#"), "Unknow character \"#\"")
        XCTAssertEqual(message("2*-1"), "Unknown operation *-")
        XCTAssertEqual(message("MAX(1"), "Function is wrong.")
        XCTAssertEqual(message("'abc"), "String index out of range: 4")
        XCTAssertEqual(message("*-1"), "java.lang.NullPointerException")
        XCTAssertEqual(message("1\\x"), "java.text.ParseException: Unparseable number: \"x\"")
        XCTAssertThrowsError(try Eval("(1)(2)")) { XCTAssertEqual(($0 as? EvalError)?.kind, .nullPointer) }
        XCTAssertThrowsError(try Eval("\"#{FOO(1)}\"")) { XCTAssertEqual(($0 as? EvalError)?.kind, .nullPointer) }
        XCTAssertThrowsError(try eval("1!2")) { XCTAssertEqual(($0 as? EvalError)?.message, "Wrong construction: 1!2") }
    }

    // MARK: EObject

    func testEObjectConversions() throws {
        let b = EObject(any: true)
        XCTAssertTrue(b.isBoolean)
        XCTAssertEqual(try b.longValue(), 1)
        XCTAssertEqual(try EObject(.string("")).booleanValue(), false)
        XCTAssertEqual(try EObject(.string("0")).booleanValue(), true)
        XCTAssertEqual(try EObject(.double(0.1)).booleanValue(), true)
        XCTAssertEqual(try EObject(.null).doubleValue(), 0)
        XCTAssertEqual(try EObject(.null).stringValue(), "")
        XCTAssertEqual(try EObject(.string("=3*3")).doubleValue(), 9)
        XCTAssertEqual(try EObject(.double(-2.7)).intValue(), -2)
        XCTAssertEqual(try EObject(.string("2.9")).longValue(), 2)
        if case .int(5) = try EObject(.int(5)).numberValue() {} else { XCTFail() }
        if case .double(7) = try EObject(.string("7")).numberValue() {} else { XCTFail() }
        let el = MElement(id: 3, name: "Bob", qualifierId: 1)
        XCTAssertEqual(try EObject(any: el).stringValue(), "Bob")
        XCTAssertEqual(try EObject(any: EObject(.double(1.23456))).stringValue(), "1.235",
                       "a nested EObject is read through its string form, as in Java")
    }
}
