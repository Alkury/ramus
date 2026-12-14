// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.idef.elements.ArrowPainter.paintTop /
// paintBottom (the IDEF0 page frame "kit"), MovingArea page size (initSize, TOP_PART_A,
// BOTTOM_PART_A, getFunctionNumber), IDEFPanel.setMovingAreaSize.
//
// The values are exposed as data plus the cell geometry Java computed (integer pixel arithmetic
// on the zoomed page width/height), so a canvas or an exporter can draw the same frame.

import Foundation

/// Values of the frame header/footer of one diagram.
public struct DiagramFrameKit: Hashable {
    /// "USED AT:" value (`ProjectOptions.usedAt` of the model root).
    public var usedAt: String
    /// "AUTHOR:" value (`NFunction.author`: own, else inherited, else project author).
    public var author: String
    /// "DATE:" = create date (`dd.MM.yyyy`).
    public var date: String
    /// "REV:" = revision date (`dd.MM.yyyy`).
    public var revision: String
    /// "PROJECT:" value (`ProjectOptions.projectName`).
    public var project: String
    /// Filled status marker row (0 WORKING, 1 DRAFT, 2 RECOMMENDED, 3 PUBLICATION; 4 other = none).
    public var statusType: Int
    public var statusOtherName: String
    /// Up to 3 readers (name ≤ 13 chars, else first 10 + "...") and their dates.
    public var readers: [(name: String, date: String)] {
        get { zip(readerNames, readerDates).map { ($0, $1) } }
        set { readerNames = newValue.map { $0.name }; readerDates = newValue.map { $0.date } }
    }
    var readerNames: [String] = []
    var readerDates: [String] = []
    /// CONTEXT cell: true on the top (context) diagram ("TOP" centred).
    public var isTopDiagram: Bool
    /// Sibling boxes of the parent diagram (thumbnail), in diagram coordinates of the parent.
    public var contextBoxes: [FRectangle]
    /// Index in `contextBoxes` of the current box (drawn filled).
    public var contextCurrentIndex: Int?
    /// Footer "Node:" (IDEF0 node code; DFDS code on DFDS diagrams).
    public var node: String
    /// Footer "Title:" (diagram name; on an IDEF0 A-0 diagram the name of its single box).
    public var title: String
    /// Footer "Number:" (`indexOfFunction + 1`; ".k" per horizontal page is added by `number(page:)`).
    public var number: String
    public var horizontalPageCount: Int

    public func number(page: Int) -> String { horizontalPageCount > 1 ? number + "." + String(page + 1) : number }

    public static func == (a: DiagramFrameKit, b: DiagramFrameKit) -> Bool {
        a.usedAt == b.usedAt && a.author == b.author && a.date == b.date && a.revision == b.revision && a.project == b.project
            && a.statusType == b.statusType && a.readerNames == b.readerNames && a.readerDates == b.readerDates
            && a.isTopDiagram == b.isTopDiagram && a.contextBoxes == b.contextBoxes && a.node == b.node && a.title == b.title
            && a.number == b.number
    }

    public func hash(into h: inout Hasher) { h.combine(node); h.combine(title) }
}

/// English captions of the kit (resource bundle `clasificators.properties`).
public enum FrameKitCaptions {
    nonisolated(unsafe) public static var usedAt = "USED AT:"
    nonisolated(unsafe) public static var author = "AUTHOR:"
    nonisolated(unsafe) public static var project = "PROJECT:"
    nonisolated(unsafe) public static var date = "DATE:"
    nonisolated(unsafe) public static var rev = "REV:"
    nonisolated(unsafe) public static var notes = "NOTE:"
    nonisolated(unsafe) public static var reader = "READER"
    nonisolated(unsafe) public static var readerDate = "DATE"
    nonisolated(unsafe) public static var context = "CONTEXT:"
    nonisolated(unsafe) public static var top = "TOP"
    nonisolated(unsafe) public static var node = "Node:"
    nonisolated(unsafe) public static var title = "Title:"
    nonisolated(unsafe) public static var number = "Number:"
    /// `Status.STATUS_NAMES` resolved.
    nonisolated(unsafe) public static var statuses = ["WORKING", "DRAFT", "RECOMMENDED", "PUBLICATION"]
}

/// Java's header cell boundaries for a page part of width `W` and height `H` (pixels, Int math).
public struct FrameHeaderLayout: Hashable {
    public var left: Int
    public var width: Int
    public var height: Int
    /// End of the USED AT cell (`left + W/6`).
    public var x3: Int
    /// End of the author/project cell (`left + W/2`).
    public var x2: Int
    /// Row height (`H/4`) = width of the status marker column.
    public var row: Int
    /// Separator between status names and READER/DATE (`x2 + w2`).
    public var readerX: Int
    /// Start of the CONTEXT cell.
    public var contextX: Int

    /// Java `paintTop(g, height, area, font, partNumber, hPageCount)` geometry.
    public init(pageWidth: Int, height: Int, partNumber: Int = 0, pageCount: Int = 1) {
        var width = pageWidth / max(1, pageCount)
        var left = 0
        if partNumber > 0 {
            left = width * partNumber
            width += 1
        }
        self.left = left
        self.width = width
        self.height = height
        let div = max(1, Int(Double(width / max(1, height)) * 0.65))
        contextX = left + width - width / div
        x2 = left + Int(Double(width) / 2.0)
        row = height / 4
        let w2 = (contextX - x2 + row) / 2
        readerX = x2 + w2
        x3 = left + width / 6
    }
}

/// Java's footer cell boundaries.
public struct FrameFooterLayout: Hashable {
    public var left: Int
    public var width: Int
    public var height: Int
    /// Node | Title separator (`left + W/5`).
    public var titleX: Int
    /// Title | Number separator (`left + W/5*4`).
    public var numberX: Int

    public init(pageWidth: Int, height: Int, partNumber: Int = 0, pageCount: Int = 1) {
        var width = pageWidth / max(1, pageCount)
        var left = 0
        if partNumber > 0 {
            left = width * partNumber
            width += 1
        }
        self.left = left
        self.width = width
        self.height = height
        titleX = left + width / 5
        numberX = left + width / 5 * 4
    }
}

/// Full page layout (header + client area + footer), diagram units.
public struct DiagramPageLayout: Hashable {
    /// Java `MOVING_AREA_WIDTH/HEIGHT` (page incl. header/footer).
    public var pageWidth: Double
    public var pageHeight: Double
    /// `TOP_PART_A` (66.6) and `BOTTOM_PART_A` (44.4): constant for A4/A3 like Java.
    public var headerHeight: Double
    public var footerHeight: Double
    /// The drawing area below the header (`CLIENT_WIDTH × CLIENT_HEIGHT`).
    public var clientRect: FRectangle
    public var horizontalPageCount: Int
    /// "A4"/"A3" + optional "xN".
    public var pageSize: String
    /// Landscape (Java pages are always landscape: 800 × 555 per A4 part).
    public var isLandscape: Bool { pageWidth >= pageHeight }
}

extension DiagramEditor {
    /// Values of the IDEF0 frame of the shown diagram.
    public var frameKit: DiagramFrameKit { DiagramEditor.frameKit(for: function, dataPlugin: dataPlugin) }

    public static func frameKit(for f: NFunction, dataPlugin: ModelDataPlugin) -> DiagramFrameKit {
        let po = f.projectOptions
        let rs = po.readedModel.sortReaded(3)
        var contextBoxes: [FRectangle] = []
        var current: Int?
        let isTop = f == dataPlugin.baseFunction
        if !isTop, let parent = f.parentRow as? NFunction {
            for (i, c) in parent.childFunctions.enumerated() {
                contextBoxes.append(c.bounds)
                if c == f { current = i }
            }
        }
        let node = f.decompositionType == DiagramType.dfds
            ? FunctionCodes.dfdsKod(f, baseFunction: dataPlugin.baseFunction) : FunctionCodes.idef0Kod(f)
        var title = f.name
        if isTop && f.decompositionType != DiagramType.dfds, let first = f.childFunctions.first { title = first.name }
        var kit = DiagramFrameKit(usedAt: po.usedAt, author: f.author ?? "", date: Readed.format(f.createDate),
                                  revision: Readed.format(f.revDate), project: po.projectName,
                                  statusType: f.status.type, statusOtherName: f.status.otherName,
                                  isTopDiagram: isTop, contextBoxes: contextBoxes, contextCurrentIndex: current,
                                  node: node, title: title,
                                  number: String(dataPlugin.nDataPlugin.indexOfFunction(f) + 1),
                                  horizontalPageCount: DiagramMetrics(pageSize: f.pageSize).horizontalPageCount)
        kit.readers = rs.map { r in
            var s = r.reader
            if s.count > 13 { s = String(s.prefix(10)) + "..." }
            return (s, r.dateString)
        }
        return kit
    }

    /// Page geometry of the shown diagram (Java `initSize` / `setMovingAreaSize`).
    public var pageLayout: DiagramPageLayout {
        let m = metrics
        return DiagramPageLayout(pageWidth: m.movingAreaWidth, pageHeight: m.movingAreaHeight, headerHeight: m.topPart,
                                 footerHeight: m.bottomPart,
                                 clientRect: FRectangle(0, m.topPart, m.clientWidth, m.clientHeight),
                                 horizontalPageCount: m.horizontalPageCount, pageSize: function.pageSize ?? "A4")
    }
}
