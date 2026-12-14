// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import RamusCore
@testable import RamusCharts

final class ChartDataTests: XCTestCase {
    var engine: MemoryEngine!
    var nameAttr: Attribute!, sales: Attribute!, cost: Attribute!, region: Attribute!
    var q: Qualifier!
    var rows: [Element] = []

    override func setUp() {
        engine = MemoryEngine.make()
        nameAttr = engine.userAttribute("Name", "Text")
        region = engine.userAttribute("Region", "Text")
        sales = engine.userAttribute("Sales", "Double")
        cost = engine.userAttribute("Cost", "Long")
        q = engine.userQualifier("Shops", attributes: [nameAttr, region, sales, cost])
        rows = [
            engine.row(q, [nameAttr: "A", region: "North", sales: 10.0, cost: 4]),
            engine.row(q, [nameAttr: "B", region: "South", sales: 20.0]),
            engine.row(q, [nameAttr: "C", region: "North", sales: 5.0, cost: 1]),
            engine.row(q, [nameAttr: "D", sales: 99.0]),                  // no region
        ]
    }

    private func elementsSelection() -> ChartSourceSelection {
        ChartSourceSelection(sourceType: .elements,
                             qualifierSelections: [.init(qualifierId: q.id, elementIds: rows.map { $0.id })])
    }

    func testBarChartComputation() throws {
        let config = ChartConfiguration(chartType: "Bar", source: elementsSelection(),
                                        barKeyAttributeId: nameAttr.id, barValueAttributeIds: [sales.id, cost.id],
                                        barCategoryAxisLabel: "Shop", barValueAxisLabel: "UAH", barOrientation: .horizontal)
        let chart = ChartOperations.createChart(engine: engine, name: "Sales", configuration: config)
        XCTAssertEqual(engine.transactions, ["start", "commit"])
        XCTAssertEqual(chart.name, "Sales")
        let r = try ChartOperations.chartResult(engine: engine, chart: chart)
        XCTAssertEqual(r.spec.kind, .bar)
        XCTAssertEqual(r.spec.title, "Sales")
        XCTAssertEqual(r.spec.orientation, .horizontal)
        XCTAssertEqual(r.spec.categoryAxis?.label, "Shop")
        XCTAssertEqual(r.spec.valueAxis?.label, "UAH")
        XCTAssertTrue(r.spec.isThreeDimensional)
        XCTAssertTrue(r.spec.legend.isVisible)
        XCTAssertEqual(r.data.categories, ["A", "B", "C", "D"])
        // Java iterated the Hashtable keys: bar-attribute-value-1 comes before -0.
        XCTAssertEqual(r.data.series.map { $0.name }, ["Cost", "Sales"])
        XCTAssertEqual(r.data.series[0].values, [4, nil, 1, nil])
        XCTAssertEqual(r.data.series[1].values, [10, 20, 5, 99])
        XCTAssertEqual(r.data.series[0].paint, ChartPaint.barFirstSeries)
        XCTAssertEqual(r.data.series[1].paint.color, ChartColor.defaultPalette[0])
        XCTAssertEqual(r.data.valueRange, 0...99)
    }

    func testBarDuplicateCategoriesOverwrite() throws {
        let config = ChartConfiguration(chartType: "Bar", source: elementsSelection(),
                                        barKeyAttributeId: region.id, barValueAttributeIds: [sales.id])
        let chart = ChartOperations.createChart(engine: engine, name: "By region", configuration: config)
        let r = try ChartOperations.chartResult(engine: engine, chart: chart)
        XCTAssertEqual(r.data.categories, ["North", "South"])
        XCTAssertEqual(r.data.series[0].values, [5, 20], "DefaultCategoryDataset.addValue replaces")
    }

    func testPieChartComputationAndNotSetUp() throws {
        var config = ChartConfiguration(chartType: "Pie", source: elementsSelection(),
                                        pieKeyAttributeId: nameAttr.id, pieValueAttributeId: cost.id)
        let chart = ChartOperations.createChart(engine: engine, name: "Cost share", configuration: config)
        let r = try ChartOperations.chartResult(engine: engine, chart: chart)
        XCTAssertEqual(r.spec.kind, .pie)
        XCTAssertFalse(r.spec.isThreeDimensional)
        XCTAssertEqual(r.data.slices.map { $0.key }, ["A", "C"])
        XCTAssertEqual(r.data.slices.map { $0.value }, [4, 1])
        XCTAssertEqual(r.data.slices[0].fraction, 0.8, accuracy: 1e-9)
        XCTAssertEqual(r.data.slices.map { $0.paint.color }, [ChartColor.palette(0), ChartColor.palette(1)])

        config.pieValueAttributeId = nil
        XCTAssertFalse(config.isSetUp)
        ChartOperations.updateChart(engine: engine, chart: chart, name: "Renamed", configuration: config)
        XCTAssertEqual(engine.element(withId: chart.id)?.name, "Renamed")
        XCTAssertThrowsError(try ChartOperations.chartResult(engine: engine, chart: chart)) {
            XCTAssertEqual($0 as? ChartError, .notSetUp)
        }
        let source = ChartOperations.chartSource(engine: engine, chart: chart)!
        XCTAssertNil(source.property(ChartConstants.pieAttributeValue))
        XCTAssertEqual(source.property(ChartConstants.sourceType), "elements")
    }

    func testConfigurationRoundTrip() {
        let config = ChartConfiguration(chartType: "Bar", source: elementsSelection(),
                                        barKeyAttributeId: nameAttr.id, barValueAttributeIds: [cost.id, sales.id],
                                        barCategoryAxisLabel: "", barValueAxisLabel: "v", barOrientation: .vertical)
        let chart = ChartOperations.createChart(engine: engine, name: "X", configuration: config)
        let loaded = ChartOperations.configuration(engine: engine, chart: chart)!
        XCTAssertEqual(loaded.chartType, "Bar")
        XCTAssertEqual(loaded.barKeyAttributeId, nameAttr.id)
        XCTAssertEqual(loaded.barValueAttributeIds, [sales.id, cost.id], "Hashtable order, as Java")
        XCTAssertEqual(loaded.barValueAxisLabel, "v")
        XCTAssertEqual(loaded.source.sourceType, .elements)
        XCTAssertEqual(loaded.source.selectedElementIds, rows.map { $0.id })
        let source = ChartOperations.chartSource(engine: engine, chart: chart)!
        XCTAssertEqual(source.property(ChartConstants.barCategoryAxisLabel), "", "empty labels are stored")
        XCTAssertEqual(source.property(ChartConstants.barOrientation), "bar-orientation-vertical")
    }

    func testPreviewDoesNotTouchTheModel() throws {
        let before = engine.elementsById.count
        let config = ChartConfiguration(chartType: "Pie", source: elementsSelection(),
                                        pieKeyAttributeId: nameAttr.id, pieValueAttributeId: sales.id)
        let r = try ChartOperations.preview(engine: engine, title: "Preview", configuration: config)
        XCTAssertEqual(r.spec.title, "Preview")
        XCTAssertEqual(r.data.slices.count, 4)
        XCTAssertEqual(engine.elementsById.count, before)
    }

    func testDeletedElementsAreSkipped() throws {
        let config = ChartConfiguration(chartType: "Pie", source: elementsSelection(),
                                        pieKeyAttributeId: nameAttr.id, pieValueAttributeId: sales.id)
        let chart = ChartOperations.createChart(engine: engine, name: "P", configuration: config)
        engine.deleteElement(id: rows[0].id)
        let r = try ChartOperations.chartResult(engine: engine, chart: chart)
        XCTAssertEqual(r.data.slices.map { $0.key }, ["B", "C", "D"])
        // ids of deleted elements survive a load/save cycle
        let s = ChartOperations.chartSource(engine: engine, chart: chart)!
        XCTAssertEqual(s.qualifierSources[0].elementSources.count, 4)
    }

    func testTableSourceMode() throws {
        // A Core.Table attribute "Items" on qualifier Orders; its table qualifier holds rows
        // linked to the owner through TableElementIdAttribute.
        let items = engine.userAttribute("Items", "Table")
        let orders = engine.userQualifier("Orders", attributes: [nameAttr, items])
        let tableQ = engine.createSystemQualifier()
        tableQ.name = "TableQualifier_\(items.id)"
        let product = engine.userAttribute("Product", "Text")
        let qty = engine.userAttribute("Qty", "Double")
        tableQ.attributes = [product, qty]
        engine.updateQualifier(tableQ)
        let tableId = engine.systemAttribute(named: "TableElementIdAttribute")!

        let order1 = engine.row(orders, [nameAttr: "Order 1"])
        let order2 = engine.row(orders, [nameAttr: "Order 2"])
        let r1 = engine.row(tableQ, [product: "Nuts", qty: 3.0, tableId: order1.id])
        let r2 = engine.row(tableQ, [product: "Bolts", qty: 7.0, tableId: order1.id])
        _ = engine.row(tableQ, [product: "Glue", qty: 1.0, tableId: order2.id])
        // explicit row order: r2 before r1
        engine.setStream(path: DefaultChartStandardAttributes.tablePath(elementId: order1.id, attributeId: items.id),
                         data: Data("\(r2.id) \(r1.id) ".utf8))

        var selection = ChartSourceSelection.new(engine: engine)
        XCTAssertEqual(selection.tableAttributeId, items.id, "combo defaults to the first table attribute")
        selection.setSourceType(.table)
        selection.select(elementIds: [order1.id], inQualifier: orders.id)
        let config = ChartConfiguration(chartType: "Bar", source: selection,
                                        barKeyAttributeId: product.id, barValueAttributeIds: [qty.id])
        let chart = ChartOperations.createChart(engine: engine, name: "Order lines", configuration: config)

        let src = ChartOperations.chartSource(engine: engine, chart: chart)!
        XCTAssertEqual(src.property("source-type"), "table")
        let qs = src.qualifierSources[0]
        XCTAssertEqual(qs.qualifierId, tableQ.id)
        XCTAssertEqual(qs.elementsLoadType, "all")
        XCTAssertEqual(qs.filterSources[0].attributeId, tableId.id)
        XCTAssertEqual(qs.filterSources[0].value, String(order1.id))
        XCTAssertEqual(qs.elementSources.map { $0.elementId }, [order1.id], "Java keeps the owner element source")

        let r = try ChartOperations.chartResult(engine: engine, chart: chart)
        XCTAssertEqual(r.data.categories, ["Bolts", "Nuts"])
        XCTAssertEqual(r.data.series[0].values, [7, 3])

        // Reading it back into the editor converts to the owner selection (changeSourceForTable)
        let back = ChartConfiguration(source: src)
        XCTAssertEqual(back.source.sourceType, .table)
        XCTAssertEqual(back.source.tableOwnerElementId, order1.id)
        XCTAssertEqual(back.source.tableAttributeId, items.id)
        XCTAssertEqual(back.source.qualifierSelections, [.init(qualifierId: orders.id, elementIds: [order1.id])])

        // Chart.TableChart attribute: same chart over another owner's rows
        let tc = engine.createAttribute(TableChartPlugin.attributeType)
        tc.name = "Lines chart"
        engine.updateAttribute(tc)
        ChartOperations.setTableChart(engine: engine, attribute: tc, chart: chart)
        XCTAssertEqual(ChartOperations.tableChart(engine: engine, attribute: tc)?.id, chart.id)
        let stored = engine.values["-1/\(tc.id)"]!.first as! TableChartPersistent
        XCTAssertEqual(stored.attributeId, tc.id, "autoset attributeId")
        let r2b = try ChartOperations.tableChartResult(engine: engine, attribute: tc, element: order2)
        XCTAssertEqual(r2b.spec.title, "Order 2")
        XCTAssertEqual(r2b.data.categories, ["Glue"])
    }

    func testChartLinkAttribute() {
        let link = engine.createAttribute(ChartLinkPlugin.attributeType)
        link.name = "Dashboard"
        engine.updateAttribute(link)
        let chart = ChartOperations.createChart(engine: engine, name: "C", configuration: ChartConfiguration(chartType: "Pie"))
        ChartOperations.setLinkedChart(engine: engine, element: rows[0], attribute: link, chart: chart)
        XCTAssertEqual(engine.attributeValue(element: rows[0], attribute: link) as? Int, chart.id)
        XCTAssertTrue(engine.values["\(rows[0].id)/\(link.id)"]!.first is ChartLinkPersistent)
        XCTAssertEqual(ChartOperations.linkedChart(engine: engine, element: rows[0], attribute: link)?.id, chart.id)
        XCTAssertEqual(ChartOperations.linkCellText(value: chart.id, language: "en"), "Chart")
        ChartOperations.setLinkedChart(engine: engine, element: rows[0], attribute: link, chart: nil)
        XCTAssertNil(ChartOperations.linkedChart(engine: engine, element: rows[0], attribute: link))
        XCTAssertNil(ChartOperations.linkCellText(value: nil))
    }

    func testStringsAndTypes() {
        XCTAssertEqual(ChartStrings.string("ChartType.Bar", language: "uk"), "Стовпчикова")
        XCTAssertEqual(ChartStrings.string("Error.chartNotSetuped", language: "en"), "Please, setup the diagram first!")
        XCTAssertEqual(ChartStrings.string("Nope", language: "ru"), "Nope")
        XCTAssertEqual(ChartTypeRegistry.shared.chartTypes.map { $0.type }, ["Bar", "Pie"])
        XCTAssertEqual(ChartTypeRegistry.shared.chartType("Pie")?.title(language: "ru"), "Круговой")
    }
}
