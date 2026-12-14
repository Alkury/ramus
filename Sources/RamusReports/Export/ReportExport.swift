// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// HTML and DocBook export of report output (Java HTMLPrintable.ExportToHTMLAction wrote the
// HTML bytes; DocBookScriptReportEditorView exported the DocBook XML re-indented with an
// identity Transformer). PDF and DOCX: see ReportPDFExporter / ReportDOCXExporter.

import Foundation

public enum ReportExport {
    /// Java "Export to HTML": the report HTML as UTF-8.
    public static func writeHTML(_ html: String, to url: URL) throws {
        try Data(html.utf8).write(to: url, options: .atomic)
    }

    /// Java DocBook "Export to file" (indented XML).
    public static func docBookXML(_ xml: String) throws -> Data {
        let doc = try XMLDocument(xmlString: xml, options: [.nodePreserveWhitespace])
        return doc.xmlData(options: [.nodePrettyPrint])
    }

    /// Paper sizes in points.
    public static let a4 = CGSize(width: 595.28, height: 841.89)
    public static let a3Landscape = CGSize(width: 1190.55, height: 841.89)
}
