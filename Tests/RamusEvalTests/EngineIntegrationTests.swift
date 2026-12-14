// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// End-to-end tests of the Eval plugins on the real engine stack (RamusDocument), including the
// Fixtures/*.rsf models: formulas, recalculation, undo/redo, save/reopen, scripts.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusEval

final class EngineIntegrationTests: XCTestCase {

    static var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    static var fixtures: [URL] {
        let dir = packageRoot.appendingPathComponent("Fixtures")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "rsf" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    var providers: [PluginProvider] { [SimpleAttributePluginSuit()] }
    var tmp: URL!

    override func setUp() {
        super.setUp()
        Eval.format = .english
        RamusEval.registerPlugins()
        RamusEval.registerPlugins() // idempotent
        // As the Java GUI does: creating a qualifier creates its element in the qualifiers-qualifier
        // (which owns the qualifier's formulas).
        StandardAttributesPlugin.isAutocreateFromQualifiers = true
        tmp = FileManager.default.temporaryDirectory.appendingPathComponent("RamusEvalTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tmp)
        super.tearDown()
    }

    // MARK: helpers

    struct Goods {
        let qualifier: Qualifier
        let name, price, qty, total, sum, note: Attribute
        let apple, pear: Element
    }

    private func attribute(_ engine: Engine, _ name: String, _ type: String) -> Attribute {
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: type))
        a.name = name
        engine.updateAttribute(a)
        return a
    }

    /// Creates qualifier "Goods" (or reuses the given qualifier, adding attributes) with two elements.
    private func makeGoods(_ engine: Engine, into existing: Qualifier? = nil) -> Goods {
        let name = attribute(engine, "GName", "Text")
        let price = attribute(engine, "Price", "Double")
        let qty = attribute(engine, "Qty", "Double")
        let total = attribute(engine, "Total", "Double")
        let sum = attribute(engine, "Sum", "Double")
        let note = attribute(engine, "Note", "Text")
        let q: Qualifier
        if let existing {
            q = existing
            q.attributes += [name, price, qty, total, sum, note]
        } else {
            q = engine.createQualifier()
            q.name = "Goods"
            q.attributes = [name, price, qty, total, sum, note]
            q.attributeForName = name.id
        }
        engine.updateQualifier(q)
        let apple = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: apple, attribute: name, value: "Apple")
        let pear = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: pear, attribute: name, value: "Pear")
        for (e, p, n) in [(apple, 2.0, 3.0), (pear, 10.0, 1.0)] {
            engine.setAttributeValue(element: e, attribute: price, value: p)
            engine.setAttributeValue(element: e, attribute: qty, value: n)
        }
        let q2 = engine.qualifier(withId: q.id)!
        return Goods(qualifier: q2, name: name, price: price, qty: qty, total: total, sum: sum, note: note,
                     apple: engine.element(withId: apple.id)!, pear: engine.element(withId: pear.id)!)
    }

    private func double(_ engine: Engine, _ e: Element, _ a: Attribute) -> Double? {
        engine.attributeValue(element: e, attribute: a) as? Double
    }

    /// Sets an element formula (user text -> stored text) and returns the stored text.
    @discardableResult
    private func setElementFormula(_ engine: Engine, _ e: Element, _ a: Attribute, _ text: String) throws -> String {
        let util = try XCTUnwrap(EvalUtil.utils(for: engine))
        let stored = try util.compile(text: text, element: e, attribute: a)
        engine.setCalculateInfo(CalculateInfo(elementId: e.id, attributeId: a.id, formula: stored))
        return stored
    }

    private func setQualifierFormula(_ engine: Engine, _ g: Goods, _ text: String, target: Attribute) throws {
        let util = try XCTUnwrap(EvalUtil.utils(for: engine))
        let stored = try util.compile(qualifier: g.qualifier, userFunction: text)
        EvalPlugin.setFunctions(engine, qualifier: g.qualifier,
                                [FunctionPersistent(function: stored, qualifierAttributeId: target.id, autochange: 1)])
    }

    // MARK: schema and plugin registration

    func testFunctionPersistentSchemaMatchesJava() {
        XCTAssertEqual(FunctionPersistent.schema.validationErrors, [])
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let types = doc.engine.systemAttributeTypes().map { $0.description }
        XCTAssertTrue(types.contains("Eval.Function"))
        XCTAssertNotNil(EvalPlugin.plugin(for: doc.engine))
        XCTAssertNotNil(EvalPlugin.functionAttribute(doc.engine))
        XCTAssertNotNil(doc.engine.systemQualifier(named: EvalPlugin.QUALIFIER_EVAL_FUNCTION_DEPENDENCES))
        XCTAssertNotNil(IEngineImpl.formulaDependencyResolver)
    }

    // MARK: element formulas

    func testElementFormulaRecalculatesThroughEngineEvents() throws {
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let engine = doc.engine
        let g = makeGoods(engine)
        let stored = try setElementFormula(engine, g.apple, g.total, "[Price]*[Qty]+[Pear.Price]")
        XCTAssertEqual(stored, "E\(g.apple.id)A\(g.price.id)*E\(g.apple.id)A\(g.qty.id)+E\(g.pear.id)A\(g.price.id)")
        XCTAssertEqual(double(engine, g.apple, g.total), 16)
        XCTAssertEqual(engine.dependences(elementId: g.pear.id, attributeId: g.price.id, autoRecalculate: true).count, 1,
                       "formula_dependences written through IEngineImpl.formulaDependencyResolver")
        engine.setAttributeValue(element: g.pear, attribute: g.price, value: 100.0)
        XCTAssertEqual(double(engine, g.apple, g.total), 106)
        // chain + text result + error message
        try setElementFormula(engine, g.pear, g.note, "\"total=#{[Apple.Total]}\"")
        XCTAssertEqual(engine.attributeValue(element: g.pear, attribute: g.note) as? String, "total=106")
        engine.setAttributeValue(element: g.apple, attribute: g.qty, value: 1.0)
        XCTAssertEqual(engine.attributeValue(element: g.pear, attribute: g.note) as? String, "total=102")
        try setElementFormula(engine, g.apple, g.note, "1/0")
        XCTAssertEqual(engine.attributeValue(element: g.apple, attribute: g.note) as? String, "Infinite or NaN")
        // decompile back to user text
        let util = try XCTUnwrap(EvalUtil.utils(for: engine))
        let info = try XCTUnwrap(engine.calculateInfo(elementId: g.apple.id, attributeId: g.total.id))
        XCTAssertEqual(try util.decompile(formula: info.formula!, element: g.apple), "[Price]*[Qty]+[Pear.Price]")
    }

    func testCircularFormulasOnRealEngineTerminate() throws {
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let engine = doc.engine
        let g = makeGoods(engine)
        try setElementFormula(engine, g.apple, g.total, "[Sum]+1")
        try setElementFormula(engine, g.apple, g.sum, "[Total]+1")
        engine.setAttributeValue(element: g.apple, attribute: g.total, value: 10.0)
        // JournaledEngine (Java `missAttributes`) ignores a re-entrant set of the attribute being
        // set, so the cycle stops one step earlier than with a plain engine.
        XCTAssertEqual(double(engine, g.apple, g.sum), 11)
        XCTAssertEqual(double(engine, g.apple, g.total), 10)
    }

    func testUndoRedoAcrossRecalculation() throws {
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let engine = doc.engine
        let g = makeGoods(engine)
        try setElementFormula(engine, g.apple, g.total, "[Price]*[Qty]")
        XCTAssertEqual(double(engine, g.apple, g.total), 6)

        engine.startUserTransaction()
        engine.setAttributeValue(element: g.apple, attribute: g.price, value: 5.0)
        engine.commitUserTransaction()
        XCTAssertEqual(double(engine, g.apple, g.total), 15)

        engine.undoUserTransaction()
        XCTAssertEqual(double(engine, g.apple, g.price), 2)
        XCTAssertEqual(double(engine, g.apple, g.total), 6, "the recalculated value is undone with its input")
        engine.redoUserTransaction()
        XCTAssertEqual(double(engine, g.apple, g.price), 5)
        XCTAssertEqual(double(engine, g.apple, g.total), 15)
    }

    func testDisableAutoupdateInstallsNoRecalculation() throws {
        StandardAttributesPlugin.setDefaultDisableAutoupdate(true)
        defer { StandardAttributesPlugin.setDefaultDisableAutoupdate(false) }
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        XCTAssertTrue(StandardAttributesPlugin.isDisableAutoupdate(doc.engine))
        let plugin = try XCTUnwrap(EvalPlugin.plugin(for: doc.engine))
        XCTAssertNil(plugin.recalculator)
        XCTAssertNotNil(EvalUtil.utils(for: doc.engine), "EvalUtil is still available (compile/decompile)")
    }

    // MARK: qualifier formulas

    func testQualifierFormulasAndFunctionDependences() throws {
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let engine = doc.engine
        let g = makeGoods(engine)
        XCTAssertNotNil(StandardAttributesPlugin.element(engine, qualifierId: g.qualifier.id), "qualifier element")
        try setQualifierFormula(engine, g, "[Price]*[Qty]+[Goods.Pear.Qty]", target: g.sum)
        XCTAssertEqual(EvalPlugin.functions(engine, qualifier: g.qualifier).count, 1, "stored")
        XCTAssertEqual(double(engine, g.apple, g.sum), 7)
        XCTAssertEqual(double(engine, g.pear, g.sum), 11)
        let plugin = try XCTUnwrap(EvalPlugin.plugin(for: engine))
        let deps = plugin.formulaEngine.functionDependences()
        XCTAssertEqual(deps.count, 1)
        XCTAssertEqual(deps.first?.sourceElementId, g.pear.id)
        XCTAssertEqual(deps.first?.qualifierId, g.qualifier.id)

        engine.setAttributeValue(element: g.apple, attribute: g.price, value: 4.0)
        XCTAssertEqual(double(engine, g.apple, g.sum), 13)
        engine.setAttributeValue(element: g.pear, attribute: g.qty, value: 2.0)
        XCTAssertEqual(double(engine, g.apple, g.sum), 14, "other element's value tracked via function dependences")
        XCTAssertEqual(double(engine, g.pear, g.sum), 22)

        let created = engine.createElement(qualifierId: g.qualifier.id)
        XCTAssertEqual(double(engine, created, g.sum), 2, "new element: NULL*NULL+2")

        let util = try XCTUnwrap(EvalUtil.utils(for: engine))
        let fps = EvalPlugin.functions(engine, qualifier: g.qualifier)
        XCTAssertEqual(try util.decompile(qualifier: g.qualifier, function: fps[0].function!),
                       "[Price]*[Qty]+[Goods.Pear.Qty]")

        // manual calculate (non-autochange formulas)
        var manual = [FunctionPersistent(function: "A\(g.price.id)+1", qualifierAttributeId: g.total.id, autochange: 0)]
        try EvalPlugin.calculate(engine, qualifier: g.qualifier, functions: &manual)
        XCTAssertEqual(double(engine, g.pear, g.total), 11)
    }

    func testDeletingAnElementNullsFormulaReferencesAndWarns() throws {
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let engine = doc.engine
        let g = makeGoods(engine)
        try setElementFormula(engine, g.apple, g.total, "[Pear.Price]*2")
        let plugin = try XCTUnwrap(EvalPlugin.plugin(for: engine))
        let status = try XCTUnwrap(plugin.elementsDeleteStatus(elementIds: [g.pear.id], engine: doc.journaledEngine))
        XCTAssertEqual(status.delete, .warning)
        XCTAssertTrue(status.pluginAnswer!.contains("<td>Goods</td><td>Apple</td><td>Total</td>"))
        engine.deleteElement(id: g.pear.id)
        XCTAssertEqual(engine.calculateInfo(elementId: g.apple.id, attributeId: g.total.id)?.formula, "NULL*2")
        XCTAssertEqual(double(engine, g.apple, g.total), 0)
    }

    func testReplaceElements() throws {
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let engine = doc.engine
        let g = makeGoods(engine)
        let plum = engine.createElement(qualifierId: g.qualifier.id)
        engine.setAttributeValue(element: plum, attribute: g.price, value: 7.0)
        try setElementFormula(engine, g.apple, g.total, "[Pear.Price]")
        engine.replaceElements([g.pear], with: plum)
        XCTAssertEqual(engine.calculateInfo(elementId: g.apple.id, attributeId: g.total.id)?.formula, "E\(plum.id)A\(g.price.id)")
        XCTAssertEqual(double(engine, g.apple, g.total), 7)
    }

    // MARK: scripts

    func testScriptFunctionsFromProjectStreams() throws {
        let doc = RamusDocument.new(providers: providers, session: false)
        defer { doc.close() }
        let engine = doc.engine
        let g = makeGoods(engine)
        engine.setStream(path: "/script/lib.js", data: Data("function triple(x) { return x.doubleValue() * 3; }".utf8))
        try setElementFormula(engine, g.apple, g.total, "triple([Price])+1")
        XCTAssertEqual(double(engine, g.apple, g.total), 7)
        // redefining the script recalculates formulas using its functions
        engine.setStream(path: "/script/lib.js", data: Data("function triple(x) { return x.doubleValue() * 30; }".utf8))
        XCTAssertEqual(double(engine, g.apple, g.total), 61)
        try setElementFormula(engine, g.apple, g.note, "greet('x')")
        XCTAssertNil(engine.attributeValue(element: g.apple, attribute: g.note), "unknown script function -> NULL")
    }

    func testJavaScriptCoreRuntime() throws {
        let holder = try JavaScriptCoreRuntime().compile(script: """
            var rate = 2;
            function f(a, b) { return a.doubleValue() * rate + b.doubleValue(); }
            function s(a) { return 'v=' + a; }
            function t() { return true; }
            function boom() { throw new Error('x'); }
            """)
        XCTAssertEqual(Set(holder.functionNames), ["rate", "f", "s", "t", "boom"])
        XCTAssertTrue(holder.isFunctionExists("f"))
        XCTAssertFalse(holder.isFunctionExists("g"))
        XCTAssertEqual(try holder.tryToInvoke("f", [EObject(.double(3)), EObject(.string("4"))])?.doubleValue(), 10)
        XCTAssertEqual(try holder.tryToInvoke("s", [EObject(.double(1.5))])?.stringValue(), "v=1.5")
        XCTAssertEqual(holder.tryToInvoke("t", [])?.isBoolean, true)
        XCTAssertNil(holder.tryToInvoke("boom", []))
        XCTAssertNil(holder.tryToInvoke("nope", []))
        XCTAssertThrowsError(try JavaScriptCoreRuntime().compile(script: "function ("))
    }

    // MARK: fixtures

    func testFixturesOpenRecalculateUndoSaveAndReopen() throws {
        XCTAssertFalse(Self.fixtures.isEmpty)
        for url in Self.fixtures {
            let name = url.lastPathComponent
            let doc = try RamusDocument.open(url: url, providers: providers, ignoreFileVersion: true, session: false)
            let engine = doc.engine
            let util = try XCTUnwrap(EvalUtil.utils(for: engine), name)
            XCTAssertNotNil(EvalPlugin.functionAttribute(engine), name)

            // stored formulas of the fixture (if any) decompile to user text
            for info in engine.findCalculateInfos(like: "%", autoRecalculate: false) {
                let element = engine.element(withId: info.elementId)
                XCTAssertNoThrow(try util.decompile(formula: info.formula ?? "", element: element), name)
            }
            for q in engine.qualifiers() {
                for fp in EvalPlugin.functions(engine, qualifier: q) {
                    XCTAssertNoThrow(try util.decompile(qualifier: q, function: fp.function ?? ""), name)
                }
            }

            // add formulas to the first user qualifier of the model
            let host = engine.qualifiers().first { StandardAttributesPlugin.element(engine, qualifierId: $0.id) != nil }
            let g = makeGoods(engine, into: host)
            try setElementFormula(engine, g.apple, g.total, "[Price]*[Qty]")
            try setQualifierFormula(engine, g, "[Price]+[Qty]", target: g.sum)
            XCTAssertEqual(double(engine, g.apple, g.total), 6, name)
            XCTAssertEqual(double(engine, g.pear, g.sum), 11, name)

            engine.startUserTransaction()
            engine.setAttributeValue(element: g.apple, attribute: g.qty, value: 10.0)
            engine.commitUserTransaction()
            XCTAssertEqual(double(engine, g.apple, g.total), 20, name)
            XCTAssertEqual(double(engine, g.apple, g.sum), 12, name)
            engine.undoUserTransaction()
            XCTAssertEqual(double(engine, g.apple, g.total), 6, name)
            XCTAssertEqual(double(engine, g.apple, g.sum), 5, name)
            engine.redoUserTransaction()
            XCTAssertEqual(double(engine, g.apple, g.total), 20, name)

            let saved = tmp.appendingPathComponent(name)
            try doc.save(to: saved)
            if let keep = ProcessInfo.processInfo.environment["RAMUS_EVAL_KEEP_DIR"] {
                try? FileManager.default.copyItem(at: saved, to: URL(fileURLWithPath: keep).appendingPathComponent(name))
            }
            let storedFormula = engine.calculateInfo(elementId: g.apple.id, attributeId: g.total.id)?.formula
            doc.close()

            let re = try RamusDocument.open(url: saved, providers: providers, ignoreFileVersion: true, session: false)
            defer { re.close() }
            let e2 = re.engine
            let apple = try XCTUnwrap(e2.element(withId: g.apple.id), name)
            let price = try XCTUnwrap(e2.attribute(withId: g.price.id), name)
            let total = try XCTUnwrap(e2.attribute(withId: g.total.id), name)
            let sum = try XCTUnwrap(e2.attribute(withId: g.sum.id), name)
            let q = try XCTUnwrap(e2.qualifier(withId: g.qualifier.id), name)
            XCTAssertEqual(e2.calculateInfo(elementId: apple.id, attributeId: total.id)?.formula, storedFormula, name)
            XCTAssertEqual(e2.dependences(elementId: apple.id, attributeId: price.id, autoRecalculate: true).count, 1, name)
            let fps = EvalPlugin.functions(e2, qualifier: q)
            XCTAssertEqual(fps.count, 1, name)
            XCTAssertEqual(fps.first?.qualifierAttributeId, sum.id, name)
            XCTAssertEqual(fps.first?.qualifierTableAttributeId, -1, name)
            XCTAssertEqual(fps.first?.autochange, 1, name)
            XCTAssertEqual(double(e2, apple, total), 20, name)
            e2.setAttributeValue(element: apple, attribute: price, value: 3.0)
            XCTAssertEqual(double(e2, apple, total), 30, name)
            XCTAssertEqual(double(e2, apple, sum), 13, name)
        }
    }
}
