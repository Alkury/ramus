// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.attribute.{AttributePlugin,
// AbstractAttributePlugin,AttributeConverter,AbstractAttributeConverter,AttributePluginProvider,
// EngineParalleler}.

import Foundation

/// Java `AttributeConverter`: converts between a typed attribute value (`Any?`, e.g.
/// `String`, `Double`, `[ElementListPersistent]`...) and table rows.
///
/// `persistents[i]` corresponds to `AttributePlugin.attributePersistents[i]` (one list per
/// table; ONE_TO_ONE tables have 0 or 1 rows).
public protocol AttributeConverter: AnyObject {
    /// Java `toObject(List<Persistent>[], long elementId, long attributeId, IEngine)`.
    func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any?
    /// Java `toPersistens(Object, long, long, IEngine)` (sic). Must return one list per
    /// attribute-persistent class, even if empty. Autoset fields are filled by the engine.
    func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]]
    /// Java `getFindObjects(Object)`; nil if the type isn't searchable.
    func findObjects(for object: Any?) -> [FindObject]?
}

/// Java `AbstractAttributeConverter`: `findObjects` returns nil.
open class AbstractAttributeConverter: AttributeConverter {
    public init() {}
    open func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        preconditionFailure("\(type(of: self)).toObject is abstract")
    }
    open func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        preconditionFailure("\(type(of: self)).toPersistents is abstract")
    }
    open func findObjects(for object: Any?) -> [FindObject]? { nil }
}

/// Java `EngineParalleler`: maps source ids to destination objects when copying between engines.
public protocol EngineParalleler: AnyObject {
    func attribute(sourceAttributeId: Int) -> Attribute?
    func qualifier(sourceQualifierId: Int) -> Qualifier?
    func element(sourceElementId: Int) -> Element?
}

/// Java `AttributePlugin`: defines one attribute type (`name` = plugin name, `typeName`).
public protocol AttributePlugin: Plugin {
    /// Java `getPersistents()`: `attributePersistents + attributePropertyPersistents`.
    var persistents: [Persistent.Type] { get }
    /// Java `getAttributeConverter()`.
    var attributeConverter: AttributeConverter { get }
    /// Java `getTypeName()`, e.g. `"Text"`.
    var typeName: String { get }
    /// Java `isComparable()`.
    var isComparable: Bool { get }
    /// Java `isSystem()`: system types are hidden from the user.
    var isSystem: Bool { get }
    /// Java `getAttributePersistents()`: tables holding per-element values.
    var attributePersistents: [Persistent.Type] { get }
    /// Java `fillAttributeQuery(PersistentRow, long, long, ArrayList<Object>, ArrayList<String>, IEngine)`:
    /// adds WHERE parameters (autoset element/attribute columns) for loading a value.
    func fillAttributeQuery(row: PersistentRow, attributeId: Int, elementId: Int,
                            params: inout [Any], paramFields: inout [String], engine: IEngine)
    /// Java `getAttributePropertyPersistents()`: tables holding the attribute's own settings
    /// (value read with `element == nil`).
    var attributePropertyPersistents: [Persistent.Type] { get }
    /// Java `isLight()`.
    var isLight: Bool { get }
    /// Java `copyAttribute(...)`: copy a value between engines (import/merge).
    func copyAttribute(sourceEngine: Engine, destinationEngine: Engine,
                       sourceAttribute: Attribute, destinationAttribute: Attribute,
                       sourceElement: Element?, destinationElement: Element?,
                       paralleler: EngineParalleler?)
    /// Java `toUserValue(Engine, Attribute, Element, Object)`.
    func toUserValue(engine: Engine, attribute: Attribute, element: Element?, value: Any?) -> Any?
    /// Java `isHistorySupport()`.
    var isHistorySupport: Bool { get }
}

public extension AttributePlugin {
    /// The `AttributeType` this plugin defines.
    var attributeType: AttributeType {
        AttributeType(pluginName: name, typeName: typeName, isComparable: isComparable,
                      isLight: isLight, isHistorySupport: isHistorySupport)
    }
}

/// Java `AbstractAttributePlugin`. Subclasses override at least `name`, `typeName`,
/// `attributeConverter` and usually `attributePersistents`.
open class AbstractAttributePlugin: AbstractPlugin, AttributePlugin {
    public override init() { super.init() }

    open var attributePersistents: [Persistent.Type] { [] }
    open var attributePropertyPersistents: [Persistent.Type] { [] }
    open var persistents: [Persistent.Type] { attributePersistents + attributePropertyPersistents }
    open var attributeConverter: AttributeConverter { preconditionFailure("\(type(of: self)).attributeConverter is abstract") }
    open var typeName: String { preconditionFailure("\(type(of: self)).typeName is abstract") }
    open var isComparable: Bool { true }
    open var isSystem: Bool { false }
    open var isLight: Bool { true }
    /// Defaults to `isLight`, as in Java.
    open var isHistorySupport: Bool { isLight }

    open func fillAttributeQuery(row: PersistentRow, attributeId: Int, elementId: Int,
                                 params: inout [Any], paramFields: inout [String], engine: IEngine) {
        for field in row.fields where field.isAutoset {
            if field.type == .element && elementId >= 0 {
                params.append(elementId)
                paramFields.append(field.databaseName)
            } else if attributeId >= 0 && field.type == .attribute {
                params.append(attributeId)
                paramFields.append(field.databaseName)
            }
        }
    }

    open func copyAttribute(sourceEngine: Engine, destinationEngine: Engine,
                            sourceAttribute: Attribute, destinationAttribute: Attribute,
                            sourceElement: Element?, destinationElement: Element?,
                            paralleler: EngineParalleler?) {
        guard let se = sourceElement, let de = destinationElement else { return }
        if let v = sourceEngine.attributeValue(element: se, attribute: sourceAttribute) {
            destinationEngine.setAttributeValue(element: de, attribute: destinationAttribute, value: v)
        }
    }

    /// Also registers `self` as plugin property `"<typeName>.Plugin"` (see `AttributeType.attributePlugin`).
    open override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        engine.setPluginProperty(pluginName: name, key: typeName + ".Plugin", value: self)
    }

    open func toUserValue(engine: Engine, attribute: Attribute, element: Element?, value: Any?) -> Any? { value }
}

/// Java `AttributePluginProvider`: system attribute plugins first, then user ones.
open class AttributePluginProvider: PluginProvider {
    public init() {}
    open func attributePlugins() -> [AttributePlugin] { [] }
    open func systemAttributePlugins() -> [AttributePlugin] { [] }
    open func plugins() -> [Plugin] {
        var list: [Plugin] = []
        list.append(contentsOf: systemAttributePlugins() as [Plugin])
        list.append(contentsOf: attributePlugins() as [Plugin])
        return list
    }
}
