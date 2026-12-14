// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import RamusCore
@testable import RamusAttributes

final class StandardAttributesPluginTests: XCTestCase {
    private var engine: TestEngine!
    private var factory: PluginFactory!

    override func setUp() {
        super.setUp()
        (engine, factory) = makeTestEngine()
    }

    override func tearDown() {
        StandardAttributesPlugin.isAutocreateFromQualifiers = false
        factory.clear()
        engine = nil
        super.tearDown()
    }

    func testSystemQualifiersCreatedOnEmptyEngine() {
        let names = engine.systemQualifiers().map { $0.name }
        XCTAssertEqual(names, ["HistoryQualifier", "QualifiersQualifier", "AttributesQualifier", "IconsQualifier"])
        let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
        XCTAssertEqual(qq.systemAttributes.map { $0.name },
                       ["QualifierAttributes", "QualifierId", "AttributeName", "HierarchicalAttribute"])
        XCTAssertEqual(qq.attributeForName, StandardAttributesPlugin.attributeNameAttribute(engine).id)
        let aq = StandardAttributesPlugin.attributesQualifier(engine)
        XCTAssertEqual(aq.systemAttributes.map { $0.name },
                       ["QualifierAttributes", "HierarchicalAttribute", "AttributeId", "AttributeName", "AttributeTypeName"])
        let prop = engine.attributeValue(element: nil, attribute: StandardAttributesPlugin.qualifierAttributesAttribute(engine))
            as? ElementListPropertyPersistent
        XCTAssertEqual(prop?.qualifier1, qq.id)
        XCTAssertEqual(prop?.qualifier2, aq.id)
        XCTAssertEqual(StandardAttributesPlugin.iconsQualifier(engine)?.systemAttributes.map { $0.name },
                       ["IconsAttribute", "IconsQualifierOpenFolders", "IconsQualifierClosedFolders", "IconsQualifierLeafs"])
        XCTAssertNotNil(StandardAttributesPlugin.leafIconsAttribute(engine))
        XCTAssertEqual(engine.systemAttribute(named: "TableElementIdAttribute")?.attributeType.description, "Core.Long")
        XCTAssertTrue(StandardAttributesPlugin.standardPlugin(engine) === factory.plugins[1])
        let qe = engine.createElement(qualifierId: qq.id)
        XCTAssertNotNil(SimpleAttributesUtil.qualifierId(engine, element: qe))
        XCTAssertEqual(SimpleAttributesUtil.qualifierId(engine, element: qe), StandardAttributesPlugin.qualifierId(engine, element: qe))
    }

    func testSecondEngineReloadsExistingSystemData() {
        // A second StandardAttributesPlugin on the same storage loads instead of creating.
        let plugin = StandardAttributesPlugin()
        let before = engine.systemQualifiers().count
        // Same engine: the plugin property is replaced but qualifiers are found by name.
        plugin.initialize(engine: engine, accessRules: AllowAllAccessRules())
        XCTAssertEqual(engine.systemQualifiers().count, before)
        XCTAssertEqual(StandardAttributesPlugin.qualifiersQualifier(engine).id,
                       engine.systemQualifier(named: "QualifiersQualifier")?.id)
    }

    func testAttributeMirroring() {
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        let mirror = StandardAttributesPlugin.element(engine, forAttribute: a)
        XCTAssertNotNil(mirror)
        XCTAssertEqual(StandardAttributesPlugin.attributeId(engine, element: mirror!), a.id)
        XCTAssertEqual(engine.attributeValue(element: mirror!, attribute: StandardAttributesPlugin.attributeTypeNameAttribute(engine)) as? String,
                       "Core.Text")
        a.name = "Renamed"
        engine.updateAttribute(a)
        XCTAssertEqual(engine.attributeValue(element: mirror!, attribute: StandardAttributesPlugin.attributeNameAttribute(engine)) as? String,
                       "Renamed")
        // Rename through the mirror element.
        engine.setAttributeValue(element: mirror!, attribute: StandardAttributesPlugin.attributeNameAttribute(engine), value: "Back")
        XCTAssertEqual(engine.attribute(withId: a.id)?.name, "Back")

        // New attributes are chained after the last one (hierarchy previous id).
        let b = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Long"))
        let mirrorB = StandardAttributesPlugin.element(engine, forAttribute: b)!
        let hp = engine.attributeValue(element: mirrorB, attribute: StandardAttributesPlugin.hierarchicalAttribute(engine))
            as? HierarchicalPersistent
        XCTAssertEqual(hp?.previousElementId, mirror!.id)
        XCTAssertEqual(hp?.parentElementId, -1)

        // System attribute types are not mirrored.
        let sys = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Hierarchical"))
        XCTAssertNil(StandardAttributesPlugin.element(engine, forAttribute: sys))

        engine.deleteAttribute(id: b.id)
        XCTAssertNil(StandardAttributesPlugin.element(engine, forAttribute: b))
    }

    func testQualifierMirroring() {
        let nameA = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        // Creating an element in the qualifiers-qualifier creates a qualifier.
        let qq = StandardAttributesPlugin.qualifiersQualifier(engine)
        let qe = engine.createElement(qualifierId: qq.id)
        guard let qid = StandardAttributesPlugin.qualifierId(engine, element: qe), let q = engine.qualifier(withId: qid) else {
            return XCTFail("qualifier not created")
        }
        XCTAssertFalse(q.isSystem)
        XCTAssertTrue(q.systemAttributes.contains(StandardAttributesPlugin.hierarchicalAttribute(engine)))
        // Renaming the mirror element renames the qualifier.
        engine.setAttributeValue(element: qe, attribute: StandardAttributesPlugin.attributeNameAttribute(engine), value: "Clients")
        XCTAssertEqual(engine.qualifier(withId: qid)?.name, "Clients")
        // Updating the qualifier updates the mirror's name and attribute list.
        let q2 = engine.qualifier(withId: qid)!
        q2.name = "Customers"
        q2.attributes.append(nameA)
        engine.updateQualifier(q2)
        XCTAssertEqual(engine.attributeValue(element: qe, attribute: StandardAttributesPlugin.attributeNameAttribute(engine)) as? String,
                       "Customers")
        let list = engine.attributeValue(element: qe, attribute: StandardAttributesPlugin.qualifierAttributesAttribute(engine))
            as? [ElementListPersistent]
        XCTAssertEqual(list?.map { $0.element2Id }, [StandardAttributesPlugin.element(engine, forAttribute: nameA)!.id])
        XCTAssertEqual(StandardAttributesPlugin.element(engine, qualifierId: qid)?.id, qe.id)
        // Deleting the mirror element deletes the qualifier.
        engine.deleteElement(id: qe.id)
        XCTAssertNil(engine.qualifier(withId: qid))
    }

    func testAutocreateFromQualifiers() {
        StandardAttributesPlugin.isAutocreateFromQualifiers = true
        let q = engine.createQualifier()
        XCTAssertNotNil(StandardAttributesPlugin.element(engine, qualifierId: q.id))
        engine.deleteQualifier(id: q.id)
        XCTAssertNil(StandardAttributesPlugin.element(engine, qualifierId: q.id))
    }

    func testTableAttributeHelpers() {
        let nameA = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        let owner = makeQualifier(engine, name: "Owner", nameAttribute: nameA)
        let table = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Table"))
        let column = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Double"))
        let tq = engine.createSystemQualifier()
        tq.name = StandardAttributesPlugin.tableQualifierName(table)
        tq.attributes = [column]
        tq.systemAttributes.append(StandardAttributesPlugin.tableElementIdAttribute(engine))
        engine.updateQualifier(tq)
        XCTAssertEqual(tq.name, "TableQualifier_\(table.id)")
        XCTAssertTrue(StandardAttributesPlugin.isTableQualifier(tq))
        XCTAssertEqual(StandardAttributesPlugin.attribute(engine, forTable: tq), table)
        owner.attributes.append(table)
        engine.updateQualifier(owner)

        let e = engine.createElement(qualifierId: owner.id)
        let r1 = StandardAttributesPlugin.createTableElement(engine, attribute: table, element: e)
        let r2 = StandardAttributesPlugin.createTableElement(engine, attribute: table, element: e)
        XCTAssertEqual(StandardAttributesPlugin.tableElements(engine, attribute: table, element: e).map { $0.id }, [r1.id, r2.id])
        XCTAssertEqual(StandardAttributesPlugin.element(engine, forTableElement: r1)?.id, e.id)

        // Changing a row fires a Table attribute event on the owner.
        var ownerEvents: [Int] = []
        let l = ElementAttributeAdapter { ev in if ev.attribute == table { ownerEvents.append(ev.element!.id) } }
        engine.addElementAttributeListener(l, qualifier: owner)
        engine.setAttributeValue(element: r1, attribute: column, value: 1.5)
        XCTAssertEqual(ownerEvents, [e.id])

        StandardAttributesPlugin.saveTableAttributeOrder(engine, tableElement: e, tableAttribute: table, elements: [r2, r1])
        XCTAssertEqual(engine.stream(path: StandardAttributesPlugin.tablePath(elementId: e.id, attributeId: table.id)),
                       Data("\(r2.id) \(r1.id) ".utf8))
        XCTAssertEqual(StandardAttributesPlugin.orderedTableElements(engine, attribute: table, element: e).map { $0.id }, [r2.id, r1.id])

        // TableCache edits and commits.
        let cache = TableCache(engine: engine, attribute: table, element: e)
        XCTAssertEqual(cache.rows.count, 2)
        cache.removeRow(cache.rows.first { $0.element?.id == r2.id }!)
        cache.createRow().objects[0] = 9.0
        cache.commit()
        let rows = StandardAttributesPlugin.tableElements(engine, attribute: table, element: e)
        XCTAssertEqual(rows.count, 2)
        XCTAssertFalse(rows.contains { $0.id == r2.id })
        XCTAssertEqual(rows.compactMap { engine.attributeValue(element: $0, attribute: column) as? Double }.sorted(), [1.5, 9.0])

        // Deleting the owner deletes its table rows.
        engine.deleteElement(id: e.id)
        XCTAssertTrue(engine.elements(qualifierId: tq.id).isEmpty)
        engine.removeElementAttributeListener(l, qualifier: owner)
    }

    func testHistory() {
        let nameA = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        let value = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Double"))
        let q = makeQualifier(engine, name: "Q", nameAttribute: nameA)
        engine.setProperties(path: StandardAttributesPlugin.PROPERTIES,
                             [StandardAttributesPlugin.HISTORY_QUALIFIER_KEY + String(q.id): "\(value.id) 9999"])
        XCTAssertEqual(StandardAttributesPlugin.historyQualifiers(engine), [q.id: [value.id]])
        XCTAssertEqual(StandardAttributesPlugin.historyQualifier(engine).attributes.map { $0.id }, [value.id])
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: value, value: 1.0)
        engine.setAttributeValue(element: e, attribute: value, value: 2.0)
        engine.setAttributeValue(element: e, attribute: nameA, value: "not tracked")
        let history = StandardAttributesPlugin.history(engine, element: e, attribute: value)
        // Java quirk kept: the history listener runs inside setAttribute(e, value), so
        // AbstractJournaledEngine's re-entrancy guard (missAttributes) drops the copy of the value
        // itself; records carry element, attribute and time only.
        XCTAssertEqual(history.count, 2)
        XCTAssertTrue(history.allSatisfy { $0.value == nil && $0.date != nil })
        XCTAssertTrue(StandardAttributesPlugin.hasHistory(engine, element: e, attribute: value))
        XCTAssertFalse(StandardAttributesPlugin.hasHistory(engine, element: e, attribute: nameA))
        // Removing the attribute from the configuration drops its history.
        engine.setProperties(path: StandardAttributesPlugin.PROPERTIES, [:])
        XCTAssertTrue(StandardAttributesPlugin.history(engine, element: e, attribute: value).isEmpty)
    }

    func testAutochangePlugin() {
        let a1 = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        let a2 = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Long"))
        engine.setProperties(path: AutochangePlugin.AUTO_ADD_ATTRIBUTES, [
            AutochangePlugin.AUTO_ADD_ATTRIBUTE_IDS: "\(a1.id), \(a2.id) 9999",
            AutochangePlugin.ATTRIBUTE_FOR_NAME: String(a1.id),
        ])
        let q = engine.createQualifier()
        let stored = engine.qualifier(withId: q.id)!
        XCTAssertEqual(stored.attributes.map { $0.id }, [a1.id, a2.id])
        XCTAssertEqual(stored.attributeForName, a1.id)
    }

    func testDisableAutoupdate() {
        StandardAttributesPlugin.setDisableAutoupdate(engine, true)
        XCTAssertTrue(StandardAttributesPlugin.isDisableAutoupdate(engine))
        let a = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        XCTAssertNil(StandardAttributesPlugin.element(engine, forAttribute: a))
        let q = engine.createQualifier()
        XCTAssertFalse(engine.qualifier(withId: q.id)!.systemAttributes.contains(StandardAttributesPlugin.hierarchicalAttribute(engine)))
        StandardAttributesPlugin.setDisableAutoupdate(engine, false)

        StandardAttributesPlugin.setDefaultDisableAutoupdate(true)
        XCTAssertTrue(StandardAttributesPlugin().isDefaultDisabledForTest)
        XCTAssertFalse(StandardAttributesPlugin().isDefaultDisabledForTest, "one-shot flag")
    }

    func testCreateElementAndParent() {
        let nameA = engine.createAttribute(AttributeType(pluginName: "Core", typeName: "Text"))
        let q = makeQualifier(engine, name: "Q", nameAttribute: nameA)
        let parent = StandardAttributesPlugin.createElement(engine, qualifierId: q.id, parentElementId: -1)
        let child = StandardAttributesPlugin.createElement(engine, qualifierId: q.id, parentElementId: parent.id)
        XCTAssertEqual(StandardAttributesPlugin.parentElement(engine, elementId: child.id)?.id, parent.id)
        XCTAssertNil(StandardAttributesPlugin.parentElement(engine, elementId: parent.id))
        XCTAssertTrue(StandardAttributesPlugin.isNameType(AttributeType(pluginName: "IDEF0", typeName: "DFDSName")))
        XCTAssertEqual(StandardAttributesPlugin.elementLists(engine).count, 0)
    }

    func testCanDeleteElementsDelegatesToQualifierRules() {
        final class NoQualifierDelete: AllowAllAccessRules { override func canDeleteQualifier(_ id: Int) -> Bool { false } }
        let plugin = StandardAttributesPlugin.standardPlugin(engine)
        let qe = engine.createElement(qualifierId: StandardAttributesPlugin.qualifiersQualifier(engine).id)
        XCTAssertTrue(plugin.canDeleteElements([qe.id], engine: engine))
        plugin.rules = NoQualifierDelete()
        XCTAssertFalse(plugin.canDeleteElements([qe.id], engine: engine))
    }
}

extension StandardAttributesPlugin {
    var isDefaultDisabledForTest: Bool {
        Mirror(reflecting: self).children.first { $0.label == "disableAutoupdate" }?.value as? Bool ?? false
    }
}
