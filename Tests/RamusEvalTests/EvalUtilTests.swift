// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Tests of the EvalUtil port (com.ramussoft.eval.Util) against an in-memory model.

import XCTest
import RamusCore
@testable import RamusEval

final class EvalUtilTests: XCTestCase {
    var engine: MockEngine!
    var util: EvalUtil!

    // Goods(1): Price(1, Double), Qty(2, Double), Total(3, Double), Name(4, Text), Items(5, Table)
    // TableQualifier_5 (50): Cost(10), Count(11)
    // Elements: Apple(100), Pear(101), "" (102) in Goods; Shop(200) in Stores(2)
    override func setUp() {
        super.setUp()
        Eval.format = .english
        engine = MockEngine()
        engine.addQualifier(1, "Goods", [
            MAttribute(id: 1, name: "Price", typeName: "Double"),
            MAttribute(id: 2, name: "Qty", typeName: "Double"),
            MAttribute(id: 3, name: "Total", typeName: "Double"),
            MAttribute(id: 4, name: "Name", typeName: "Text"),
            MAttribute(id: 5, name: "Items", typeName: "Table"),
        ])
        engine.addQualifier(2, "Stores", [MAttribute(id: 6, name: "Rent", typeName: "Long"),
                                          MAttribute(id: 1, name: "Price", typeName: "Double")])
        let table = MQualifier(id: 50, name: "TableQualifier_5", attrs: [
            MAttribute(id: 10, name: "Cost", typeName: "Double"), MAttribute(id: 11, name: "Count", typeName: "Double")])
        engine.systemQualifiers["TableQualifier_5"] = table
        engine.attributeList += table.attrs
        engine.attributeList.append(MAttribute(id: 7, name: "Flag", typeName: "Boolean"))
        engine.attributeList.append(MAttribute(id: 8, name: "When", typeName: "Date"))
        engine.attributeList.append(MAttribute(id: 9, name: "Ref", typePluginName: "Other", typeName: "X"))
        engine.addElement(100, "Apple", 1)
        engine.addElement(101, "Pear", 1)
        engine.addElement(102, "", 1)
        engine.addElement(200, "Shop", 2)
        util = EvalUtil(model: engine)
    }

    private var goods: FormulaQualifier { engine.qualifier(id: 1)! }

    func testCanonicalValues() {
        XCTAssertEqual(EvalUtil.toCanonicalValue("a]b"), "[a\\]b]")
        XCTAssertEqual(EvalUtil.toUserValue("[a\\]b]"), "a]b")
        XCTAssertEqual(EvalUtil.toUserValue("plain"), "plain")
        XCTAssertEqual(EvalUtil.toUserValue("[a\\.b]"), "a\\.b")
        XCTAssertEqual(EvalUtil.replaceDots("a.b"), "a\\.b")
        XCTAssertEqual(EvalUtil.attributeIdToValue(5), "A5")
        XCTAssertEqual(EvalUtil.tableAttributeToValue(5, 10), "A5A10")
        XCTAssertEqual(EvalUtil.elementIdToValue(7, 3), "E7A3")
        XCTAssertEqual(MetaValue(elementId: 7, attributeId: 3).description, "E7A3")
    }

    func testToMetaValue() throws {
        XCTAssertEqual(try util.toMetaValue("E12A34"), MetaValue(elementId: 12, attributeId: 34))
        XCTAssertNil(try util.toMetaValue("ELEMENT"))
        XCTAssertNil(try util.toMetaValue("A12"))
        XCTAssertThrowsError(try util.toMetaValue("E12")) { XCTAssertEqual(($0 as? EvalError)?.kind, .indexOutOfBounds) }
        XCTAssertThrowsError(try util.toMetaValue("Ex1A2")) { XCTAssertEqual(($0 as? EvalError)?.kind, .numberFormat) }
        XCTAssertEqual(try util.toMetaValues(["E1A2", "A3"]), [MetaValue(elementId: 1, attributeId: 2), nil])
    }

    func testCompileAndDecompileQualifierFormula() throws {
        let stored = try util.compile(qualifier: goods, userFunction: "[Price]*[Qty]+[Items.Cost]+[Stores.Shop.Rent]")
        XCTAssertEqual(stored, "A1*A2+A5A10+E200A6")
        XCTAssertEqual(try util.decompile(qualifier: goods, function: stored),
                       "[Price]*[Qty]+[Items.Cost]+[Stores.Shop.Rent]")
        XCTAssertEqual(try util.compile(qualifier: goods, userFunction: "ELEMENT"), "ELEMENT")
        // Java: with no element, a two-part [Element.Attribute] hits a null qualifier (NPE).
        XCTAssertThrowsError(try util.compile(qualifier: goods, userFunction: "[Shop.Rent]")) { e in
            XCTAssertEqual((e as? EvalError)?.kind, .nullPointer)
        }
        XCTAssertEqual(try util.compile(qualifier: goods, userFunction: "[E200.Rent]*2"), "E200A6*2")
        XCTAssertThrowsError(try util.compile(qualifier: goods, userFunction: "Price")) { e in
            XCTAssertEqual((e as? UnknownValuesError)?.values, ["Price"])
        }
        // Java: unresolved one-part names hit a null qualifier (NPE), not UnknownValuesException.
        XCTAssertThrowsError(try util.compile(qualifier: goods, userFunction: "[Nope]")) { e in
            XCTAssertEqual((e as? EvalError)?.kind, .nullPointer)
        }
        // Java: a two-part name starting with "E" is parsed as an element id first.
        XCTAssertThrowsError(try util.compile(qualifier: goods, userFunction: "[Extra.Price]")) { e in
            XCTAssertEqual((e as? EvalError)?.kind, .numberFormat)
        }
        XCTAssertThrowsError(try util.compile(qualifier: goods, userFunction: "[Stores.Nobody.Rent]")) { e in
            XCTAssertEqual((e as? UnknownValuesError)?.values, ["Stores.Nobody.Rent"])
        }
    }

    func testCompileAndDecompileElementFormula() throws {
        let apple = engine.element(id: 100)!
        let stored = try util.compile(text: "[Price]+[Pear.Qty]+[Stores.Shop.Rent]+[E101.Total]", element: apple, attribute: nil)
        XCTAssertEqual(stored, "E100A1+E101A2+E200A6+E101A3")
        XCTAssertEqual(try util.decompile(formula: stored, element: apple),
                       "[Price]+[Pear.Qty]+[Stores.Shop.Rent]+[Pear.Total]")
        XCTAssertEqual(try util.decompile(formula: "E102A1", element: apple), "[E102.Price]", "unnamed element")
        XCTAssertEqual(try util.decompile(formula: "E100A1", element: nil), "[Goods.Apple.Price]")
        XCTAssertThrowsError(try util.compile(text: "[Pear.Nope]", element: apple, attribute: nil)) {
            XCTAssertEqual(($0 as? UnknownValuesError)?.values, ["Pear.Nope"])
        }
        // escaped dots in names
        engine.addElement(103, "a.b", 1)
        XCTAssertEqual(try util.compile(text: "[Goods.a\\.b.Price]", element: apple, attribute: nil), "E103A1")
        XCTAssertEqual(try util.decompile(formula: "E103A1", element: engine.element(id: 200)), "[Goods.a\\.b.Price]")
    }

    func testFillAttributesAndResultConversions() throws {
        let apple = engine.element(id: 100)!
        engine.values[MetaValue(elementId: 100, attributeId: 1)] = 2.5
        engine.values[MetaValue(elementId: 100, attributeId: 2)] = 4.0
        engine.values[MetaValue(elementId: 200, attributeId: 6)] = 10
        let eval = try Eval("A1*A2+E200A6+X")
        try util.fillAttributes(eval, qualifier: goods, element: apple, tableAttribute: nil, tableQualifier: nil,
                                tableElement: nil, toUserValue: true)
        let r = try util.fillResult(attributeId: 3, eval: eval, element: apple)
        XCTAssertEqual(try r.doubleValue(), 20, "unknown X is filled with NULL")
        XCTAssertEqual(engine.value(100, 3) as? Double, 20)

        try util.fillResult(attributeId: 4, eval: try Eval("1/3"), element: apple)
        XCTAssertEqual(engine.value(100, 4) as? String, "0.333")
        try util.fillResult(attributeId: 6, eval: try Eval("7.9"), element: apple)
        XCTAssertEqual(engine.value(100, 6) as? Int, 7)
        try util.fillResult(attributeId: 7, eval: try Eval("'x'"), element: apple)
        XCTAssertEqual(engine.value(100, 7) as? Bool, true)
        try util.fillResult(attributeId: 8, eval: try Eval("1000"), element: apple)
        XCTAssertEqual(engine.value(100, 8) as? Date, Date(timeIntervalSince1970: 1))
        try util.fillResult(attributeId: 9, eval: try Eval("'raw'"), element: apple)
        XCTAssertEqual(engine.value(100, 9) as? String, "raw", "non-Core attributes get the raw value")
        try util.fillResult(attributeId: 4, eval: try Eval("NULL"), element: apple)
        XCTAssertNil(engine.value(100, 4))

        try util.fillResult(attributeId: 4, error: EvalError(.runtime, "boom"), element: apple)
        XCTAssertEqual(engine.value(100, 4) as? String, "boom")
        try util.fillResult(attributeId: 3, error: EvalError(.runtime, "boom"), element: apple)
        XCTAssertNil(engine.value(100, 3))
    }

    func testElementVariableAndTableFill() throws {
        let apple = engine.element(id: 100)!
        let row = engine.addElement(500, "", 50)
        engine.values[MetaValue(elementId: 500, attributeId: 10)] = 3.0
        let eval = try Eval("A5A10+LENGTH(ELEMENT)")
        try util.fillAttributes(eval, qualifier: goods, element: apple, tableAttribute: engine.attribute(id: 5),
                                tableQualifier: engine.systemQualifier(named: "TableQualifier_5"), tableElement: row,
                                toUserValue: true)
        XCTAssertEqual(try eval.calculate().doubleValue(), 3, "ELEMENT is the table row (empty name)")
        let e2 = try Eval("A5A10+A5A11+A1")
        XCTAssertEqual(try util.getTableAttributes(tableQualifier: nil, qualifierAttributeId: 5, eval: e2).map { $0.id }, [10, 11])
        XCTAssertEqual(util.getAttributes(qualifier: goods, eval: e2).map { $0.id }, [1])
        XCTAssertTrue(util.isAttributePresent(e2, attributeId: 1))
        var sources: [FormulaAttribute] = [engine.attribute(id: 1)!]
        util.addAttributes(sources: &sources, eval: try Eval("A1+A2+A3"), attributes: goods.formulaAttributes)
        XCTAssertEqual(sources.map { $0.id }, [1, 2, 3])
    }

    func testCreateAndFillEval() throws {
        engine.values[MetaValue(elementId: 101, attributeId: 1)] = 4.0
        engine.values[MetaValue(elementId: 200, attributeId: 6)] = 6
        let eval = try util.createAndFillEval(CalculateInfo(elementId: 100, attributeId: 3, formula: "E101A1*E200A6"),
                                              toUserValue: true)
        XCTAssertEqual(try eval.calculate().doubleValue(), 24)
        XCTAssertThrowsError(try util.createAndFillEval(CalculateInfo(elementId: 100, attributeId: 3, formula: "A1"),
                                                        toUserValue: true))
    }

    func testToUserValueIsApplied() throws {
        final class Upper: MockEngine {
            override func toUserValue(attribute: FormulaAttribute, element: FormulaElement, value: Any?) -> Any? {
                (value as? String)?.uppercased() ?? value
            }
        }
        let e = Upper()
        e.addQualifier(1, "Q", [MAttribute(id: 1, name: "N", typeName: "Text")])
        e.addElement(1, "x", 1)
        e.values[MetaValue(elementId: 1, attributeId: 1)] = "abc"
        let u = EvalUtil(model: e)
        let eval = try Eval("E1A1")
        try u.fillMetaValues(eval, toUserValue: true)
        XCTAssertEqual(try eval.calculate().stringValue(), "ABC")
        try u.fillMetaValues(eval, toUserValue: false)
        XCTAssertEqual(try eval.calculate().stringValue(), "abc")
    }

    func testSortOrdersQualifierFormulasByDependency() throws {
        // Total(3) = Price*Qty ; Price(1) = Qty+1 ; Name(4) = Total+'!' -> Price, Total, Name
        var fps = [
            FunctionPersistent(function: "A3+'!'", qualifierAttributeId: 4, autochange: 1),
            FunctionPersistent(function: "A1*A2", qualifierAttributeId: 3, autochange: 1),
            FunctionPersistent(function: "A2+1", qualifierAttributeId: 1, autochange: 1),
        ]
        let evals = try util.sort(&fps)
        XCTAssertEqual(fps.map { $0.qualifierAttributeId }, [1, 3, 4])
        XCTAssertEqual(try evals.map { try $0.formulaText() }, ["A2+1", "A1*A2", "A3+'!'"])
    }

    func testJavaTimSortSmallArraysMatchBinaryInsertionSort() {
        // stable, and identical to java.util.Arrays.sort for a total order
        var a = [5, 3, 9, 1, 3, 7, 2, 8, 0, 6]
        JavaTimSort.sort(&a) { $0 < $1 ? -1 : ($0 == $1 ? 0 : 1) }
        XCTAssertEqual(a, [0, 1, 2, 3, 3, 5, 6, 7, 8, 9])
        var big = (0..<100).map { ($0 * 37) % 101 }
        JavaTimSort.sort(&big) { $0 < $1 ? -1 : ($0 == $1 ? 0 : 1) }
        XCTAssertEqual(big, big.sorted())
        var desc = [4, 3, 2, 1]
        JavaTimSort.sort(&desc) { $0 < $1 ? -1 : ($0 == $1 ? 0 : 1) }
        XCTAssertEqual(desc, [1, 2, 3, 4])
    }

    func testScriptFunctionsAreBoundThroughScriptHolders() throws {
        final class Holder: ScriptFunctionsHolder {
            func tryToInvoke(_ name: String, _ args: [EObject?]) -> EObject? {
                name == "triple" ? EObject(.double((try? args[0]!.doubleValue() * 3) ?? 0)) : nil
            }
            func isFunctionExists(_ f: String) -> Bool { f == "triple" }
            var functionNames: [String] { ["triple"] }
        }
        final class Runtime: ScriptRuntime {
            func compile(script: String) throws -> ScriptFunctionsHolder {
                if script == "bad" { throw EvalError(.runtime, "syntax") }
                return Holder()
            }
        }
        final class Streams: ScriptStreamSource {
            var data: [String: Data] = ["/script/a.js": Data("ok".utf8), "/other": Data("x".utf8),
                                        "/script/bad.js": Data("bad".utf8)]
            var streamNames: [String] { Array(data.keys) }
            func stream(_ p: String) -> Data? { data[p] }
        }
        final class Listener: FunctionsChangeListener {
            var events: [[String]] = []
            func functionsChanged(_ e: FunctionsChangeEvent) { events.append(e.functionNames) }
        }
        let streams = Streams()
        let holders = ScriptHolders(streams: streams, runtime: Runtime(), scriptsDisabled: false)
        util.scriptHolders = holders
        XCTAssertTrue(util.isFunctionExists("triple"))
        XCTAssertFalse(util.isFunctionExists("nope"))
        let eval = try Eval("triple(2)+nope(1)")
        try util.fillMetaValues(eval)
        XCTAssertEqual(try eval.calculate().doubleValue(), 6, "unknown script function yields NULL")
        engine.properties["Scripting.Disable"] = true
        XCTAssertTrue(util.isDisableScripts)
        XCTAssertEqual(try eval.calculate().doubleValue(), 0)
        engine.properties = [:]

        let listener = Listener()
        holders.addFunctionsChangeListener(listener)
        holders.streamUpdated("/script/b.js")
        XCTAssertEqual(listener.events.count, 0, "missing stream: nothing")
        streams.data["/script/b.js"] = Data("ok".utf8)
        holders.streamUpdated("/script/b.js")
        XCTAssertEqual(listener.events, [["triple"]])
        holders.streamDeleted("/script/a.js")
        holders.streamDeleted("/script/b.js")
        XCTAssertFalse(holders.isFunctionExists("triple"))
        holders.removeFunctionsChangeListener(listener)
        XCTAssertTrue(holders.functionsChangeListeners.isEmpty)

        let disabled = ScriptHolders(streams: streams, runtime: Runtime(), scriptsDisabled: true)
        XCTAssertFalse(disabled.isFunctionExists("triple"))
    }
}
