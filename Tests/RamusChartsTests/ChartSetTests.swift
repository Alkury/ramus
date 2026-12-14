// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.

import XCTest
import RamusCore
import RamusAttributes
@testable import RamusCharts

final class ChartSetTests: XCTestCase {
    var engine: MemoryEngine!
    var nameAttr: Attribute!, value: Attribute!
    var q: Qualifier!
    var rows: [Element] = []

    override func setUp() {
        engine = MemoryEngine.make()
        nameAttr = engine.userAttribute("Name", "Text")
        value = engine.userAttribute("Value", "Double")
        q = engine.userQualifier("Q", attributes: [nameAttr, value])
        rows = [engine.row(q, [nameAttr: "a", value: 1.0]), engine.row(q, [nameAttr: "b", value: 2.0])]
    }

    private func makeChart(_ title: String) -> Element {
        ChartOperations.createChart(engine: engine, name: title, configuration: ChartConfiguration(
            chartType: "Pie",
            source: ChartSourceSelection(qualifierSelections: [.init(qualifierId: q.id, elementIds: rows.map { $0.id })]),
            pieKeyAttributeId: nameAttr.id, pieValueAttributeId: value.id))
    }

    func testChartSetLifecycle() {
        let c1 = makeChart("One"), c2 = makeChart("Two")
        let set = ChartOperations.createChartSet(engine: engine, name: "Board")
        XCTAssertEqual(ChartOperations.chartSets(engine: engine).map { $0.name }, ["Board"])
        XCTAssertEqual(ChartOperations.charts(engine: engine).map { $0.name }, ["One", "Two"])

        let links = ChartOperations.addCharts(engine: engine, charts: [c1], toChartSet: set, x: 50, y: 60)
        ChartOperations.addCharts(engine: engine, charts: [c2], toChartSet: set)
        XCTAssertEqual(links.count, 1)
        XCTAssertEqual(ChartPlugin.chartLink(engine: engine, chartSet: set, chart: c1)?.id, links[0].id)

        var layout = ChartOperations.chartSetLayout(engine: engine, chartSet: set)
        XCTAssertEqual(layout.items.count, 2)
        let b1 = layout.items.first { $0.chart?.id == c1.id }!
        XCTAssertEqual([b1.x, b1.y, b1.width, b1.height], [50, 60, 340, 300])
        let b2 = layout.items.first { $0.chart?.id == c2.id }!
        XCTAssertEqual([b2.x, b2.y], [10, 10])
        XCTAssertEqual(layout.boundingBox, ChartRect(x: 10, y: 10, width: 380, height: 350))

        ChartOperations.moveChartLink(engine: engine, link: links[0], x: 400, y: 10)
        ChartOperations.resizeChartLink(engine: engine, link: links[0], width: 200, height: 100)
        layout = ChartOperations.chartSetLayout(engine: engine, chartSet: set)
        XCTAssertEqual(layout.boundingBox, ChartRect(x: 10, y: 10, width: 590, height: 300))

        // Print: imageable 295 x 150 -> zoom = min(0.5, 0.5) * 2 = 1, drawn at 0.5
        let placements = layout.printPlacements(imageable: ChartRect(x: 20, y: 30, width: 295, height: 150))
        let p1 = placements.first { $0.item.link.id == links[0].id }!
        XCTAssertEqual(p1.pageRect, ChartRect(x: 20 + 195, y: 30, width: 100, height: 50))
        XCTAssertEqual(p1.layoutWidth, 200)
        XCTAssertEqual(p1.renderScale, 0.5)

        // Deleting a chart removes its links; deleting the set removes the rest.
        ChartOperations.deleteCharts(engine: engine, charts: [c1])
        XCTAssertNil(engine.element(withId: c1.id))
        XCTAssertEqual(ChartPlugin.chartLinks(engine: engine, chartSet: set).count, 1)
        ChartOperations.deleteChartSets(engine: engine, chartSets: [set])
        XCTAssertNil(engine.element(withId: set.id))
        XCTAssertTrue(engine.elements(qualifierId: ChartPlugin.chartLinksQualifier(engine: engine).id).isEmpty)
        XCTAssertNotNil(engine.element(withId: c2.id))
    }

    func testCreatedRowsAreChainedInTheHierarchy() {
        let h = engine.systemAttribute(named: "HierarchicalAttribute")!
        let c1 = makeChart("One"), c2 = makeChart("Two"), c3 = makeChart("Three")
        func hp(_ e: Element) -> HierarchicalPersistent { engine.attributeValue(element: e, attribute: h) as! HierarchicalPersistent }
        XCTAssertEqual([hp(c1).parentElementId, hp(c1).previousElementId], [-1, -1])
        XCTAssertEqual([hp(c2).parentElementId, hp(c2).previousElementId], [-1, c1.id])
        XCTAssertEqual(hp(c3).previousElementId, c2.id)
    }

    func testRemoveLinkKeepsChart() {
        let c = makeChart("C")
        let set = ChartOperations.createChartSet(engine: engine)
        XCTAssertEqual(set.name, "")
        let link = ChartOperations.addCharts(engine: engine, charts: [c], toChartSet: set)[0]
        ChartOperations.removeChartLink(engine: engine, link: link)
        XCTAssertTrue(ChartPlugin.chartBounds(engine: engine, chartSet: set).isEmpty)
        XCTAssertNotNil(engine.element(withId: c.id))
    }

    func testChartViewObserver() {
        let chart = makeChart("Watched")
        var events: [ChartViewEvent] = []
        let obs = ChartViewObserver(engine: engine, chart: chart) { events.append($0) }

        engine.setAttributeValue(element: rows[0], attribute: value, value: 5.0)
        XCTAssertEqual(events, [.reload])

        events = []
        ChartOperations.rename(engine: engine, element: chart, name: "New title")
        XCTAssertEqual(events, [.titleChanged("New title"), .reload])

        events = []
        var config = ChartOperations.configuration(engine: engine, chart: chart)!
        config.source.qualifierSelections = [.init(qualifierId: q.id, elementIds: [rows[1].id])]
        ChartOperations.updateChart(engine: engine, chart: chart, name: "New title", configuration: config)
        XCTAssertTrue(events.contains(.reload))
        events = []
        engine.setAttributeValue(element: rows[0], attribute: value, value: 6.0)
        XCTAssertEqual(events, [], "row 0 is no longer part of the chart after reinit")

        ChartOperations.deleteCharts(engine: engine, charts: [chart])
        XCTAssertEqual(events.last, .removed)
        obs.close()
        events = []
        engine.setAttributeValue(element: rows[1], attribute: value, value: 7.0)
        XCTAssertEqual(events, [])
    }

    func testChartSetViewObserver() {
        let c = makeChart("C")
        let set = ChartOperations.createChartSet(engine: engine, name: "S")
        var events: [ChartSetViewEvent] = []
        let obs = ChartSetViewObserver(engine: engine, chartSet: set) { events.append($0) }

        let link = ChartOperations.addCharts(engine: engine, charts: [c], toChartSet: set, x: 1, y: 2)[0]
        guard case .chartAdded(let b)? = events.last else { return XCTFail("\(events)") }
        XCTAssertEqual(b.link.id, link.id)
        XCTAssertEqual(obs.layout.items.count, 1)

        events = []
        ChartOperations.moveChartLink(engine: engine, link: link, x: 30, y: 40)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(obs.layout.items[0].x, 30)
        XCTAssertEqual(obs.layout.items[0].y, 40)

        events = []
        ChartOperations.rename(engine: engine, element: set, name: "S2")
        XCTAssertEqual(events, [.titleChanged("S2")])

        events = []
        ChartOperations.removeChartLink(engine: engine, link: link)
        XCTAssertEqual(events, [.chartRemoved(linkId: link.id)])

        ChartOperations.deleteChartSets(engine: engine, chartSets: [set])
        XCTAssertEqual(events.last, .chartSetRemoved)
        obs.close()
        obs.close()
    }
}
