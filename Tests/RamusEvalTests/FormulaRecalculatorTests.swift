// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Tests of the EvalPlugin recalculation port and of the formulas/formula_dependences index.

import XCTest
import RamusCore
@testable import RamusEval

final class FormulaRecalculatorTests: XCTestCase {
    var engine: MockEngine!
    var recalc: FormulaRecalculator!

    // Goods(1, user): Price(1), Qty(2), Total(3) Double; Note(4) Text; Items(5) Table
    // Rates(2, user): Rate(6) Double.   TableQualifier_5 (50, system table): Cost(10), Count(11), Sum(12)
    // Elements: Apple(100), Pear(101) in Goods; VAT(200) in Rates; rows 500, 501 of Apple's Items.
    override func setUp() {
        super.setUp()
        Eval.format = .english
        engine = MockEngine()
        engine.addQualifier(1, "Goods", [
            MAttribute(id: 1, name: "Price", typeName: "Double"),
            MAttribute(id: 2, name: "Qty", typeName: "Double"),
            MAttribute(id: 3, name: "Total", typeName: "Double"),
            MAttribute(id: 4, name: "Note", typeName: "Text"),
            MAttribute(id: 5, name: "Items", typeName: "Table"),
        ])
        engine.addQualifier(2, "Rates", [MAttribute(id: 6, name: "Rate", typeName: "Double")])
        let table = MQualifier(id: 50, name: "TableQualifier_5", attrs: [
            MAttribute(id: 10, name: "Cost", typeName: "Double"), MAttribute(id: 11, name: "Count", typeName: "Double"),
            MAttribute(id: 12, name: "Sum", typeName: "Double")])
        engine.systemQualifiers[table.name] = table
        engine.attributeList += table.attrs
        engine.tableQualifierIds.insert(50)
        engine.tableIdAttribute = MAttribute(id: 99, name: "TableElementId", typeName: "Long")
        engine.attributeList.append(engine.tableIdAttribute!)
        engine.addElement(100, "Apple", 1)
        engine.addElement(101, "Pear", 1)
        engine.addElement(200, "VAT", 2)
        engine.addElement(500, "", 50)
        engine.addElement(501, "", 50)
        engine.tableParents = [500: 100, 501: 100]
        set(100, 1, 2.0); set(100, 2, 3.0); set(101, 1, 10.0); set(101, 2, 1.0); set(200, 6, 0.5)
        set(500, 10, 2.0); set(500, 11, 5.0); set(501, 10, 1.5); set(501, 11, 2.0)
        recalc = FormulaRecalculator(engine: engine)
        engine.recalculator = recalc
    }

    private func set(_ e: Int, _ a: Int, _ v: Any?) { engine.values[MetaValue(elementId: e, attributeId: a)] = v }
    private func d(_ e: Int, _ a: Int) -> Double? { engine.value(e, a) as? Double }

    // MARK: element formulas (CalculateInfo)

    func testElementFormulaIsComputedAndFollowsItsSources() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E100A1*E100A2"))
        XCTAssertEqual(d(100, 3), 6)
        try engine.setCalculateInfo(CalculateInfo(elementId: 101, attributeId: 3, formula: "E100A3+E101A1"))
        XCTAssertEqual(d(101, 3), 16)
        try engine.userSet(100, 1, 5.0)
        XCTAssertEqual(d(100, 3), 15)
        XCTAssertEqual(d(101, 3), 25, "transitive dependency recalculated depth-first")
    }

    func testNonAutoRecalculateFormulaOnlyComputedOnFormulaChange() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E100A1+1", autoRecalculate: false))
        XCTAssertEqual(d(100, 3), 3)
        try engine.userSet(100, 1, 7.0)
        XCTAssertEqual(d(100, 3), 3)
    }

    func testCircularElementFormulasTerminate() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 1, formula: "E100A2+1"))
        XCTAssertEqual(d(100, 1), 4)
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 2, formula: "E100A1+1"))
        // Y=5 -> X=6 -> Y=7 -> X already on the stack: stop
        XCTAssertEqual(d(100, 2), 7)
        XCTAssertEqual(d(100, 1), 6)
        engine.writes.removeAll()
        try engine.userSet(100, 1, 10.0)
        XCTAssertEqual(d(100, 2), 11)
        XCTAssertEqual(d(100, 1), 12, "the user value is overwritten once, then the cycle stops")
        XCTAssertEqual(engine.writes.count, 3)
    }

    func testThreeWayCycleTerminates() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 1, formula: "E100A3+1"))
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 2, formula: "E100A1+1"))
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E100A2+1"))
        engine.writes.removeAll()
        try engine.userSet(100, 1, 0.0)
        XCTAssertEqual(d(100, 2), 1)
        XCTAssertEqual(d(100, 3), 2)
        XCTAssertEqual(d(100, 1), 3)
        XCTAssertEqual(engine.writes.count, 4)
    }

    func testFormulaErrorsAreWrittenAsTextOrNull() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 4, formula: "1/0"))
        XCTAssertEqual(engine.value(100, 4) as? String, "Infinite or NaN")
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "1/0"))
        XCTAssertEqual(d(100, 3), .infinity)
        try engine.setCalculateInfo(CalculateInfo(elementId: 101, attributeId: 4, formula: "'abc'*2"))
        XCTAssertNil(engine.value(101, 4), "NullPointerException has no message")
        try engine.setCalculateInfo(CalculateInfo(elementId: 101, attributeId: 4, formula: "E100A1+'!'"))
        XCTAssertEqual(engine.value(101, 4) as? String, "2!")
    }

    func testJournaledEventsAndDisableRecalcAreIgnored() throws {
        try engine.index.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E100A1"))
        try recalc.attributeChanged(element: engine.element(id: 100), attribute: engine.attribute(id: 1)!, isJournaled: true)
        XCTAssertNil(d(100, 3))
        recalc.disableRecalc = true
        try recalc.attributeChanged(element: engine.element(id: 100), attribute: engine.attribute(id: 1)!)
        XCTAssertNil(d(100, 3))
        recalc.disableRecalc = false
        try recalc.attributeChanged(element: nil, attribute: engine.attribute(id: 1)!)
        XCTAssertEqual(d(100, 3), 2, "element == nil rechecks every element having the attribute")
    }

    // MARK: qualifier formulas (FunctionPersistent)

    func testQualifierFormulaAppliesToAllElementsAndFollowsChanges() throws {
        try engine.setQualifierFunctions(qualifierId: 1, [FunctionPersistent(function: "A1*A2", qualifierAttributeId: 3, autochange: 1)])
        XCTAssertEqual(d(100, 3), 6)
        XCTAssertEqual(d(101, 3), 10)
        try engine.userSet(101, 2, 4.0)
        XCTAssertEqual(d(101, 3), 40)
        engine.writes.removeAll()
        try engine.userSet(101, 4, "note")
        XCTAssertEqual(engine.writes.count, 1, "unreferenced attribute does not trigger the formula")

        let fresh = engine.addElement(102, "Plum", 1)
        set(102, 1, 3.0); set(102, 2, 3.0)
        try recalc.elementCreated(fresh)
        XCTAssertEqual(d(102, 3), 9)
    }

    func testQualifierFormulaWithoutAutochangeIsNotApplied() throws {
        try engine.setQualifierFunctions(qualifierId: 1, [FunctionPersistent(function: "A1*A2", qualifierAttributeId: 3, autochange: 0)])
        XCTAssertNil(d(100, 3))
        try engine.userSet(100, 1, 9.0)
        XCTAssertNil(d(100, 3))
    }

    func testQualifierFormulaElementVariable() throws {
        try engine.setQualifierFunctions(qualifierId: 1, [FunctionPersistent(function: "ELEMENT+':'+A1", qualifierAttributeId: 4, autochange: 1)])
        // recalculateQualifierAttribute does not bind ELEMENT (Java), so the formula first fails
        // (NPE -> null), but writing that null re-triggers the formula through the attribute
        // listener, where ELEMENT is bound.
        XCTAssertEqual(engine.value(100, 4) as? String, "Apple:2")
        try engine.userSet(100, 1, 1.0)
        XCTAssertEqual(engine.value(100, 4) as? String, "Apple:1")
    }

    func testQualifierFormulaReadingAnotherElementTracksIt() throws {
        try engine.setQualifierFunctions(qualifierId: 1, [FunctionPersistent(function: "A1*E200A6", qualifierAttributeId: 3, autochange: 1)])
        XCTAssertEqual(d(100, 3), 1)
        XCTAssertEqual(engine.deps.count, 1)
        XCTAssertEqual(engine.deps[0].sourceElementId, 200)
        XCTAssertEqual(engine.deps[0].attributeId, 3)
        try engine.userSet(200, 6, 2.0)
        XCTAssertEqual(d(100, 3), 4)
        XCTAssertEqual(d(101, 3), 20)
        recalc.qualifierDeleted(engine.qualifier(id: 1)!)
        XCTAssertTrue(engine.deps.isEmpty)
    }

    func testTableFormulas() throws {
        try engine.setQualifierFunctions(qualifierId: 1, [
            FunctionPersistent(function: "A5A10*A5A11", qualifierAttributeId: 5, qualifierTableAttributeId: 12, autochange: 1)])
        XCTAssertEqual(d(500, 12), 10)
        XCTAssertEqual(d(501, 12), 3)
        try engine.userSet(501, 10, 4.0)
        XCTAssertEqual(d(501, 12), 8)
        XCTAssertEqual(d(500, 12), 10)
    }

    func testCalculateRunsFormulasInDependencyOrder() throws {
        var fps = [FunctionPersistent(function: "A1*A2", qualifierAttributeId: 3, autochange: 0),
                   FunctionPersistent(function: "A2+1", qualifierAttributeId: 1, autochange: 0)]
        try recalc.calculate(qualifier: engine.qualifier(id: 1)!, functions: &fps)
        XCTAssertEqual(fps.map { $0.qualifierAttributeId }, [1, 3])
        XCTAssertEqual(d(100, 1), 4)
        XCTAssertEqual(d(100, 3), 12, "Total sees the Price computed in the same pass")
        XCTAssertEqual(d(101, 3), 2)
    }

    func testFunctionsChangedRecalculatesFormulasUsingThem() throws {
        final class H: ScriptFunctionsHolder {
            var k = 1.0
            func tryToInvoke(_ n: String, _ a: [EObject?]) -> EObject? { n == "K" ? EObject(.double(k)) : nil }
            func isFunctionExists(_ f: String) -> Bool { f == "K" }
            var functionNames: [String] { ["K"] }
        }
        final class R: ScriptRuntime {
            let h: H
            init(_ h: H) { self.h = h }
            func compile(script: String) throws -> ScriptFunctionsHolder { h }
        }
        final class S: ScriptStreamSource {
            var streamNames: [String] { ["/script/k"] }
            func stream(_ p: String) -> Data? { Data("k".utf8) }
        }
        let h = H()
        recalc.util.scriptHolders = ScriptHolders(streams: S(), runtime: R(h), scriptsDisabled: false)
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E100A1*K()"))
        XCTAssertEqual(d(100, 3), 2)
        h.k = 10
        try recalc.functionsChanged(FunctionsChangeEvent(functionNames: ["K"]))
        XCTAssertEqual(d(100, 3), 20)
    }

    // MARK: deletion / replacement

    func testBeforeElementDeletedNullsReferences() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E200A6*2"))
        try engine.setCalculateInfo(CalculateInfo(elementId: 200, attributeId: 6, formula: "7"))
        try engine.setQualifierFunctions(qualifierId: 1, [FunctionPersistent(function: "A1*E200A6", qualifierAttributeId: 4, autochange: 1)])
        try recalc.beforeElementDeleted(engine.element(id: 200)!)
        XCTAssertEqual(engine.calculateInfo(elementId: 100, attributeId: 3)?.formula, "NULL*2")
        XCTAssertNil(engine.calculateInfo(elementId: 200, attributeId: 6))
        XCTAssertEqual(engine.qualifierFunctions(qualifierId: 1).first?.function, "A1*NULL")
        XCTAssertEqual(d(100, 3), 0)
    }

    func testBeforeQualifierUpdatedDropsRemovedAttributes() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 200, attributeId: 6, formula: "E101A2+E101A1"))
        try engine.setCalculateInfo(CalculateInfo(elementId: 101, attributeId: 2, formula: "5"))
        try engine.setQualifierFunctions(qualifierId: 2, [FunctionPersistent(function: "E100A2*2", qualifierAttributeId: 6, autochange: 1)])
        let old = engine.qualifier(id: 1)! as! MQualifier
        var new = old
        new.attrs.removeAll { $0.id == 2 }
        try recalc.beforeQualifierUpdated(old: old, new: new)
        XCTAssertEqual(engine.calculateInfo(elementId: 200, attributeId: 6)?.formula, "NULL+E101A1")
        XCTAssertNil(engine.calculateInfo(elementId: 101, attributeId: 2))
        XCTAssertEqual(engine.qualifierFunctions(qualifierId: 2).first?.function, "NULL*2")
    }

    func testReplaceElementsRelinksFormulas() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 200, attributeId: 6, formula: "E101A1+E101A2"))
        try recalc.replaceElements([engine.element(id: 101)!], with: engine.element(id: 100)!)
        XCTAssertEqual(engine.calculateInfo(elementId: 200, attributeId: 6)?.formula, "E100A1+E100A2")
        XCTAssertEqual(d(200, 6), 5)
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E200A6+1"))
        try recalc.replaceElements([engine.element(id: 200)!], with: engine.element(id: 101)!)
        XCTAssertEqual(engine.calculateInfo(elementId: 100, attributeId: 3)?.formula, "NULL+1",
                       "Goods has no Rate attribute")
    }

    func testDeleteWarningListsDependentCells() throws {
        try engine.setCalculateInfo(CalculateInfo(elementId: 100, attributeId: 3, formula: "E101A1"))
        try engine.setCalculateInfo(CalculateInfo(elementId: 101, attributeId: 3, formula: "E101A1"))
        try engine.setCalculateInfo(CalculateInfo(elementId: 200, attributeId: 6, formula: "E101A2"))
        let w = try XCTUnwrap(try recalc.elementsDeleteWarning(elementIds: [101]))
        XCTAssertEqual(w.pluginName, "Core")
        XCTAssertEqual(w.answer, "{Eval.Function.Warning}<br><table><tr><td><b>{OtherElement.Qualifier}</b></td>"
            + "<td><b>{AttributeType.Core.OtherElement}</b></td><td><b>{OtherElement.Attribute}</b></td></tr>"
            + "<tr><td>Goods</td><td>Apple</td><td>Total</td></tr><tr><td>Rates</td><td>VAT</td><td>Rate</td></tr></table>")
        XCTAssertNil(try recalc.elementsDeleteWarning(elementIds: [200]))
    }

    // MARK: dependency index

    func testDependencyIndex() throws {
        let index = FormulaDependencyIndex()
        try index.setCalculateInfo(CalculateInfo(elementId: 1, attributeId: 1, formula: "E2A3+E2A3*E4A5+ELEMENT"))
        XCTAssertEqual(index.allDependences.map { $0.source }, [MetaValue(elementId: 2, attributeId: 3), MetaValue(elementId: 4, attributeId: 5)])
        XCTAssertEqual(index.dependences(elementId: 2, attributeId: 3, autoRecalculateOnly: true).map { $0.elementId }, [1])
        try index.setCalculateInfo(CalculateInfo(elementId: 9, attributeId: 9, formula: "E2A3", autoRecalculate: false))
        XCTAssertEqual(index.dependences(elementId: 2, attributeId: 3, autoRecalculateOnly: true).count, 1)
        XCTAssertEqual(index.dependences(elementId: 2, attributeId: 3, autoRecalculateOnly: false).count, 2)
        XCTAssertEqual(index.findCalculateInfos(containing: "E4A5", autoRecalculateOnly: false).count, 1)
        try index.setCalculateInfo(CalculateInfo(elementId: 1, attributeId: 1, formula: "E7A7"))
        XCTAssertTrue(index.dependences(elementId: 2, attributeId: 3, autoRecalculateOnly: true).isEmpty)
        try index.setCalculateInfo(CalculateInfo(elementId: 1, attributeId: 1, formula: nil))
        XCTAssertNil(index.calculateInfo(elementId: 1, attributeId: 1))
        index.elementDeleted(2)
        XCTAssertTrue(index.allDependences.isEmpty)
        XCTAssertEqual(index.allCalculateInfos.map { $0.elementId }, [9], "formulas of other elements stay")
        XCTAssertThrowsError(try index.setCalculateInfo(CalculateInfo(elementId: 1, attributeId: 1, formula: "1 + 2")))
        XCTAssertEqual(try FormulaDependencyIndex.references(of: "E1A2*A3"), [MetaValue(elementId: 1, attributeId: 2)])
        try index.setCalculateInfo(CalculateInfo(elementId: 5, attributeId: 2, formula: "E6A2+E6A3"))
        index.attributeRemoved(2, fromElements: [5, 6])
        XCTAssertNil(index.calculateInfo(elementId: 5, attributeId: 2))
        XCTAssertTrue(index.dependences(elementId: 6, attributeId: 3, autoRecalculateOnly: false).isEmpty)
    }
}
