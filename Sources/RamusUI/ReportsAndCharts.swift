// Part of Ramus for macOS, GPL-3.0.
// Reports (run → HTML preview → PDF / Word / HTML export) and charts (Swift Charts) workspaces.

import AppKit
import Charts
import RamusCharts
import RamusCore
import RamusDesign
import RamusReports
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// MARK: - Reports

struct ReportView: View {
    let engine: Engine
    let report: Element
    @State private var html: String?
    @State private var failure: String?
    @State private var exportError: String?

    var body: some View {
        Group {
            if let html {
                HTMLView(html: html)
            } else if let failure {
                ContentUnavailableView("Report Failed", systemImage: "exclamationmark.triangle", description: Text(failure))
            } else {
                ProgressView("Running report…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: report.id) { run() }
        .toolbar {
            ToolbarItemGroup {
                Button { run() } label: { Label("Run Again", ramus: .refresh) }
                Menu {
                    Button { export(.pdf) } label: { Label("PDF…", ramus: .exportPDF) }
                    Button { export(.docx) } label: { Label("Word Document…", ramus: .exportDOCX) }
                    Button { export(.html) } label: { Label("Web Page…", ramus: .exportHTML) }
                } label: { Label("Export", ramus: .exportFile) }
                .disabled(html == nil)
            }
        }
        .alert("Export Failed", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK") { exportError = nil }
        } message: { Text(exportError ?? "") }
    }

    func run() {
        html = nil
        failure = nil
        do { html = try RamusReports.reportQuery(engine).htmlReport(report, parameters: [:]) } catch { failure = String(describing: error) }
    }

    enum Format { case pdf, docx, html }

    func export(_ f: Format) {
        guard let html else { return }
        let panel = NSSavePanel()
        let ext = f == .pdf ? "pdf" : f == .docx ? "docx" : "html"
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .data]
        panel.nameFieldStringValue = "\(report.name).\(ext)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor in
            do {
                switch f {
                case .pdf: try await ReportPDFExporter.export(html: html, to: url)
                case .docx: try ReportDOCXExporter.export(html: html, to: url)
                case .html: try html.write(to: url, atomically: true, encoding: .utf8)
                }
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                exportError = String(describing: error)
            }
        }
    }
}

struct HTMLView: NSViewRepresentable {
    let html: String
    func makeNSView(context: Context) -> WKWebView {
        let v = WKWebView()
        v.setValue(false, forKey: "drawsBackground")
        return v
    }
    func updateNSView(_ v: WKWebView, context: Context) {
        // Reports are written for a white page; keep them readable in dark mode too.
        let styled = "<style>:root{color-scheme:light dark} body{font:13px -apple-system;margin:24px}</style>" + html
        v.loadHTMLString(styled, baseURL: nil)
    }
}

// MARK: - Charts

struct ChartDetailView: View {
    let engine: Engine
    let chart: Element
    @State private var result: ChartResult?
    @State private var failure: String?

    var body: some View {
        Group {
            if let r = result {
                VStack(alignment: .leading, spacing: RamusTheme.Space.l) {
                    Text(r.spec.title.isEmpty ? chart.name : r.spec.title).font(.title2.weight(.semibold))
                    chartBody(r)
                        .padding(RamusTheme.Space.l)
                        .ramusCard()
                }
                .padding(RamusTheme.Space.xl)
            } else if let failure {
                ContentUnavailableView("Chart Not Set Up", systemImage: "chart.bar.xaxis", description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: chart.id) {
            do { result = try ChartOperations.chartResult(engine: engine, chart: chart) } catch { failure = String(describing: error) }
        }
    }

    func color(_ p: ChartPaint) -> Color {
        Color(red: p.color.red / 255, green: p.color.green / 255, blue: p.color.blue / 255)
    }

    @ViewBuilder func chartBody(_ r: ChartResult) -> some View {
        switch r.spec.kind {
        case .pie:
            Chart(r.data.slices.filter(\.isDrawn), id: \.key) { s in
                SectorMark(angle: .value("Value", s.value), innerRadius: .ratio(0.45), angularInset: 1.5)
                    .cornerRadius(4)
                    .foregroundStyle(by: .value("Item", s.key))
                    .annotation(position: .overlay) {
                        Text(s.fraction.formatted(.percent.precision(.fractionLength(0)))).font(.caption.bold()).foregroundStyle(.white)
                    }
            }
            .chartLegend(position: .bottom)
            .frame(minHeight: 360)
        case .bar:
            let points: [(cat: String, series: String, value: Double)] = r.data.series.flatMap { s in
                zip(r.data.categories, s.values).compactMap { c, v in v.map { (c, s.name, $0) } }
            }
            Chart(points.indices, id: \.self) { i in
                let p = points[i]
                if r.spec.orientation == .horizontal {
                    BarMark(x: .value(r.spec.valueAxis?.label ?? "Value", p.value), y: .value(r.spec.categoryAxis?.label ?? "Category", p.cat))
                        .foregroundStyle(by: .value("Series", p.series))
                        .position(by: .value("Series", p.series))
                } else {
                    BarMark(x: .value(r.spec.categoryAxis?.label ?? "Category", p.cat), y: .value(r.spec.valueAxis?.label ?? "Value", p.value))
                        .foregroundStyle(by: .value("Series", p.series))
                        .position(by: .value("Series", p.series))
                }
            }
            .chartForegroundStyleScale(domain: r.data.series.map(\.name), range: r.data.series.map { color($0.paint) })
            .chartLegend(position: .bottom)
            .frame(minHeight: 360)
        }
    }
}
