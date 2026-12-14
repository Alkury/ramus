// Part of Ramus for macOS, GPL-3.0.
//
// Format detection and convenience entry points.

import Foundation

public enum SpreadsheetFormat: Sendable, Equatable {
    case xlsx
    case xls

    /// Detects the format from the file signature (not the extension).
    public static func detect(_ data: Data) -> SpreadsheetFormat? {
        if data.count >= 4, data.prefix(4) == Data([0x50, 0x4B, 0x03, 0x04]) { return .xlsx }
        if data.count >= 8, data.prefix(8) == Data(CompoundFile.signature) { return .xls }
        return nil
    }
}

extension Workbook {
    /// Reads an .xlsx/.xlsm or legacy .xls workbook, detecting the format by content.
    public static func read(contentsOf url: URL, timeZone: TimeZone = .current) throws -> Workbook {
        try read(data: Data(contentsOf: url), timeZone: timeZone)
    }

    public static func read(data: Data, timeZone: TimeZone = .current) throws -> Workbook {
        switch SpreadsheetFormat.detect(data) {
        case .xlsx: return try XLSXReader(timeZone: timeZone).read(data: data)
        case .xls: return try XLSReader(timeZone: timeZone).read(data: data)
        case nil: throw SpreadsheetError.unrecognizedFormat
        }
    }

    /// Writes the workbook as .xlsx.
    public func writeXLSX(to url: URL, timeZone: TimeZone = .current) throws {
        try XLSXWriter(timeZone: timeZone).write(self, to: url)
    }

    public func xlsxData(timeZone: TimeZone = .current) throws -> Data {
        try XLSXWriter(timeZone: timeZone).data(for: self)
    }
}
