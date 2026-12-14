// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the parts of com.ramussoft.core.attribute.simple.{HierarchicalPlugin,
// HierarchicalPersistent,OtherElementPropertyPersistent} and
// com.ramussoft.core.attribute.standard.StandardAttributesPlugin that the IDEF0 model uses.
//
// GAP ISOLATION: those classes belong to the `RamusAttributes` target (Java core-simple-attributes),
// which is being written concurrently. Instead of a compile-time dependency, the IDEF0 model reaches
// them only through engine plugin properties (exactly what Java stored) and reads/writes the
// hierarchy persistent generically by Java field name. When RamusAttributes lands, nothing here has
// to change as long as (1) its Hierarchical converter returns the `HierarchicalPersistent` object
// (like Java) and (2) its plugins publish the same plugin properties as Java.

import Foundation
import RamusCore
import RamusAttributes

/// Access to the "Core" plugin objects the IDEF0 model depends on.
public enum CoreAttributesBridge {
    /// Java `HierarchicalPlugin.HIERARHICAL_ATTRIBUTE`.
    public static let hierarchicalAttributeKey = "HierarchicalAttribute"
    /// Java `StandardAttributesPlugin.ATTRIBUTE_NAME`.
    public static let attributeNameKey = "AttributeName"
    /// Java `StandardAttributesPlugin.QUALIFIER_ID`.
    public static let qualifierIdKey = "QualifierId"
    /// Java `StandardAttributesPlugin.QUALIFIERS_QUALIFIER`.
    public static let qualifiersQualifierKey = "QualifiersQualifier"
    /// Java `StandardAttributesPlugin.STANDARD_ATTRIBUTES_PLUGIN`.
    public static let standardAttributesPluginKey = "StandardAttributesPlugin"

    /// Java `engine.getPluginProperty("Core", HIERARHICAL_ATTRIBUTE)`.
    public static func hierarchicalAttribute(_ engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: hierarchicalAttributeKey) as? Attribute
    }

    /// Java `StandardAttributesPlugin.getAttributeNameAttribute(engine)`.
    public static func attributeNameAttribute(_ engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: attributeNameKey) as? Attribute
    }

    /// Java `StandardAttributesPlugin.getAttributeQualifierId(engine)`.
    public static func attributeQualifierId(_ engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: qualifierIdKey) as? Attribute
    }

    /// Java `StandardAttributesPlugin.getQualifiersQualifier(engine)`.
    public static func qualifiersQualifier(_ engine: Engine) -> Qualifier? {
        engine.pluginProperty(pluginName: "Core", key: qualifiersQualifierKey) as? Qualifier
    }

    /// Java `StandardAttributesPlugin.isDisableAutoupdate(engine)` (false without the plugin).
    public static func isDisableAutoupdate(_ engine: Engine) -> Bool {
        guard StandardAttributesPlugin.standardPluginIfPresent(engine) != nil else { return false }
        return StandardAttributesPlugin.isDisableAutoupdate(engine)
    }

    /// Instantiates the first attribute persistent of `attribute`'s plugin (e.g. the Core
    /// `HierarchicalPersistent`), or the first *property* persistent when `property` is true.
    public static func newPersistent(for attribute: Attribute, engine: Engine, property: Bool = false) -> Persistent? {
        guard let plugin = attribute.attributeType.attributePlugin(engine: engine) else { return nil }
        let types = property ? plugin.attributePropertyPersistents : plugin.attributePersistents
        return types.first?.init()
    }

    /// Java `new OtherElementPropertyPersistent()` with qualifier + qualifierAttribute set, for a
    /// Core.OtherElement attribute.
    public static func otherElementProperty(for attribute: Attribute, engine: Engine,
                                            qualifier: Int, qualifierAttribute: Int) -> Persistent? {
        guard let p = newPersistent(for: attribute, engine: engine, property: true) else { return nil }
        p.setValue(.int(qualifier), forField: "qualifier")
        p.setValue(.int(qualifierAttribute), forField: "qualifierAttribute")
        return p
    }

    /// Java `new HierarchicalPersistent()` (parent -1, previous -1).
    public static func newHierarchical(_ engine: Engine) -> Persistent? {
        guard let a = hierarchicalAttribute(engine) else { return nil }
        let p = newPersistent(for: a, engine: engine)
        p?.setValue(.int(-1), forField: "parentElementId")
        p?.setValue(.int(-1), forField: "previousElementId")
        return p
    }
}

/// Value view over a Core `HierarchicalPersistent` (fields read by Java property name).
public struct HierarchicalLink: Hashable {
    public var parentElementId: Int
    public var previousElementId: Int
    public var iconId: Int?

    public init(parentElementId: Int = -1, previousElementId: Int = -1, iconId: Int? = -1) {
        self.parentElementId = parentElementId
        self.previousElementId = previousElementId
        self.iconId = iconId
    }

    /// Reads a `HierarchicalPersistent` (or any persistent with the same fields); nil for nil.
    public init?(_ value: Any?) {
        guard let p = value as? Persistent else { return nil }
        parentElementId = p.value(forField: "parentElementId").intValue ?? -1
        previousElementId = p.value(forField: "previousElementId").intValue ?? -1
        iconId = p.value(forField: "iconId").intValue
    }

    /// Builds the engine value (a new `HierarchicalPersistent`) for this link.
    public func makeValue(engine: Engine) -> Any? {
        guard let a = CoreAttributesBridge.hierarchicalAttribute(engine),
              let p = CoreAttributesBridge.newPersistent(for: a, engine: engine) else { return nil }
        p.setValue(.int(parentElementId), forField: "parentElementId")
        p.setValue(.int(previousElementId), forField: "previousElementId")
        p.setValue(iconId.map { .int($0) } ?? .null, forField: "iconId")
        return p
    }
}
