// Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0.
// Java origin: com.ramussoft.server.EngineFactory (shared ServerIEngineImpl over JDBC, one
// JournaledEngine per session) and com.ramussoft.server.tcp.UserEngineFactory (per-session
// DirectoryJournalFactory in a temp directory + SuperEngineFactory.createTransactionalEngine).
//
// Instead of PostgreSQL/H2 the server keeps the model in the RamusCore storage engine and
// saves it as an .rsf file (periodically and after committed user transactions).

import Foundation
import RamusCore

/// The engine stack of one client session.
public struct SessionEngine {
    /// What the session's RPCs run against (normally a `TransactionalEngine`).
    public let engine: Engine
    /// The session's undo/redo journal.
    public let journal: Journaled
    /// Fresh plugin instances of this session (initialized with `engine`).
    public let pluginFactory: PluginFactory
    /// Whether a user transaction is open (used to decide when to flush log events).
    public let isUserTransactionStarted: () -> Bool
    /// Releases the session (journal files etc.).
    public let close: () -> Void

    public init(engine: Engine, journal: Journaled, pluginFactory: PluginFactory,
                isUserTransactionStarted: @escaping () -> Bool, close: @escaping () -> Void) {
        self.engine = engine
        self.journal = journal
        self.pluginFactory = pluginFactory
        self.isUserTransactionStarted = isUserTransactionStarted
        self.close = close
    }
}

/// Where the shared model lives and how session engines are built. All methods are called on
/// the server's model queue.
public protocol ServerModelStore: AnyObject {
    /// The shared storage (Java `ServerIEngineImpl`).
    var storage: IEngine { get }
    /// Plugin factory of the storage (persistent registry, attribute types, plugin groups).
    var pluginFactory: PluginFactory { get }
    /// Integrity/plugin rules every session is subject to (Java: the `PlugableEngineAccessor`
    /// inside `IEngineImpl.getAccessor()`); `ServerAccessRules` are AND-ed on top.
    func baseAccessRules() -> AccessRules
    /// Builds a session engine stack over `storage` (a `GuardedIEngine` around `self.storage`).
    func makeSessionEngine(storage: IEngine, accessRules: AccessRules, sessionDirectory: URL) throws -> SessionEngine
    /// Writes the model to durable storage.
    func save() throws
    /// The whole model as `.rsf` bytes (backup download).
    func exportModel() throws -> Data
    func close() throws
}

public extension ServerModelStore {
    /// Union of `Plugin.groups` (Java `EngineFactory.checkIfGroupsExists`).
    var pluginGroups: [String] {
        var out: [String] = []
        for p in pluginFactory.plugins { for g in p.groups where !out.contains(g) { out.append(g) } }
        return out
    }
}

/// Production store: an `.rsf` file opened with `FileIEngineImpl`; sessions get a
/// `JournaledEngine` (journal in the session directory) wrapped by `TransactionalEngine`.
///
/// Same stack as `RamusDocument` (Java `MemoryDatabase`), but one `JournaledEngine` per
/// session over the shared storage, as Java's `EngineFactory` did.
public final class RSFModelStore: ServerModelStore {
    public let fileURL: URL
    public let providers: [PluginProvider]
    public let pluginFactory: PluginFactory
    public let engineImpl: FileIEngineImpl
    public var storage: IEngine { engineImpl }
    /// Keep `<file>.bak` with the previous version on each save.
    public var keepBackup = true

    /// Opens `fileURL` (an empty model when the file does not exist yet).
    /// `ignoreFileVersion`: open files that use plugins this build lacks (their tables are kept
    /// verbatim; values of those types can't be read).
    public init(fileURL: URL, providers: [PluginProvider] = PluginRegistry.providers, sessionsDirectory: URL? = nil,
                ignoreFileVersion: Bool = false) throws {
        self.fileURL = fileURL
        self.providers = providers
        self.pluginFactory = PluginFactory(providers: providers)
        let session = (sessionsDirectory ?? FileIEngineImpl.sessionsPath).appendingPathComponent("server-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: session, withIntermediateDirectories: true)
        engineImpl = FileIEngineImpl(id: 0, pluginFactory: pluginFactory, sessionPath: session)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try engineImpl.open(fileURL, ignoreFileVersion: ignoreFileVersion)
        }
        // The storage's own plugins (consulted by its integrity accessor) must be initialized;
        // Java's per-session ServerIEngineImpl shared the session's plugins. This server-side
        // engine (no user rules) also serves server tools.
        let je = JournaledEngine(pluginFactory: pluginFactory, delegate: engineImpl, rows: engineImpl.persistentFactory.rows,
                                 journalFactory: MemoryJournalFactory(), accessRules: engineImpl.accessor)
        serverEngine = SuperEngineFactory.createTransactionalEngine(je, journal: JournalEngineImpl(engine: je),
                                                                    pluginFactory: pluginFactory)
        serverEngine.setPluginProperty(pluginName: "Core", key: "PluginList", value: pluginFactory.plugins)
        serverEngine.setPluginProperty(pluginName: "Core", key: "PluginFactory", value: pluginFactory)
    }

    /// Unrestricted engine over the storage for server-side tools (model queue only).
    public private(set) var serverEngine: TransactionalEngine!

    public func baseAccessRules() -> AccessRules {
        let suit = IntegrityAccessorSuit()
        if engineImpl.accessor.accessors.isEmpty {
            suit.addAccessRules(PlugableEngineAccessor(engine: engineImpl, delegate: IntegrityAccessor(engine: engineImpl),
                                                       pluginFactory: pluginFactory))
        } else {
            suit.addAccessRules(engineImpl.accessor)
        }
        return suit
    }

    public func makeSessionEngine(storage: IEngine, accessRules: AccessRules, sessionDirectory: URL) throws -> SessionEngine {
        let factory = PluginFactory(providers: providers)
        let journalFactory = DirectoryJournalFactory(directory: sessionDirectory)
        let je = JournaledEngine(pluginFactory: factory, delegate: storage, rows: engineImpl.persistentFactory.rows,
                                 journalFactory: journalFactory, accessRules: accessRules)
        let journal = JournalEngineImpl(engine: je)
        let te = SuperEngineFactory.createTransactionalEngine(je, journal: journal, pluginFactory: factory)
        te.setPluginProperty(pluginName: "Core", key: "PluginList", value: factory.plugins)
        te.setPluginProperty(pluginName: "Core", key: "PluginFactory", value: factory)
        return SessionEngine(engine: te, journal: te, pluginFactory: factory,
                             isUserTransactionStarted: { te.isUserTransactionStarted() },
                             close: { journalFactory.close(); factory.clear() })
    }

    public func save() throws {
        let tmp = fileURL.deletingLastPathComponent().appendingPathComponent(".\(fileURL.lastPathComponent).saving")
        try engineImpl.saveToFile(tmp)
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            if keepBackup {
                let bak = fileURL.appendingPathExtension("bak")
                try? fm.removeItem(at: bak)
                try? fm.copyItem(at: fileURL, to: bak)
            }
            _ = try fm.replaceItemAt(fileURL, withItemAt: tmp)
        } else {
            try fm.moveItem(at: tmp, to: fileURL)
        }
    }

    public func exportModel() throws -> Data { try engineImpl.rsfData() }

    public func close() throws { try engineImpl.close() }
}
