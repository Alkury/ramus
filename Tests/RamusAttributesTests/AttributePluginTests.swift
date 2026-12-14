// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import RamusCore
@testable import RamusAttributes

final class AttributePluginTests: XCTestCase {
    private var engine: TestEngine!
    private var factory: PluginFactory!

    override func setUp() {
        super.setUp()
        (engine, factory) = makeTestEngine()
    }

    override func tearDown() {
        factory.clear()
        engine = nil
        super.tearDown()
    }

    private func type(_ t: String) -> AttributeType { AttributeType(pluginName: "Core", typeName: t) }

    private func attribute(_ t: String, name: String = "") -> Attribute {
        let a = engine.createAttribute(type(t))
        a.name = name.isEmpty ? t : name
        engine.updateAttribute(a)
        return a
    }

    // MARK: Suit

    func testPluginOrderMatchesJava() {
        let names = SimpleAttributePluginSuit().plugins().map { p -> String in
            if let a = p as? AttributePlugin { return a.name + "." + a.typeName }
            return String(describing: Swift.type(of: p))
        }
        XCTAssertEqual(names, ["Core.Hierarchical", "StandardAttributesPlugin", "Core.Icon", "Core.Text", "Core.Double",
                               "Core.Long", "Core.Date", "Core.Boolean", "Core.OtherElement", "Core.ElementList",
                               "Core.Variant", "Core.File", "Core.HTMLText", "Core.Table", "Core.Currency", "Core.Price",
                               "AutochangePlugin"])
        XCTAssertEqual(factory.systemAttributeTypes().map { $0.description }, ["Core.Hierarchical", "Core.Icon", "Core.ElementList"])
    }

    func testEvalHooksKeepJavaOrder() {
        final class FakeFunction: AbstractAttributePlugin {
            override var name: String { "Eval" }
            override var typeName: String { "Function" }
            override var isSystem: Bool { true }
            override var attributeConverter: AttributeConverter { IconPlugin.Converter() }
        }
        final class FakeEval: AbstractPlugin { override var name: String { "Eval" } }
        SimpleAttributePluginSuit.functionPluginFactory = { FakeFunction() }
        SimpleAttributePluginSuit.evalPluginFactory = { FakeEval() }
        defer {
            SimpleAttributePluginSuit.functionPluginFactory = nil
            SimpleAttributePluginSuit.evalPluginFactory = nil
        }
        let plugins = SimpleAttributePluginSuit().plugins()
        XCTAssertTrue(plugins[3] is FakeFunction)
        XCTAssertTrue(plugins.last is FakeEval)
        XCTAssertTrue(plugins[plugins.count - 2] is AutochangePlugin)
    }

    func testRegisterPluginsIsIdempotent() {
        PluginRegistry.removeAll()
        RamusAttributes.registerPlugins()
        RamusAttributes.registerPlugins()
        XCTAssertEqual(PluginRegistry.providers.count, 1)
        XCTAssertTrue(PluginRegistry.providers[0] is SimpleAttributePluginSuit)
        PluginRegistry.removeAll()
    }

    // MARK: Simple types

    func testSimpleValueRoundTrips() {
        let q = makeQualifier(engine, name: "Q", nameAttribute: attribute("Text", name: "Name"))
        let e = engine.createElement(qualifierId: q.id)
        let cases: [(String, Any, (Any?) -> Bool)] = [
            ("Text", "hello", { ($0 as? String) == "hello" }),
            ("Double", 2.5, { ($0 as? Double) == 2.5 }),
            ("Long", 42, { ($0 as? Int) == 42 }),
            ("Date", Date(timeIntervalSince1970: 1000), { ($0 as? Date) == Date(timeIntervalSince1970: 1000) }),
            ("Boolean", true, { ($0 as? Bool) == true }),
            ("Currency", 10.25, { ($0 as? Double) == 10.25 }),
        ]
        for (t, value, check) in cases {
            let a = attribute(t)
            engine.setAttributeValue(element: e, attribute: a, value: value)
            XCTAssertTrue(check(engine.attributeValue(element: e, attribute: a)), t)
            engine.setAttributeValue(element: e, attribute: a, value: nil)
            XCTAssertNil(engine.attributeValue(element: e, attribute: a), t)
        }
        let b = attribute("Boolean", name: "B")
        engine.setAttributeValue(element: e, attribute: b, value: false)
        XCTAssertEqual(engine.rows(BooleanPersistent.self).first?.value, 0)
        // Java accepted only Long for Core.Long; Swift accepts any integer type.
        let l = attribute("Long", name: "L")
        engine.setAttributeValue(element: e, attribute: l, value: Int64(7))
        XCTAssertEqual(engine.attributeValue(element: e, attribute: l) as? Int, 7)
        // Name sync (Core.Text attributeForName).
        engine.setAttributeValue(element: e, attribute: q.attributes[0], value: "Elem")
        XCTAssertEqual(engine.element(withId: e.id)?.name, "Elem")
    }

    func testFindObjects() {
        let text = factory.attributeConverter(for: type("Text"))
        XCTAssertNil(text.findObjects(for: nil))
        XCTAssertEqual(text.findObjects(for: "x")?.first?.field, "value")
        XCTAssertEqual(factory.attributeConverter(for: type("Long")).findObjects(for: 1)?.first?.field, "value")
        XCTAssertEqual(factory.attributeConverter(for: type("OtherElement")).findObjects(for: 1)?.first?.field, "other_element")
        XCTAssertNil(factory.attributeConverter(for: type("Double")).findObjects(for: 1.0))
    }

    func testCurrencyProperty() {
        let a = attribute("Currency")
        XCTAssertNil(engine.attributeValue(element: nil, attribute: a))
        let p = CurrencyPropertyPersistent()
        p.code = "UAH"
        engine.setAttributeValue(element: nil, attribute: a, value: p)
        let read = engine.attributeValue(element: nil, attribute: a) as? CurrencyPropertyPersistent
        XCTAssertEqual(read?.code, "UAH")
        XCTAssertEqual(read?.attribute, a.id)
    }

    func testPriceSortedByStartDate() {
        let q = makeQualifier(engine, name: "Q", nameAttribute: attribute("Text", name: "Name"))
        let e = engine.createElement(qualifierId: q.id)
        let a = attribute("Price")
        let p1 = PricePersistent(); p1.value = 1; p1.startDate = Date(timeIntervalSince1970: 200)
        let p2 = PricePersistent(); p2.value = 2; p2.startDate = nil
        let p3 = PricePersistent(); p3.value = 3; p3.startDate = Date(timeIntervalSince1970: 100)
        engine.setAttributeValue(element: e, attribute: a, value: Price(data: [p1, p2, p3]))
        XCTAssertEqual(engine.rows(PricePersistent.self).map { $0.position }.sorted(), [0, 1, 2])
        let price = engine.attributeValue(element: e, attribute: a) as? Price
        XCTAssertEqual(price?.data.map { $0.value }, [2, 3, 1])
        XCTAssertEqual(price?.description, "")
        engine.setAttributeValue(element: e, attribute: a, value: nil)
        XCTAssertEqual((engine.attributeValue(element: e, attribute: a) as? Price)?.data.count, 0)
    }

    func testIconAndHierarchical() {
        let q = makeQualifier(engine, name: "Q", nameAttribute: attribute("Text", name: "Name"))
        let e = engine.createElement(qualifierId: q.id)
        let icons = StandardAttributesPlugin.iconsAttribute(engine)!
        let icon = IconPersistent()
        icon.icon = Data([0x89, 0x50, 0x4E, 0x47])
        icon.name = "png"
        engine.setAttributeValue(element: e, attribute: icons, value: icon)
        XCTAssertEqual(engine.attributeValue(element: e, attribute: icons) as? IconPersistent, icon)

        let h = StandardAttributesPlugin.hierarchicalAttribute(engine)
        XCTAssertTrue(q.systemAttributes.contains(h), "HierarchicalPlugin adds the attribute to new qualifiers")
        engine.setAttributeValue(element: e, attribute: h, value: HierarchicalPersistent(parentElementId: -1, previousElementId: -1))
        let hp = engine.attributeValue(element: e, attribute: h) as? HierarchicalPersistent
        XCTAssertEqual(hp?.parentElementId, -1)
        XCTAssertEqual(hp?.elementId, e.id)
    }

    func testVariant() {
        let q = makeQualifier(engine, name: "Q", nameAttribute: attribute("Text", name: "Name"))
        let e1 = engine.createElement(qualifierId: q.id)
        let e2 = engine.createElement(qualifierId: q.id)
        let a = attribute("Variant")
        engine.setAttributeValue(element: e1, attribute: a, value: "red")
        engine.setAttributeValue(element: e2, attribute: a, value: "green")
        engine.setAttributeValue(element: e1, attribute: a, value: "green")
        XCTAssertEqual(engine.attributeValue(element: e1, attribute: a) as? String, "green")
        let props = engine.attributeValue(element: nil, attribute: a) as? [VariantPropertyPersistent]
        XCTAssertEqual(props?.map { $0.value }, ["red", "green"])
        XCTAssertEqual(props?.map { $0.variantId }, [0, 1])
        XCTAssertEqual(props?.map { $0.position }, [0, 1])
        // Reorder the variants (property value).
        let reordered = Array(props!.reversed())
        engine.setAttributeValue(element: nil, attribute: a, value: reordered)
        XCTAssertEqual((engine.attributeValue(element: nil, attribute: a) as? [VariantPropertyPersistent])?.map { $0.value },
                       ["green", "red"])
        // Unknown variant id.
        let v = engine.rows(VariantPersistent.self).first { $0.elementId == e2.id }!
        v.variantId = 77
        let t = Transaction(); t.update = [v]; t.oldUpdate = [v]
        engine.setBinaryAttribute(elementId: e2.id, attributeId: a.id, transaction: t)
        XCTAssertEqual(engine.attributeValue(element: e2, attribute: a) as? String, "WARNING: Unknown variant with variant id: 77")
    }

    func testOtherElement() {
        let nameA = attribute("Text", name: "Name")
        let target = makeQualifier(engine, name: "Target", nameAttribute: nameA)
        let source = makeQualifier(engine, name: "Source", nameAttribute: nameA)
        let t1 = engine.createElement(qualifierId: target.id)
        engine.setAttributeValue(element: t1, attribute: nameA, value: "Target one")
        let ref = attribute("OtherElement", name: "Ref")
        let prop0 = engine.attributeValue(element: nil, attribute: ref) as? OtherElementPropertyPersistent
        XCTAssertEqual(prop0?.qualifier, -1, "unset property reads as an empty persistent")
        let prop = OtherElementPropertyPersistent()
        prop.qualifier = target.id
        prop.qualifierAttribute = nameA.id
        engine.setAttributeValue(element: nil, attribute: ref, value: prop)
        source.attributes.append(ref)
        engine.updateQualifier(source)
        let s1 = engine.createElement(qualifierId: source.id)
        engine.setAttributeValue(element: s1, attribute: ref, value: t1.id)
        XCTAssertEqual(engine.attributeValue(element: s1, attribute: ref) as? Int, t1.id)
        XCTAssertEqual(engine.toUserValue(attribute: ref, element: s1, value: t1.id) as? String, "Target one")
        XCTAssertEqual(engine.findElements(qualifierId: source.id, attribute: ref, value: t1.id).map { $0.id }, [s1.id])

        let status = factory.plugins.compactMap { $0 as? OtherElementPlugin }.first!
            .elementsDeleteStatus(elementIds: [t1.id], engine: engine)
        XCTAssertEqual(status?.pluginName, "Core")
        XCTAssertEqual(status?.delete, .warning)
        XCTAssertEqual(status?.pluginAnswer,
                       "{Warning.ElementsUsedAtOtherElements}<br><table><tr><td><b>{AttributeType.Core.OtherElement}</b></td><td><b>{OtherElement.Qualifier}</b></td><td><b>{OtherElement.Attribute}</b></td></tr><tr><td></td><td> Source</td><td> Ref</td></tr></table>")

        // replaceElements re-points references.
        let t2 = engine.createElement(qualifierId: target.id)
        engine.replaceElements([t1], with: t2)
        XCTAssertEqual(engine.attributeValue(element: s1, attribute: ref) as? Int, t2.id)
    }

    func testElementList() {
        let nameA = attribute("Text", name: "Name")
        let left = makeQualifier(engine, name: "Left", nameAttribute: nameA)
        let right = makeQualifier(engine, name: "Right", nameAttribute: nameA)
        let link = attribute("ElementList", name: "Link")
        let prop = ElementListPropertyPersistent()
        prop.qualifier1 = left.id
        prop.qualifier2 = right.id
        engine.setAttributeValue(element: nil, attribute: link, value: prop)
        left.attributes.append(link); engine.updateQualifier(left)
        right.attributes.append(link); engine.updateQualifier(right)
        let l1 = engine.createElement(qualifierId: left.id)
        let r1 = engine.createElement(qualifierId: right.id)
        let r2 = engine.createElement(qualifierId: right.id)
        let other = engine.createElement(qualifierId: left.id)
        engine.setAttributeValue(element: r1, attribute: nameA, value: "R1")
        engine.setAttributeValue(element: l1, attribute: link, value: [
            ElementListPersistent(element1Id: l1.id, element2Id: r2.id),
            ElementListPersistent(element1Id: l1.id, element2Id: r1.id),
            ElementListPersistent(element1Id: other.id, element2Id: r1.id), // wrong element1 -> dropped
            ElementListPersistent(element1Id: l1.id, element2Id: other.id), // wrong qualifier -> dropped
        ])
        let fromLeft = engine.attributeValue(element: l1, attribute: link) as? [ElementListPersistent]
        XCTAssertEqual(fromLeft?.map { $0.element2Id }, [r1.id, r2.id], "sorted by (element1, element2)")
        let fromRight = engine.attributeValue(element: r1, attribute: link) as? [ElementListPersistent]
        XCTAssertEqual(fromRight?.map { $0.element1Id }, [l1.id], "fillAttributeQuery selects element2_id for the right side")
        XCTAssertEqual(ElementListPlugin.elements(engine, attribute: link, element: r1), [l1.id])

        let plugin = factory.plugins.compactMap { $0 as? ElementListPlugin }.first!
        XCTAssertEqual(plugin.qualifierDeleteStatus(qualifierId: left.id, engine: engine)?.delete, .canNot)
        XCTAssertNil(plugin.qualifierDeleteStatus(qualifierId: 9999, engine: engine))
        let status = plugin.elementsDeleteStatus(elementIds: [r1.id], engine: engine)
        XCTAssertTrue(status?.pluginAnswer?.contains("<tr><td></td><td> Left</td><td> Link</td></tr>") ?? false)

        // beforeElementDeleted listener clears the links of the deleted element.
        engine.deleteElement(id: l1.id)
        XCTAssertTrue(engine.rows(ElementListPersistent.self).isEmpty)
    }

    func testElementListWithoutPropertyIsNoOp() {
        let nameA = attribute("Text", name: "Name")
        let q = makeQualifier(engine, name: "Q", nameAttribute: nameA)
        let link = attribute("ElementList", name: "Link")
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: link, value: [ElementListPersistent(element1Id: e.id, element2Id: 1)])
        XCTAssertTrue(engine.rows(ElementListPersistent.self).isEmpty)
    }

    func testFileAndHTML() {
        let q = makeQualifier(engine, name: "Q", nameAttribute: attribute("Text", name: "Name"))
        let e = engine.createElement(qualifierId: q.id)
        let file = attribute("File")
        let fp = FilePersistent()
        fp.name = "a.txt"
        fp.path = "/tmp/a.txt"
        fp.data = Data("abc".utf8)
        engine.setAttributeValue(element: e, attribute: file, value: fp)
        let path = "/elements/\(e.id)/\(file.id)/Core/file"
        XCTAssertEqual(engine.stream(path: path), Data("abc".utf8))
        let read = engine.attributeValue(element: e, attribute: file) as? FilePersistent
        XCTAssertEqual(read?.name, "a.txt")
        XCTAssertEqual(read?.data, Data("abc".utf8))
        XCTAssertTrue(engine.pluginProperty(pluginName: "Core", key: FilePlugin.PLUGIN_NAME) is FilePlugin)
        engine.setAttributeValue(element: e, attribute: file, value: nil)
        XCTAssertNil(engine.stream(path: path))
        XCTAssertNil(engine.attributeValue(element: e, attribute: file))

        let html = attribute("HTMLText")
        engine.setAttributeValue(element: e, attribute: html, value: HTMLPage(data: Data("<b>x</b>".utf8), path: nil))
        let page = engine.attributeValue(element: e, attribute: html) as? HTMLPage
        XCTAssertEqual(page?.description, "<b>x</b>")
        XCTAssertEqual(page?.path, "/elements/\(e.id)/\(html.id)/Core/index.html")
        XCTAssertFalse(html.attributeType.isLight || factory.attributePlugin(for: html.attributeType)!.isLight)
    }

    func testTableProperty() {
        let table = attribute("Table")
        let g = TableGroupablePropertyPersistent()
        g.otherAttribute = 5
        g.name = "Group"
        engine.setAttributeValue(element: nil, attribute: table, value: [g])
        let read = engine.attributeValue(element: nil, attribute: table) as? [TableGroupablePropertyPersistent]
        XCTAssertEqual(read?.map { $0.name }, ["Group"])
        XCTAssertEqual(read?.first?.attribute, table.id)
    }

    func testConverterLeniencyOnBadData() {
        // Java threw on more than one row in a ONE_TO_ONE table; Swift uses the first row.
        let c = factory.attributeConverter(for: type("Text"))
        let v = c.toObject([[TextPersistent(value: "a"), TextPersistent(value: "b")]], elementId: 1, attributeId: 1, engine: engine)
        XCTAssertEqual(v as? String, "a")
    }
}
