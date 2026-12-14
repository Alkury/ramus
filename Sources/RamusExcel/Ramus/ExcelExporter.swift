// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.excel.Exporter.
//
// Exports a qualifier's element table to one sheet: a bold, centred, light
// cornflower-blue header row with the attribute names, then one row per
// element in tree pre-order. Java wrote .xls (HSSF); this port writes .xlsx.

import Foundation

public struct ExcelExportOptions: Sendable {
    /// Size columns to their content (clamped). Java left default widths. Default: true.
    public var autoColumnWidths = true
    public var minimumColumnWidth: Double = 8
    public var maximumColumnWidth: Double = 60
    /// Keep the header visible while scrolling. Not in Java. Default: true.
    public var freezeHeaderRow = true

    public init() {}
}

public enum ExcelExporter {
    /// POI IndexedColors.LIGHT_CORNFLOWER_BLUE (index 31, #CCCCFF).
    public static let headerFillColor = "CCCCFF"

    public static let headerStyle = CellStyle(bold: true, fillColor: headerFillColor, borders: .all(.thin),
                                              horizontalAlignment: .center)
    public static let normalStyle = CellStyle(borders: .all(.thin), horizontalAlignment: .left, wrapText: true)
    /// Java used a separate un-bordered "m/d/yy" style; the port keeps the table borders on dates.
    public static let dateStyle = CellStyle(borders: .all(.thin), horizontalAlignment: .left, numberFormat: "m/d/yy")

    /// Builds the sheet for `source` (Java `Exporter.exportToFile` minus the file I/O).
    public static func makeSheet(from source: ExcelExportSource, options: ExcelExportOptions = ExcelExportOptions(),
                                 existingSheetNames: [String] = []) -> Sheet {
        let columns = source.exportColumns
        var sheet = Sheet(name: Workbook.validSheetName(source.tableName, existing: existingSheetNames))
        sheet.showGridLines = false
        sheet.fitToPage = true
        sheet.horizontallyCentered = true
        if options.freezeHeaderRow { sheet.frozenRows = 1 }

        var widths = [Double](repeating: 0, count: columns.count)
        sheet.setRowHeight(12.75, row: 0)
        for (j, column) in columns.enumerated() {
            sheet.set(.string(column.name), row: 0, column: j, style: headerStyle)
            widths[j] = textWidth(column.name) + 2
        }

        var r = 1
        for values in source.exportRows() {
            sheet.touchRow(r)
            for (j, column) in columns.enumerated() where column.isLight {
                let value = j < values.count ? values[j] : nil
                switch value {
                case .none:
                    sheet.set(.empty, row: r, column: j, style: normalStyle)
                case .text(let s)?:
                    sheet.set(s.isEmpty ? .empty : .string(s), row: r, column: j, style: normalStyle)
                    widths[j] = max(widths[j], textWidth(s))
                case .number(let d)?:
                    sheet.set(.number(d), row: r, column: j, style: normalStyle)
                    widths[j] = max(widths[j], Double(CellValue.format(d).count))
                case .date(let d)?:
                    sheet.set(.date(d), row: r, column: j, style: dateStyle)
                    widths[j] = max(widths[j], 10)
                }
            }
            r += 1
        }

        if options.autoColumnWidths {
            for (j, w) in widths.enumerated() {
                sheet.columnWidths[j] = min(options.maximumColumnWidth, max(options.minimumColumnWidth, w + 1))
            }
        }
        return sheet
    }

    public static func makeWorkbook(from source: ExcelExportSource, options: ExcelExportOptions = ExcelExportOptions()) -> Workbook {
        Workbook(sheets: [makeSheet(from: source, options: options)])
    }

    /// Exports to an .xlsx file (Java: `.xls` appended when missing; here `.xlsx`).
    public static func export(_ source: ExcelExportSource, to url: URL, options: ExcelExportOptions = ExcelExportOptions()) throws {
        try makeWorkbook(from: source, options: options).writeXLSX(to: url)
    }

    /// Java `ExportToExcelAction`: appends the extension when the user typed none.
    public static func normalizedExportURL(_ url: URL) -> URL {
        url.pathExtension.lowercased() == "xlsx" ? url : url.appendingPathExtension("xlsx")
    }

    /// Approximate width in characters of the longest line (CJK counts double).
    static func textWidth(_ s: String) -> Double {
        var best = 0.0
        for line in s.split(separator: "\n", omittingEmptySubsequences: false) {
            var w = 0.0
            for u in line.unicodeScalars { w += u.value >= 0x1100 && u.properties.isEmojiPresentation || (0x2E80...0xFFDC).contains(u.value) ? 2 : 1 }
            best = max(best, w)
        }
        return best
    }
}
