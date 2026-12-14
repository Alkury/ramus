// Part of Ramus for macOS, GPL-3.0.
// RamusNet protocol v1 — engine event encoding. Replaces Java `net.common.tcp.EventHolder`
// (interface name + method name + serialized arguments) with a typed layout:
//
//   event := array [kind:int, journaled:bool, field...]
//
//   attribute*  (1-4)   [element|null, attribute|null, old, new]   (old/new: Attribute records)
//   elementAttributeChanged (10) [element|null, attribute, oldValue, newValue]  (attribute values)
//   element*    (20-22) [oldElement|null, newElement|null, qualifierId]
//   qualifier*  (30-33) [oldQualifier|null, newQualifier|null]
//   stream*     (40-41) [path, data|null]
//   formulaChanged (50) [old ci|null, new ci|null]
//   branch*     (60-62) [branchId, parentBranchId]
//   journal*    (70-73) [commandTypeCode, index]   (only start/end user transaction, like Java)

import Foundation
import RamusCore

public enum RemoteEventKind: Int {
    case attributeCreated = 1, attributeUpdated, attributeDeleted, beforeAttributeDeleted
    case elementAttributeChanged = 10
    case elementCreated = 20, elementDeleted, beforeElementDeleted
    case qualifierCreated = 30, qualifierDeleted, qualifierUpdated, beforeQualifierUpdated
    case streamUpdated = 40, streamDeleted
    case formulaChanged = 50
    case branchCreated = 60, branchDeleted, branchActivated
    case journalBeforeStore = 70, journalAfterStore, journalAfterUndo, journalAfterRedo

    var isBranch: Bool { (60...62).contains(rawValue) }
    var isJournal: Bool { (70...73).contains(rawValue) }
}

/// `AttributeEvent` received from the server. `newValueUnknown` is set when the sender could
/// not encode the new value (no codec): caches must reload instead of storing `nil`.
public final class RemoteAttributeEvent: AttributeEvent {
    public let newValueUnknown: Bool
    public init(engine: Engine?, element: Element?, attribute: Attribute?, oldValue: Any?, newValue: Any?,
                journaled: Bool, newValueUnknown: Bool) {
        self.newValueUnknown = newValueUnknown
        super.init(engine: engine, element: element, attribute: attribute, oldValue: oldValue, newValue: newValue,
                   journaled: journaled)
    }
}

/// A decoded event ready to be fired on a client engine.
public enum RemoteEvent {
    case attribute(RemoteEventKind, AttributeEvent)
    case elementAttribute(AttributeEvent)
    case element(RemoteEventKind, ElementEvent)
    case qualifier(RemoteEventKind, QualifierEvent)
    case stream(RemoteEventKind, StreamEvent)
    case formula(FormulaEvent)
    case branch(RemoteEventKind, BranchEvent)
    case journal(RemoteEventKind, commandType: Int, index: Int)
}

/// Encodes core engine events (server side).
public final class EventEncoder {
    public let coder: WireCoder
    public let pluginFactory: PluginFactory?
    public weak var engine: IEngine?

    public init(coder: WireCoder, pluginFactory: PluginFactory?, engine: IEngine?) {
        self.coder = coder
        self.pluginFactory = pluginFactory
        self.engine = engine
    }

    private func any(_ v: Any?) -> WireValue {
        (try? coder.encode(v)) ?? .record(.unencodable, [.string(String(describing: v.map { type(of: $0) }))])
    }

    private func element(_ e: Element?) -> WireValue { e.map(coder.encodeElement) ?? .null }
    private func qualifier(_ q: Qualifier?) -> WireValue { q.map(coder.encodeQualifier) ?? .null }

    public func attributeEvent(_ kind: RemoteEventKind, _ e: AttributeEvent) -> WireValue {
        .array([.int(kind.rawValue), .bool(e.isJournaled), element(e.element),
                e.attribute.map(coder.encodeAttribute) ?? .null, any(e.oldValue), any(e.newValue)])
    }

    public func elementAttributeChanged(_ e: AttributeEvent) -> WireValue {
        guard let a = e.attribute else { return attributeEvent(.elementAttributeChanged, e) }
        let conv = pluginFactory?.attributePlugin(for: a.attributeType)?.attributeConverter
        let eid = e.element?.id ?? -1
        return .array([.int(RemoteEventKind.elementAttributeChanged.rawValue), .bool(e.isJournaled), element(e.element),
                       coder.encodeAttribute(a),
                       coder.encodeAttributeValueLossy(e.oldValue, attribute: a, elementId: eid, engine: engine, converter: conv),
                       coder.encodeAttributeValueLossy(e.newValue, attribute: a, elementId: eid, engine: engine, converter: conv)])
    }

    public func elementEvent(_ kind: RemoteEventKind, _ e: ElementEvent) -> WireValue {
        .array([.int(kind.rawValue), .bool(e.isJournaled), element(e.oldElement), element(e.newElement), .int(e.qualifierId)])
    }

    public func qualifierEvent(_ kind: RemoteEventKind, _ e: QualifierEvent) -> WireValue {
        .array([.int(kind.rawValue), .bool(e.isJournaled), qualifier(e.oldQualifier), qualifier(e.newQualifier)])
    }

    public func streamEvent(_ kind: RemoteEventKind, _ e: StreamEvent) -> WireValue {
        .array([.int(kind.rawValue), .bool(e.isJournaled), .string(e.path), e.data.map { .data($0) } ?? .null])
    }

    public func formulaEvent(_ e: FormulaEvent) -> WireValue {
        .array([.int(RemoteEventKind.formulaChanged.rawValue), .bool(e.isJournaled),
                e.oldFormula.map(coder.encodeCalculateInfo) ?? .null, e.newFormula.map(coder.encodeCalculateInfo) ?? .null])
    }

    public func branchEvent(_ kind: RemoteEventKind, _ e: BranchEvent) -> WireValue {
        .array([.int(kind.rawValue), .bool(e.isJournaled), .int(e.branchId), .int(e.parentBranchId)])
    }

    public func journalEvent(_ kind: RemoteEventKind, _ e: JournalEvent) -> WireValue? {
        guard let c = e.command, c is StartUserTransactionCommand || c is EndUserTransactionCommand else { return nil }
        return .array([.int(kind.rawValue), .bool(false), .int(Command.typeCode(of: c) ?? 0), .int(e.index)])
    }
}

/// Decodes events (client side).
public final class EventDecoder {
    public let coder: WireCoder
    public let pluginFactory: PluginFactory?

    public init(coder: WireCoder, pluginFactory: PluginFactory?) {
        self.coder = coder
        self.pluginFactory = pluginFactory
    }

    private func isUnknown(_ w: WireValue) -> Bool { if case .record(.unencodable, _) = w { return true }; return false }

    private func element(_ w: WireValue) throws -> Element? { w.isNull ? nil : try coder.decodeElement(w) }
    private func qualifier(_ w: WireValue) throws -> Qualifier? { w.isNull ? nil : try coder.decodeQualifier(w) }

    /// - Parameters:
    ///   - engine: engine stamped into the events and used by converter fallbacks.
    ///   - forceJournaled: Java set `journaled = true` on events of other clients.
    public func decode(_ w: WireValue, engine: Engine?, forceJournaled: Bool) throws -> RemoteEvent {
        guard let a = w.arrayValue, a.count >= 2, let k = a[0].intValue, let kind = RemoteEventKind(rawValue: k) else {
            throw RamusNetError.malformed("bad event \(w)")
        }
        let j = forceJournaled || (a[1].boolValue ?? false)
        func need(_ n: Int) throws { if a.count < n { throw RamusNetError.malformed("event \(kind) needs \(n) fields") } }
        switch kind {
        case .attributeCreated, .attributeUpdated, .attributeDeleted, .beforeAttributeDeleted:
            try need(6)
            let ev = AttributeEvent(engine: engine, element: try element(a[2]),
                                    attribute: a[3].isNull ? nil : try coder.decodeAttribute(a[3]),
                                    oldValue: try coder.decode(a[4]), newValue: try coder.decode(a[5]), journaled: j)
            return .attribute(kind, ev)
        case .elementAttributeChanged:
            try need(6)
            let attr = try coder.decodeAttribute(a[3])
            let el = try element(a[2])
            let conv = pluginFactory?.attributePlugin(for: attr.attributeType)?.attributeConverter
            let eid = el?.id ?? -1
            func value(_ v: WireValue) -> Any? {
                (try? coder.decodeAttributeValue(v, attribute: attr, elementId: eid, engine: engine, converter: conv)) ?? nil
            }
            let ev = RemoteAttributeEvent(engine: engine, element: el, attribute: attr, oldValue: value(a[4]),
                                          newValue: value(a[5]), journaled: j, newValueUnknown: isUnknown(a[5]))
            return .elementAttribute(ev)
        case .elementCreated, .elementDeleted, .beforeElementDeleted:
            try need(5)
            return .element(kind, ElementEvent(engine: engine, oldElement: try element(a[2]), newElement: try element(a[3]),
                                               qualifierId: a[4].intValue ?? -1, journaled: j))
        case .qualifierCreated, .qualifierDeleted, .qualifierUpdated, .beforeQualifierUpdated:
            try need(4)
            return .qualifier(kind, QualifierEvent(engine: engine, oldQualifier: try qualifier(a[2]),
                                                   newQualifier: try qualifier(a[3]), journaled: j))
        case .streamUpdated, .streamDeleted:
            try need(4)
            return .stream(kind, StreamEvent(engine: engine, path: a[2].stringValue ?? "", data: a[3].dataValue, journaled: j))
        case .formulaChanged:
            try need(4)
            return .formula(FormulaEvent(engine: engine, journaled: j,
                                         oldFormula: a[2].isNull ? nil : try coder.decodeCalculateInfo(a[2]),
                                         newFormula: a[3].isNull ? nil : try coder.decodeCalculateInfo(a[3])))
        case .branchCreated, .branchDeleted, .branchActivated:
            try need(4)
            return .branch(kind, BranchEvent(engine: engine, journaled: j, branchId: a[2].intValue ?? 0,
                                             parentBranchId: a[3].intValue ?? 0))
        case .journalBeforeStore, .journalAfterStore, .journalAfterUndo, .journalAfterRedo:
            try need(4)
            return .journal(kind, commandType: a[2].intValue ?? 0, index: a[3].intValue ?? 0)
        }
    }
}

public extension RemoteEvent {
    /// Fires the event on `engine`'s listeners (Java `TcpClientEngine.callEvent`).
    func fire(on engine: AbstractEngine) {
        switch self {
        case .attribute(let k, let e):
            switch k {
            case .attributeCreated: engine.fireAttributeCreated(e)
            case .attributeUpdated: engine.fireAttributeUpdated(e)
            case .attributeDeleted: engine.fireAttributeDeleted(e)
            default: engine.fireBeforeAttributeDeleted(e)
            }
        case .elementAttribute(let e): engine.attributeChanged(e)
        case .element(let k, let e):
            switch k {
            case .elementCreated: engine.elementCreated(e)
            case .elementDeleted: engine.elementDeleted(e)
            default: engine.beforeElementDeleted(e)
            }
        case .qualifier(let k, let e):
            switch k {
            case .qualifierCreated: engine.fireQualifierCreated(e)
            case .qualifierDeleted: engine.fireQualifierDeleted(e)
            case .qualifierUpdated: engine.fireQualifierUpdated(e)
            default: engine.fireBeforeQualifierUpdated(e)
            }
        case .stream(let k, let e):
            if k == .streamUpdated { engine.fireStreamUpdated(e) } else { engine.fireStreamDeleted(e) }
        case .formula(let e): engine.formulaChanged(e)
        case .branch(let k, let e):
            switch k {
            case .branchCreated: engine.fireBranchCreated(e)
            case .branchDeleted: engine.fireBranchDeleted(e)
            default: engine.fireBranchActivated(e)
            }
        case .journal:
            break // handled by the journal facet of the receiving engine
        }
    }
}
