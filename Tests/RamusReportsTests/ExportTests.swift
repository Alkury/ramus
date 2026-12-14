// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.

import XCTest
@testable import RamusReports

final class ExportTests: XCTestCase {
    static let html: String = {
        var rows = ""
        for i in 1...150 { rows += "<tr><td>\(i)</td><td>Строка отчёта \(i)</td></tr>\n" }
        return "<html><head><style>td{font-size:12pt}</style></head><body><h1>Отчёт</h1><table border=1>\(rows)</table></body></html>"
    }()

    @MainActor
    func testPDF() async throws {
        let pdf = try await ReportPDFExporter.pdf(html: Self.html)
        XCTAssertTrue(pdf.starts(with: Data("%PDF".utf8)))
        XCTAssertGreaterThan(ReportPDFExporter.pageCount(pdf), 1)
    }

    @MainActor
    func testDOCX() throws {
        let docx = try ReportDOCXExporter.docx(html: Self.html)
        XCTAssertTrue(docx.starts(with: Data("PK".utf8)))
        XCTAssertGreaterThan(docx.count, 1000)
    }

    func testDocBookIndent() throws {
        let data = try ReportExport.docBookXML("<book><chapter><title>A</title></chapter></book>")
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\n"))
    }
}
