// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.common.print.{RamusPrintable,
// AbstractRamusPrintable, PrintableImpl, PrintPreviewComponent, HTMLPrintable, ExportAction},
// com.ramussoft.gui.common.PrintPlugin, Options.get/setPageFormat, idef0-common
// com.ramussoft.pb.print.IDEF0Printable (diagram page math).

import Foundation
import Observation

// MARK: - Page format

/// Java `PageFormat` orientation.
public enum PageOrientation: String, Sendable, CaseIterable {
    case portrait = "PORTRAIT", landscape = "LANDSCAPE", reverseLandscape = "REVERSE_LANDSCAPE"
}

/// Java `Paper` + `PageFormat` (points, 1/72 inch). The paper is always described in portrait;
/// the `page*`/`imageable*` accessors apply the orientation like Java.
public struct PageSetup: Equatable, Sendable {
    public var orientation: PageOrientation
    public var paperWidth: Double
    public var paperHeight: Double
    /// Paper imageable rect (portrait coordinates).
    public var paperImageableX: Double
    public var paperImageableY: Double
    public var paperImageableWidth: Double
    public var paperImageableHeight: Double

    public init(orientation: PageOrientation = .portrait, paperWidth: Double, paperHeight: Double, margin: Double = 72) {
        self.orientation = orientation
        self.paperWidth = paperWidth
        self.paperHeight = paperHeight
        paperImageableX = margin
        paperImageableY = margin
        paperImageableWidth = paperWidth - 2 * margin
        paperImageableHeight = paperHeight - 2 * margin
    }

    /// Java default `PageFormat` (US Letter, 1" margins, portrait).
    public static let javaDefault = PageSetup(paperWidth: 612, paperHeight: 792)
    /// ISO A4 with 1" margins.
    public static let a4 = PageSetup(paperWidth: 595.2756, paperHeight: 841.8898)

    public var isLandscape: Bool { orientation != .portrait }
    /// `PageFormat.getWidth()`.
    public var pageWidth: Double { isLandscape ? paperHeight : paperWidth }
    public var pageHeight: Double { isLandscape ? paperWidth : paperHeight }

    public var imageableX: Double {
        switch orientation {
        case .portrait: return paperImageableX
        case .landscape: return paperHeight - (paperImageableY + paperImageableHeight)
        case .reverseLandscape: return paperImageableY
        }
    }

    public var imageableY: Double {
        switch orientation {
        case .portrait: return paperImageableY
        case .landscape: return paperImageableX
        case .reverseLandscape: return paperWidth - (paperImageableX + paperImageableWidth)
        }
    }

    public var imageableWidth: Double { isLandscape ? paperImageableHeight : paperImageableWidth }
    public var imageableHeight: Double { isLandscape ? paperImageableWidth : paperImageableHeight }

    // Persistence keys of Options.setPageFormat (visuals/<name>.conf).
    static let orientationKey = "orientation"
    static let keys = (ih: "paper.ImageableHeight", iw: "paper.ImageableWidth", h: "paper.Height", w: "paper.Width",
                       ix: "paper.ImageableX", iy: "paper.ImageableY")

    /// Java `Options.getPageFormat(name, default)`. Names Ramus used: `"idef0-page-format"`,
    /// `"html-page-format.xml"`.
    public static func load(name: String, store: AppPreferenceStore, default def: PageSetup = .javaDefault) -> PageSetup {
        let s = ScopedPreferenceStore(base: store, scope: name)
        var p = def
        if let o = s.string(forKey: orientationKey), let v = PageOrientation(rawValue: o) { p.orientation = v }
        guard let ih = s.string(forKey: keys.ih).flatMap(Double.init), let iw = s.string(forKey: keys.iw).flatMap(Double.init),
              let h = s.string(forKey: keys.h).flatMap(Double.init), let w = s.string(forKey: keys.w).flatMap(Double.init),
              let x = s.string(forKey: keys.ix).flatMap(Double.init), let y = s.string(forKey: keys.iy).flatMap(Double.init) else { return p }
        p.paperWidth = w; p.paperHeight = h
        p.paperImageableX = x; p.paperImageableY = y; p.paperImageableWidth = iw; p.paperImageableHeight = ih
        return p
    }

    /// Java `Options.setPageFormat(name, pageFormat)`.
    public func save(name: String, store: AppPreferenceStore) {
        let s = ScopedPreferenceStore(base: store, scope: name)
        s.set(orientation.rawValue, forKey: PageSetup.orientationKey)
        s.setDouble(paperImageableHeight, forKey: PageSetup.keys.ih)
        s.setDouble(paperImageableWidth, forKey: PageSetup.keys.iw)
        s.setDouble(paperImageableX, forKey: PageSetup.keys.ix)
        s.setDouble(paperImageableY, forKey: PageSetup.keys.iy)
        s.setDouble(paperHeight, forKey: PageSetup.keys.h)
        s.setDouble(paperWidth, forKey: PageSetup.keys.w)
    }
}

// MARK: - Printable

/// Java `RamusPrintable`: something that can be paginated, previewed and printed. The drawing
/// itself (`print(Graphics2D, page)`) is done by the UI layer; models provide page count and
/// per-page format.
public protocol WorkspacePrintable: AnyObject {
    var pageCount: Int { get }
    /// `getPageFormat(pageFormat, pageIndex)` (most printables use one format).
    func pageSetup(forPage index: Int) -> PageSetup
    var pageSetup: PageSetup { get set }
    /// Print job name (Java default "Ramus printing").
    var jobName: String { get }
    /// Key of the remembered print job / page format (Java `getJobKey`: "default", "idef0").
    var jobKey: String { get }
    /// Extra preview toolbar actions (e.g. Action.ExportToHTML, ExportToImages).
    var exportTargets: [ExportTarget] { get }
}

public extension WorkspacePrintable {
    func pageSetup(forPage index: Int) -> PageSetup { pageSetup }
    var jobName: String { "Ramus printing" }
    var jobKey: String { "default" }
    var exportTargets: [ExportTarget] { [] }
}

// MARK: - Export

/// Export targets offered by printables/views (`ExportAction` subclasses and print plugins).
public struct ExportTarget: Equatable, Hashable, Sendable, Identifiable {
    /// Action command / title key.
    public var command: String
    /// File extension including the dot (Java `getExtension()`).
    public var fileExtension: String
    public var icon: String?
    public var id: String { command }

    public static let html = ExportTarget(command: "Action.ExportToHTML", fileExtension: ".html", icon: "/com/ramussoft/gui/print/html.png")
    /// print-to-pdf module (PrintPlugin) — native PDF on macOS.
    public static let pdf = ExportTarget(command: "Action.PrintToPDF", fileExtension: ".pdf", icon: nil)
    /// Report DOCX export hook (RamusReports).
    public static let docx = ExportTarget(command: "Action.ExportToDOCX", fileExtension: ".docx", icon: nil)
    public static let images = ExportTarget(command: "ExportToImages", fileExtension: ".png", icon: nil)
    public static let excel = ExportTarget(command: "Action.ExportToExcel", fileExtension: ".xls", icon: nil)
}

/// Handler that writes an export (registered by the modules that can produce the format).
public protocol ExportHandler: AnyObject {
    func export(_ printable: WorkspacePrintable?, to url: URL) throws
}

/// Java `ExportAction` logic: remembered file per exporter (`<key>FILE`), forced extension,
/// overwrite confirmation (`File.Exists`).
public final class ExportCoordinator {
    public let store: AppPreferenceStore
    private var handlers: [ExportTarget: ExportHandler] = [:]

    public init(store: AppPreferenceStore) { self.store = store }

    public func register(_ handler: ExportHandler, for target: ExportTarget) { handlers[target] = handler }
    public func handler(for target: ExportTarget) -> ExportHandler? { handlers[target] }

    /// Initial file of the save panel.
    public func suggestedURL(for target: ExportTarget) -> URL? {
        store.string(forKey: target.command + "FILE").map { URL(fileURLWithPath: $0) }
    }

    /// Appends the extension when missing (case-insensitive check, as Java).
    public static func normalizedURL(_ url: URL, target: ExportTarget) -> URL {
        url.lastPathComponent.lowercased().hasSuffix(target.fileExtension) ? url
            : url.deletingLastPathComponent().appendingPathComponent(url.lastPathComponent + target.fileExtension)
    }

    /// True when the view must ask `File.Exists` first.
    public static func needsOverwriteConfirmation(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    public func export(_ printable: WorkspacePrintable?, target: ExportTarget, to url: URL) throws {
        let u = ExportCoordinator.normalizedURL(url, target: target)
        store.set(u.path, forKey: target.command + "FILE")
        guard let h = handlers[target] else {
            throw NSError(domain: "Ramus", code: 2, userInfo: [NSLocalizedDescriptionKey: "No exporter for \(target.command)"])
        }
        try h.export(printable, to: u)
    }
}

// MARK: - Print preview

/// Preview layout (Java `PREVIW_LAYOUT`: 0 grid, 1 column).
public enum PreviewLayoutMode: Int, Sendable {
    case grid = 0
    case column = 1
}

/// Model of the print preview (Java `PrintPreviewComponent`): toolbar = Print (Cmd+P,
/// print.png), Page setup (page-setup.png), [print plugins e.g. PDF], printable actions
/// (Export...), separator, layout toggles `Action.PreviewGridLayout` / `Action.PreviewColumnLayout`,
/// separator, editable zoom combo ("400 %", "200 %", "100 %", "75 %", "50 %"); status bar
/// "PageOf" ("Page {0} of {1}"); Cmd+wheel zooms by 20%. Zoom and layout are remembered
/// (`PREV_ZOOM`, `PREVIW_LAYOUT`).
@Observable
public final class PrintPreviewModel {
    /// Space between pages (screen points at zoom 1).
    public static let pageSpacing: Double = 40
    public static let zoomOptions = ["400 %", "200 %", "100 %", "75 %", "50 %"]

    public let printable: WorkspacePrintable
    public let store: AppPreferenceStore
    public private(set) var layout: PreviewLayoutMode
    public private(set) var zoom: Double
    public private(set) var columnCount = 1
    /// Size of the visible area (set by the view; grid layout fits columns to it).
    public var viewportSize: (width: Double, height: Double) = (800, 600) {
        didSet { setZoom(zoom) }
    }

    public init(printable: WorkspacePrintable, store: AppPreferenceStore) {
        self.printable = printable
        self.store = store
        layout = PreviewLayoutMode(rawValue: store.integer(AppOptionKeys.previewLayout, default: 0)) ?? .grid
        zoom = store.double(AppOptionKeys.previewZoom, default: 1)
        setZoom(zoom)
    }

    /// Largest page size (Java `getPageSize`).
    public var maxPageSize: (width: Double, height: Double) {
        var w = 0.0, h = 0.0
        for i in 0..<printable.pageCount {
            let p = printable.pageSetup(forPage: i)
            w = max(w, p.pageWidth); h = max(h, p.pageHeight)
        }
        return (w, h)
    }

    public var pageCount: Int { printable.pageCount }
    public var rowCount: Int { pageCount == 0 ? 0 : (pageCount - 1) / columnCount + 1 }

    /// Java `setCurrentZoom`: clamps to 0.1...10; grid fits as many columns as the width allows.
    public func setZoom(_ newZoom: Double) {
        let z = min(max(newZoom, 0.1), 10)
        if layout == .grid {
            let pw = maxPageSize.width
            var c = 1
            while ((pw + PrintPreviewModel.pageSpacing / z) * Double(c) + pw) * z < viewportSize.width { c += 1 }
            columnCount = c
        } else {
            columnCount = 1
        }
        zoom = z
        store.setDouble(z, forKey: AppOptionKeys.previewZoom)
    }

    /// Zoom combo text, e.g. "75 %" or "120".
    @discardableResult
    public func setZoomText(_ text: String) -> Bool {
        var v = text.trimmingCharacters(in: .whitespaces)
        if v.hasSuffix("%") { v = String(v.dropLast()).trimmingCharacters(in: .whitespaces) }
        guard let i = Int(v) else { return false }
        setZoom(Double(i) / 100)
        return true
    }

    public var zoomText: String { "\(Int(zoom * 100)) %" }

    /// Cmd + mouse wheel (rotation in wheel units).
    public func wheelZoom(rotation: Double) { setZoom(zoom - 0.2 * rotation) }

    public func setLayout(_ mode: PreviewLayoutMode) {
        layout = mode
        store.setInteger(mode.rawValue, forKey: AppOptionKeys.previewLayout)
        setZoom(zoom)
    }

    /// Java `setFitZoom(Dimension)`: zoom and columns so all pages fit the viewport.
    public func fitAll() {
        let n = Double(pageCount)
        guard n > 0 else { return }
        let ps = maxPageSize
        let xy = (ps.width + PrintPreviewModel.pageSpacing) * (ps.height + PrintPreviewModel.pageSpacing) * (n + 1)
        let z = (viewportSize.width * viewportSize.height / xy).squareRoot()
        var c = Int(viewportSize.width / ((ps.width + PrintPreviewModel.pageSpacing / z) * z))
        c = max(1, min(c, pageCount))
        zoom = min(max(z, 0.1), 10)
        columnCount = c
    }

    /// Java `setOnePageZoom`: one column, page width = viewport width.
    public func fitPageWidth() {
        let ps = maxPageSize
        guard pageCount > 0, ps.width > 0 else { return }
        zoom = viewportSize.width / ps.width
        columnCount = 1
    }

    /// Total content size in screen points.
    public var contentSize: (width: Double, height: Double) {
        let ps = maxPageSize
        let s = PrintPreviewModel.pageSpacing / zoom
        let w = Double(columnCount - 1) * (ps.width + s) + ps.width
        let h = Double(rowCount) * (ps.height + s)
        return (w * zoom, h * zoom)
    }

    /// Frame of page `index` in content coordinates (screen points) — draw the white page, its
    /// border and the printable's page inside; the label "- n -" goes under it.
    public func pageFrame(_ index: Int) -> (x: Double, y: Double, width: Double, height: Double) {
        let ps = maxPageSize
        let s = PrintPreviewModel.pageSpacing / zoom
        let row = index / columnCount, col = index % columnCount
        let p = printable.pageSetup(forPage: index)
        return ((Double(col) * (ps.width + s) + 1) * zoom, Double(row) * (ps.height + s) * zoom, p.pageWidth * zoom, p.pageHeight * zoom)
    }

    /// Status bar text for the first visible page.
    public func pageOfText(visiblePage: Int, language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) -> String {
        WorkspaceStrings.messageFormat(WorkspaceStrings.string("PageOf", language: language), [visiblePage + 1, pageCount])
    }

    /// Toolbar commands in Java order (export targets of the printable follow the print plugins).
    public var toolbarCommands: [String] {
        ["Action.Print", "Action.PageSetup", ExportTarget.pdf.command] + printable.exportTargets.map(\.command)
            + ["-", "Action.PreviewGridLayout", "Action.PreviewColumnLayout", "-", "Zoom"]
    }
}

// MARK: - Pagination math

public enum Pagination {
    /// Java `HTMLPrintable` page breaking. The document is laid out at width
    /// `imageableWidth / scale` (scale 0.70); `blocks` are the leaf boxes (y, height) in document
    /// coordinates in layout order. Returns the document y where each page starts. A box that
    /// does not fit moves to the next page; a box taller than a page is printed on every page it
    /// intersects.
    public static func htmlPageStarts(blocks: [(y: Double, height: Double)], imageableHeight: Double, scale: Double = 0.70) -> [Double] {
        let client = imageableHeight / scale
        guard client > 0 else { return [] }
        var starts: [Double] = []
        var start = 0.0
        while starts.count < 100_000 {
            var end = client
            var exists = false
            for b in blocks {
                let y = b.y - start
                let maxY = y + b.height
                guard maxY >= 0 else { continue }
                if b.height > client && y < client && maxY > 0 {
                    exists = true
                } else if y >= 0 {
                    if maxY <= client { exists = true } else if y < end { end = y }
                }
            }
            if !exists { break }
            starts.append(start)
            start += end > 0 ? end : client
        }
        return starts
    }

    /// Table pagination: rows are never split, the header repeats on every page. Returns the
    /// row ranges of each page.
    public static func tablePages(rowHeights: [Double], headerHeight: Double, pageHeight: Double) -> [Range<Int>] {
        var pages: [Range<Int>] = []
        var first = 0
        var used = headerHeight
        for (i, h) in rowHeights.enumerated() {
            if used + h > pageHeight && i > first {
                pages.append(first..<i)
                first = i
                used = headerHeight
            }
            used += h
        }
        if first < rowHeights.count || pages.isEmpty { pages.append(first..<rowHeights.count) }
        return pages
    }

    /// Column bands of a table wider than the page (`repeatFirst` columns repeat on every band).
    public static func tableColumnBands(columnWidths: [Double], pageWidth: Double, repeatFirst: Int = 0) -> [[Int]] {
        let fixed = Array(columnWidths.indices.prefix(repeatFirst))
        let fixedWidth = fixed.reduce(0) { $0 + columnWidths[$1] }
        var bands: [[Int]] = []
        var cur: [Int] = []
        var used = fixedWidth
        for i in columnWidths.indices.dropFirst(repeatFirst) {
            if used + columnWidths[i] > pageWidth && !cur.isEmpty {
                bands.append(fixed + cur); cur = []; used = fixedWidth
            }
            cur.append(i); used += columnWidths[i]
        }
        if !cur.isEmpty || bands.isEmpty { bands.append(fixed + cur) }
        return bands
    }

    /// One printed piece of a diagram: `part` of `partCount` horizontal parts (diagram page size
    /// "A4x2" = 2 parts); `upperHalf` tells where it goes on a portrait sheet.
    public struct DiagramPiece: Equatable, Sendable {
        public var diagram: Int
        public var part: Int
        public var partCount: Int
        /// nil for landscape sheets (one piece per sheet).
        public var upperHalf: Bool?
    }

    /// Parts of a diagram from its page size string ("A4", "A4x3" → 3).
    public static func partCount(pageSize: String?) -> Int {
        guard let s = pageSize, let x = s.firstIndex(of: "x"), let n = Int(s[s.index(after: x)...]) else { return 1 }
        return max(1, n)
    }

    /// Java `IDEF0Printable.getPageCount` / `print(g, n)`: sheets with their pieces. Landscape:
    /// one diagram part per sheet; portrait: two parts per sheet (upper and lower half).
    public static func diagramSheets(partCounts: [Int], orientation: PageOrientation) -> [[DiagramPiece]] {
        var pieces: [DiagramPiece] = []
        for (d, n) in partCounts.enumerated() { for p in 0..<max(1, n) { pieces.append(DiagramPiece(diagram: d, part: p, partCount: max(1, n))) } }
        if orientation != .portrait { return pieces.map { [$0] } }
        var sheets: [[DiagramPiece]] = []
        var i = 0
        while i < pieces.count {
            var a = pieces[i]; a.upperHalf = true
            var sheet = [a]
            if i + 1 < pieces.count { var b = pieces[i + 1]; b.upperHalf = false; sheet.append(b) }
            sheets.append(sheet)
            i += 2
        }
        return sheets
    }
}
