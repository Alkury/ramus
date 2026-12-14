// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// HTML report -> DOCX. The Java version had no DOCX export: gui-framework-core only shipped
// the docx.png/pdf.png icons and report-common declared a `DocBookExporter` service interface
// with no implementation. This uses AppKit's HTML importer and Office Open XML writer
// (NSAttributedString, document type .officeOpenXML): text, fonts, lists and tables.

import Foundation
import AppKit

public enum ReportDOCXExporter {
    /// Converts report HTML into a .docx document. Main thread (AppKit HTML import uses WebKit).
    @MainActor
    public static func docx(html: String) throws -> Data {
        let data = Data(html.utf8)
        let attributed = try NSAttributedString(
            data: data,
            options: [.documentType: NSAttributedString.DocumentType.html,
                      .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil)
        return try attributed.data(from: NSRange(location: 0, length: attributed.length),
                                   documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
    }

    @MainActor
    public static func export(html: String, to url: URL) throws {
        try docx(html: html).write(to: url, options: .atomic)
    }
}
