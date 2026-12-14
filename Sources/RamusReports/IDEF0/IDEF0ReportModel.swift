// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// The IDEF0 model access needed by the report connections of idef0-report-core
// (Java com.ramussoft.idef0.IDEF0Plugin static accessors, StandardAttributesPlugin model-tree
// attributes, and the value classes SectorBorderPersistent, AnyToAnyPersistent, DFDSName).
//
// This is a seam: `EngineIDEF0ReportModel` finds everything through the engine (plugin
// properties of plugin "IDEF0" — what IDEF0Plugin.initialize stores — falling back to the
// system qualifier/attribute names) and reads persistent values by their Java field names,
// so it works with RamusIDEF0's types without a compile-time dependency on them.

import Foundation
import RamusCore

/// A sector border (Java `SectorBorderPersistent`): which side of which function box an
/// arrow segment starts or ends at.
public struct IDEF0SectorBorder: Sendable {
    /// 0 output (right), 1 mechanism (bottom), 2 input (left), 3 control (top); < 0 border.
    public var functionType: Int
    /// Function element id.
    public var function: Int
    /// 1 when the arrow is tunnelled ("soft"), nil if unset.
    public var tunnelSoft: Int?
    public init(functionType: Int, function: Int, tunnelSoft: Int?) {
        self.functionType = functionType
        self.function = function
        self.tunnelSoft = tunnelSoft
    }
}

/// An element attached to an arrow (Java `AnyToAnyPersistent`).
public struct IDEF0AddedElement: Sendable {
    public var otherElement: Int
    public var elementStatus: String?
    public init(otherElement: Int, elementStatus: String?) {
        self.otherElement = otherElement
        self.elementStatus = elementStatus
    }
}

/// What the IDEF0 report connections need from the IDEF0 model.
public protocol IDEF0ReportModel: AnyObject {
    func baseStreamQualifier(_ engine: Engine) -> Qualifier?
    func baseSectorQualifier(_ engine: Engine) -> Qualifier?
    func baseFunctions(_ engine: Engine) -> Qualifier?
    func modelTree(_ engine: Engine) -> Qualifier?
    /// Java `IDEF0Plugin.isFunction(Qualifier)`: an IDEF0 model qualifier.
    func isFunction(_ qualifier: Qualifier) -> Bool

    func sectorFunctionAttribute(_ engine: Engine) -> Attribute?
    func sectorStreamAttribute(_ engine: Engine) -> Attribute?
    func sectorBorderStartAttribute(_ engine: Engine) -> Attribute?
    func sectorBorderEndAttribute(_ engine: Engine) -> Attribute?
    func decompositionTypeAttribute(_ engine: Engine) -> Attribute?
    func functionTypeAttribute(_ engine: Engine) -> Attribute?
    func functionOwnerAttribute(_ engine: Engine) -> Attribute?
    func linkAttribute(_ engine: Engine) -> Attribute?
    func streamAddedAttribute(_ engine: Engine) -> Attribute?
    func baseFunctionQualifierIdAttribute(_ engine: Engine) -> Attribute?
    /// StandardAttributesPlugin "QualifierId" attribute of the model tree rows.
    func modelTreeQualifierIdAttribute(_ engine: Engine) -> Attribute?

    func sectorBorder(_ value: Any?) -> IDEF0SectorBorder?
    func addedElements(_ value: Any?) -> [IDEF0AddedElement]
    /// Java `DFDSName.getLongName()`; nil if `value` is not a DFDS name.
    func dfdsLongName(_ value: Any?) -> String??
    /// Java `OwnersConnection.loadOunerIDs`: qualifier ids of owners ("OUNERS_IDS" of
    /// "/properties/idef0.xml").
    func ownerQualifierIds(_ engine: Engine) -> [Int]
}

/// Default `IDEF0ReportModel` reading the model through the engine only.
public final class EngineIDEF0ReportModel: IDEF0ReportModel {
    public init() {}

    private func q(_ e: Engine, _ key: String) -> Qualifier? {
        (e.pluginProperty(pluginName: "IDEF0", key: key) as? Qualifier) ?? e.systemQualifier(named: key)
    }

    private func a(_ e: Engine, _ key: String) -> Attribute? {
        (e.pluginProperty(pluginName: "IDEF0", key: key) as? Attribute) ?? e.systemAttribute(named: key)
    }

    public func baseStreamQualifier(_ e: Engine) -> Qualifier? { q(e, "F_STREAMS") }
    public func baseSectorQualifier(_ e: Engine) -> Qualifier? { q(e, "F_SECTORS") }
    public func baseFunctions(_ e: Engine) -> Qualifier? { q(e, "F_BASE_FUNCTIONS") }
    public func modelTree(_ e: Engine) -> Qualifier? { q(e, "F_MODEL_TREE") }

    public func isFunction(_ qualifier: Qualifier) -> Bool {
        qualifier.systemAttributes.contains { $0.attributeType.typeName == "VisualData" }
    }

    public func sectorFunctionAttribute(_ e: Engine) -> Attribute? { a(e, "F_FUNCTION_SECTOR") }
    public func sectorStreamAttribute(_ e: Engine) -> Attribute? { a(e, "F_SECTOR_STREAM") }
    public func sectorBorderStartAttribute(_ e: Engine) -> Attribute? { a(e, "F_SECTOR_BORDER_START") }
    public func sectorBorderEndAttribute(_ e: Engine) -> Attribute? { a(e, "F_SECTOR_BORDER_END") }
    public func decompositionTypeAttribute(_ e: Engine) -> Attribute? { a(e, "F_DECOMPOSITION_TYPE") }
    /// Java looked the function attributes up in `plugin.functionAttributes` by name.
    public func functionTypeAttribute(_ e: Engine) -> Attribute? { e.systemAttribute(named: "F_TYPE") }
    public func functionOwnerAttribute(_ e: Engine) -> Attribute? { e.systemAttribute(named: "F_OUNER_ID") }
    public func linkAttribute(_ e: Engine) -> Attribute? { a(e, "F_LINK") }
    public func streamAddedAttribute(_ e: Engine) -> Attribute? { a(e, "F_STREAM_ADDED") }
    public func baseFunctionQualifierIdAttribute(_ e: Engine) -> Attribute? { a(e, "F_BASE_FUNCTION_QUALIFIER_ID") }

    public func modelTreeQualifierIdAttribute(_ e: Engine) -> Attribute? {
        if let tree = modelTree(e), let attr = tree.systemAttributes.first(where: { $0.name == "QualifierId" }) { return attr }
        return e.systemAttribute(named: "QualifierId")
    }

    public func sectorBorder(_ value: Any?) -> IDEF0SectorBorder? {
        if let b = value as? IDEF0SectorBorder { return b }
        guard let ft = JavaSupport.intField(value, "functionType") else { return nil }
        return IDEF0SectorBorder(functionType: ft, function: JavaSupport.intField(value, "function") ?? -1,
                                 tunnelSoft: JavaSupport.intField(value, "tunnelSoft"))
    }

    public func addedElements(_ value: Any?) -> [IDEF0AddedElement] {
        guard let list = JavaSupport.list(value) else { return [] }
        return list.compactMap { p in
            if let e = p as? IDEF0AddedElement { return e }
            guard let other = JavaSupport.intField(p, "otherElement") else { return nil }
            return IDEF0AddedElement(otherElement: other, elementStatus: JavaSupport.stringField(p, "elementStatus"))
        }
    }

    public func dfdsLongName(_ value: Any?) -> String?? {
        guard let p = value as? Persistent, p.schema.field(named: "longName") != nil,
              p.schema.field(named: "shortName") != nil else { return nil }
        return .some(JavaSupport.stringField(p, "longName"))
    }

    public func ownerQualifierIds(_ e: Engine) -> [Int] {
        let props = JavaSupport.loadXMLProperties(e.stream(path: "/properties/idef0.xml"))
        guard let value = props["OUNERS_IDS"] else { return [] }
        return value.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" || $0 == "\u{0C}" })
            .compactMap { Int($0) }
    }
}

/// Registry of the IDEF0 model seam (replace to wire a different implementation).
public enum IDEF0Reports {
    nonisolated(unsafe) public static var model: IDEF0ReportModel = EngineIDEF0ReportModel()
}
