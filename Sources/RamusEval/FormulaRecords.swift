// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Ports of com.ramussoft.eval.MetaValue, FunctionPersistent,
// com.ramussoft.eval.event.FunctionsChangeEvent/Listener and com.ramussoft.common.CalculateInfo.

import Foundation
import RamusCore

/// Port of MetaValue: reference to one attribute value of one element, encoded in formulas as
/// `E<elementId>A<attributeId>`.
public struct MetaValue: Hashable, Sendable, CustomStringConvertible {
    public let elementId: Int
    public let attributeId: Int

    public init(elementId: Int, attributeId: Int) {
        self.elementId = elementId
        self.attributeId = attributeId
    }

    public var description: String {
        EvalUtil.elementPrefix + String(elementId) + EvalUtil.attributePrefix + String(attributeId)
    }
}

extension CalculateInfo {
    /// The formula cell as a MetaValue.
    public var target: MetaValue { MetaValue(elementId: elementId, attributeId: attributeId) }
}

/// Port of com.ramussoft.eval.FunctionPersistent: one qualifier-level formula, persisted in table
/// `functions` (`ramus_attribute_functions` in .rsf files; columns ATTRIBUTE_ID, AUTOCHANGE,
/// ELEMENT_ID, FUNCTION, QUALIFIER_ATTRIBUTE_ID, QUALIFIER_TABLE_ATTRIBUTE_ID). It computes
/// attribute `qualifierAttributeId` of every element of the qualifier; when
/// `qualifierTableAttributeId` is not -1, `qualifierAttributeId` is a Table attribute and the
/// formula fills column `qualifierTableAttributeId` of each table row. `elementId`/`attributeId`
/// (from AbstractPersistent) are the qualifier's element and the "FunctionAttribute" attribute.
public final class FunctionPersistent: AbstractPersistent {
    /// `@Text(id = 2)` — nullable String in Java.
    public var function: String?
    /// `@Long(id = 3, primary = true)`
    public var qualifierAttributeId: Int = 0
    /// `@Long(id = 5, primary = true, setDefaultValue = true)`
    public var qualifierTableAttributeId: Int = -1
    /// `@Integer(id = 4)`
    public var autochange: Int = 0

    public required init() { super.init() }

    /// Java `FunctionPersistent(String, long, long, int)`.
    public convenience init(function: String?, qualifierAttributeId: Int, qualifierTableAttributeId: Int = -1,
                            autochange: Int, elementId: Int = -1, attributeId: Int = -1) {
        self.init()
        self.function = function
        self.qualifierAttributeId = qualifierAttributeId
        self.qualifierTableAttributeId = qualifierTableAttributeId
        self.autochange = autochange
        self.elementId = elementId
        self.attributeId = attributeId
    }

    public override class var schema: PersistentSchema {
        .define(FunctionPersistent.self, javaClass: "com.ramussoft.eval.FunctionPersistent",
                table: "functions", type: .oneToOne, fields: [
                    .text("function", id: 2, \.function),
                    .long("qualifierAttributeId", id: 3, \.qualifierAttributeId, primary: true),
                    .integer("autochange", id: 4, \.autochange),
                    .long("qualifierTableAttributeId", id: 5, \.qualifierTableAttributeId, primary: true, defaultValue: -1),
                ])
    }

    /// Java table name used by FunctionPersistent's @Table annotation.
    public static let tableName = "functions"

    /// Detached copy (Java code mutates the list it gets from the engine; we copy to keep the
    /// engine's cached/journaled old value intact).
    public func detachedCopy() -> FunctionPersistent {
        FunctionPersistent(function: function, qualifierAttributeId: qualifierAttributeId,
                           qualifierTableAttributeId: qualifierTableAttributeId, autochange: autochange,
                           elementId: elementId, attributeId: attributeId)
    }
}

/// Port of com.ramussoft.eval.event.FunctionsChangeEvent.
public struct FunctionsChangeEvent: Sendable {
    public let functionNames: [String]
    public init(functionNames: [String]) { self.functionNames = functionNames }
}

/// Port of com.ramussoft.eval.event.FunctionsChangeListener.
public protocol FunctionsChangeListener: AnyObject {
    func functionsChanged(_ event: FunctionsChangeEvent)
}
