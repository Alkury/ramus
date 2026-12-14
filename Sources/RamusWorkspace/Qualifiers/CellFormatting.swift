// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the table cell renderers / ValueGetters of the
// com.ramussoft.gui.attribute.*AttributePlugin classes (TextAttributePlugin, DoubleAttributePlugin
// + DoubleCellRendererWithFix, LongAttributePlugin, DateAttributePlugin, BooleanAttributePlugin,
// CurrencyAttributePlugin, PriceAttributePlugin, OtherElementPlugin.OtherElementValueGetter,
// ElementListPlugin/FilePlugin/HTMLTextAttributePlugin/TablePlugin value getters) as used by
// RowTreeTableModel.getValueAt.

import Foundation
import RamusCore
import RamusAttributes

/// Horizontal alignment of a cell (Java renderer `setHorizontalAlignment`).
public enum CellAlignment: String, Sendable {
    case leading, center, trailing
}

/// What a table cell shows: text plus optional check box state (Boolean attributes).
public struct CellDisplay: Equatable, Sendable {
    /// Plain text (Java: the renderer `JLabel` text / `toString()` of the value-getter result).
    public var text: String
    public var alignment: CellAlignment
    /// Non-nil for check-box cells (Java BooleanRenderer): the check state.
    public var checkState: Bool?
    /// True when `text` is a placeholder for a value edited in a dialog (File, HTML text, Table,
    /// Projection): Java showed the localised type name in the cell.
    public var isPlaceholder: Bool

    public init(text: String, alignment: CellAlignment = .leading, checkState: Bool? = nil, isPlaceholder: Bool = false) {
        self.text = text
        self.alignment = alignment
        self.checkState = checkState
        self.isPlaceholder = isPlaceholder
    }

    public static let empty = CellDisplay(text: "")
}

/// Context handed to a formatter.
public struct CellContext {
    public let engine: Engine
    public let attribute: Attribute
    /// Element of the row (nil for group nodes).
    public let element: Element?
    public let language: QualifierLanguage

    public init(engine: Engine, attribute: Attribute, element: Element?, language: QualifierLanguage = .current) {
        self.engine = engine
        self.attribute = attribute
        self.element = element
        self.language = language
    }
}

/// Converts an attribute value into cell display (Java `TableCellRenderer` + `ValueGetter`).
/// Implement it for richer attribute types and register it with `AttributeDisplayRegistry`.
public protocol CellFormatting {
    func display(_ value: Any?, context: CellContext) -> CellDisplay
}

/// Closure-based formatter.
public struct ClosureCellFormatter: CellFormatting {
    private let body: (Any?, CellContext) -> CellDisplay
    public init(_ body: @escaping (Any?, CellContext) -> CellDisplay) { self.body = body }
    public func display(_ value: Any?, context: CellContext) -> CellDisplay { body(value, context) }
}

/// Registry of cell formatters by attribute type (`"Core.Text"`; a bare type name such as `"Text"`
/// means plugin `"Core"`). The Attributes editors register richer formatters here; the qualifier
/// view-models always format through `AttributeDisplayRegistry.display(...)`.
public enum AttributeDisplayRegistry {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var formatters: [String: CellFormatting] = [:]

    private static func key(_ typeName: String) -> String {
        typeName.contains(".") ? typeName : "Core." + typeName
    }

    /// Registers (or replaces) the formatter for an attribute type.
    public static func register(typeName: String, formatter: CellFormatting) {
        lock.lock(); formatters[key(typeName)] = formatter; lock.unlock()
    }

    /// Removes a registered formatter (the default one is used again).
    public static func unregister(typeName: String) {
        lock.lock(); formatters[key(typeName)] = nil; lock.unlock()
    }

    /// The registered formatter, else the built-in default for the type, else `TextCellFormatter`.
    public static func formatter(for type: AttributeType) -> CellFormatting {
        lock.lock()
        let f = formatters[type.description]
        lock.unlock()
        return f ?? DefaultCellFormatters.formatter(for: type)
    }

    /// Formats `value` of `attribute`.
    public static func display(_ value: Any?, context: CellContext) -> CellDisplay {
        formatter(for: context.attribute.attributeType).display(value, context: context)
    }
}

/// Built-in formatters for the simple attribute types of RamusAttributes.
public enum DefaultCellFormatters {
    public static func formatter(for type: AttributeType) -> CellFormatting {
        guard type.pluginName == "Core" else { return TextCellFormatter() }
        switch type.typeName {
        case "Double": return NumberCellFormatter(fractionDigits: 3)
        case "Long": return NumberCellFormatter(fractionDigits: 0)
        case "Date": return DateCellFormatter()
        case "Boolean": return BooleanCellFormatter()
        case "Currency": return CurrencyCellFormatter()
        case "Price": return PriceCellFormatter()
        case "OtherElement": return OtherElementCellFormatter()
        case "ElementList", "File", "HTMLText", "Table": return TypeNameCellFormatter()
        case "Variant", "Text": return TextCellFormatter()
        default: return TextCellFormatter()
        }
    }

    /// Java `DecimalFormat` default pattern `#,##0.###` in the current locale.
    static func numberFormatter(fractionDigits: Int) -> NumberFormatter {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.minimumFractionDigits = 0
        f.maximumFractionDigits = fractionDigits
        return f
    }
}

/// `toString()` of the value (Java DefaultTableCellRenderer). Strings verbatim.
public struct TextCellFormatter: CellFormatting {
    public init() {}
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        guard let value = value else { return .empty }
        if let s = value as? String { return CellDisplay(text: s) }
        return CellDisplay(text: String(describing: value))
    }
}

/// Double / Long (Java DoubleCellRendererWithFix, default Number renderer): right aligned,
/// grouped, up to `fractionDigits` decimals.
public struct NumberCellFormatter: CellFormatting {
    public let fractionDigits: Int
    public init(fractionDigits: Int) { self.fractionDigits = fractionDigits }
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        guard let d = JavaValue.double(value) else {
            if let value = value { return CellDisplay(text: String(describing: value), alignment: .trailing) }
            return CellDisplay(text: "", alignment: .trailing)
        }
        let f = DefaultCellFormatters.numberFormatter(fractionDigits: fractionDigits)
        return CellDisplay(text: f.string(from: NSNumber(value: d)) ?? String(d), alignment: .trailing)
    }
}

/// Java `DateAttributePlugin.DATE_INSTANCE` (`DateFormat.MEDIUM` date).
public struct DateCellFormatter: CellFormatting {
    public init() {}
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        guard let date = value as? Date else { return TextCellFormatter().display(value, context: context) }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return CellDisplay(text: f.string(from: date))
    }
}

/// Java BooleanRenderer: a centred check box (nil value = unchecked).
public struct BooleanCellFormatter: CellFormatting {
    public init() {}
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        let b = JavaValue.bool(value) ?? false
        return CellDisplay(text: "", alignment: .center, checkState: b)
    }
}

/// Java CurrencyAttributePlugin renderer: right aligned number with two decimals followed by the
/// attribute's currency code (attribute property `CurrencyPropertyPersistent.code`).
public struct CurrencyCellFormatter: CellFormatting {
    public init() {}
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        guard let d = JavaValue.double(value) else { return CellDisplay(text: "", alignment: .trailing) }
        let f = DefaultCellFormatters.numberFormatter(fractionDigits: 2)
        f.minimumFractionDigits = 2
        var text = f.string(from: NSNumber(value: d)) ?? String(d)
        if let p = context.engine.attributeValue(element: nil, attribute: context.attribute) as? CurrencyPropertyPersistent,
           let code = p.code, !code.isEmpty {
            text += " " + code
        }
        return CellDisplay(text: text, alignment: .trailing)
    }
}

/// Java PriceAttributePlugin.format: the last non-nil price, in the currency format.
public struct PriceCellFormatter: CellFormatting {
    public init() {}
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        guard let price = value as? Price else { return CellDisplay(text: "", alignment: .trailing) }
        var res: Double?
        for p in price.data where p.value != nil { res = p.value }
        guard let r = res else { return CellDisplay(text: "", alignment: .trailing) }
        let f = DefaultCellFormatters.numberFormatter(fractionDigits: 2)
        f.minimumFractionDigits = 2
        return CellDisplay(text: f.string(from: NSNumber(value: r)) ?? String(r), alignment: .trailing)
    }
}

/// Java OtherElementPlugin.OtherElementValueGetter: the referenced element's value of the
/// attribute chosen in the attribute property (`qualifierAttribute`).
public struct OtherElementCellFormatter: CellFormatting {
    public init() {}
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        let engine = context.engine
        guard let p = engine.attributeValue(element: nil, attribute: context.attribute) as? OtherElementPropertyPersistent,
              engine.qualifier(withId: p.qualifier) != nil,
              let shown = engine.attribute(withId: p.qualifierAttribute) else {
            return CellDisplay(text: QualifierStrings.string("AttributeOrQualifierNotFound", language: context.language))
        }
        guard let id = JavaValue.long(value), let other = engine.element(withId: id) else { return .empty }
        guard let v = engine.attributeValue(element: other, attribute: shown) else { return .empty }
        return CellDisplay(text: (v as? String) ?? String(describing: v))
    }
}

/// File / HTML text / Table / Projection: Java showed the localised attribute type name
/// (`AttributeType.Core.<Type>`); the value is edited in a dialog.
public struct TypeNameCellFormatter: CellFormatting {
    public init() {}
    public func display(_ value: Any?, context: CellContext) -> CellDisplay {
        CellDisplay(text: QualifierStrings.string("AttributeType." + context.attribute.attributeType.description,
                                                  language: context.language),
                    isPlaceholder: true)
    }
}
