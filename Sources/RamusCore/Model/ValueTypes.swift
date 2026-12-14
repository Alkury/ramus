// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.{AttributeType,Branch,CalculateInfo,
// Delete,DeleteStatus,DeleteStatusList,BinaryDataHolder} and com.ramussoft.common.attribute.FindObject.

import Foundation

/// Java `AttributeType`: identifies an attribute plugin by `(pluginName, typeName)`.
///
/// Equality/hash use **only** `pluginName` and `typeName` (Java override); the flags are
/// descriptive. `description` is `"Plugin.Type"` (e.g. `"Core.Text"`), as Java `toString()`.
public struct AttributeType: Hashable, CustomStringConvertible {
    public var pluginName: String
    public var typeName: String
    /// Java `isComparable()`.
    public var isComparable: Bool
    /// Java `isLight()`; default `true`.
    public var isLight: Bool
    /// Java `isHistorySupport()`; default `true`.
    public var isHistorySupport: Bool

    public init(pluginName: String, typeName: String, isComparable: Bool = true,
                isLight: Bool = true, isHistorySupport: Bool = true) {
        self.pluginName = pluginName
        self.typeName = typeName
        self.isComparable = isComparable
        self.isLight = isLight
        self.isHistorySupport = isHistorySupport
    }

    public static func == (lhs: AttributeType, rhs: AttributeType) -> Bool {
        lhs.pluginName == rhs.pluginName && lhs.typeName == rhs.typeName
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(pluginName)
        hasher.combine(typeName)
    }

    public var description: String { "\(pluginName).\(typeName)" }

    /// Java `getAttributePlugin(Engine)`: looks up the plugin instance the plugin stored as
    /// plugin property `"<typeName>.Plugin"` during `initialize`.
    public func attributePlugin(engine: Engine) -> AttributePlugin? {
        engine.pluginProperty(pluginName: pluginName, key: typeName + ".Plugin") as? AttributePlugin
    }
}

/// Java `Branch`: a node of the model's branch (version) tree. Branch 0 is the root.
public final class Branch {
    public var branchId: Int = 0
    public var children: [Branch] = []
    public var reason: String?
    public var user: String?
    public var type: Int = 0
    public var parentBranchId: Int = 0
    public var module: String?
    public var creationTime: Date = Date()

    public init(branchId: Int = 0, parentBranchId: Int = 0, reason: String? = nil,
                type: Int = 0, module: String? = nil) {
        self.branchId = branchId
        self.parentBranchId = parentBranchId
        self.reason = reason
        self.type = type
        self.module = module
    }

    /// Depth-first search for a branch with `id` in this subtree.
    public func find(_ id: Int) -> Branch? {
        if branchId == id { return self }
        for c in children { if let r = c.find(id) { return r } }
        return nil
    }
}

/// Java `CalculateInfo`: a formula bound to an (element, attribute) cell.
/// Value semantics + value equality exactly like the Java `equals/hashCode` override.
public struct CalculateInfo: Hashable {
    public var elementId: Int
    public var attributeId: Int
    public var formula: String?
    public var autoRecalculate: Bool

    public init(elementId: Int = 0, attributeId: Int = 0, formula: String? = nil, autoRecalculate: Bool = true) {
        self.elementId = elementId
        self.attributeId = attributeId
        self.formula = formula
        self.autoRecalculate = autoRecalculate
    }
}

/// Java enum `Delete`.
public enum Delete: String, Hashable {
    case can = "CAN"
    case canNot = "CAN_NOT"
    case warning = "WARNING"
}

/// Java `DeleteStatus`: a plugin's answer to "may this be deleted?".
public struct DeleteStatus: Hashable {
    public var pluginName: String?
    /// Default `.warning`, as in Java.
    public var delete: Delete
    public var pluginAnswer: String?

    public init(pluginName: String? = nil, delete: Delete = .warning, pluginAnswer: String? = nil) {
        self.pluginName = pluginName
        self.delete = delete
        self.pluginAnswer = pluginAnswer
    }
}

/// Java `DeleteStatusList extends ArrayList<DeleteStatus>`.
/// `add(nil)` is ignored; `canDelete` is false if any status is `.canNot`.
public struct DeleteStatusList: Sequence {
    public private(set) var statuses: [DeleteStatus] = []
    /// Replaces Java's anonymous subclass in `LocalAccessor` whose `canDelete()` was always false.
    public var alwaysDenied: Bool = false

    public init(_ statuses: [DeleteStatus] = [], alwaysDenied: Bool = false) {
        self.statuses = statuses
        self.alwaysDenied = alwaysDenied
    }

    public mutating func add(_ status: DeleteStatus?) {
        if let s = status { statuses.append(s) }
    }

    public mutating func addAll(_ other: DeleteStatusList) {
        statuses.append(contentsOf: other.statuses)
    }

    public var canDelete: Bool {
        if alwaysDenied { return false }
        return !statuses.contains { $0.delete == .canNot }
    }

    public var count: Int { statuses.count }
    public var isEmpty: Bool { statuses.isEmpty }
    public func makeIterator() -> IndexingIterator<[DeleteStatus]> { statuses.makeIterator() }
}

/// Java `attribute.FindObject`: a (database field, value) search criterion.
public struct FindObject {
    public var field: String?
    public var object: Any?

    public init(field: String? = nil, object: Any? = nil) {
        self.field = field
        self.object = object
    }
}

/// Java `BinaryDataHolder` (RMI helper; kept for completeness).
public struct BinaryDataHolder {
    public var objects: [Data] = []
    public init(objects: [Data] = []) { self.objects = objects }
}
