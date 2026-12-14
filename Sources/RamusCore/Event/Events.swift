// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.event.*.
//
// Listener interfaces -> class-bound protocols with empty default implementations (so the
// Java *Adapter classes are unnecessary for conformers). The *Adapter classes still exist as
// open classes with optional closures, handy for one-off listeners:
//     let l = ElementAdapter(elementCreated: { e in ... })
//     engine.addElementListener(l, qualifier: q)   // keep `l` alive: engine holds it strongly
// Listeners are compared by identity (===) on removal, like Java.

import Foundation

/// Java `event.Event` (renamed to avoid clashing with `LogEvent`).
open class EngineEvent: CustomStringConvertible {
    /// Java transient `engine`.
    public var engine: Engine?
    /// True when the event is produced by undo/redo/journal replay (Java `isJournaled`).
    public var isJournaled: Bool

    public init(engine: Engine?, journaled: Bool) {
        self.engine = engine
        self.isJournaled = journaled
    }

    open var description: String { "\(type(of: self))(journaled: \(isJournaled))" }
}

/// Java `AttributeEvent`. `element == nil` means the attribute *property* (value bound to the
/// attribute itself) changed, or (for AttributeListener) the attribute definition changed.
open class AttributeEvent: EngineEvent {
    public let element: Element?
    public let attribute: Attribute?
    public let oldValue: Any?
    public let newValue: Any?

    public init(engine: Engine?, element: Element?, attribute: Attribute?, oldValue: Any?, newValue: Any?,
                journaled: Bool = false) {
        self.element = element
        self.attribute = attribute
        self.oldValue = oldValue
        self.newValue = newValue
        super.init(engine: engine, journaled: journaled)
    }

    open override var description: String {
        "AttributeEvent [attribute=\(String(describing: attribute)), element=\(String(describing: element)), newValue=\(String(describing: newValue)), oldValue=\(String(describing: oldValue))]"
    }
}

/// Java `ElementEvent`. Created: `newElement != nil`; deleted: `oldElement != nil`.
open class ElementEvent: EngineEvent {
    public let oldElement: Element?
    public let newElement: Element?
    public let qualifierId: Int

    public init(engine: Engine?, oldElement: Element?, newElement: Element?, qualifierId: Int, journaled: Bool = false) {
        self.oldElement = oldElement
        self.newElement = newElement
        self.qualifierId = qualifierId
        super.init(engine: engine, journaled: journaled)
    }
}

/// Java `QualifierEvent`.
open class QualifierEvent: EngineEvent {
    public let oldQualifier: Qualifier?
    public let newQualifier: Qualifier?

    public init(engine: Engine?, oldQualifier: Qualifier?, newQualifier: Qualifier?, journaled: Bool = false) {
        self.oldQualifier = oldQualifier
        self.newQualifier = newQualifier
        super.init(engine: engine, journaled: journaled)
    }

    /// Java `getQualifier()`: new if present, else old.
    public var qualifier: Qualifier? { newQualifier ?? oldQualifier }
}

/// Java `StreamEvent`.
open class StreamEvent: EngineEvent {
    public let path: String
    public let data: Data?

    public init(engine: Engine?, path: String, data: Data?, journaled: Bool) {
        self.path = path
        self.data = data
        super.init(engine: engine, journaled: journaled)
    }
}

/// Java `FormulaEvent`.
open class FormulaEvent: EngineEvent {
    public let oldFormula: CalculateInfo?
    public let newFormula: CalculateInfo?

    public init(engine: Engine?, journaled: Bool, oldFormula: CalculateInfo?, newFormula: CalculateInfo?) {
        self.oldFormula = oldFormula
        self.newFormula = newFormula
        super.init(engine: engine, journaled: journaled)
    }
}

/// Java `BranchEvent`.
open class BranchEvent: EngineEvent {
    public let branchId: Int
    public let parentBranchId: Int

    public init(engine: Engine?, journaled: Bool, branchId: Int, parentBranchId: Int) {
        self.branchId = branchId
        self.parentBranchId = parentBranchId
        super.init(engine: engine, journaled: journaled)
    }
}

// MARK: - Listener protocols

/// Java `AttributeListener` (attribute *definitions* created/updated/deleted).
public protocol AttributeListener: AnyObject {
    func attributeUpdated(_ event: AttributeEvent)
    func attributeCreated(_ event: AttributeEvent)
    func attributeDeleted(_ event: AttributeEvent)
    func beforeAttributeDeleted(_ event: AttributeEvent)
}
public extension AttributeListener {
    func attributeUpdated(_ event: AttributeEvent) {}
    func attributeCreated(_ event: AttributeEvent) {}
    func attributeDeleted(_ event: AttributeEvent) {}
    func beforeAttributeDeleted(_ event: AttributeEvent) {}
}

/// Java `ElementListener`.
public protocol ElementListener: AnyObject {
    func elementCreated(_ event: ElementEvent)
    func elementDeleted(_ event: ElementEvent)
    func beforeElementDeleted(_ event: ElementEvent)
}
public extension ElementListener {
    func elementCreated(_ event: ElementEvent) {}
    func elementDeleted(_ event: ElementEvent) {}
    func beforeElementDeleted(_ event: ElementEvent) {}
}

/// Java `ElementAttributeListener` (attribute *values* of elements changed).
public protocol ElementAttributeListener: AnyObject {
    func attributeChanged(_ event: AttributeEvent)
}

/// Java `QualifierListener`.
public protocol QualifierListener: AnyObject {
    func qualifierCreated(_ event: QualifierEvent)
    func qualifierDeleted(_ event: QualifierEvent)
    func qualifierUpdated(_ event: QualifierEvent)
    func beforeQualifierUpdated(_ event: QualifierEvent)
}
public extension QualifierListener {
    func qualifierCreated(_ event: QualifierEvent) {}
    func qualifierDeleted(_ event: QualifierEvent) {}
    func qualifierUpdated(_ event: QualifierEvent) {}
    func beforeQualifierUpdated(_ event: QualifierEvent) {}
}

/// Java `StreamListener`.
public protocol StreamListener: AnyObject {
    func streamUpdated(_ event: StreamEvent)
    func streamDeleted(_ event: StreamEvent)
}
public extension StreamListener {
    func streamUpdated(_ event: StreamEvent) {}
    func streamDeleted(_ event: StreamEvent) {}
}

/// Java `FormulaListener`.
public protocol FormulaListener: AnyObject {
    func formulaChanged(_ event: FormulaEvent)
}

/// Java `BranchListener`.
public protocol BranchListener: AnyObject {
    func branchCreated(_ event: BranchEvent)
    func branchDeleted(_ event: BranchEvent)
    func branchActivated(_ event: BranchEvent)
}
public extension BranchListener {
    func branchCreated(_ event: BranchEvent) {}
    func branchDeleted(_ event: BranchEvent) {}
    func branchActivated(_ event: BranchEvent) {}
}

// MARK: - Adapters (Java *Adapter); subclass and override, or pass closures.

open class AttributeAdapter: AttributeListener {
    public var onUpdated: ((AttributeEvent) -> Void)?
    public var onCreated: ((AttributeEvent) -> Void)?
    public var onDeleted: ((AttributeEvent) -> Void)?
    public var onBeforeDeleted: ((AttributeEvent) -> Void)?
    public init(attributeUpdated: ((AttributeEvent) -> Void)? = nil, attributeCreated: ((AttributeEvent) -> Void)? = nil,
                attributeDeleted: ((AttributeEvent) -> Void)? = nil, beforeAttributeDeleted: ((AttributeEvent) -> Void)? = nil) {
        onUpdated = attributeUpdated; onCreated = attributeCreated
        onDeleted = attributeDeleted; onBeforeDeleted = beforeAttributeDeleted
    }
    open func attributeUpdated(_ event: AttributeEvent) { onUpdated?(event) }
    open func attributeCreated(_ event: AttributeEvent) { onCreated?(event) }
    open func attributeDeleted(_ event: AttributeEvent) { onDeleted?(event) }
    open func beforeAttributeDeleted(_ event: AttributeEvent) { onBeforeDeleted?(event) }
}

open class ElementAdapter: ElementListener {
    public var onCreated: ((ElementEvent) -> Void)?
    public var onDeleted: ((ElementEvent) -> Void)?
    public var onBeforeDeleted: ((ElementEvent) -> Void)?
    public init(elementCreated: ((ElementEvent) -> Void)? = nil, elementDeleted: ((ElementEvent) -> Void)? = nil,
                beforeElementDeleted: ((ElementEvent) -> Void)? = nil) {
        onCreated = elementCreated; onDeleted = elementDeleted; onBeforeDeleted = beforeElementDeleted
    }
    open func elementCreated(_ event: ElementEvent) { onCreated?(event) }
    open func elementDeleted(_ event: ElementEvent) { onDeleted?(event) }
    open func beforeElementDeleted(_ event: ElementEvent) { onBeforeDeleted?(event) }
}

/// Closure-backed `ElementAttributeListener` (Java code used anonymous classes).
open class ElementAttributeAdapter: ElementAttributeListener {
    public var onChanged: ((AttributeEvent) -> Void)?
    public init(_ attributeChanged: ((AttributeEvent) -> Void)? = nil) { onChanged = attributeChanged }
    open func attributeChanged(_ event: AttributeEvent) { onChanged?(event) }
}

open class QualifierAdapter: QualifierListener {
    public var onCreated: ((QualifierEvent) -> Void)?
    public var onDeleted: ((QualifierEvent) -> Void)?
    public var onUpdated: ((QualifierEvent) -> Void)?
    public var onBeforeUpdated: ((QualifierEvent) -> Void)?
    public init(qualifierCreated: ((QualifierEvent) -> Void)? = nil, qualifierDeleted: ((QualifierEvent) -> Void)? = nil,
                qualifierUpdated: ((QualifierEvent) -> Void)? = nil, beforeQualifierUpdated: ((QualifierEvent) -> Void)? = nil) {
        onCreated = qualifierCreated; onDeleted = qualifierDeleted
        onUpdated = qualifierUpdated; onBeforeUpdated = beforeQualifierUpdated
    }
    open func qualifierCreated(_ event: QualifierEvent) { onCreated?(event) }
    open func qualifierDeleted(_ event: QualifierEvent) { onDeleted?(event) }
    open func qualifierUpdated(_ event: QualifierEvent) { onUpdated?(event) }
    open func beforeQualifierUpdated(_ event: QualifierEvent) { onBeforeUpdated?(event) }
}

open class StreamAdapter: StreamListener {
    public var onUpdated: ((StreamEvent) -> Void)?
    public var onDeleted: ((StreamEvent) -> Void)?
    public init(streamUpdated: ((StreamEvent) -> Void)? = nil, streamDeleted: ((StreamEvent) -> Void)? = nil) {
        onUpdated = streamUpdated; onDeleted = streamDeleted
    }
    open func streamUpdated(_ event: StreamEvent) { onUpdated?(event) }
    open func streamDeleted(_ event: StreamEvent) { onDeleted?(event) }
}

open class FormulaAdapter: FormulaListener {
    public var onChanged: ((FormulaEvent) -> Void)?
    public init(_ formulaChanged: ((FormulaEvent) -> Void)? = nil) { onChanged = formulaChanged }
    open func formulaChanged(_ event: FormulaEvent) { onChanged?(event) }
}

open class BranchAdapter: BranchListener {
    public var onCreated: ((BranchEvent) -> Void)?
    public var onDeleted: ((BranchEvent) -> Void)?
    public var onActivated: ((BranchEvent) -> Void)?
    public init(branchCreated: ((BranchEvent) -> Void)? = nil, branchDeleted: ((BranchEvent) -> Void)? = nil,
                branchActivated: ((BranchEvent) -> Void)? = nil) {
        onCreated = branchCreated; onDeleted = branchDeleted; onActivated = branchActivated
    }
    open func branchCreated(_ event: BranchEvent) { onCreated?(event) }
    open func branchDeleted(_ event: BranchEvent) { onDeleted?(event) }
    open func branchActivated(_ event: BranchEvent) { onActivated?(event) }
}

/// Identity-based listener list helpers (Java `AbstractEngine.addListener/removeListener`).
public enum ListenerList {
    public static func adding<T>(_ list: [T], _ listener: T) -> [T] { list + [listener] }

    /// Removes the first element identical (===) to `listener`. Java threw
    /// "Listener not found and can not be removed"; Swift ignores the call (debug log only).
    public static func removing<T>(_ list: [T], _ listener: T) -> [T] {
        let target = listener as AnyObject
        guard let i = list.firstIndex(where: { ($0 as AnyObject) === target }) else {
            #if DEBUG
            print("RamusCore: listener not found and can not be removed: \(listener)")
            #endif
            return list
        }
        var r = list
        r.remove(at: i)
        return r
    }
}
