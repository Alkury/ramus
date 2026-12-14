// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.{SimpleAttributePluginSuit,
// Util}, com.ramussoft.core.history.Record.

import Foundation
import RamusCore

/// Java `SimpleAttributePluginSuit`: the provider of every core attribute type plus the
/// standard (system qualifiers / history) and autochange plugins.
///
/// Plugin order is Java's:
/// `Hierarchical, StandardAttributes, Icon, [Eval.Function], Text, Double, Long, Date, Boolean,
///  OtherElement, ElementList, Variant, File, HTMLText, Table, Currency, Price, Autochange, [Eval]`.
///
/// `Eval.Function` (`com.ramussoft.eval.FunctionPlugin`) and `EvalPlugin` live in the RamusEval
/// target, which depends on this one; RamusEval installs them through `functionPluginFactory`
/// and `evalPluginFactory` (set them before the first `plugins()` call), so the order above is
/// preserved without a dependency cycle.
open class SimpleAttributePluginSuit: AttributePluginProvider {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var _functionPluginFactory: (() -> AttributePlugin)?
    nonisolated(unsafe) private static var _evalPluginFactory: (() -> Plugin)?

    /// Creates the "Eval"/"Function" system attribute plugin (Java `new FunctionPlugin()`).
    public static var functionPluginFactory: (() -> AttributePlugin)? {
        get { lock.lock(); defer { lock.unlock() }; return _functionPluginFactory }
        set { lock.lock(); _functionPluginFactory = newValue; lock.unlock() }
    }

    /// Creates the formula recalculation plugin (Java `new EvalPlugin()`).
    public static var evalPluginFactory: (() -> Plugin)? {
        get { lock.lock(); defer { lock.unlock() }; return _evalPluginFactory }
        set { lock.lock(); _evalPluginFactory = newValue; lock.unlock() }
    }

    public override init() { super.init() }

    open override func attributePlugins() -> [AttributePlugin] {
        [TextPlugin(), DoublePlugin(), LongPlugin(), DatePlugin(), BooleanPlugin(),
         OtherElementPlugin(), ElementListPlugin(), VariantPlugin(), FilePlugin(), HTMLTextPlugin(),
         TablePlugin(), CurrencyPlugin(), PricePlugin()]
    }

    open override func systemAttributePlugins() -> [AttributePlugin] {
        var res: [AttributePlugin] = [HierarchicalPlugin(), IconPlugin()]
        if let f = SimpleAttributePluginSuit.functionPluginFactory { res.append(f()) }
        return res
    }

    open override func plugins() -> [Plugin] {
        var res = super.plugins()
        res.insert(StandardAttributesPlugin(), at: 1)
        res.append(AutochangePlugin())
        if let f = SimpleAttributePluginSuit.evalPluginFactory { res.append(f()) }
        return res
    }
}

/// Java `com.ramussoft.core.attribute.simple.Util`.
public enum SimpleAttributesUtil {
    /// Java `getQualifierId(Engine, Element)`: value of the system attribute `QualifierId` of an
    /// element of the qualifiers-qualifier.
    public static func qualifierId(_ engine: Engine, element: Element) -> Int? {
        guard let attribute = engine.pluginProperty(pluginName: "Core", key: StandardAttributesPlugin.QUALIFIER_ID) as? Attribute else {
            return nil
        }
        return JavaValue.long(engine.attributeValue(element: element, attribute: attribute))
    }
}

/// Java `com.ramussoft.core.history.Record`: one historical value of an attribute
/// (see `StandardAttributesPlugin.history`). Ordered by date.
public final class Record: Comparable, CustomStringConvertible {
    public var date: Date?
    public var value: Any?
    /// The element of the history qualifier that stores this value.
    public var element: Element?

    public init(date: Date? = nil, value: Any? = nil, element: Element? = nil) {
        self.date = date
        self.value = value
        self.element = element
    }

    public static func < (lhs: Record, rhs: Record) -> Bool {
        (lhs.date ?? .distantPast) < (rhs.date ?? .distantPast)
    }

    /// Identity (Java did not override `equals`).
    public static func == (lhs: Record, rhs: Record) -> Bool { lhs === rhs }

    public var description: String { "Record(\(String(describing: date)), \(String(describing: value)))" }
}
