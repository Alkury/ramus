// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. The formula dialog against the real RamusEval adapter.

import XCTest
import RamusCore
import RamusAttributes
import RamusEval
@testable import RamusWorkspace

final class RamusEvalServiceTests: XCTestCase {
    func testSetFormulaWithRamusEval() throws {
        RamusAttributes.registerPlugins()
        let oldF = SimpleAttributePluginSuit.functionPluginFactory, oldE = SimpleAttributePluginSuit.evalPluginFactory
        let oldR = IEngineImpl.formulaDependencyResolver
        RamusEval.registerPlugins()
        defer {
            SimpleAttributePluginSuit.functionPluginFactory = oldF
            SimpleAttributePluginSuit.evalPluginFactory = oldE
            IEngineImpl.formulaDependencyResolver = oldR
        }
        let doc = RamusDocument.new(providers: [SimpleAttributePluginSuit()], session: false)
        defer { WorkspaceFormulaServices.remove(for: doc.engine); doc.close() }
        let engine = doc.engine
        engine.startUserTransaction()
        let q = engine.createQualifier(); q.name = "Q"
        let name = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text")); name.name = "Name"; engine.updateAttribute(name)
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Double")); a.name = "A"; engine.updateAttribute(a)
        let b = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Double")); b.name = "B"; engine.updateAttribute(b)
        q.attributes = [name, a, b]; q.attributeForName = name.id
        engine.updateQualifier(q)
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: name, value: "x")
        engine.setAttributeValue(element: e, attribute: a, value: 2.0)
        engine.commitUserTransaction()

        let service = try XCTUnwrap(WorkspaceFormulaServices.service(for: engine) as? RamusEvalFormulaService)
        XCTAssertEqual(try service.evaluateNumber("2*(3+4)"), 14)
        XCTAssertFalse(service.functionNames.isEmpty)
        let f = FormulaDialogModel(engine: engine, element: e, attribute: b, language: .en)
        f.text = "[A]*10"
        XCTAssertEqual(f.apply(), .applied, f.messages.joined())
        let stored = try XCTUnwrap(engine.calculateInfo(elementId: e.id, attributeId: b.id)?.formula)
        XCTAssertTrue(stored.contains("A\(a.id)"), stored)
        XCTAssertEqual(FormulaDialogModel(engine: engine, element: e, attribute: b, language: .en).text.replacingOccurrences(of: " ", with: ""),
                       "[A]*10")
        f.text = "[Nope]+1"
        if case .rejected(let m) = f.apply() { XCTAssertFalse(m.isEmpty) } else { XCTFail("unknown value must be rejected") }
    }
}
