// Part of Ramus for macOS, GPL-3.0.
// Printing and PDF export of diagrams: each diagram becomes one landscape page with its IDEF0
// frame, drawn with the same renderer as the canvas. Printing goes through the system print panel,
// which provides the preview, page range and PDF options.

import AppKit
import PDFKit
import RamusDesign
import RamusAgent
import RamusIDEF0
import SwiftUI

public extension DocumentSession {
    enum PrintScope { case activeDiagram, wholeModel }

    /// Diagrams to print, in node order: the active one, or every diagram of its model.
    func printableFunctions(_ scope: PrintScope) -> [NFunction] {
        guard let id = model.activeDiagramID, let f = functions[id] else { return [] }
        switch scope {
        case .activeDiagram: return [f]
        case .wholeModel:
            var root = f
            while let p = root.parent as? NFunction { root = p }
            return IDEF0Models.allFunctions(root).filter { $0 == root || $0.isHaveRealChilds }
        }
    }

    /// One A4 landscape PDF page per diagram (always light, as on paper).
    func diagramsPDF(_ scope: PrintScope) -> Data? {
        let fs = printableFunctions(scope)
        guard !fs.isEmpty else { return nil }
        let pageSize = CGSize(width: 842, height: 595)
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let pdf = CGContext(consumer: consumer, mediaBox: &box, [kCGPDFContextTitle as String: model.documentTitle] as CFDictionary)
        else { return nil }
        for f in fs {
            let e = DiagramEditor(function: f, measurer: CoreTextMeasurer(), headless: true)
            let page = CGSize(width: e.clientWidth, height: e.metrics.topPart + e.clientHeight + e.metrics.bottomPart)
            let view = DiagramPage(model: e.renderModel, kit: e.frameKit, top: e.metrics.topPart, bottom: e.metrics.bottomPart, showsGrid: false)
                .frame(width: page.width, height: page.height)
                .background(Color.white)
                .environment(\.colorScheme, .light)
                .tint(RamusTheme.Palette.accent)
            e.close()
            let renderer = ImageRenderer(content: view)
            let margin: CGFloat = 24
            let scale = min((pageSize.width - 2 * margin) / page.width, (pageSize.height - 2 * margin) / page.height)
            pdf.beginPDFPage(nil)
            renderer.render { size, draw in
                pdf.saveGState()
                // ImageRenderer draws top-down; place the scaled page in the centre of the sheet.
                pdf.translateBy(x: (pageSize.width - size.width * scale) / 2, y: (pageSize.height - size.height * scale) / 2)
                pdf.scaleBy(x: scale, y: scale)
                draw(pdf)
                pdf.restoreGState()
            }
            pdf.endPDFPage()
        }
        pdf.closePDF()
        return data as Data
    }
}

@MainActor
enum DiagramPrinting {
    static func print(_ session: DocumentSession, scope: DocumentSession.PrintScope) {
        guard let data = session.diagramsPDF(scope), let doc = PDFDocument(data: data) else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.orientation = .landscape
        info.topMargin = 18; info.bottomMargin = 18; info.leftMargin = 18; info.rightMargin = 18
        guard let op = doc.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true) else { return }
        op.showsPrintPanel = true
        op.showsProgressPanel = true
        op.jobTitle = session.model.documentTitle
        op.run()
    }

    static func exportPDF(_ session: DocumentSession, scope: DocumentSession.PrintScope) {
        guard let data = session.diagramsPDF(scope) else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = session.model.documentTitle + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? data.write(to: url)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func exportSVG(_ session: DocumentSession) {
        guard let f = session.printableFunctions(.activeDiagram).first else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.svg]
        panel.nameFieldStringValue = "\(FunctionCodes.idef0Kod(f)) \(f.name).svg"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let e = DiagramEditor(function: f, measurer: CoreTextMeasurer(), headless: true)
        defer { e.close() }
        try? DiagramSVG.render(e).write(to: url, atomically: true, encoding: .utf8)
    }
}
