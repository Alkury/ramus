// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.client.TcpClientEngine (an `Engine` + `Journaled` proxy that sends
// every call to the server, fires the call's own events synchronously and the events of other
// clients later on the UI thread, ignoring their branch events).

import Foundation
import RamusCore

/// How pushed events of other clients are delivered.
public enum RemoteEventDelivery {
    /// `DispatchQueue.main.async` (Java `SwingUtilities.invokeLater`). Use the engine on main.
    case mainQueue
    /// On the given serial queue — the queue that uses the engine.
    case queue(DispatchQueue)
    /// Only when `processRemoteEvents()` is called (tests, custom run loops).
    case manual
}

/// `Engine` + `Journaled` implementation that forwards to a RamusNet server.
///
/// The `Engine` API is synchronous and non-throwing; a failed call (connection lost, access
/// denied, ...) is reported to `errorHandler`, remembered in `lastError`, and a neutral value
/// is returned (nil, empty list, `false`, or an object with id -1 for creations). Wrap code in
/// `checked { }` to get the first failure as a thrown error instead.
///
/// Normally used through `ClientCachedEngine` (see `RamusClient`).
public final class RemoteEngine: AbstractEngine, Journaled {
    public private(set) var connection: RamusConnection
    public let pluginFactory: PluginFactory
    public let coder: WireCoder
    let decoder: EventDecoder
    public var eventDelivery: RemoteEventDelivery {
        didSet { installPushHandler() }
    }
    /// Engine stamped into events and handed to converters/plugins (the cached engine).
    public weak var publicEngine: Engine?
    /// Failed calls. Called on the calling thread.
    public var errorHandler: ((RamusNetError, String) -> Void)?
    public private(set) var lastError: RamusNetError?
    /// Called after events were applied (used to invalidate rule caches).
    var afterEvents: (() -> Void)?

    private var journalListenerList: [JournalListener] = []
    private var captureStack: [RamusNetError?] = []
    private var draining = false
    private let journalListenerLock = NSLock()

    public init(connection: RamusConnection, pluginFactory: PluginFactory, eventDelivery: RemoteEventDelivery = .mainQueue) {
        self.connection = connection
        self.pluginFactory = pluginFactory
        self.coder = WireCoder(persistentRegistries: [pluginFactory.persistentRegistry])
        self.decoder = EventDecoder(coder: coder, pluginFactory: pluginFactory)
        self.eventDelivery = eventDelivery
        super.init()
        installPushHandler()
    }

    /// Replaces the connection after a reconnect.
    func replaceConnection(_ c: RamusConnection) {
        connection = c
        installPushHandler()
    }

    private func installPushHandler() {
        let delivery = eventDelivery
        connection.onPush = { [weak self] in
            switch delivery {
            case .mainQueue: DispatchQueue.main.async { self?.processRemoteEvents() }
            case .queue(let q): q.async { self?.processRemoteEvents() }
            case .manual: break
            }
        }
    }

    private var eventEngine: Engine { publicEngine ?? self }

    // MARK: - Calls

    /// Raw call: drains earlier pushes, applies the call's own events, returns the result.
    public func invoke(_ method: RemoteMethod, _ args: [WireValue] = []) throws -> WireValue {
        try invoke(name: method.rawValue, args)
    }

    func invoke(name: String, _ args: [WireValue]) throws -> WireValue {
        let r = try connection.call(name: name, args)
        apply(pushes: connection.takePushes(upTo: r.pushMark))
        apply(events: r.events, own: true)
        return r.result
    }

    func report(_ error: Error, _ what: String) {
        let e = (error as? RamusNetError) ?? .server("\(error)")
        lastError = e
        if !captureStack.isEmpty, captureStack[captureStack.count - 1] == nil { captureStack[captureStack.count - 1] = e }
        errorHandler?(e, what)
    }

    /// Calls `method`, decodes the result; on failure reports and returns `fallback`.
    func run<T>(_ method: RemoteMethod, _ args: [WireValue] = [], _ fallback: @autoclosure () -> T,
                _ decode: (WireValue) throws -> T) -> T {
        do {
            return try decode(try invoke(method, args))
        } catch {
            report(error, method.rawValue)
            return fallback()
        }
    }

    func runVoid(_ method: RemoteMethod, _ args: [WireValue] = []) {
        run(method, args, ()) { _ in () }
    }

    /// Runs `body` and throws the first remote failure that happened inside it.
    public func checked<T>(_ body: () throws -> T) throws -> T {
        captureStack.append(nil)
        let r: T
        do { r = try body() } catch { captureStack.removeLast(); throw error }
        if let e = captureStack.removeLast() { throw e }
        return r
    }

    // MARK: - Events

    /// Delivers pending events of other clients (Java: `invokeLater` + `callEvent(holder, false)`).
    public func processRemoteEvents() {
        apply(pushes: connection.takePushes())
    }

    /// Blocks until at least one push is queued (or timeout), then processes all. For tests and
    /// non-UI tools using `.manual` delivery. Returns false on timeout.
    @discardableResult
    public func waitForRemoteEvents(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while connection.pendingPushCount == 0 {
            if Date() >= deadline { return false }
            Thread.sleep(forTimeInterval: 0.005)
        }
        processRemoteEvents()
        return true
    }

    private func apply(pushes: [RamusConnection.Push]) {
        for p in pushes { apply(events: p.events, own: false) }
    }

    private func apply(events: [WireValue], own: Bool) {
        guard !events.isEmpty else { return }
        for w in events {
            let ev: RemoteEvent
            do {
                ev = try decoder.decode(w, engine: eventEngine, forceJournaled: !own)
            } catch {
                report(error, "event")
                continue
            }
            switch ev {
            case .branch where !own:
                continue // Java ignored other clients' branch events
            case .journal(let kind, let code, let index):
                let cmd = Command.commandType(forCode: code)?.init(engine: nil)
                let je = JournalEvent(journal: self, command: cmd, index: index)
                for l in journalListeners() {
                    switch kind {
                    case .journalBeforeStore: l.beforeStore(je)
                    case .journalAfterStore: l.afterStore(je)
                    case .journalAfterUndo: l.afterUndo(je)
                    default: l.afterRedo(je)
                    }
                }
            default:
                ev.fire(on: self)
            }
        }
        afterEvents?()
    }

    // MARK: - helpers

    private func encQ(_ q: Qualifier) -> WireValue { coder.encodeQualifier(q) }
    private func encA(_ a: Attribute) -> WireValue { coder.encodeAttribute(a) }
    private func encE(_ e: Element?) -> WireValue { e.map(coder.encodeElement) ?? .null }
    private func optQ(_ w: WireValue) throws -> Qualifier? { w.isNull ? nil : try coder.decodeQualifier(w) }
    private func optA(_ w: WireValue) throws -> Attribute? { w.isNull ? nil : try coder.decodeAttribute(w) }
    private func optE(_ w: WireValue) throws -> Element? { w.isNull ? nil : try coder.decodeElement(w) }
    private func qs(_ w: WireValue) throws -> [Qualifier] { try (w.arrayValue ?? []).map(coder.decodeQualifier) }
    private func ats(_ w: WireValue) throws -> [Attribute] { try (w.arrayValue ?? []).map(coder.decodeAttribute) }
    private func els(_ w: WireValue) throws -> [Element] { try (w.arrayValue ?? []).map(coder.decodeElement) }
    private func cis(_ w: WireValue) throws -> [CalculateInfo] { try (w.arrayValue ?? []).map(coder.decodeCalculateInfo) }
    private func txs(_ w: WireValue) throws -> [Transaction] { try (w.arrayValue ?? []).map(coder.decodeTransaction) }
    private func int(_ w: WireValue) throws -> Int {
        guard let i = w.intValue else { throw RamusNetError.malformed("int expected") }
        return i
    }
    private func bool(_ w: WireValue) -> Bool { w.boolValue ?? false }
    private func converter(_ a: Attribute) -> AttributeConverter? { pluginFactory.attributePlugin(for: a.attributeType)?.attributeConverter }

    func encodeValue(_ v: Any?, _ a: Attribute, _ elementId: Int) throws -> WireValue {
        try coder.encodeAttributeValue(v, attribute: a, elementId: elementId, engine: self, converter: converter(a))
    }

    func decodeValue(_ w: WireValue, _ a: Attribute, _ elementId: Int) throws -> Any? {
        try coder.decodeAttributeValue(w, attribute: a, elementId: elementId, engine: self, converter: converter(a))
    }

    // MARK: - IEngine: qualifiers

    public override func createQualifier() -> Qualifier { createQualifier(id: -1) }
    public override func createQualifier(id: Int) -> Qualifier {
        run(.createQualifier, [.int(id)], Qualifier(id: -1)) { try coder.decodeQualifier($0) }
    }
    public override func createSystemQualifier() -> Qualifier { createSystemQualifier(id: -1) }
    public override func createSystemQualifier(id: Int) -> Qualifier {
        run(.createSystemQualifier, [.int(id)], Qualifier(id: -1, name: "", isSystem: true)) { try coder.decodeQualifier($0) }
    }
    public override func qualifier(withId id: Int) -> Qualifier? { run(.getQualifier, [.int(id)], nil) { try optQ($0) } }
    public override func qualifiers() -> [Qualifier] { run(.getQualifiers, [], []) { try qs($0) } }
    public override func systemQualifiers() -> [Qualifier] { run(.getSystemQualifiers, [], []) { try qs($0) } }
    public override func systemQualifier(named name: String) -> Qualifier? {
        run(.getSystemQualifier, [.string(name)], nil) { try optQ($0) }
    }
    public override func qualifier(named name: String) -> Qualifier? {
        run(.getQualifierByName, [.string(name)], nil) { try optQ($0) }
    }
    public override func updateQualifier(_ qualifier: Qualifier) { runVoid(.updateQualifier, [encQ(qualifier)]) }
    public override func deleteQualifier(id: Int) { runVoid(.deleteQualifier, [.int(id)]) }

    // MARK: attributes

    public override func createAttribute(_ type: AttributeType) -> Attribute { createAttribute(id: -1, type: type) }
    public override func createAttribute(id: Int, type: AttributeType) -> Attribute {
        run(.createAttribute, [.int(id), coder.encodeAttributeType(type)], Attribute(id: -1, attributeType: type)) {
            try coder.decodeAttribute($0)
        }
    }
    public override func createSystemAttribute(_ type: AttributeType) -> Attribute {
        run(.createSystemAttribute, [coder.encodeAttributeType(type)], Attribute(id: -1, attributeType: type, isSystem: true)) {
            try coder.decodeAttribute($0)
        }
    }
    public override func attribute(withId id: Int) -> Attribute? { run(.getAttribute, [.int(id)], nil) { try optA($0) } }
    public override func attributes() -> [Attribute] { run(.getAttributes, [], []) { try ats($0) } }
    public override func systemAttributes() -> [Attribute] { run(.getSystemAttributes, [], []) { try ats($0) } }
    public override func attribute(named name: String) -> Attribute? {
        run(.getAttributeByName, [.string(name)], nil) { try optA($0) }
    }
    public override func systemAttribute(named name: String) -> Attribute? {
        run(.getSystemAttribute, [.string(name)], nil) { try optA($0) }
    }
    public override func updateAttribute(_ attribute: Attribute) { runVoid(.updateAttribute, [encA(attribute)]) }
    public override func deleteAttribute(id: Int) { runVoid(.deleteAttribute, [.int(id)]) }
    public override func attributeTypes() -> [AttributeType] {
        run(.getAttributeTypes, [], []) { try ($0.arrayValue ?? []).map(coder.decodeAttributeType) }
    }
    public override func systemAttributeTypes() -> [AttributeType] {
        run(.getSystemAttributeTypes, [], []) { try ($0.arrayValue ?? []).map(coder.decodeAttributeType) }
    }

    // MARK: elements

    public override func createElement(qualifierId: Int) -> Element { createElement(qualifierId: qualifierId, elementId: -1) }
    public override func createElement(qualifierId: Int, elementId: Int) -> Element {
        run(.createElement, [.int(qualifierId), .int(elementId)], Element(id: -1, qualifierId: qualifierId, name: nil)) {
            try coder.decodeElement($0)
        }
    }
    public override func element(withId id: Int) -> Element? { run(.getElement, [.int(id)], nil) { try optE($0) } }
    public override func element(named name: String, qualifierId: Int) -> Element? {
        run(.getElementByName, [.string(name), .int(qualifierId)], nil) { try optE($0) }
    }
    public override func elements(qualifierId: Int) -> [Element] { run(.getElements, [.int(qualifierId)], []) { try els($0) } }
    public override func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element] {
        do {
            let fo = try findObjects.map(coder.encodeFindObject)
            return run(.getElementsByFind, [.int(qualifierId), encA(attribute), .array(fo)], []) { try els($0) }
        } catch {
            report(error, RemoteMethod.getElementsByFind.rawValue)
            return []
        }
    }
    public override func elementCount(qualifierId: Int) -> Int { run(.getElementCount, [.int(qualifierId)], 0) { try int($0) } }
    public override func qualifierId(forElement elementId: Int) -> Int {
        run(.getQualifierIdForElement, [.int(elementId)], -1) { try int($0) }
    }
    public override func deleteElement(id: Int) { runVoid(.deleteElement, [.int(id)]) }
    public override func setElementQualifier(elementId: Int, qualifierId: Int) {
        runVoid(.setElementQualifier, [.int(elementId), .int(qualifierId)])
    }

    // MARK: raw data

    public override func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]] {
        run(.getBinaryElements, [.int(qualifierId), .array(attributeIds.map { .int($0) })], [:]) { w in
            var out: [Element: [[[Persistent]]]] = [:]
            for pair in w.arrayValue ?? [] {
                guard let p = pair.arrayValue, p.count == 2 else { continue }
                out[try coder.decodeElement(p[0])] = try (p[1].arrayValue ?? []).map(coder.decodePersistentLists)
            }
            return out
        }
    }
    public override func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]] {
        run(.getBinaryAttribute, [.int(elementId), .int(attributeId)], []) { try coder.decodePersistentLists($0) }
    }
    public override func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]] {
        run(.getBinaryBranchAttribute, [.int(elementId), .int(attributeId), .int(branchId)], []) { try coder.decodePersistentLists($0) }
    }
    @discardableResult
    public override func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool {
        run(.setBinaryAttribute, [.int(elementId), .int(attributeId), coder.encodeTransaction(transaction)], false) { bool($0) }
    }
    public override func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction] {
        run(.getAttributeWhatWillBeDeleted, [.int(elementId)], []) { try txs($0) }
    }
    public override func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction] {
        run(.getAttributesWhatWillBeDeleted, [.int(elementId), .array(attributes.map(encA))], []) { try txs($0) }
    }
    public override func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction {
        run(.getAttributePropertyWhatWillBeDeleted, [.int(attributeId)], Transaction()) { try coder.decodeTransaction($0) }
    }
    public override func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction] {
        run(.getQualifierAttributeWhatWillBeDeleted, [.int(qualifierId), .int(attributeId)], [:]) { w in
            var out: [Element: Transaction] = [:]
            for pair in w.arrayValue ?? [] {
                guard let p = pair.arrayValue, p.count == 2 else { continue }
                out[try coder.decodeElement(p[0])] = try coder.decodeTransaction(p[1])
            }
            return out
        }
    }

    private var cachedId: Int?
    public override var id: Int {
        if let i = cachedId { return i }
        let i = run(.getId, [], 0) { try int($0) }
        cachedId = i
        return i
    }

    // MARK: streams, sequences, formulas

    public override func streamNames() -> [String] { run(.getStreamNames, [], []) { ($0.arrayValue ?? []).compactMap(\.stringValue) } }
    @discardableResult
    public override func deleteStream(path: String) -> Bool { run(.deleteStream, [.string(path)], false) { bool($0) } }
    public override func stream(path: String) -> Data? { run(.getStream, [.string(path)], nil) { $0.dataValue } }
    public override func setStream(path: String, data: Data?) {
        runVoid(.setStream, [.string(path), data.map { .data($0) } ?? .null])
    }
    public override func setUndoableStream(path: String, data: Data?) {
        runVoid(.setUndoableStream, [.string(path), data.map { .data($0) } ?? .null])
    }
    public override func nextValue(sequence: String) -> Int { run(.nextValue, [.string(sequence)], -1) { try int($0) } }
    public override func setCalculateInfo(_ info: CalculateInfo) { runVoid(.setCalculateInfo, [coder.encodeCalculateInfo(info)]) }
    public override func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo? {
        run(.getCalculateInfo, [.int(elementId), .int(attributeId)], nil) { $0.isNull ? nil : try coder.decodeCalculateInfo($0) }
    }
    public override func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo] {
        run(.getDependences, [.int(elementId), .int(attributeId), .bool(autoRecalculate)], []) { try cis($0) }
    }
    public override func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo] {
        run(.findCalculateInfos, [.string(pattern), .bool(autoRecalculate)], []) { try cis($0) }
    }

    // MARK: branches

    @discardableResult
    public override func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int {
        run(.createBranch, [.int(parent), reason.map { .string($0) } ?? .null, .int(type), module.map { .string($0) } ?? .null], -1) {
            try int($0)
        }
    }
    public override func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?) {
        runVoid(.createBranchWithId, [.int(parent), .int(branchId), reason.map { .string($0) } ?? .null, .int(type),
                                      module.map { .string($0) } ?? .null])
    }
    public override func deleteBranch(_ branchId: Int) { runVoid(.deleteBranch, [.int(branchId)]) }
    public override var activeBranch: Int { run(.getActiveBranch, [], 0) { try int($0) } }
    public override func setActiveBranch(_ branchId: Int) { runVoid(.setActiveBranch, [.int(branchId)]) }
    public override func rootBranch() -> Branch { run(.getRootBranch, [], Branch()) { try coder.decodeBranch($0) } }
    public override func updateBranch(_ branch: Branch) { runVoid(.updateBranch, [coder.encodeBranch(branch)]) }

    // MARK: - Engine: typed values

    public override func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]] {
        run(.getElementsValues, [encQ(qualifier), .array(attributes.map(encA))], [:]) { w in
            var out: [Element: [Any?]] = [:]
            for pair in w.arrayValue ?? [] {
                guard let p = pair.arrayValue, p.count == 2 else { continue }
                let e = try coder.decodeElement(p[0])
                let vals = p[1].arrayValue ?? []
                var row: [Any?] = []
                row.reserveCapacity(attributes.count)
                for (i, a) in attributes.enumerated() {
                    guard i < vals.count else { row.append(nil); continue }
                    do { row.append(try decodeValue(vals[i], a, e.id)) } catch { report(error, "decode \(a.attributeType)"); row.append(nil) }
                }
                out[e] = row
            }
            return out
        }
    }

    public override func attributeValue(element: Element?, attribute: Attribute) -> Any? {
        run(.getAttributeValue, [encE(element), encA(attribute)], nil) { try decodeValue($0, attribute, element?.id ?? -1) }
    }

    public override func setAttributeValue(element: Element?, attribute: Attribute, value: Any?) {
        do {
            let v = try encodeValue(value, attribute, element?.id ?? -1)
            runVoid(.setAttributeValue, [encE(element), encA(attribute), v])
        } catch {
            report(error, RemoteMethod.setAttributeValue.rawValue)
        }
    }

    public override func toUserValue(attribute: Attribute, element: Element?, value: Any?) -> Any? {
        guard value != nil else { return nil }
        do {
            let v = try encodeValue(value, attribute, element?.id ?? -1)
            return run(.toUserValue, [encA(attribute), encE(element), v], value) { w in
                if let v = try? decodeValue(w, attribute, element?.id ?? -1) { return v }
                return try coder.decode(w)
            }
        } catch {
            // Local fallback (plugins are installed on the client too).
            return pluginFactory.attributePlugin(for: attribute.attributeType)?
                .toUserValue(engine: eventEngine, attribute: attribute, element: element, value: value) ?? value
        }
    }

    public override func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element] {
        do {
            let v = try encodeValue(value, attribute, -1)
            return run(.findElements, [.int(qualifierId), encA(attribute), v], []) { try els($0) }
        } catch {
            report(error, RemoteMethod.findElements.rawValue)
            return []
        }
    }

    public override func replaceElements(_ oldElements: [Element], with newElement: Element) {
        runVoid(.replaceElements, [.array(oldElements.map(coder.encodeElement)), coder.encodeElement(newElement)])
    }

    /// Java `getDeligate()` returned null on the client.
    public override var delegate: IEngine? { nil }

    /// Plugin functional interfaces are created locally over the public (cached) engine; their
    /// work goes through the engine API and therefore to the server.
    public override func functionalInterface(ofType type: Any.Type) -> Any? {
        for p in pluginFactory.plugins where p.functionalInterface == type {
            return p.createFunctionalInterfaceObject(engine: eventEngine, iEngine: eventEngine)
        }
        return nil
    }

    /// Calls a server function registered with `RamusServer.registerExtension`.
    public func callExtension(_ name: String, _ args: [Any?]) throws -> Any? {
        let enc = try args.map { try coder.encode($0) }
        return try coder.decode(try invoke(.callExtension, [.string(name), .array(enc)]))
    }

    // MARK: - Journaled

    public func canUndo() -> Bool { run(.canUndo, [], false) { bool($0) } }
    public func canRedo() -> Bool { run(.canRedo, [], false) { bool($0) } }
    public func startUserTransaction() { runVoid(.startUserTransaction) }
    public func commitUserTransaction() { runVoid(.commitUserTransaction) }
    public func rollbackUserTransaction() { runVoid(.rollbackUserTransaction) }
    public func redoUserTransaction() { runVoid(.redoUserTransaction) }
    public func undoUserTransaction() { runVoid(.undoUserTransaction) }
    public func isUserTransactionStarted() -> Bool { run(.isUserTransactionStarted, [], false) { bool($0) } }
    public func setNoUndoPoint() { runVoid(.setNoUndoPoint) }
    public var branch: Int { run(.getJournalBranch, [], 0) { try int($0) } }
    public var isEnabled: Bool {
        get { run(.isJournalEnabled, [], false) { bool($0) } }
        set { /* Java threw: not supported remotely */ }
    }
    /// Java `TcpClientEngine.close()` closed the connection.
    public func close() { connection.close() }

    public func addJournalListener(_ listener: JournalListener) {
        journalListenerLock.lock(); defer { journalListenerLock.unlock() }
        journalListenerList.append(listener)
    }
    public func removeJournalListener(_ listener: JournalListener) {
        journalListenerLock.lock(); defer { journalListenerLock.unlock() }
        journalListenerList = ListenerList.removing(journalListenerList, listener)
    }
    public func journalListeners() -> [JournalListener] {
        journalListenerLock.lock(); defer { journalListenerLock.unlock() }
        return journalListenerList
    }
}
