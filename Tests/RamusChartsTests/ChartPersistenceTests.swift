// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import RamusCore
@testable import RamusCharts

final class ChartPersistenceTests: XCTestCase {

    func testChartLinkPersistentSchemaMatchesJava() {
        let s = ChartLinkPersistent.schema
        XCTAssertEqual(s.validationErrors, [])
        XCTAssertEqual(s.javaClassName, "com.ramussoft.chart.core.ChartLinkPersistent")
        XCTAssertEqual(s.tableName, "chart_links")
        XCTAssertEqual(s.tableType, .oneToOne)
        XCTAssertEqual(s.allFields.map { $0.name }, ["attributeId", "elementId", "otherElementId", "valueBranchId"])
        XCTAssertEqual(s.allFields.map { $0.databaseName }, ["attribute_id", "element_id", "other_element_id", "value_branch_id"])
        let other = s.field(named: "otherElementId")!
        XCTAssertEqual(other.fieldId, 2)
        XCTAssertEqual(other.type, .long)
        XCTAssertFalse(other.isPrimary)
        XCTAssertTrue(s.field(named: "attributeId")!.isAutoset)
        XCTAssertTrue(s.field(named: "elementId")!.isPrimary)
    }

    func testTableChartPersistentSchemaMatchesJava() {
        let s = TableChartPersistent.schema
        XCTAssertEqual(s.validationErrors, [])
        XCTAssertEqual(s.javaClassName, "com.ramussoft.chart.core.TableChartPersistent")
        XCTAssertEqual(s.tableName, "table_charts")
        XCTAssertEqual(s.allFields.map { $0.name }, ["attributeId", "otherElementId", "valueBranchId"])
        let a = s.field(named: "attributeId")!
        XCTAssertEqual(a.fieldId, 0)
        XCTAssertEqual(a.type, .attribute)
        XCTAssertTrue(a.isPrimary && a.isAutoset)
        let o = s.field(named: "otherElementId")!
        XCTAssertEqual(o.fieldId, 1)
        XCTAssertEqual(o.type, .long)
    }

    func testProviderAndAttributeTypes() {
        let plugins = ChartPluginProvider().plugins()
        XCTAssertEqual(plugins.map { $0.name }, ["Chart", "Chart", "Chart"])
        XCTAssertTrue(plugins[0] is ChartPlugin)
        let link = plugins[1] as! ChartLinkPlugin
        let table = plugins[2] as! TableChartPlugin
        XCTAssertEqual(link.attributeType.description, "Chart.Link")
        XCTAssertFalse(link.isComparable)
        XCTAssertFalse(link.isLight)
        XCTAssertFalse(link.isSystem)
        XCTAssertEqual(table.attributeType.description, "Chart.TableChart")
        XCTAssertTrue(table.attributePersistents.isEmpty)
        XCTAssertTrue(table.attributePropertyPersistents.first == TableChartPersistent.self)

        let factory = PluginFactory(plugins: plugins)
        XCTAssertNotNil(factory.persistentRegistry.type(forJavaClass: "com.ramussoft.chart.core.ChartLinkPersistent"))
        XCTAssertNotNil(factory.persistentRegistry.type(forJavaClass: "com.ramussoft.chart.core.TableChartPersistent"))
        XCTAssertEqual(Set(factory.attributeTypes().map { $0.description }), ["Chart.Link", "Chart.TableChart"])
    }

    func testRegisterPluginsIsIdempotent() {
        PluginRegistry.removeAll()
        RamusCharts.registerPlugins()
        RamusCharts.registerPlugins()
        XCTAssertEqual(PluginRegistry.providers.count, 1)
        XCTAssertTrue(PluginRegistry.providers[0] is ChartPluginProvider)
        PluginRegistry.removeAll()
    }

    func testChartPluginCreatesThenFindsModelObjects() {
        let engine = MemoryEngine.make()
        let charts = ChartPlugin.chartsQualifier(engine: engine)
        let sets = ChartPlugin.chartSetsQualifier(engine: engine)
        let links = ChartPlugin.chartLinksQualifier(engine: engine)
        XCTAssertEqual(charts.name, "QUALIFIER_CHARTS")
        XCTAssertEqual(sets.name, "QUALIFIER_CHART_SETS")
        XCTAssertEqual(links.name, "QUALIFIER_CHART_LINKS")
        XCTAssertTrue(charts.isSystem && sets.isSystem && links.isSystem)
        let name = engine.systemAttribute(named: "AttributeName")!
        XCTAssertEqual(charts.attributes, [name])
        XCTAssertEqual(charts.attributeForName, name.id)
        XCTAssertEqual(charts.systemAttributes.map { $0.name }, ["HierarchicalAttribute"])
        XCTAssertEqual(links.systemAttributes.map { $0.name }, [
            "ATTRIBUTE_CHART_SET_X", "ATTRIBUTE_CHART_SET_Y", "ATTRIBUTE_CHART_SET_WIDTH",
            "ATTRIBUTE_CHART_SET_HEIGHT", "ATTRIBUTE_CHART_SET", "ATTRIBUTE_CHART"])
        XCTAssertEqual(ChartPlugin.chartInSetX(engine: engine).attributeType.description, "Core.Double")
        XCTAssertEqual(ChartPlugin.chartAttribute(engine: engine).attributeType.description, "Core.Long")

        let qualifierCount = engine.qualifiersById.count
        let reopened = engine.reopen()
        XCTAssertEqual(reopened.qualifiersById.count, qualifierCount, "second init must not create qualifiers")
        XCTAssertEqual(ChartPlugin.chartsQualifier(engine: reopened).id, charts.id)
        XCTAssertEqual(ChartPlugin.chartLinksQualifier(engine: reopened).id, links.id)
        XCTAssertEqual(ChartPlugin.chartInSetHeight(engine: reopened).id, ChartPlugin.chartInSetHeight(engine: engine).id)
    }

    /// A stream exactly as Java's identity Transformer writes it.
    static let javaXML = """
    <?xml version="1.0" encoding="UTF-8" standalone="no"?><chart-source chart-type="Bar"><qualifier qualifier-id="12" elements-load-type="selected"><elements><source element-id="101"/><source element-id="102"/></elements><attributes/><filters/></qualifier><preferences><property key="bar-value-axis-label" value="Sum &amp; &lt;total&gt;"/><property key="bar-attribute-value-1" value="8"/><property key="bar-attribute-key" value="7"/><property key="source-type" value="elements"/><property key="bar-attribute-value-0" value="9"/><property key="bar-orientation" value="bar-orientation-horizontal"/></preferences></chart-source>
    """

    func testReadsJavaWrittenXML() {
        let engine = MemoryEngine.make()
        let s = ChartSource(engine: engine)
        XCTAssertTrue(s.load(data: Data(Self.javaXML.utf8)))
        XCTAssertEqual(s.chartType, "Bar")
        XCTAssertEqual(s.qualifierSources.count, 1)
        XCTAssertEqual(s.qualifierSources[0].qualifierId, 12)
        XCTAssertEqual(s.qualifierSources[0].elementsLoadType, "selected")
        XCTAssertEqual(s.qualifierSources[0].elementSources.map { $0.elementId }, [101, 102])
        XCTAssertEqual(s.property("bar-value-axis-label"), "Sum & <total>")
        // Java Hashtable order of the loaded keys: value-1 before value-0.
        XCTAssertEqual(s.propertyAttributeIds("bar-attribute-value-"), [8, 9])
        XCTAssertEqual(s.orderedPreferences.map { $0.key }, ["bar-attribute-value-1", "bar-attribute-value-0", "source-type", "bar-orientation", "bar-attribute-key", "bar-value-axis-label"])
        XCTAssertEqual(s.longProperty("bar-attribute-key"), 7)
        XCTAssertEqual(ChartOrientation(preferenceValue: s.property(ChartConstants.barOrientation)), .horizontal)
    }

    func testWritesJavaFormatAndRoundTrips() {
        let engine = MemoryEngine.make()
        let s = ChartSource(engine: engine)
        s.chartType = "Pie"
        let q = s.createQualifierSource()
        q.qualifierId = 5
        let e = s.createElementSource(); e.elementId = 6
        q.elementSources = [e]
        let f = s.createFilterSource(); f.attributeId = 3; f.value = "77"
        q.filterSources = [f]
        let a = s.createAttributeSource(); a.attributeId = 4
        q.attributeSources = [a]
        s.qualifierSources = [q]
        s.setProperty("pie-attribute-key", "1")
        s.setProperty("x", "a\"b\nc")
        let text = String(decoding: s.save(), as: UTF8.self)
        XCTAssertEqual(text, """
        <?xml version="1.0" encoding="UTF-8" standalone="no"?><chart-source chart-type="Pie"><qualifier qualifier-id="5" elements-load-type="selected"><elements><source element-id="6"/></elements><attributes><source attribute-id="4"/></attributes><filters><source attribute-id="3" filter-value="77"/></filters></qualifier><preferences><property key="x" value="a&quot;b&#10;c"/><property key="pie-attribute-key" value="1"/></preferences></chart-source>
        """)
        let r = ChartSource(engine: engine)
        XCTAssertTrue(r.load(data: s.save()))
        XCTAssertEqual(r.chartType, "Pie")
        XCTAssertEqual(r.property("x"), "a\"b\nc")
        XCTAssertEqual(r.qualifierSources[0].filterSources[0].value, "77")
        XCTAssertEqual(r.qualifierSources[0].attributeSources[0].attributeId, 4)
        XCTAssertEqual(r.save(), s.save())
    }

    func testMissingLoadTypeDefaultsToSelectedAndGarbageIsRejected() {
        let engine = MemoryEngine.make()
        let s = ChartSource(engine: engine)
        XCTAssertTrue(s.load(data: Data("<chart-source chart-type=\"Pie\"><qualifier qualifier-id=\"1\"/></chart-source>".utf8)))
        XCTAssertEqual(s.qualifierSources[0].elementsLoadType, QualifierSource.elementsLoadTypeSelected)
        XCTAssertFalse(s.load(data: Data("not xml <".utf8)))
        XCTAssertEqual(s.chartType, "Pie", "failed load leaves the source unchanged")
    }

    func testPropertyAttributesReplaceAndPreferencePath() {
        let engine = MemoryEngine.make()
        let s = ChartSource(engine: engine)
        s.setPropertyAttributeIds("p-", [5, 6, 7])
        s.setPropertyAttributeIds("p-", [9])
        XCTAssertEqual(s.preferences.keys.sorted(), ["p-0"])
        XCTAssertEqual(s.propertyAttributeIds("p-"), [9])
        s.setAttributeProperty("k", attributeId: nil)
        XCTAssertNil(s.property("k"))
        XCTAssertEqual(ChartSource.preferencesPath(elementId: 767, attributeId: 17), "/elements/767/17/chart.xml")
    }
}
