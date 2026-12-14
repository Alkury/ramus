// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.idef0.attribute.{AnyToAnyPlugin,ColorPlugin,
// DFDSNamePlugin,DecompositionTypePlugin,FRectanglePlugin,FontPlugin,FunctionOwnerPlugin,
// FunctionTypePlugin,ProjectPreferencesPlugin,SectorBorderPlugin,SectorPlugin,SectorPointPlugin,
// SectorPropertiesPlugin,StatusPlugin,TextLabelPlugin,VisualDataPlugin} and
// com.ramussoft.core.attribute.simple.SimpleAttributeConverter (local copy, see below).
//
// Value types returned by `engine.attributeValue(...)` for each IDEF0 attribute type:
//
// | AttributeType                 | Swift value                          | Java value              |
// |-------------------------------|--------------------------------------|-------------------------|
// | IDEF0.Color                   | `RGBA`                               | `java.awt.Color`        |
// | IDEF0.Font                    | `FontSpec`                           | `java.awt.Font`         |
// | IDEF0.FRectangle              | `FRectangle`                         | `FRectangle`            |
// | IDEF0.Status                  | `Status`                             | `Status`                |
// | IDEF0.Type / DecompositionType| `Int`                                | `Integer`               |
// | IDEF0.OunerId                 | `Int` (element id)                   | `Long`                  |
// | IDEF0.VisualData              | `Data`                               | `byte[]`                |
// | IDEF0.Sector/SectorBorder/SectorProperties/DFDSName | the persistent (a copy) | the persistent |
// | IDEF0.SectorPoint             | `[SectorPointPersistent]` (sorted)   | `List`                  |
// | IDEF0.TextLabel               | `[TextLabelPersistent]` (sorted)     | `List`                  |
// | IDEF0.AnyToAny                | `[AnyToAnyPersistent]`               | `List`                  |
// | IDEF0.ProjectPreferences      | `ProjectOptions`                     | `ProjectOptions`        |

import Foundation
import RamusAttributes
import RamusCore

/// Plugin name of every IDEF0 attribute type (Java `"IDEF0"`).
public let IDEF0PluginName = "IDEF0"

// MARK: - helpers

/// Java number unboxing helper: accepts Int / Int32 / Int64 / NSNumber.
func javaInt(_ any: Any?) -> Int? {
    switch any {
    case let v as Int: return v
    case let v as Int32: return Int(v)
    case let v as Int64: return Int(v)
    case let v as NSNumber: return v.intValue
    default: return nil
    }
}

/// Local stand-in for Java `com.ramussoft.core.attribute.simple.SimpleAttributeConverter`
/// (lives in RamusAttributes, not available yet): 0 or 1 persistent <-> value.
open class SimpleIDEF0Converter: AbstractAttributeConverter {
    open override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        guard let list = persistents.first, !list.isEmpty else { return nil }
        precondition(list.count == 1, "Size of list for simple persistent object must be 1 or 0 \(list)")
        return toObject(list[0])
    }

    open override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        var res: [Persistent] = []
        if let object = object, let p = toPersistent(object) { res.append(p) }
        return [res]
    }

    open func toPersistent(_ value: Any) -> Persistent? { preconditionFailure("abstract") }
    open func toObject(_ persistent: Persistent) -> Any? { preconditionFailure("abstract") }
}

/// Closure-based `SimpleIDEF0Converter`.
final class ClosureConverter: SimpleIDEF0Converter {
    let read: (Persistent) -> Any?
    let write: (Any) -> Persistent?
    init(read: @escaping (Persistent) -> Any?, write: @escaping (Any) -> Persistent?) {
        self.read = read
        self.write = write
    }
    override func toObject(_ persistent: Persistent) -> Any? { read(persistent) }
    override func toPersistent(_ value: Any) -> Persistent? { write(value) }
}

/// A converter returning (a copy of) the persistent itself: Sector, SectorBorder,
/// SectorProperties, DFDSName.
final class PassThroughConverter: SimpleIDEF0Converter {
    override func toObject(_ persistent: Persistent) -> Any? { persistent.copy() }
    override func toPersistent(_ value: Any) -> Persistent? { (value as? Persistent)?.copy() }
}

/// Common base: system (except DFDSName), not comparable, plugin "IDEF0".
open class IDEF0AttributePlugin: AbstractAttributePlugin {
    open override var name: String { IDEF0PluginName }
    open override var isComparable: Bool { false }
    open override var isSystem: Bool { true }
}

// MARK: - plugins

/// Java `ColorPlugin` ("IDEF0.Color").
public final class ColorPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "Color" }
    public override var attributePersistents: [Persistent.Type] { [ColorPersistent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { RGBA(rgb: ($0 as! ColorPersistent).color) },
                         write: { v in
                             guard let c = v as? RGBA else { return nil }
                             let p = ColorPersistent()
                             p.color = c.argb
                             return p
                         })
    }
}

/// Java `DecompositionTypePlugin` ("IDEF0.DecompositionType"): `MovingArea.DIAGRAM_TYPE_*`.
public final class DecompositionTypePlugin: IDEF0AttributePlugin {
    public override var typeName: String { "DecompositionType" }
    public override var attributePersistents: [Persistent.Type] { [DecompositionTypePersistent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { ($0 as! DecompositionTypePersistent).type },
                         write: { v in
                             guard let t = javaInt(v) else { return nil }
                             let p = DecompositionTypePersistent()
                             p.type = t
                             return p
                         })
    }
}

/// Java `FRectanglePlugin` ("IDEF0.FRectangle").
public final class FRectanglePlugin: IDEF0AttributePlugin {
    public override var typeName: String { "FRectangle" }
    public override var requiredPlugins: [String] { ["Core"] }
    public override var attributePersistents: [Persistent.Type] { [FRectanglePersistent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { p in
            let fp = p as! FRectanglePersistent
            return FRectangle(fp.x, fp.y, fp.width, fp.height)
        }, write: { v in
            guard let r = v as? FRectangle else { return nil }
            let e = FRectanglePersistent()
            e.x = r.x
            e.y = r.y
            e.width = r.width
            e.height = r.height
            return e
        })
    }
}

/// Java `FontPlugin` ("IDEF0.Font").
public final class FontPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "Font" }
    public override var attributePersistents: [Persistent.Type] { [FontPersistent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { p in
            let f = p as! FontPersistent
            return FontSpec(name: f.name ?? "Dialog", style: f.style, size: f.size)
        }, write: { v in
            guard let f = v as? FontSpec else { return nil }
            let p = FontPersistent()
            p.name = f.name
            p.style = f.style
            p.size = f.size
            return p
        })
    }
}

/// Java `FunctionOwnerPlugin` ("IDEF0.OunerId"): owner row element id.
public final class FunctionOwnerPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "OunerId" }
    public override var attributePersistents: [Persistent.Type] { [FunctionOunerPersistent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { ($0 as! FunctionOunerPersistent).ounerId },
                         write: { v in
                             guard let id = javaInt(v) else { return nil }
                             let p = FunctionOunerPersistent()
                             p.ounerId = id
                             return p
                         })
    }

    public override func copyAttribute(sourceEngine: Engine, destinationEngine: Engine,
                                       sourceAttribute: Attribute, destinationAttribute: Attribute,
                                       sourceElement: Element?, destinationElement: Element?,
                                       paralleler: EngineParalleler?) {
        guard let se = sourceElement,
              let id = javaInt(sourceEngine.attributeValue(element: se, attribute: sourceAttribute)) else { return }
        destinationEngine.setAttributeValue(element: destinationElement, attribute: destinationAttribute,
                                            value: paralleler?.element(sourceElementId: id)?.id)
    }
}

/// Java `FunctionTypePlugin` ("IDEF0.Type"): `Function.TYPE_*`.
public final class FunctionTypePlugin: IDEF0AttributePlugin {
    public override var typeName: String { "Type" }
    public override var attributePersistents: [Persistent.Type] { [FunctionTypePersistent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { ($0 as! FunctionTypePersistent).type },
                         write: { v in
                             guard let t = javaInt(v) else { return nil }
                             let p = FunctionTypePersistent()
                             p.type = t
                             return p
                         })
    }
}

/// Java `StatusPlugin` ("IDEF0.Status").
public final class StatusPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "Status" }
    public override var attributePersistents: [Persistent.Type] { [StatusPersistent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { p in
            let s = p as! StatusPersistent
            return Status(type: s.type, otherName: s.otherName)
        }, write: { v in
            guard let s = v as? Status else { return nil }
            let p = StatusPersistent()
            p.otherName = s.otherName
            p.type = s.type
            return p
        })
    }
}

/// Java `VisualDataPlugin` ("IDEF0.VisualData"): raw `Data`.
public final class VisualDataPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "VisualData" }
    public override var attributePersistents: [Persistent.Type] { [VisualDataPersisitent.self] }
    public override var attributeConverter: AttributeConverter {
        ClosureConverter(read: { ($0 as! VisualDataPersisitent).data ?? Data() },
                         write: { v in
                             guard let d = v as? Data else { return nil }
                             let p = VisualDataPersisitent()
                             p.data = d
                             return p
                         })
    }
}

/// Java `SectorPlugin` ("IDEF0.Sector").
public final class SectorPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "Sector" }
    public override var attributePersistents: [Persistent.Type] { [SectorPersistent.self] }
    public override var attributeConverter: AttributeConverter { PassThroughConverter() }
}

/// Java `SectorBorderPlugin` ("IDEF0.SectorBorder").
public final class SectorBorderPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "SectorBorder" }
    public override var attributePersistents: [Persistent.Type] { [SectorBorderPersistent.self] }
    public override var attributeConverter: AttributeConverter { PassThroughConverter() }
}

/// Java `SectorPropertiesPlugin` ("IDEF0.SectorProperties").
public final class SectorPropertiesPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "SectorProperties" }
    public override var attributePersistents: [Persistent.Type] { [SectorPropertiesPersistent.self] }
    public override var attributeConverter: AttributeConverter { PassThroughConverter() }
}

/// Java `DFDSNamePlugin` ("IDEF0.DFDSName"): a *user* attribute type (not system, comparable).
public final class DFDSNamePlugin: IDEF0AttributePlugin {
    /// Java `ROLE` placeholder in DFDS name sources.
    public static let role = "\\role"
    /// Java `TERM` placeholder in DFDS name sources.
    public static let term = "\\term"
    /// Java `DFDSNamePlugin.type`.
    public static let type = AttributeType(pluginName: "IDEF0", typeName: "DFDSName")

    public override var typeName: String { "DFDSName" }
    public override var isComparable: Bool { true }
    public override var isSystem: Bool { false }
    public override var attributePersistents: [Persistent.Type] { [DFDSName.self] }
    public override var attributeConverter: AttributeConverter { PassThroughConverter() }
}

/// List converter (SectorPoint, TextLabel): sorted by `position` on read; positions renumbered on write.
final class PositionedListConverter<P: AbstractPersistent>: AbstractAttributeConverter {
    let position: ReferenceWritableKeyPath<P, Int>
    init(_ position: ReferenceWritableKeyPath<P, Int>) { self.position = position }

    override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        let list = (persistents.first ?? []).compactMap { ($0 as? P)?.copy() }
        return list.sorted { $0[keyPath: position] < $1[keyPath: position] }
    }

    override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        let list = (object as? [P]) ?? []
        var res: [Persistent] = []
        for (i, p) in list.enumerated() {
            let c = p.copy()
            c[keyPath: position] = i
            res.append(c)
        }
        return [res]
    }
}

/// Java `SectorPointPlugin` ("IDEF0.SectorPoint"): `[SectorPointPersistent]`.
public final class SectorPointPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "SectorPoint" }
    public override var isLight: Bool { true }
    public override var attributePersistents: [Persistent.Type] { [SectorPointPersistent.self] }
    public override var attributeConverter: AttributeConverter { PositionedListConverter<SectorPointPersistent>(\.position) }
}

/// Java `TextLabelPlugin` ("IDEF0.TextLabel"): `[TextLabelPersistent]`.
public final class TextLabelPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "TextLabel" }
    public override var isLight: Bool { true }
    public override var attributePersistents: [Persistent.Type] { [TextLabelPersistent.self] }
    public override var attributeConverter: AttributeConverter { PositionedListConverter<TextLabelPersistent>(\.position) }
}

final class AnyToAnyConverter: AbstractAttributeConverter {
    override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        (persistents.first ?? []).compactMap { ($0 as? AnyToAnyPersistent)?.copy() }
    }

    override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let list = object as? [AnyToAnyPersistent] else { return [[]] }
        return [list.map { $0.copy() }]
    }
}

/// Java `AnyToAnyPlugin` ("IDEF0.AnyToAny"): the "added rows" of a stream, `[AnyToAnyPersistent]`.
public final class AnyToAnyPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "AnyToAny" }
    public override var attributePersistents: [Persistent.Type] { [AnyToAnyPersistent.self] }
    public override var attributeConverter: AttributeConverter { AnyToAnyConverter() }

    public override func copyAttribute(sourceEngine: Engine, destinationEngine: Engine,
                                       sourceAttribute: Attribute, destinationAttribute: Attribute,
                                       sourceElement: Element?, destinationElement: Element?,
                                       paralleler: EngineParalleler?) {
        guard let se = sourceElement else { return }
        let list = (sourceEngine.attributeValue(element: se, attribute: sourceAttribute) as? [AnyToAnyPersistent]) ?? []
        var dest: [AnyToAnyPersistent] = []
        for s in list {
            if let element = paralleler?.element(sourceElementId: s.otherElement) {
                let d = AnyToAnyPersistent(otherElement: element.id)
                d.elementStatus = s.elementStatus
                dest.append(d)
            }
        }
        destinationEngine.setAttributeValue(element: destinationElement, attribute: destinationAttribute, value: dest)
    }

    /// Java `getElementsDeleteStatus`: warns when rows are used as stream "added rows".
    /// Java ran SQL over the H2 tables; this port answers the main case through the engine API
    /// (rows referenced by any stream of `F_STREAMS`) and lists the referencing streams' names.
    public override func elementsDeleteStatus(elementIds: [Int], engine: IEngine) -> DeleteStatus? {
        guard let e = self.engine,
              let streams = IDEF0Plugin.baseStreamQualifier(e),
              let added = IDEF0Plugin.streamAddedAttribute(e) else { return nil }
        let ids = Set(elementIds)
        var names: [String] = []
        for (element, values) in e.elements(qualifier: streams, attributes: [added]) {
            let list = (values.first as? [AnyToAnyPersistent]) ?? []
            if list.contains(where: { ids.contains($0.otherElement) }) {
                let n = element.name.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty && !names.contains(n) { names.append(n) }
            }
        }
        if names.isEmpty { return nil }
        names.sort { StringCollator.compare($0, $1) < 0 }
        return DeleteStatus(pluginName: name, delete: .warning,
                            pluginAnswer: "{Warning.ElementsUsedAtFunctions}" + names.map { "<br>" + $0 }.joined())
    }

    /// Java `replaceElements`: re-points stream "added rows" from `oldElements` to `newElement`.
    public override func replaceElements(engine: Engine, oldElements: [Element], newElement: Element) {
        guard let qualifier = IDEF0Plugin.baseStreamQualifier(engine),
              let added = IDEF0Plugin.streamAddedAttribute(engine) else { return }
        for (stream, values) in engine.elements(qualifier: qualifier, attributes: [added]) {
            let value = (values.first as? [AnyToAnyPersistent]) ?? []
            guard oldElements.contains(where: { o in value.contains { $0.otherElement == o.id } }) else { continue }
            var list: [AnyToAnyPersistent] = []
            if !value.contains(where: { $0.otherElement == newElement.id }) {
                list.append(AnyToAnyPersistent(otherElement: newElement.id))
            }
            for p in value where !oldElements.contains(where: { $0.id == p.otherElement }) { list.append(p) }
            engine.setAttributeValue(element: stream, attribute: added, value: list)
        }
    }
}

final class ProjectPreferencesConverter: AbstractAttributeConverter {
    override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        guard let first = persistents.first?.first as? IDEF0ModelPreferencesPersistent else { return nil }
        let result = ProjectOptions(delegate: first.copy())
        if persistents.count > 1 {
            for p in persistents[1] {
                if let r = p as? ReaderPersistent { result.readedModel.addReaded().delegate = r.copy() }
            }
        }
        return result
    }

    override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let po = object as? ProjectOptions else { return [[], []] }
        return [[po.delegate.copy()], po.readedModel.allReaded().map { $0.delegate.copy() }]
    }
}

/// Java `ProjectPreferencesPlugin` ("IDEF0.ProjectPreferences"): `ProjectOptions`.
public final class ProjectPreferencesPlugin: IDEF0AttributePlugin {
    public override var typeName: String { "ProjectPreferences" }
    public override var attributePersistents: [Persistent.Type] { [IDEF0ModelPreferencesPersistent.self, ReaderPersistent.self] }
    public override var attributeConverter: AttributeConverter { ProjectPreferencesConverter() }
}
