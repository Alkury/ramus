// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.server.StorageLogExtension (table ramus_qualifiers_log,
// server/create-log.sql) and the per-session `Log` built in com.ramussoft.server.EngineFactory
// (`createEvent` stamping the user login and an id from sequence qualifiers_log_seq).

import Foundation
import RamusCore

/// Append-only change log of the server ("who changed what"). Persisted as JSON Lines
/// (`fileURL`), newest entries also kept in memory for queries. Thread-safe.
public final class ServerChangeLog: @unchecked Sendable {
    public let fileURL: URL?
    public let maxInMemory: Int
    private let lock = NSLock()
    private var events: [ServerLogEvent] = []   // ascending by id
    private var lastId = 0
    private var handle: FileHandle?
    /// Called (on the caller's thread) for every stored event — e.g. a live log view.
    public var onAppend: ((ServerLogEvent) -> Void)?

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    public init(fileURL: URL?, maxInMemory: Int = 100_000) throws {
        self.fileURL = fileURL
        self.maxInMemory = maxInMemory
        guard let url = fileURL else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            let text = try String(contentsOf: url, encoding: .utf8)
            for line in text.split(separator: "\n") where !line.isEmpty {
                if let e = try? dec.decode(ServerLogEvent.self, from: Data(line.utf8)) {
                    events.append(e)
                    lastId = max(lastId, e.id)
                }
            }
            if events.count > maxInMemory { events.removeFirst(events.count - maxInMemory) }
        } else {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        handle = try FileHandle(forWritingTo: url)
        try handle?.seekToEnd()
    }

    deinit { try? handle?.close() }

    /// Java sequence `qualifiers_log_seq`.
    public func nextId() -> Int {
        lock.lock(); defer { lock.unlock() }
        lastId += 1
        return lastId
    }

    /// Java `StorageLogExtension.store`: events without old and new value are skipped.
    public func append(_ event: ServerLogEvent) {
        guard event.oldValue != nil || event.newValue != nil else { return }
        lock.lock()
        events.append(event)
        if events.count > maxInMemory { events.removeFirst(events.count - maxInMemory) }
        lastId = max(lastId, event.id)
        if let h = handle, var line = try? ServerChangeLog.encoder.encode(event) {
            line.append(0x0A)
            try? h.write(contentsOf: line)
        }
        let cb = onAppend
        lock.unlock()
        cb?(event)
    }

    /// Java `getEvents(int maxSize)`: newest first.
    public func events(limit: Int) -> [ServerLogEvent] {
        lock.lock(); defer { lock.unlock() }
        return Array(events.reversed().prefix(max(0, limit)))
    }

    /// Java `getEvents(String[] keys, Object[] values, int maxSize)`: AND of `key == value` for
    /// the keys `attribute_id`, `element_id`, `qualifier_id` (other keys ignored; no valid key ->
    /// empty list, like Java). Newest first.
    public func events(keys: [String], values: [Int?], limit: Int) -> [ServerLogEvent] {
        let valid: Set<String> = ["attribute_id", "element_id", "qualifier_id"]
        let filters = zip(keys, values).filter { valid.contains($0.0) }
        guard !filters.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        var out: [ServerLogEvent] = []
        for e in events.reversed() where filters.allSatisfy({ e.value(forKey: $0.0) == $0.1 }) {
            out.append(e)
            if out.count >= limit { break }
        }
        return out
    }

    public var count: Int { lock.lock(); defer { lock.unlock() }; return events.count }
}

/// Java `StorageLogExtension` as a `LogExtension` of a session `Log`.
final class ChangeLogStorageExtension: AbstractLogExtension {
    let changeLog: ServerChangeLog
    init(changeLog: ServerChangeLog) { self.changeLog = changeLog }
    override var type: String { "engine-log-storage" }

    override func store(_ event: LogEvent) {
        func int(_ k: String) -> Int? {
            switch event.attribute(k) {
            case let i as Int: return i
            case let n as NSNumber: return n.intValue
            default: return nil
            }
        }
        changeLog.append(ServerLogEvent(id: event.id, time: event.eventTime, type: event.type, user: event.user,
                                        changeType: event.changeType, oldValue: event.oldValue, newValue: event.newValue,
                                        attributeId: int(EngineLogExtension.attributeIdKey),
                                        elementId: int(EngineLogExtension.elementIdKey),
                                        qualifierId: int(EngineLogExtension.qualifierIdKey)))
    }
}

/// The per-session `Log` (Java anonymous subclass in `EngineFactory.createJournaledEngine`).
final class SessionLog: Log {
    let changeLog: ServerChangeLog
    let userLogin: () -> String?

    init(engine: Engine, journaled: Journaled, changeLog: ServerChangeLog, user: @escaping () -> String?) {
        self.changeLog = changeLog
        self.userLogin = user
        super.init(engine: engine, journaled: journaled)
        addExtension(EngineLogExtension(engine: engine, journaled: journaled))
        addExtension(ChangeLogStorageExtension(changeLog: changeLog))
    }

    override func createEvent(type: String, callback: UpdateEventCallback) -> LogEvent {
        callback.createEvent(log: self, id: changeLog.nextId(), timestamp: Date(), type: type,
                             userName: userLogin() ?? "admin", sessionObject: nil)
    }
}
