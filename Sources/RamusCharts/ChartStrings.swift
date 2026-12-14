// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.gui.{ChartResourceManager,ChartPlugin,
// AbstractChartPlugin,ChartGUIFramework,charts.PieChartPlugin,charts.BarChartPlugin} and the
// resource bundles com/ramussoft/chart/labels{,_ru,_uk}.properties.

import Foundation
import RamusCore

/// Java `ChartResourceManager`: UI strings of the chart module (en / ru / uk).
public enum ChartStrings {
    public static let en: [String: String] = [
        "Action.ChartPreferences": "Chart Preferences",
        "Action.CreateChart": "Create New Chart",
        "Action.CreateChartSet": "Create Chart set",
        "Action.DeleteChart": "Delete Chart",
        "Action.DeleteChartSet": "Delete Chart set",
        "Action.OpenChart": "Open Chart",
        "Action.OpenChartSet": "Open Chart set",
        "AttributeType.Chart.Link": "Link to chart",
        "AttributeType.Chart.TableChart": "Table chart",
        "Chart": "Chart",
        "Chart.key": "Key:",
        "Chart.name": "Chart name:",
        "Chart.type": "Chart type:",
        "Chart.value": "Value:",
        "Chart.values": "Values:",
        "ChartType.Bar": "Bar",
        "ChartType.Pie": "Pie",
        "Error.chartNotSetuped": "Please, setup the diagram first!",
        "Label.categoryAxis": "Category axis label",
        "Label.valueAxis": "Value axis label",
        "Label.xAxis": "X axis label:",
        "Label.yAxis": "Y axis label:",
        "Message.MoveChartToChartSet": "To add chart, move an item from charts window here.",
        "Orientation": "Orientation:",
        "Orientation.horizontal": "Horizontal",
        "Orientation.vertical": "Vertical",
        "SourceType": "Source type:",
        "SourceType.elements": "Items",
        "SourceType.table": "Table",
        "SourceType.tableAttribute": "Table attribute:",
        "View.chartSets": "Chart sets",
        "View.charts": "Charts",
        "Workspace.charts": "Charts",
    ]

    public static let ru: [String: String] = [
        "Action.ChartPreferences": "Свойства графика",
        "Action.CreateChart": "Создать график",
        "Action.CreateChartSet": "Создать набор графиков",
        "Action.DeleteChart": "Удалить график",
        "Action.DeleteChartSet": "Удалить набор графиков",
        "Action.OpenChart": "Открыть график",
        "Action.OpenChartSet": "Открыть набор графиков",
        "AttributeType.Chart.Link": "Ссылка на график",
        "AttributeType.Chart.TableChart": "Графік для таблицы",
        "Chart": "График",
        "Chart.key": "Ключ:",
        "Chart.name": "Название графика:",
        "Chart.type": "Тип графика:",
        "Chart.value": "Значение:",
        "Chart.values": "Значения:",
        "ChartType.Bar": "Столбиковая",
        "ChartType.Pie": "Круговой",
        "Error.chartNotSetuped": "График не настроен!",
        "Label.categoryAxis": "Подпись оси категорий",
        "Label.valueAxis": "Подпись оси значений",
        "Label.xAxis": "Подпись оси x:",
        "Label.yAxis": "Подпись оси y:",
        "Message.MoveChartToChartSet": "Чтобы добавить график, перетяните нужный элемент из окна Графики",
        "Orientation": "Ориентация:",
        "Orientation.horizontal": "Горизонтальная",
        "Orientation.vertical": "Вертикальная",
        "SourceType": "Тип источника данных:",
        "SourceType.elements": "Элементы",
        "SourceType.table": "Таблица",
        "SourceType.tableAttribute": "Табличный атрибут:",
        "View.chartSets": "Наборы графиков",
        "View.charts": "Графики",
        "Workspace.charts": "Графики",
    ]

    public static let uk: [String: String] = [
        "Action.ChartPreferences": "Властивості графіка",
        "Action.CreateChart": "Створити графік",
        "Action.CreateChartSet": "Створити набір графіків",
        "Action.DeleteChart": "Видалити графік",
        "Action.DeleteChartSet": "Видилити набір графіків",
        "Action.OpenChart": "Відкрити графік",
        "Action.OpenChartSet": "Відкрити набір графіків",
        "AttributeType.Chart.Link": "Посилання на графік",
        "AttributeType.Chart.TableChart": "Табличний графік",
        "Chart": "Графік",
        "Chart.key": "Ключ:",
        "Chart.name": "Назва графіка:",
        "Chart.type": "Тип графіка:",
        "Chart.value": "Значення:",
        "Chart.values": "Значення:",
        "ChartType.Bar": "Стовпчикова",
        "ChartType.Pie": "Круговий",
        "Error.chartNotSetuped": "Графік не налаштований!",
        "Label.categoryAxis": "Підпис осі категорій",
        "Label.valueAxis": "Підпис осі значень",
        "Label.xAxis": "Підпис вісі x:",
        "Label.yAxis": "Підпис вісі y:",
        "Message.MoveChartToChartSet": "Щоб додати графік перетягніть потрібний елемент з вікна Графіки",
        "Orientation": "Орієнтація:",
        "Orientation.horizontal": "Горизонтальна",
        "Orientation.vertical": "Вертикальна",
        "SourceType": "Тип джерела даних:",
        "SourceType.elements": "Елементи",
        "SourceType.table": "Таблиця",
        "SourceType.tableAttribute": "Табличний атрибут:",
        "View.chartSets": "Набори графіків",
        "View.charts": "Графіки",
        "Workspace.charts": "Графіки",
    ]

    /// Java `ChartResourceManager.getString(key)`. `language` = "en" / "ru" / "uk"
    /// (default: the user's preferred language). Unknown keys fall back to English, then to
    /// the key itself (Java fell back to `GlobalResourcesManager`).
    public static func string(_ key: String, language: String? = nil) -> String {
        let lang = language ?? Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        let table: [String: String]
        switch lang {
        case "ru": table = ru
        case "uk": table = uk
        default: table = en
        }
        return table[key] ?? en[key] ?? key
    }
}

/// Java gui `ChartPlugin` (renamed: the core `ChartPlugin` keeps its Java name): one chart
/// type offered in the "Chart type" combo.
public protocol ChartTypePlugin: AnyObject {
    /// Java `getType()`.
    var type: String { get }
    /// Java `getTitle()`: `ChartResourceManager.getString("ChartType." + type)`.
    func title(language: String?) -> String
    /// Java `createChartChangeHook`.
    func createChartChangeHook(engine: Engine, element: Element, chartSource: ChartSource) -> ChartChangeHook
    /// A blank configuration for this type (Java `createChartSetupEditor` on a new chart).
    func newConfiguration(engine: Engine) -> ChartConfiguration
}

/// Java `AbstractChartPlugin` / `PieChartPlugin` / `BarChartPlugin`.
open class StandardChartTypePlugin: ChartTypePlugin {
    public let type: String
    public init(type: String) { self.type = type }
    open func title(language: String? = nil) -> String { ChartStrings.string("ChartType." + type, language: language) }
    open func createChartChangeHook(engine: Engine, element: Element, chartSource: ChartSource) -> ChartChangeHook {
        DefaultChartChangeHook(engine: engine, element: element, chartSource: chartSource)
    }
    open func newConfiguration(engine: Engine) -> ChartConfiguration {
        ChartConfiguration(chartType: type, source: .new(engine: engine))
    }
}

/// Java `ChartGUIFramework`: the chart types the UI offers.
public final class ChartTypeRegistry {
    nonisolated(unsafe) public static let shared = ChartTypeRegistry()
    private var plugins: [ChartTypePlugin] = []

    public init() {
        // Java filled a Hashtable and listed `values()`: for {"Pie","Bar"} that enumerates Bar
        // first, so "Bar" was the create dialog's default selection.
        add(StandardChartTypePlugin(type: ChartConstants.typeBar))
        add(StandardChartTypePlugin(type: ChartConstants.typePie))
    }

    public func add(_ plugin: ChartTypePlugin) {
        plugins.removeAll { $0.type == plugin.type }
        plugins.append(plugin)
    }

    /// Java `getChartPlugin(type)`.
    public func chartType(_ type: String?) -> ChartTypePlugin? { plugins.first { $0.type == type } }

    /// Java `getChartPlugins()` (combo order; first = default).
    public var chartTypes: [ChartTypePlugin] { plugins }
}
