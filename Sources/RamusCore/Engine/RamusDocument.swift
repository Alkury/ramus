// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.MemoryDatabase (engine stack
// construction) and the session-recovery part of com.ramussoft.local.Runner.

import Foundation

/// One open model: builds the same engine stack Java's `MemoryDatabase` builds —
/// `FileIEngineImpl` (storage, `PersistentFactory.rebuild`) -> `JournaledEngine` (plugins
/// initialized) -> optional `CachedEngine` -> `TransactionalEngine` (`SuperEngineFactory`),
/// with plugin properties `"Core"/"PluginList"` and `"Core"/"PluginFactory"` set.
///
/// ```swift
/// let doc = try RamusDocument.open(url: url)          // uses PluginRegistry.providers
/// let engine = doc.engine                              // Engine & Journaled
/// engine.startUserTransaction(); ...; engine.commitUserTransaction()
/// try doc.save()                                       // or save(to:)
/// doc.close()
/// ```
public final class RamusDocument {
    /// The engine to hand to plugins/UI (Java: the proxy from `SuperEngineFactory`).
    public let engine: TransactionalEngine
    public let journaledEngine: JournaledEngine
    /// Present when created with `cached: true`.
    public let cachedEngine: CachedEngine?
    public let storage: FileIEngineImpl
    public let pluginFactory: PluginFactory
    public let journalFactory: DirectoryJournalFactory
    /// Java `getAccessRules`: the storage's `IntegrityAccessorSuit`.
    public var accessRules: AccessRules { storage.accessor }
    /// The file the document was opened from / last saved to.
    public private(set) var url: URL?

    private init(storage: FileIEngineImpl, factory: PluginFactory, journalFactory: DirectoryJournalFactory, cached: Bool,
                 load: ((FileIEngineImpl) throws -> Void)? = nil) rethrows {
        self.storage = storage
        self.pluginFactory = factory
        self.journalFactory = journalFactory
        try load?(storage)
        if cached {
            let j = DeferredPluginJournaledEngine(pluginFactory: factory, delegate: storage, rows: storage.persistentFactory.rows,
                                                  journalFactory: journalFactory, accessRules: storage.accessor)
            let c = CachedEngine(source: j)
            for p in factory.plugins { p.initialize(engine: c, accessRules: storage.accessor) }
            journaledEngine = j
            cachedEngine = c
            engine = SuperEngineFactory.createTransactionalEngine(c, journal: JournalEngineImpl(engine: j), pluginFactory: factory,
                                                                  iEngine: storage)
        } else {
            let j = JournaledEngine(pluginFactory: factory, delegate: storage, rows: storage.persistentFactory.rows,
                                    journalFactory: journalFactory, accessRules: storage.accessor)
            journaledEngine = j
            cachedEngine = nil
            engine = SuperEngineFactory.createTransactionalEngine(j, journal: JournalEngineImpl(engine: j), pluginFactory: factory)
        }
        engine.setPluginProperty(pluginName: "Core", key: "PluginList", value: factory.plugins)
        engine.setPluginProperty(pluginName: "Core", key: "PluginFactory", value: factory)
        url = storage.file
    }

    private static func makeStorage(_ providers: [PluginProvider], session: Bool) -> (FileIEngineImpl, PluginFactory, DirectoryJournalFactory) {
        let factory = PluginFactory(providers: providers)
        let storage = FileIEngineImpl(id: 0, pluginFactory: factory, newSession: session)
        let journals: DirectoryJournalFactory = storage.tmpPath.map { DirectoryJournalFactory(directory: $0) } ?? MemoryJournalFactory()
        return (storage, factory, journals)
    }

    /// An empty model.
    /// - Parameters:
    ///   - providers: plugin providers (default: everything registered in `PluginRegistry`).
    ///   - session: keep streams and journals in a session directory under
    ///     `FileIEngineImpl.sessionsPath` (crash recovery); `false` keeps everything in memory.
    ///   - cached: insert a `CachedEngine` (Java `MemoryDatabase(true)`).
    public static func new(providers: [PluginProvider] = PluginRegistry.providers, session: Bool = true,
                           cached: Bool = false) -> RamusDocument {
        let (s, f, j) = makeStorage(providers, session: session)
        return RamusDocument(storage: s, factory: f, journalFactory: j, cached: cached)
    }

    /// Opens an `.rsf` file, or a YAML project when `FileIEngineImpl.projectFormat` recognizes it.
    public static func open(url: URL, providers: [PluginProvider] = PluginRegistry.providers, ignoreFileVersion: Bool = false,
                            session: Bool = true, cached: Bool = false) throws -> RamusDocument {
        let (s, f, j) = makeStorage(providers, session: session)
        do {
            return try RamusDocument(storage: s, factory: f, journalFactory: j, cached: cached) { storage in
                if let pf = FileIEngineImpl.projectFormat, pf.isProject(url) {
                    try storage.openProject(url, ignoreFileVersion: ignoreFileVersion)
                } else {
                    try storage.open(url, ignoreFileVersion: ignoreFileVersion)
                }
            }
        } catch {
            try? s.close()
            throw error
        }
    }

    /// Saves to `url` (YAML project if the project format recognizes the target, else `.rsf`).
    public func save(to url: URL) throws {
        if let pf = FileIEngineImpl.projectFormat, pf.isProject(url) {
            try storage.saveProject(url)
        } else {
            try storage.saveToFile(url)
        }
        self.url = url
        engine.setPluginProperty(pluginName: "Core", key: "Changed", value: nil)
    }

    /// Saves to the current `url`.
    public func save() throws {
        guard let u = url else { throw RamusRuntimeError("Document has no file yet; use save(to:)") }
        try save(to: u)
    }

    /// `.rsf` bytes of the current model (Java `writeToStream`).
    public func rsfData() throws -> Data { try storage.rsfData() }

    /// Closes journals and the storage. A clean close deletes the session directory (Java
    /// removed it on normal exit); set `storage.clearSessionPath = false` first to keep it for
    /// crash-recovery style tests.
    public func close() {
        guard !closed else { return }
        closed = true
        cachedEngine?.detachFromSource()
        journalFactory.close()
        let keep = !storage.clearSessionPath
        let session = storage.tmpPath
        try? storage.close()
        if !keep, let s = session, FileManager.default.fileExists(atPath: s.path) {
            try? FileManager.default.removeItem(at: s)
        }
    }

    private var closed = false

    /// Removes session directories left behind that are neither locked by a running document
    /// nor recoverable (no journal with content). Returns the removed directories.
    @discardableResult
    public static func purgeStaleSessions() -> [URL] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: FileIEngineImpl.sessionsPath, includingPropertiesForKeys: nil) else { return [] }
        var removed: [URL] = []
        for d in dirs where !FileIEngineImpl.isSessionLocked(d) && !hasJournalData(d) {
            if (try? fm.removeItem(at: d)) != nil { removed.append(d) }
        }
        return removed
    }

    static func hasJournalData(_ d: URL) -> Bool {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: d.path) else { return false }
        return files.contains { f in
            f.hasPrefix("ramus-") && f.hasSuffix(".journal")
                && ((try? fm.attributesOfItem(atPath: d.appendingPathComponent(f).path)[.size] as? Int) ?? 0) > 0
        }
    }

    // MARK: session recovery

    /// Session directories left by a crashed process (not locked, containing journals).
    public static func recoverableSessions() -> [URL] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: FileIEngineImpl.sessionsPath, includingPropertiesForKeys: nil) else { return [] }
        return dirs.filter { !FileIEngineImpl.isSessionLocked($0) && hasJournalData($0) }
    }

    /// Java `Runner` recovery: reopens `source.rms` of the session, replays every branch
    /// journal (complete user transactions only), restores extracted streams.
    /// Returns nil when the journals hold no change.
    public static func recover(session: URL, providers: [PluginProvider] = PluginRegistry.providers,
                               cached: Bool = false) throws -> RamusDocument? {
        let factory = PluginFactory(providers: providers)
        let storage = FileIEngineImpl(id: 0, pluginFactory: factory, sessionPath: session)
        let journals = DirectoryJournalFactory(directory: session)
        let source = session.appendingPathComponent("source.rms")
        let original = FileIEngineImpl.sessionSourceFile(session)
        let doc = try RamusDocument(storage: storage, factory: factory, journalFactory: journals, cached: cached) { s in
            if FileManager.default.fileExists(atPath: source.path) { try s.open(source, ignoreFileVersion: true) }
        }
        let current = doc.journaledEngine.journal
        current.isEnabled = false
        var exist = false
        for journal in journals.loadJournals(engine: doc.journaledEngine) {
            var hadStart = false
            var last: Command?
            while journal.canRedo() {
                guard let c = journal.redo({ cmd in
                    if cmd is StartUserTransactionCommand { hadStart = true }
                    return hadStart
                }) else { break }
                last = c
            }
            if journal.pointer == 0 || last is StopUndoPointCommand { continue }
            exist = true
            if !(last is EndUserTransactionCommand) {
                while journal.canUndo() {
                    if journal.undo() is StartUserTransactionCommand { break }
                }
            }
        }
        guard exist else {
            doc.close()
            return nil
        }
        storage.recoveryStreams()
        doc.engine.setPluginProperty(pluginName: "Core", key: "Changed", value: true)
        doc.engine.setActiveBranch(-1)
        doc.url = original
        return doc
    }
}

/// Java `MemoryDatabase.createJournaledEngine(cached)`: plugins are initialized with the
/// `CachedEngine` instead.
final class DeferredPluginJournaledEngine: JournaledEngine {
    override func initializePlugins(_ factory: PluginFactory, accessRules: AccessRules) {}
}
