// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.{ReportPlugin, ReportPluginProvider}: the system qualifier
// "F_REPORTS_QUALIFIER" whose elements are the reports of a model (name, base qualifier id,
// type), and the `ReportQuery` functional interface.

import Foundation
import RamusCore

/// Report kinds (Java `ReportPlugin.TYPE_*`, stored in the "F_REPORT_TYPE" attribute).
public enum ReportType: String, CaseIterable, Sendable {
    /// "Standard" report: an XML form (labels and tables with queries), `report.1.xml`.
    case xml = "XML"
    /// JavaScript Server Pages report producing HTML, `report.jssp`.
    case jssp = "JSSP"
    /// JSSP report producing DocBook XML, `report.jssp`.
    case docBook = "DOC_BOOK"

    /// Localisation key of the type name (`ReportResources`).
    public var titleKey: String {
        switch self {
        case .xml: return "ReportType.XML"
        case .jssp: return "ReportType.JSSP"
        case .docBook: return "ReportType.JSSPDocBook"
        }
    }
}

/// Java `ReportPlugin` (plugin name "ReportCorePlugin").
public final class ReportPlugin: AbstractPlugin {
    static let reportCorePlugin = "ReportCorePlugin"
    static let pluginKey = "Plugin"
    /// System qualifier of reports.
    public static let reportsQualifierName = "F_REPORTS_QUALIFIER"
    public static let reportNameAttributeName = "F_REPORT_NAME"
    public static let reportQualifierAttributeName = "F_REPORT_QUALIFIER"
    public static let reportTypeAttributeName = "F_REPORT_TYPE"
    public static let typeXML = ReportType.xml.rawValue
    public static let typeJSSP = ReportType.jssp.rawValue
    public static let typeJSSPDocBook = ReportType.docBook.rawValue

    private(set) var reports: Qualifier!
    private(set) var reportName: Attribute!
    private(set) var reportQualifier: Attribute!
    private(set) var reportType: Attribute!

    public override init() { super.init() }

    public override var name: String { Self.reportCorePlugin }

    public override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        engine.setPluginProperty(pluginName: name, key: Self.pluginKey, value: self)
        if let existing = engine.systemQualifier(named: Self.reportsQualifierName) {
            reports = existing
            reportName = engine.systemAttribute(named: Self.reportNameAttributeName)
            reportQualifier = engine.systemAttribute(named: Self.reportQualifierAttributeName)
        } else {
            let q = engine.createSystemQualifier()
            reports = q
            reportName = createAttribute(Self.reportNameAttributeName, AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
            reportQualifier = createAttribute(Self.reportQualifierAttributeName, AttributeType(pluginName: "Core", typeName: "Long", isComparable: true))
            q.name = Self.reportsQualifierName
            q.attributes.append(reportName)
            q.systemAttributes.append(reportQualifier)
            q.attributeForName = reportName.id
            if let hierarchical = engine.pluginProperty(pluginName: "Core", key: ReportRowSet.hierarchicalAttributeKey) as? Attribute {
                q.systemAttributes.append(hierarchical)
            }
            engine.updateQualifier(q)
        }
        reportType = engine.systemAttribute(named: Self.reportTypeAttributeName)
        if reportType == nil {
            reportType = createAttribute(Self.reportTypeAttributeName, AttributeType(pluginName: "Core", typeName: "Text", isComparable: true))
            reports.systemAttributes.append(reportType)
            engine.updateQualifier(reports)
        }
    }

    private func createAttribute(_ name: String, _ type: AttributeType) -> Attribute {
        let attribute = engine.createSystemAttribute(type)
        attribute.name = name
        engine.updateAttribute(attribute)
        return attribute
    }

    public override var functionalInterface: Any.Type? { ReportQuery.self }

    public override func createFunctionalInterfaceObject(engine: Engine, iEngine: IEngine) -> Any? {
        ReportQueryImpl(engine: engine)
    }

    public override var isCriticalToOpenFile: Bool { false }

    // MARK: Static accessors (Java static helpers)

    /// Java `getReportPlugin(Engine)`.
    public static func reportPlugin(_ engine: Engine) -> ReportPlugin? {
        engine.pluginProperty(pluginName: reportCorePlugin, key: pluginKey) as? ReportPlugin
    }

    /// Java `getReportsQualifier(Engine)` (falls back to the system qualifier by name when
    /// the plugin was not initialised on this engine).
    public static func reportsQualifier(_ engine: Engine) throws -> Qualifier {
        if let q = reportPlugin(engine)?.reports ?? engine.systemQualifier(named: reportsQualifierName) { return q }
        throw ReportError("The model has no reports qualifier (ReportPlugin not initialised)")
    }

    /// Java `getReportNameAttribute(Engine)`.
    public static func reportNameAttribute(_ engine: Engine) -> Attribute? {
        reportPlugin(engine)?.reportName ?? engine.systemAttribute(named: reportNameAttributeName)
    }

    /// Java `getReportQualifierElementIdAttribute(Engine)`.
    public static func reportQualifierElementIdAttribute(_ engine: Engine) -> Attribute? {
        reportPlugin(engine)?.reportQualifier ?? engine.systemAttribute(named: reportQualifierAttributeName)
    }

    /// Java `getReportTypeAttribute(Engine)`.
    public static func reportTypeAttribute(_ engine: Engine) -> Attribute? {
        reportPlugin(engine)?.reportType ?? engine.systemAttribute(named: reportTypeAttributeName)
    }

    /// Java `setReportName(Engine, Element, String)`.
    public static func setReportName(_ engine: Engine, _ element: Element, _ name: String) {
        guard let a = reportNameAttribute(engine) else { return }
        engine.setAttributeValue(element: element, attribute: a, value: name)
    }

    /// Java `getReportQualifierElementId(Engine, Element)` (-1 if unset).
    public static func reportQualifierElementId(_ engine: Engine, _ element: Element) -> Int {
        guard let a = reportQualifierElementIdAttribute(engine) else { return -1 }
        return JavaSupport.int(engine.attributeValue(element: element, attribute: a)) ?? -1
    }

    /// Java `setReportQualifierElementId(Engine, Element, long)`.
    public static func setReportQualifierElementId(_ engine: Engine, _ element: Element, _ id: Int) {
        guard let a = reportQualifierElementIdAttribute(engine) else { return }
        engine.setAttributeValue(element: element, attribute: a, value: id)
    }
}

/// Java `ReportPluginProvider`.
public final class ReportPluginProvider: PluginProvider {
    public init() {}
    public func plugins() -> [Plugin] { [ReportPlugin()] }
}
