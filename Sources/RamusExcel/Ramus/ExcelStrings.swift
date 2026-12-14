// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com/ramussoft/excel/labels*.properties.
//
// UI strings of the Excel plugin (en, ru, uk; the Java "de" bundle was empty).

import Foundation

public struct ExcelStrings: Sendable, Equatable {
    public var exportToExcel: String
    public var importFromExcel: String
    public var doNotImport: String
    public var sheetName: String
    public var noSheetsAreFound: String
    public var applyToAllSheets: String
    public var uniqueElements: String

    public static let english = ExcelStrings(
        exportToExcel: "Export to Excel", importFromExcel: "Import from Excel",
        doNotImport: "Do not import", sheetName: "Sheet Name", noSheetsAreFound: "No sheets are found",
        applyToAllSheets: "Apply to all sheets (not recomended)", uniqueElements: "Unique Item")

    public static let russian = ExcelStrings(
        exportToExcel: "Экспортировать в Excel", importFromExcel: "Импортировать из Excel",
        doNotImport: "Не импортировать", sheetName: "Название вкладки",
        noSheetsAreFound: "В файле не найдено ни одного листа",
        applyToAllSheets: "Применить ко всем вкладкам (не рекомендуется)",
        uniqueElements: "Не создавать дубликаты с одинаковыми названиями")

    public static let ukrainian = ExcelStrings(
        exportToExcel: "Експортувати в Excel", importFromExcel: "Імпортувати з Excel",
        doNotImport: "Не імпортувати", sheetName: "Назва вкладки",
        noSheetsAreFound: "В файлі не знайдено жодного листа",
        applyToAllSheets: "Застосувати до всіх вкладок (не рекомендується)",
        uniqueElements: "Не створювати дублікати з однаковою назвою")

    public static func forLanguage(_ code: String?) -> ExcelStrings {
        switch code {
        case "ru": return .russian
        case "uk": return .ukrainian
        default: return .english
        }
    }

    public static var current: ExcelStrings {
        forLanguage(Locale.current.language.languageCode?.identifier)
    }
}
