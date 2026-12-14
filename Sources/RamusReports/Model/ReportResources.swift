// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.ReportResourceManager and the resource bundles
// com/ramussoft/report/reportgui{,_ru,_uk}.properties (strings used by error messages, the
// report editor model and the keyword tables).

import Foundation

/// Localised strings of the report module (Java `ReportResourceManager`).
public enum ReportResources {
    /// Language used by `string(_:)` when none is given: the user's preferred language if
    /// it is "ru" or "uk", English otherwise.
    nonisolated(unsafe) public static var defaultLanguage: String = {
        let lang = Locale.current.language.languageCode?.identifier ?? "en"
        return (lang == "ru" || lang == "uk") ? lang : "en"
    }()

    /// Java `ReportResourceManager.getString(key)`; falls back to English, then the key.
    public static func string(_ key: String, language: String? = nil) -> String {
        if key == "BoldItalic" { return string("Bold", language: language) + " " + string("Italic", language: language) }
        let lang = language ?? defaultLanguage
        let table: [String: String]
        switch lang {
        case "ru": table = ru
        case "uk": table = uk
        default: table = en
        }
        return table[key] ?? en[key] ?? key
    }

    /// Java `MessageFormat.format(getString(key), args)` (simple `{n}` substitution).
    public static func format(_ key: String, _ arguments: [Any?], language: String? = nil) -> String {
        messageFormat(string(key, language: language), arguments)
    }

    /// Minimal `java.text.MessageFormat`: replaces `{n}` by `String.valueOf(args[n])`.
    public static func messageFormat(_ pattern: String, _ arguments: [Any?]) -> String {
        var result = pattern
        for (i, a) in arguments.enumerated() {
            result = result.replacingOccurrences(of: "{\(i)}", with: a.map { JavaSupport.toString($0) } ?? "null")
        }
        return result
    }

    static let en: [String: String] = [
        "Action.AddLabel": "Label",
        "Action.AddTable": "Table",
        "Action.AddTableColumn": "Table column",
        "Action.ExportReportToFile": "Export to file",
        "Action.ExportReportToJSSP": "Export report to JSSP file",
        "Action.ExportReportToXML": "Export report to XML file",
        "Action.ImportReportFromJSSP": "Import report from JSSP file",
        "Action.ImportReportFromXML": "Import report from XML file",
        "Action.RemoveReportSelectedComponents": "Delete",
        "AllModels": "[ALL MODELS]",
        "AttributesList": "Report attributes",
        "Bold": "Bold",
        "Center": "Center",
        "Code": "Code",
        "CodeIDEF0": "CodeIDEF0",
        "CreateReportDialog.title": "Create new report",
        "Error.attributeNotFound": "Attribute {0} not found",
        "Error.differentBaseQualifiers": "Different base catalogs {0}, {1}",
        "Error.matrixNotFound": "Matrix {0} not found",
        "Error.noModelProperty": "Set model attribute for report",
        "Error.noRowsFoundForRows": "Cannot get serial number for row {0}, please use rows.getAttribute method",
        "Error.qualifierNoFound": "Catalog {0} not found",
        "Error.queryWordsCount": "Query {0} does not contain attribute's name or does not contain a quelifier's name",
        "Error.reportEmpty": "Report's form is empty",
        "Error.reportNotFound": "Report {0} not found",
        "Error.tableQueryEmpty": "Table's query is empty, please set the query first",
        "Error.wrongNumberFormatForOrderNumber": "Wrong number format for order number {0}",
        "Format.HTML": "Format HTML",
        "HTMLView.title": "HTML",
        "Italic": "Italic",
        "Justify": "Justify",
        "Left": "Left",
        "Name": "Name",
        "No": "No",
        "PreviewView.title": "Preview",
        "QualifierName": "CatalogName",
        "QueryView.emptyQueryText": "Set base catalog property for report to set query",
        "QueryView.title": "Query",
        "Report.Loading": "Report loading...",
        "ReportAttribute.BodyAdd": " (body)",
        "ReportAttribute.HeadAdd": " (head)",
        "ReportAttribute.borderSize": "Border size",
        "ReportAttribute.columnWidth": "Column width",
        "ReportAttribute.connectoToNextTable": "Connect to next table",
        "ReportAttribute.font": "Font",
        "ReportAttribute.fontType": "Text type",
        "ReportAttribute.model": "Model",
        "ReportAttribute.orderNumber": "Order number",
        "ReportAttribute.printFor": "Print for",
        "ReportAttribute.qualifier": "Catalog",
        "ReportAttribute.query": "Query",
        "ReportAttribute.sameBaseQualifier": "The same base catalog",
        "ReportAttribute.size": "Size",
        "ReportAttribute.style": "HTML Style",
        "ReportAttribute.text": "Text",
        "ReportAttribute.textAlign": "Alignment",
        "ReportType.JSSP": "JSSP",
        "ReportType.JSSPDocBook": "JSSP DocBook",
        "ReportType.XML": "Standard",
        "Right": "Right",
        "ScriptEditorView.title": "JSSP",
        "SerialNumber": "SerialNumber",
        "Simple": "Simple",
        "XMLReportEditorView.title": "Report form",
        "XMLView.title": "XML",
        "Yes": "Yes",
        "printFor.allElements": "All items",
        "printFor.haveChilds": "Have children",
        "printFor.haveNoChilds": "Have no children",
        "workspace.reportEditor": "Report editor",
    ]

    static let ru: [String: String] = [
        "Action.AddLabel": "Добавить надпись",
        "Action.AddTable": "Добавить таблицу",
        "Action.AddTableColumn": "Добавить столбец в таблицу",
        "Action.ExportReportToFile": "Сохранить в файл",
        "Action.ExportReportToJSSP": "Экспортировать в JSSP файл",
        "Action.ExportReportToXML": "Экспортировать в XML файл",
        "Action.ImportReportFromJSSP": "Импортировать из JSSP файла",
        "Action.ImportReportFromXML": "Импортировать из XML файла",
        "Action.RemoveReportSelectedComponents": "Удалить выделенные объекты",
        "AllModels": "[ВСЕ МОДЕЛИ]",
        "AttributesList": "Атрибуты отчёта",
        "Bold": "Жирный",
        "Center": "По центру",
        "Code": "Код",
        "CreateReportDialog.title": "Создание отчёта",
        "Error.attributeNotFound": "Атрибут {0} не найден",
        "Error.differentBaseQualifiers": "В запросе встречаются разные базовые классификаторы {0}, {1}",
        "Error.matrixNotFound": "Матричная проекция {0} не найдена",
        "Error.noModelProperty": "Задайте свойство модель для отчёта",
        "Error.noRowsFoundForRows": "Невозможно получить порядковый номер для записи с типом Row, пожайлуста используйте метод Rows.getAttribute.",
        "Error.qualifierNoFound": "Классификатор {0} не найден",
        "Error.queryWordsCount": "Запрос {0} не содержит название атрибута или не содержит название классификатора",
        "Error.reportEmpty": "Форма отчёта пуста",
        "Error.reportNotFound": "Отчёт {0} не найден",
        "Error.tableQueryEmpty": "Таблица содержит пустой запрос",
        "Error.wrongNumberFormatForOrderNumber": "Неправильный формат числа для номера сортировки {0}",
        "Format.HTML": "Форматировать HTML",
        "Italic": "Курсив",
        "Justify": "По ширине",
        "Left": "По левому краю",
        "Name": "Название",
        "No": "Нет",
        "PreviewView.title": "Просмотр",
        "QualifierName": "НазваниеКлассификатора",
        "QueryView.emptyQueryText": "Задайте значения базового классификатора что бы иметь возможность пользоваться запросом",
        "QueryView.title": "Запрос",
        "Report.Loading": "Формирование отчёта...",
        "ReportAttribute.BodyAdd": " (тело)",
        "ReportAttribute.HeadAdd": " (заголовок)",
        "ReportAttribute.borderSize": "Тольщина границы",
        "ReportAttribute.columnWidth": "Ширина столбца",
        "ReportAttribute.connectoToNextTable": "Связать со следующей таблицей",
        "ReportAttribute.font": "Шрифт",
        "ReportAttribute.fontType": "Тип текста",
        "ReportAttribute.model": "Модель",
        "ReportAttribute.orderNumber": "Номер сортировки",
        "ReportAttribute.printFor": "Печатать для",
        "ReportAttribute.qualifier": "Классификатор",
        "ReportAttribute.query": "Запрос",
        "ReportAttribute.sameBaseQualifier": "Единый базовый классификатор",
        "ReportAttribute.size": "Размер",
        "ReportAttribute.style": "Стиль HTML",
        "ReportAttribute.text": "Текст",
        "ReportAttribute.textAlign": "Выравнивание",
        "ReportType.XML": "Стандартный",
        "Right": "По правому краю",
        "SerialNumber": "НПП",
        "Simple": "Простой",
        "XMLReportEditorView.title": "Форма отчёта",
        "XMLView.title": "XML",
        "Yes": "Да",
        "printFor.allElements": "Всех элементов",
        "printFor.haveChilds": "Которые имеют дочерние элементы",
        "printFor.haveNoChilds": "Которые не имеют дочерние элементы",
        "workspace.reportEditor": "Редактор отчётов",
    ]

    static let uk: [String: String] = [
        "Action.AddLabel": "Додати напис",
        "Action.AddTable": "Додати таблицю",
        "Action.AddTableColumn": "Додати стовпчик в таблицю",
        "Action.ExportReportToFile": "Зберегти в файл",
        "Action.ExportReportToJSSP": "Експортувати в JSSP файл",
        "Action.ExportReportToXML": "Експортувати в XML файл",
        "Action.ImportReportFromJSSP": "Імпортувати з JSSP файла",
        "Action.ImportReportFromXML": "Імпортувати з XML файла",
        "Action.RemoveReportSelectedComponents": "Видалити виділені об’екти",
        "AllModels": "[УСІ МОДЕЛІ]",
        "AttributesList": "Атрибути елементів звіту",
        "Bold": "Жирний",
        "Center": "По центру",
        "Code": "Код",
        "CodeIDEF0": "КодIDEF0",
        "CreateReportDialog.title": "Створення звіту",
        "Error.attributeNotFound": "Атрибут {0} не знайдено",
        "Error.differentBaseQualifiers": "В запиті зустрічаються різні базові класифікатори {0}, {1}",
        "Error.matrixNotFound": "Матрична проекція {0} не знайдена",
        "Error.noModelProperty": "Задайте властивість модель для звіта",
        "Error.noRowsFoundForRows": "Неможливо отримати порядковий номер для запису с типом Row, будь-ласка використувуйте метод Rows.getAttribute.",
        "Error.qualifierNoFound": "Класифікатор {0} не знайдено.",
        "Error.queryWordsCount": "Запит {0} не містить назви атрибута або не містить назви класифікатора",
        "Error.reportEmpty": "Форма звіту пуста",
        "Error.reportNotFound": "Звіт {0} не знайдено",
        "Error.tableQueryEmpty": "Таблиця містить пустий запит",
        "Error.wrongNumberFormatForOrderNumber": "Неправильний формат числа для номеру сортування {0}",
        "Format.HTML": "Форматувати HTML",
        "Italic": "Курсив",
        "Justify": "По ширині",
        "Left": "По лівому краю",
        "Name": "Назва",
        "No": "Ні",
        "PreviewView.title": "Перегляд",
        "QualifierName": "НазваКласифікатора",
        "QueryView.emptyQueryText": "Задайте значення базового класифікатора для звіту, щоб мати можливість користуватись запитом",
        "QueryView.title": "Запит",
        "Report.Loading": "Формування звіту...",
        "ReportAttribute.BodyAdd": " (тіло)",
        "ReportAttribute.HeadAdd": " (заголовок)",
        "ReportAttribute.borderSize": "Товщина границі",
        "ReportAttribute.columnWidth": "Ширина стовпчика",
        "ReportAttribute.connectoToNextTable": "Пов’язати з наступною таблицею",
        "ReportAttribute.font": "Шрифт",
        "ReportAttribute.fontType": "Тип тексту",
        "ReportAttribute.model": "Модель",
        "ReportAttribute.orderNumber": "Номер сортування",
        "ReportAttribute.printFor": "Друкувати для",
        "ReportAttribute.qualifier": "Класифікатор",
        "ReportAttribute.query": "Запит",
        "ReportAttribute.sameBaseQualifier": "Єдиний базовий класифікатор",
        "ReportAttribute.size": "Розмір",
        "ReportAttribute.style": "Стиль HTML",
        "ReportAttribute.text": "Текст",
        "ReportAttribute.textAlign": "Вирівнювання",
        "ReportType.XML": "Стандартний",
        "Right": "По правому краю",
        "SerialNumber": "НПП",
        "Simple": "Простий",
        "XMLReportEditorView.title": "Форма звіту",
        "XMLView.title": "XML",
        "Yes": "Так",
        "printFor.allElements": "Всіх елементів",
        "printFor.haveChilds": "Що мають дочірні елементи",
        "printFor.haveNoChilds": "Що не мають дочірні елементи",
        "workspace.reportEditor": "Редактор звітів",
    ]
}
