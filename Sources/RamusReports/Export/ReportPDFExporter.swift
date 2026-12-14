// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// HTML report -> PDF. Java printed reports through HTMLPrintable (a Swing JEditorPane laid
// out at page width / 0.70 and drawn scaled by 0.70) into an iText PdfGraphics2D
// (module print-to-pdf, A3 landscape pages). Here WebKit renders the HTML into one tall
// vector PDF page (WKWebView.createPDF) which CoreGraphics then cuts into pages.
// This file is the only one of the module that imports WebKit/AppKit.

import Foundation
import WebKit
import PDFKit

public enum ReportPDFExporter {
    /// Java `HTMLPrintable.SCALE`.
    public static let scale: CGFloat = 0.70

    /// Renders `html` into a paginated PDF. Must run on the main actor (WebKit).
    /// - Parameters:
    ///   - paperSize: page size in points (default A4 portrait).
    ///   - margin: margin in points on every side.
    @MainActor
    public static func pdf(html: String, paperSize: CGSize = ReportExport.a4, margin: CGFloat = 36,
                           baseURL: URL? = nil) async throws -> Data {
        let printable = CGSize(width: paperSize.width - 2 * margin, height: paperSize.height - 2 * margin)
        let layoutWidth = printable.width / scale
        let tall = try await renderSinglePage(html: html, width: layoutWidth, baseURL: baseURL)
        return paginate(tall, paperSize: paperSize, margin: margin, scale: scale)
    }

    /// Writes the PDF to a file.
    @MainActor
    public static func export(html: String, to url: URL, paperSize: CGSize = ReportExport.a4) async throws {
        try await pdf(html: html, paperSize: paperSize).write(to: url, options: .atomic)
    }

    @MainActor
    private static func renderSinglePage(html: String, width: CGFloat, baseURL: URL?) async throws -> Data {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: width, height: 800), configuration: config)
        let loader = NavigationWaiter()
        webView.navigationDelegate = loader
        webView.loadHTMLString(html, baseURL: baseURL)
        try await loader.wait()
        let height = try await webView.evaluateJavaScript(
            "Math.max(document.body ? document.body.scrollHeight : 0, document.documentElement.scrollHeight)") as? Double ?? 800
        webView.frame = CGRect(x: 0, y: 0, width: width, height: max(1, CGFloat(height)))
        let pdfConfig = WKPDFConfiguration()
        pdfConfig.rect = CGRect(x: 0, y: 0, width: width, height: max(1, CGFloat(height)))
        return try await webView.pdf(configuration: pdfConfig)
    }

    /// Cuts the first page of `data` into pages of `paperSize`.
    static func paginate(_ data: Data, paperSize: CGSize, margin: CGFloat, scale: CGFloat) -> Data {
        guard let provider = CGDataProvider(data: data as CFData), let source = CGPDFDocument(provider),
              let page = source.page(at: 1) else { return data }
        let box = page.getBoxRect(.mediaBox)
        let sliceHeight = (paperSize.height - 2 * margin) / scale
        let pageCount = max(1, Int((box.height / sliceHeight).rounded(.up)))
        let out = NSMutableData()
        var media = CGRect(origin: .zero, size: paperSize)
        guard let consumer = CGDataConsumer(data: out as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &media, nil) else { return data }
        for i in 0..<pageCount {
            ctx.beginPDFPage(nil)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: margin, y: margin, width: paperSize.width - 2 * margin, height: paperSize.height - 2 * margin))
            // PDF origin is bottom-left: slice i covers source y from top - (i+1)*h to top - i*h.
            let sliceTop = box.maxY - CGFloat(i) * sliceHeight
            ctx.translateBy(x: margin, y: paperSize.height - margin)
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -box.minX, y: -sliceTop)
            ctx.drawPDFPage(page)
            ctx.restoreGState()
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return out as Data
    }

    /// Page count of a PDF (for callers/tests).
    public static func pageCount(_ data: Data) -> Int { PDFDocument(data: data)?.pageCount ?? 0 }

    @MainActor
    private final class NavigationWaiter: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Void, Error>?
        private var done = false
        private var error: Error?

        func wait() async throws {
            if done { if let error { throw error }; return }
            try await withCheckedThrowingContinuation { c in continuation = c }
        }

        private func finish(_ e: Error?) {
            done = true
            error = e
            if let c = continuation {
                continuation = nil
                if let e { c.resume(throwing: e) } else { c.resume() }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            finish(error)
        }
    }
}
