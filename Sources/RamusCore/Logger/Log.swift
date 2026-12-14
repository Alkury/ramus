// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.logger.*.

import Foundation

/// Java `logger.Event` (renamed to avoid clashing with `EngineEvent`): one change-log entry.
public final class LogEvent: Comparable {
    public static let dataUnset = -1
    public static let dataCreated = 0
    public static let dataRemoved = 1
    public static let dataUpdated = 2
    public static let dataMix = 3

    public weak var log: Log?
    /// Java `getChangeType()/setChangeType`.
    public var changeType: Int = LogEvent.dataUnset
    public var oldValue: String?
    public var newValue: String?
    public var id: Int
    public let eventTime: Date
    public var attributes: [String: Any]?
    public let type: String
    public var user: String?
    public var sessionObject: Any?

    public init(log: Log?, id: Int, eventTime: Date, type: String, user: String? = "admin (local)", sessionObject: Any? = nil) {
        self.log = log
        self.id = id
        self.eventTime = eventTime
        self.type = type
        self.user = user
        self.sessionObject = sessionObject
    }

    /// Java `getAttribute(String)`.
    public func attribute(_ name: String) -> Any? { attributes?[name] }
    /// Java `setAttribute(String, Object)`.
    public func setAttribute(_ name: String, _ value: Any?) {
        if attributes == nil { attributes = [:] }
        attributes![name] = value
    }

    /// Java `add(Event)`: merges attributes.
    public func add(_ other: LogEvent) {
        guard let oa = other.attributes else { return }
        if attributes == nil { attributes = oa } else { for (k, v) in oa { attributes![k] = v } }
    }

    /// Java `cancel()`.
    public func cancel() { log?.cancelEvent(self) }

    public static func < (l: LogEvent, r: LogEvent) -> Bool { l.eventTime < r.eventTime }
    public static func == (l: LogEvent, r: LogEvent) -> Bool { l === r }
}

/// Java `LogListener`.
public protocol LogListener: AnyObject {
    func logEvent(_ event: LogEvent)
}

/// Java `ILog`.
public protocol ILog: AnyObject {
    /// Java `getEvents(int)`.
    func events(initialSize: Int) -> [LogEvent]
    /// Java `getEventsWithParams(String[], Object[], int)`.
    func events(keys: [String], values: [Any?], initialSize: Int) -> [LogEvent]
    func addLogListener(_ listener: LogListener)
    func removeLogListener(_ listener: LogListener)
    func logListeners() -> [LogListener]
}

/// Java `LogExtension`.
public protocol LogExtension: AnyObject {
    func events(maxSize: Int) -> [LogEvent]
    func events(keys: [String], values: [Any?], maxSize: Int) -> [LogEvent]
    /// Java `init(Log)`.
    func initialize(log: Log)
    func dispose()
    func beforeStore(_ event: LogEvent)
    func store(_ event: LogEvent)
    var type: String { get }
    func toString(_ event: LogEvent) -> String
}

/// Java `UpdateEventCallback`.
public protocol UpdateEventCallback: AnyObject {
    /// Java `init(Event)`.
    func initialize(_ event: LogEvent)
    func update(_ event: LogEvent)
    var type: String { get }
    func canAddInfo(_ event: LogEvent) -> Bool
    func createEvent(log: Log, id: Int, timestamp: Date, type: String, userName: String?, sessionObject: Any?) -> LogEvent
}

/// Java `Log`: groups engine changes into log events. Fully implemented.
open class Log: ILog {
    public static let defaultMaxTextualLength = 300

    public let engine: Engine
    public let journaled: Journaled
    private var extensions: [LogExtension] = []
    private var openEvent: LogEvent?
    private var maxId = 0
    private var listeners: [LogListener] = []

    public init(engine: Engine, journaled: Journaled) {
        self.engine = engine
        self.journaled = journaled
    }

    open func dispose() {
        applyOpen()
        for e in extensions { e.dispose() }
        extensions.removeAll()
    }

    private func applyOpen() {
        guard let ev = openEvent else { return }
        for e in extensions { e.beforeStore(ev) }
        for e in extensions { e.store(ev) }
        for l in listeners { l.logEvent(ev) }
        openEvent = nil
    }

    /// Java `applayEventAnyway()` (sic).
    open func applyEventAnyway() { applyOpen() }

    open func fireUpdateEvent(_ callback: UpdateEventCallback) {
        if let ev = openEvent, !callback.canAddInfo(ev) { applyOpen() }
        let isNew = openEvent == nil
        let ev = openEvent ?? createEvent(type: callback.type, callback: callback)
        openEvent = ev
        if isNew { callback.initialize(ev) }
        // `initialize` may cancel the event (Java then still called update on the stale object).
        callback.update(ev)
    }

    open func createEvent(type: String, callback: UpdateEventCallback) -> LogEvent {
        maxId += 1
        return callback.createEvent(log: self, id: maxId, timestamp: Date(), type: type,
                                    userName: "admin(local)", sessionObject: nil)
    }

    private func merged(_ lists: [[LogEvent]]) -> [LogEvent] {
        var map: [Int: LogEvent] = [:]
        for list in lists {
            for ev in list {
                if let old = map[ev.id] { old.add(ev) } else { map[ev.id] = ev }
            }
        }
        return map.values.sorted()
    }

    open func events(initialSize: Int) -> [LogEvent] {
        merged(extensions.map { $0.events(maxSize: initialSize) })
    }

    open func events(keys: [String], values: [Any?], initialSize: Int) -> [LogEvent] {
        merged(extensions.map { $0.events(keys: keys, values: values, maxSize: initialSize) })
    }

    open func addExtension(_ e: LogExtension) {
        extensions.append(e)
        e.initialize(log: self)
    }

    open func toString(_ event: LogEvent) -> String {
        for e in extensions where e.type == event.type { return e.toString(event) }
        return "Old value\(event.oldValue ?? "null") New Value \(event.newValue ?? "null")"
    }

    open func cancelEvent(_ event: LogEvent) {
        if openEvent === event { openEvent = nil }
    }

    /// Java `getLogExtensionByClass(Class)`.
    open func logExtension<T>(ofType type: T.Type) -> T? {
        for e in extensions { if let t = e as? T { return t } }
        return nil
    }

    open func addLogListener(_ listener: LogListener) { listeners.append(listener) }
    open func removeLogListener(_ listener: LogListener) { listeners = ListenerList.removing(listeners, listener) }
    open func logListeners() -> [LogListener] { listeners }
}

/// Java `AbstractLogExtension`.
open class AbstractLogExtension: LogExtension {
    public weak var log: Log?
    public init() {}
    open func events(maxSize: Int) -> [LogEvent] { [] }
    open func events(keys: [String], values: [Any?], maxSize: Int) -> [LogEvent] { events(maxSize: maxSize) }
    open func initialize(log: Log) { self.log = log }
    open func dispose() {}
    open func beforeStore(_ event: LogEvent) {}
    open func store(_ event: LogEvent) {}
    open var type: String { preconditionFailure("\(Swift.type(of: self)).type is abstract") }
    open func toString(_ event: LogEvent) -> String {
        switch event.changeType {
        case LogEvent.dataCreated: return "Created: \(event.newValue ?? "null")"
        case LogEvent.dataRemoved: return "Removed: \(event.oldValue ?? "null")"
        case LogEvent.dataUpdated:
            return "Updated old data: \(event.oldValue ?? "null"), new data: \(event.newValue ?? "null")"
        default: return ""
        }
    }
}

/// Java `MemoryStorageLogExtension`.
open class MemoryStorageLogExtension: AbstractLogExtension {
    public private(set) var stored: [LogEvent] = []
    open override var type: String { "memory-storage" }
    open override func events(maxSize: Int) -> [LogEvent] {
        stored.count <= maxSize ? stored : Array(stored.suffix(maxSize))
    }
    open override func store(_ event: LogEvent) { stored.append(event) }
}

/// Java `AbstractUpdateEventCallback`.
open class AbstractUpdateEventCallback: UpdateEventCallback {
    public init() {}
    open func initialize(_ event: LogEvent) {}
    open func update(_ event: LogEvent) {}
    open var type: String { preconditionFailure("\(Swift.type(of: self)).type is abstract") }
    open func canAddInfo(_ event: LogEvent) -> Bool { false }

    /// Java `hasAttribute(Event, String, Object)` for id values.
    public func hasAttribute(_ event: LogEvent, _ name: String, _ value: Int?) -> Bool {
        guard let o = event.attribute(name) else { return value == nil }
        return (o as? Int) == value
    }

    open func createEvent(log: Log, id: Int, timestamp: Date, type: String, userName: String?, sessionObject: Any?) -> LogEvent {
        LogEvent(log: log, id: id, eventTime: Date(), type: type, user: userName, sessionObject: sessionObject)
    }
}

/// Java `EngineLogExtension`: logs qualifier/attribute/element changes; flushes on commit.
open class EngineLogExtension: AbstractLogExtension, ElementListener, ElementAttributeListener, AttributeListener,
    QualifierListener, JournalListener {
    public static let name = "engine"
    public static let attributeIdKey = "attribute_id"
    public static let qualifierIdKey = "qualifier_id"
    public static let elementIdKey = "element_id"

    public let engine: Engine
    public let journaled: Journaled

    public init(engine: Engine, journaled: Journaled) {
        self.engine = engine
        self.journaled = journaled
    }

    open override var type: String { EngineLogExtension.name }

    open override func initialize(log: Log) {
        super.initialize(log: log)
        engine.addAttributeListener(self)
        engine.addElementAttributeListener(self, qualifier: nil)
        engine.addElementListener(self, qualifier: nil)
        engine.addQualifierListener(self)
        journaled.addJournalListener(self)
    }

    open override func dispose() {
        super.dispose()
        engine.removeAttributeListener(self)
        engine.removeElementAttributeListener(self, qualifier: nil)
        engine.removeElementListener(self, qualifier: nil)
        engine.removeQualifierListener(self)
        journaled.removeJournalListener(self)
    }

    open func qualifierCreated(_ event: QualifierEvent) {
        log?.fireUpdateEvent(QualifierUpdateCallback(event, forceCreated: true))
    }
    open func qualifierDeleted(_ event: QualifierEvent) { log?.fireUpdateEvent(QualifierUpdateCallback(event)) }
    open func qualifierUpdated(_ event: QualifierEvent) { log?.fireUpdateEvent(QualifierUpdateCallback(event)) }
    open func attributeUpdated(_ event: AttributeEvent) { log?.fireUpdateEvent(AttributeUpdateCallback(event)) }
    open func attributeCreated(_ event: AttributeEvent) { log?.fireUpdateEvent(AttributeUpdateCallback(event)) }
    open func attributeDeleted(_ event: AttributeEvent) { log?.fireUpdateEvent(AttributeUpdateCallback(event)) }

    open func attributeChanged(_ event: AttributeEvent) {
        if event.attribute?.isSystem == true { return }
        log?.fireUpdateEvent(ElementEventCallback(event))
    }

    open func elementDeleted(_ event: ElementEvent) {
        guard let old = event.oldElement else { return }
        log?.fireUpdateEvent(ElementDeletedCallback(old))
    }

    open func afterStore(_ event: JournalEvent) {
        if event.command is EndUserTransactionCommand { log?.applyEventAnyway() }
    }
    open func afterRedo(_ event: JournalEvent) {
        if event.command is EndUserTransactionCommand { log?.applyEventAnyway() }
    }

    private final class ElementDeletedCallback: AbstractUpdateEventCallback {
        let element: Element
        init(_ e: Element) { element = e }
        override var type: String { EngineLogExtension.name }
        override func update(_ event: LogEvent) {
            event.changeType = LogEvent.dataRemoved
            event.setAttribute(EngineLogExtension.elementIdKey, element.id)
            event.setAttribute(EngineLogExtension.qualifierIdKey, element.qualifierId)
            event.oldValue = element.name
        }
        override func canAddInfo(_ event: LogEvent) -> Bool { false }
    }
}

/// Java `QualifierUpdateCallback` (+ the anonymous "created" subclass via `forceCreated`).
open class QualifierUpdateCallback: AbstractUpdateEventCallback {
    public let event: QualifierEvent
    let forceCreated: Bool

    public init(_ event: QualifierEvent, forceCreated: Bool = false) {
        self.event = event
        self.forceCreated = forceCreated
    }

    open override var type: String { EngineLogExtension.name }

    open override func initialize(_ e: LogEvent) {
        e.setAttribute(EngineLogExtension.qualifierIdKey, event.qualifier?.id)
        if let old = event.oldQualifier {
            if event.newQualifier == nil {
                if e.changeType == LogEvent.dataCreated { e.cancel() } else {
                    e.changeType = LogEvent.dataRemoved
                    e.oldValue = old.description
                }
            } else {
                e.changeType = LogEvent.dataUpdated
                if !old.name.trimmingCharacters(in: .whitespaces).isEmpty { e.oldValue = old.description }
            }
        } else {
            e.changeType = LogEvent.dataCreated
        }
    }

    open override func update(_ e: LogEvent) {
        if let n = event.newQualifier { e.newValue = n.description }
        if forceCreated { e.changeType = LogEvent.dataCreated }
    }

    open override func canAddInfo(_ e: LogEvent) -> Bool {
        e.type == type && hasAttribute(e, EngineLogExtension.qualifierIdKey, event.qualifier?.id)
    }
}

/// Java `AttributeUpdateCallback`.
open class AttributeUpdateCallback: AbstractUpdateEventCallback {
    public let event: AttributeEvent
    public init(_ event: AttributeEvent) { self.event = event }
    open override var type: String { EngineLogExtension.name }

    open override func initialize(_ e: LogEvent) {
        e.setAttribute(EngineLogExtension.attributeIdKey, event.attribute?.id)
        if let old = event.oldValue {
            if event.newValue == nil {
                if e.changeType == LogEvent.dataCreated { e.cancel() } else {
                    e.changeType = LogEvent.dataRemoved
                    e.oldValue = "\(old)"
                }
            } else {
                e.changeType = LogEvent.dataUpdated
                e.oldValue = "\(old)"
            }
        } else {
            e.changeType = LogEvent.dataCreated
        }
    }

    open override func update(_ e: LogEvent) {
        if event.newValue != nil { e.newValue = event.attribute?.description }
    }

    open override func canAddInfo(_ e: LogEvent) -> Bool {
        e.type == type && hasAttribute(e, EngineLogExtension.attributeIdKey, event.attribute?.id)
    }
}

/// Java `ElementEventCallback`: element attribute value changes.
open class ElementEventCallback: AbstractUpdateEventCallback {
    public let attributeEvent: AttributeEvent
    public init(_ event: AttributeEvent) { attributeEvent = event }
    open override var type: String { EngineLogExtension.name }

    private func text(_ e: LogEvent, _ value: Any?) -> String? {
        guard let value = value, let attr = attributeEvent.attribute,
              let user = e.log?.engine.toUserValue(attribute: attr, element: attributeEvent.element, value: value)
        else { return nil }
        return "\(user)"
    }

    open override func initialize(_ e: LogEvent) {
        e.changeType = LogEvent.dataUpdated
        e.setAttribute(EngineLogExtension.elementIdKey, attributeEvent.element?.id)
        e.setAttribute(EngineLogExtension.attributeIdKey, attributeEvent.attribute?.id)
        e.setAttribute(EngineLogExtension.qualifierIdKey, attributeEvent.element?.qualifierId)
        e.oldValue = text(e, attributeEvent.oldValue)
    }

    open override func update(_ e: LogEvent) { e.newValue = text(e, attributeEvent.newValue) }

    open override func canAddInfo(_ e: LogEvent) -> Bool {
        e.type == type
            && hasAttribute(e, EngineLogExtension.attributeIdKey, attributeEvent.attribute?.id)
            && hasAttribute(e, EngineLogExtension.elementIdKey, attributeEvent.element?.id)
    }
}
