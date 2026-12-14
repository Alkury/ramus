// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.

import XCTest
import RamusCore
import RamusEval
@testable import RamusReports

final class ReportEngineTests: XCTestCase {
    override class func setUp() {
        super.setUp()
        RamusReports.registerPlugins()
    }

    /// Documents (1 > 1.1, 1.2; 2) and Processes; projection "Использует" Processes -> Documents.
    func makeModel() -> (ModelBuilder, Qualifier, Qualifier) {
        let m = ModelBuilder()
        let docs = m.qualifier("Документы")
        let d1 = m.element(docs, "Внешние")
        let d11 = m.element(docs, "Нормативно-правовые акты", parent: d1)
        let d12 = m.element(docs, "Счета на оплату", parent: d1)
        let d2 = m.element(docs, "Внутренние")
        let procs = m.qualifier("Процессы")
        let p1 = m.element(procs, "Продажа")
        let p2 = m.element(procs, "Закупка")
        m.projection("Использует", procs, docs, [(p1, d11), (p1, d12), (p2, d2)])
        return (m, docs, procs)
    }

    func testConverter() {
        let js = JSSPToJsConverter("<b>\"x\"</b>\n<% var a = 1; %>\n<%=a+1%>\tz").convert()
        XCTAssertEqual(js, "doc.print(\"<b>\\\"x\\\"</b>\\n\");\n var a = 1; doc.print(\"\\n\");\ndoc.print(a+1);doc.print(\"\\tz\");")
        // an empty text segment between two tags still prints "" (as Java)
        XCTAssertEqual(JSSPToJsConverter("<%a()%><%b()%>").convert(), "doc.print(\"\");a()doc.print(\"\");b()doc.print(\"\");")
    }

    func testRowSetHierarchyCodesAndLevels() throws {
        let (m, docs, _) = makeModel()
        let data = ReportData(engine: m.engine)
        let rows = data.rows(docs)
        XCTAssertEqual(rows.rows.map(\.name), ["Внешние", "Нормативно-правовые акты", "Счета на оплату", "Внутренние"])
        XCTAssertEqual(rows.rows.map(\.code), ["1", "1.1", "1.2", "2"])
        XCTAssertEqual(rows.rows.map(\.level), [1, 2, 2, 1])
        XCTAssertEqual(ReportRow.idef0Code(rows[1]), "A1")
        XCTAssertEqual((try rows[0].attribute("Код") as? Code)?.code, "1")
        XCTAssertTrue((try rows[1].attribute("Название")) as? ReportRow === rows[1])
        XCTAssertThrowsError(try rows[0].attribute("Нет такого"))
    }

    func testQueryAndTable() throws {
        let (m, _, _) = makeModel()
        let data = ReportData(engine: m.engine)
        let rows = try data.rows(byQuery: "Процессы.Использует")
        XCTAssertEqual(rows.rows.map(\.name), ["Нормативно-правовые акты", "Счета на оплату", "Внутренние"])
        let table = rows.toTable()
        XCTAssertEqual(table.columnCount, 2)
        XCTAssertEqual(table.rowCount, 3)
        XCTAssertEqual(table.cell(row: 0, column: 0)?.name, "Продажа")
        XCTAssertEqual(table.cell(row: 2, column: 0)?.name, "Закупка")
        XCTAssertThrowsError(try data.rows(byQuery: "Процессы.Неизвестно"))
    }

    func testXMLReport() throws {
        let (m, _, procs) = makeModel()
        let form = """
        <?xml version="1.0" encoding="UTF-8"?><Report><attribute name="BaseRow">\(procs.id)</attribute>\
        <Label><attribute name="Text">[Процессы.Код] [Процессы.Название]</attribute><attribute name="FontType">1</attribute></Label>\
        <Table><attribute name="Quary">[Процессы.Использует]</attribute><attribute name="Border">1</attribute>\
        <TitleElement><attribute name="Text">№</attribute></TitleElement><TitleElement><attribute name="Text">Документ</attribute></TitleElement>\
        <BodyElement><attribute name="Text">[Процессы.Использует.НПП]</attribute></BodyElement>\
        <BodyElement><attribute name="Text">[Процессы.Использует.Код] [Процессы.Использует.Название]</attribute></BodyElement></Table></Report>
        """
        let report = try m.report("Процессы", .xml, form)
        let q = ReportQueryImpl(engine: m.engine)
        XCTAssertEqual(q.htmlReportQuery(report), procs)
        let html = try q.htmlReport(report)
        XCTAssertTrue(html.hasPrefix("<html>\n<head>\n<style>\n</style>\n</head>\n<body>\n<p style=\"font-weight: bold;\">1 Продажа</p>"), html)
        XCTAssertTrue(html.contains("<p style=\"font-weight: bold;\">2 Закупка</p>"), html)
        XCTAssertTrue(html.contains("<table width =\"100%\" border=\"1\">"))
        XCTAssertTrue(html.contains("<tr>\n<td>1</td>\n<td>1.1 Нормативно-правовые акты</td>\n</tr>"), html)
        XCTAssertTrue(html.contains("<tr>\n<td>2</td>\n<td>1.2 Счета на оплату</td>\n</tr>"), html)
        XCTAssertTrue(html.contains("<td>1</td>\n<td>2 Внутренние</td>"), html)
        // selected base elements only
        let only = Query(); only.elements = [m.engine.element(named: "Закупка", qualifierId: procs.id)!]
        let html2 = try q.htmlReport(report, parameters: ["query": only])
        XCTAssertFalse(html2.contains("Продажа"))
        XCTAssertTrue(html2.contains("2 Закупка"))
    }

    func testJSSPReport() throws {
        let (m, _, _) = makeModel()
        let page = """
        <%
        var documents = data.getRows("Документы");
        %>
        <table>
        <% for(var d=0;d<documents.size();d++){ var document = documents.get(d); %>
        <tr><td><%=document.getCode()%></td><td><%=document.getAttribute("Название")%></td><td><%=document.level%></td></tr>
        <% } %>
        </table>
        <i><%=data.getRowsByQuery("Процессы.Использует")%></i>|<%=documents.get(0).getAttributeNames().indexOf("Название")%>|<%=documents[3]%>|<%=1234%>
        """
        let report = try m.report("Документы", .jssp, page)
        let html = try ReportQueryImpl(engine: m.engine).htmlReport(report)
        XCTAssertTrue(html.contains("<tr><td>1.2</td><td>Счета на оплату</td><td>2</td></tr>"), html)
        XCTAssertTrue(html.contains("<i>Нормативно-правовые акты; Счета на оплату; Внутренние</i>|0|Внутренние|"), html)
        XCTAssertTrue(html.hasPrefix("<html>\n<head>\n<style>\n</style>\n</head>\n<body>\n"), html)
    }

    func testJSSPErrorPageAndNestedReport() throws {
        let (m, _, _) = makeModel()
        try m.report("Inner", .jssp, "<html><head><style>p.x { color: red; }</style></head><body><p class=\"x\">inner</p></body></html>")
        let outer = try m.report("Outer", .jssp, "<html><head></head><body>A<%=data.getReport(\"Inner\")%>B</body></html>")
        let html = try ReportQueryImpl(engine: m.engine).htmlReport(outer)
        XCTAssertTrue(html.contains("A<p class=\"rsfc1\">inner</p>B"), html)
        XCTAssertTrue(html.contains("p.rsfc1"), html)

        let bad = try m.report("Bad", .jssp, "line1\n<% var x = 1;\nfoo.bar(); %>\nline4")
        let err = try ReportQueryImpl(engine: m.engine).htmlReport(bad)
        XCTAssertTrue(err.contains("at line number 3"), err)
        XCTAssertTrue(err.contains("<font color=\"#FF0000\">foo.bar(); %&gt;</font>"), err)
    }

    func testScriptTimeLimit() throws {
        let (m, _, _) = makeModel()
        let old = JSSPReportEngine.timeLimit
        JSSPReportEngine.timeLimit = 0.5
        defer { JSSPReportEngine.timeLimit = old }
        let r = try m.report("Loop", .jssp, "<% while(true){} %>")
        let html = try ReportQueryImpl(engine: m.engine).htmlReport(r)
        XCTAssertTrue(html.contains("Script worked too long"), html)
    }

    func testReportsListAndDocBook() throws {
        let (m, _, _) = makeModel()
        try m.report("A", .xml, "<Report/>")
        let b = try m.report("B", .docBook, "<book><%=1+1%></book>")
        let q = ReportQueryImpl(engine: m.engine)
        XCTAssertEqual(q.htmlReports().map(\.name), ["A", "B"])
        XCTAssertEqual(try q.htmlReport(b), "<book>2</book>")
    }

    func testOutPrintHTMLPageMergesStyles() {
        let out = Out()
        out.print(HTMLSource("<html><head><style>td { color: red }\n.big { font-size: 20pt }</style></head><body><td>x</td><p style=\"a:b\">y</p></body></html>"))
        let html = out.realWrite()
        XCTAssertTrue(html.contains("td.rsfc1"), html)
        XCTAssertTrue(html.contains("<td class=\"rsfc1\">x</td>"), html)
    }

    func testScriptRuntimeForFormulas() throws {
        let holder = try JavaScriptRuntime().compile(script: "function twice(a){ return a.doubleValue()*2; }\nfunction hello(s){ return 'hi ' + s; }")
        XCTAssertTrue(holder.isFunctionExists("twice"))
        XCTAssertFalse(holder.isFunctionExists("nope"))
        XCTAssertEqual(try holder.tryToInvoke("twice", [EObject(any: 21.0)])?.doubleValue(), 42)
        XCTAssertEqual(try holder.tryToInvoke("hello", [EObject(any: "x")])?.stringValue(), "hi x")
        XCTAssertNil(holder.tryToInvoke("nope", []))
        XCTAssertTrue(holder.functionNames.contains("twice"))
        XCTAssertThrowsError(try JavaScriptRuntime().compile(script: "function ("))
    }

    func testScriptModules() throws {
        let m = ModelBuilder()
        let path = try ScriptModules.create(m.engine, name: "Utils")
        XCTAssertEqual(path, "/script/js/eval/Utils.js")
        XCTAssertThrowsError(try ScriptModules.create(m.engine, name: "Utils"))
        XCTAssertThrowsError(try ScriptModules.create(m.engine, name: "bad1"))
        ScriptModules.save(m.engine, path: path, source: "function f(){}")
        XCTAssertEqual(ScriptModules.source(m.engine, path: path), "function f(){}")
        XCTAssertEqual(ScriptModules.modules(m.engine), [path])
        let console = JavaScriptConsole(engine: m.engine)
        XCTAssertEqual(console.evaluate("1+2"), "3")
        console.evaluate("print('a', data.getRows('Нет'))")
        XCTAssertTrue(console.evaluate("x.y").contains("ReferenceError"))
    }
}
