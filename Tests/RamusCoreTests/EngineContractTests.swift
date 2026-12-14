// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
@testable import RamusCore

// MARK: - A minimal attribute plugin (the pattern every attribute module follows)

final class TestTextConverter: AbstractAttributeConverter {
    override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        (persistents.first?.first as? TestTextPersistent)?.value
    }
    override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let s = object as? String else { return [[]] }
        let p = TestTextPersistent()
        p.value = s
        return [[p]]
    }
}

final class TestTextPlugin: AbstractAttributePlugin {
    override var name: String { "Core" }
    override var typeName: String { "Text" }
    override var attributePersistents: [Persistent.Type] { [TestTextPersistent.self] }
    override var attributeConverter: AttributeConverter { TestTextConverter() }
}

final class TestProvider: AttributePluginProvider {
    override func attributePlugins() -> [AttributePlugin] { [TestTextPlugin()] }
}

/// AbstractJournaledEngine over a tiny dictionary store — exercises the value layer.
final class DictEngine: AbstractJournaledEngine {
    var store: [String: [[Persistent]]] = [:]
    var qualifiersById: [Int: Qualifier] = [:]
    private func key(_ e: Int, _ a: Int) -> String { "\(e)/\(a)" }
    override var activeBranch: Int { 0 }
    override func qualifier(withId id: Int) -> Qualifier? { qualifiersById[id] }
    override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        store[key(elementId, attributeId)] ?? [[]]
    }
    override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        binaryAttribute(elementId: elementId, attributeId: attributeId)
    }
    override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        var list = binaryAttribute(elementId: elementId, attributeId: attributeId)[0]
        list.removeAll { p in transaction.delete.contains { $0 === p } || transaction.oldUpdate.contains { $0 === p } }
        list += transaction.save + transaction.update
        store[key(elementId, attributeId)] = [list]
        return true
    }
}

final class Recorder: ElementAttributeListener, QualifierListener {
    var changes: [AttributeEvent] = []
    var created = 0
    func attributeChanged(_ event: AttributeEvent) { changes.append(event) }
    func qualifierCreated(_ event: QualifierEvent) { created += 1 }
}

final class EngineContractTests: XCTestCase {
    func testUniqueEqualitySemantics() {
        XCTAssertEqual(Attribute(id: 5) as Unique, Qualifier(id: 5) as Unique) // Java Unique.equals
        XCTAssertNotEqual(Element(id: 1, qualifierId: 2, name: nil), Element(id: 1, qualifierId: 3, name: "x"))
        XCTAssertEqual(Element(id: 1, qualifierId: 2, name: nil).name, "")
        let set: Set<Element> = [Element(id: 1, qualifierId: 2, name: "a"), Element(id: 1, qualifierId: 2, name: "b")]
        XCTAssertEqual(set.count, 1)
        XCTAssertEqual(AttributeType(pluginName: "Core", typeName: "Text", isComparable: false),
                       AttributeType(pluginName: "Core", typeName: "Text"))
        XCTAssertEqual(AttributeType(pluginName: "Core", typeName: "Text").description, "Core.Text")
        var l = DeleteStatusList()
        l.add(nil)
        l.add(DeleteStatus(pluginName: "X", delete: .warning))
        XCTAssertTrue(l.canDelete)
        l.add(DeleteStatus(delete: .canNot))
        XCTAssertFalse(l.canDelete)
    }

    func testPluginFactoryAndValueLayer() {
        PluginRegistry.removeAll()
        PluginRegistry.register(TestProvider())
        PluginRegistry.register(TestProvider()) // same class: ignored
        XCTAssertEqual(PluginRegistry.providers.count, 1)
        let factory = PluginFactory(providers: PluginRegistry.providers)
        let textType = AttributeType(pluginName: "Core", typeName: "Text")
        XCTAssertEqual(factory.attributeTypes(), [textType])
        XCTAssertNotNil(factory.persistentRegistry.type(forJavaClass: "com.ramussoft.core.attribute.simple.TextPersistent"))

        let engine = DictEngine(pluginFactory: factory)
        for p in factory.plugins { p.initialize(engine: engine, accessRules: AllowAllAccessRules()) }
        XCTAssertTrue(textType.attributePlugin(engine: engine) === factory.plugins[0])

        let q = Qualifier(id: 1, name: "Q")
        let attr = Attribute(id: 10, name: "Name", attributeType: textType)
        q.attributeForName = attr.id
        engine.qualifiersById[1] = q
        let element = Element(id: 100, qualifierId: 1, name: "")
        let rec = Recorder()
        engine.addElementAttributeListener(rec, qualifier: q)

        engine.setAttributeValue(element: element, attribute: attr, value: "Hello")
        XCTAssertEqual(engine.attributeValue(element: element, attribute: attr) as? String, "Hello")
        XCTAssertEqual(element.name, "Hello") // attributeForName sync (Core.Text)
        let stored = engine.store["100/10"]![0][0] as! TestTextPersistent
        XCTAssertEqual(stored.attributeId, 10) // autoset filled by the engine
        XCTAssertEqual(stored.elementId, 100)
        XCTAssertEqual(rec.changes.count, 1)
        XCTAssertNil(rec.changes[0].oldValue as? String)

        engine.setAttributeValue(element: element, attribute: attr, value: "World")
        XCTAssertEqual(engine.store["100/10"]![0].count, 1) // updated, not duplicated
        XCTAssertEqual(rec.changes.last?.oldValue as? String, "Hello")

        engine.removeElementAttributeListener(rec, qualifier: q)
        engine.setAttributeValue(element: element, attribute: attr, value: nil)
        XCTAssertNil(engine.attributeValue(element: element, attribute: attr))
        XCTAssertEqual(rec.changes.count, 2)
        PluginRegistry.removeAll()
    }

    func testPluginPropertiesAndListeners() {
        let engine = DictEngine(pluginFactory: PluginFactory(plugins: []))
        engine.setPluginProperty(pluginName: "Core", key: "X", value: 5)
        XCTAssertEqual(engine.pluginProperty(pluginName: "Core", key: "X") as? Int, 5)
        engine.setPluginProperty(pluginName: "Core", key: "X", value: nil)
        XCTAssertNil(engine.pluginProperty(pluginName: "Core", key: "X"))

        let r = Recorder()
        engine.addQualifierListener(r)
        engine.fireQualifierCreated(QualifierEvent(engine: engine, oldQualifier: nil, newQualifier: Qualifier(id: 1)))
        XCTAssertEqual(r.created, 1)
        engine.removeQualifierListener(r)
        XCTAssertTrue(engine.qualifierListeners().isEmpty)

        var created: [Int] = []
        let adapter = ElementAdapter(elementCreated: { created.append($0.newElement!.id) })
        engine.addElementListener(adapter, qualifier: nil)
        engine.elementCreated(ElementEvent(engine: engine, oldElement: nil, newElement: Element(id: 3, qualifierId: 1, name: ""), qualifierId: 1))
        XCTAssertEqual(created, [3])
    }

    func testPropertiesXmlRoundTrip() throws {
        let props = ["b": "x<y & \"z\"", "a": "Привіт"]
        let data = try PropertiesXml.store(props, comment: "Path: /p")
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("<entry key=\"a\">Привіт</entry>\n<entry key=\"b\">"))
        XCTAssertEqual(PropertiesXml.load(data), props)
    }

    func testVersionCompareAndCommandCodes() {
        XCTAssertFalse(FileIEngineImpl.isOlderVersion("2.0", "2.0.2"))
        XCTAssertTrue(FileIEngineImpl.isOlderVersion("2.1", "2.0.2"))
        XCTAssertTrue(FileIEngineImpl.isOlderVersion("2.0", "2"))
        XCTAssertFalse(FileIEngineImpl.isOlderVersion(nil, "1"))
        XCTAssertEqual(Command.typeCode(of: NewBranchCommand(engine: nil)), 17)
        XCTAssertTrue(Command.commandType(forCode: 9) == TransactionStorageCommand.self)
    }

    func testIntegrityAccessorSuit() {
        let suit = IntegrityAccessorSuit()
        XCTAssertTrue(suit.canCreateQualifier())
        final class Deny: AllowAllAccessRules { override func canCreateQualifier() -> Bool { false } }
        suit.addAccessRules(Deny())
        XCTAssertFalse(suit.canCreateQualifier())
        XCTAssertTrue(suit.canCreateAttribute())
    }
}
