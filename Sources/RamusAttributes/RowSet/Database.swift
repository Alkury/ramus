// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.database.{Database,AbstractDatabase,
// MemoryDatabase,LoadableDatabase,FileDatabaseFactory}.
//
// Not ported: `H2Database` (a developer test harness bound to a hard-coded H2 path) and
// `JournaledDatabase` (its constructor always threw "Not implementated yes"). The JDBC template
// accessors (`createTemplate`, `getTemplate`, `createConnection`) have no equivalent: the
// in-memory table store lives inside `IEngineImpl`.

import Foundation
import RamusCore

/// Java `Database`: named engines (`name` is ignored by the local implementations).
public protocol Database: AnyObject {
    /// Java `getEngine(String)`.
    func engine(named name: String?) -> Engine
    /// Java `getAccessRules(String)`.
    func accessRules(named name: String?) -> AccessRules
}

/// Java `AbstractDatabase`.
open class AbstractDatabase {
    public init() {}

    /// Java `createPluginFactory(List<PluginProvider>)`.
    open func createPluginFactory(_ providers: [PluginProvider]) -> PluginFactory {
        var plugins: [Plugin] = []
        for suit in providers { plugins.append(contentsOf: suit.plugins()) }
        return PluginFactory(plugins: plugins)
    }
}

/// Java `MemoryDatabase`: builds the standard local engine stack
/// `FileIEngineImpl -> JournaledEngine -> TransactionalEngine` (optionally with a
/// `CachedEngine`) over `SimpleAttributePluginSuit` + every registered provider, and opens
/// `file` (an `.rsf` or a YAML project) if given.
///
/// ```swift
/// RamusAttributes.registerPlugins()            // + other modules' register()
/// let db = try MemoryDatabase(file: url)
/// let engine = db.engine(named: nil)           // a TransactionalEngine (Journaled)
/// ```
open class MemoryDatabase: AbstractDatabase, Database {
    public private(set) var accessor: AccessRules!
    public private(set) var engine: Engine!
    /// Java protected `journaledEngine`.
    public private(set) var journaledEngine: JournaledEngine!
    /// Java private `impl`.
    public private(set) var impl: FileIEngineImpl!
    /// Java `getJournalFactory()`.
    public private(set) var journalFactory: DirectoryJournalFactory!
    public private(set) var pluginFactory: PluginFactory!
    private let cached: Bool
    private let file: URL?

    /// Java `MemoryDatabase(boolean cached)` + `FileDatabaseFactory.createDatabase(File)`.
    /// Java wrapped every failure into a RuntimeException; Swift throws.
    public init(file: URL? = nil, cached: Bool = false) throws {
        self.cached = cached
        self.file = file
        super.init()
        try createEngines()
    }

    /// For subclasses that build the engines themselves (Java `LoadableDatabase` overrides
    /// `createEngines()` with an empty body and calls `super.createEngines()` later).
    public init(deferred file: URL?, cached: Bool = false) {
        self.cached = cached
        self.file = file
        super.init()
    }

    /// Java `createEngines()`.
    open func createEngines() throws {
        var suits: [PluginProvider] = []
        loadSuits(&suits)
        let factory = createPluginFactory(suits)
        pluginFactory = factory
        let impl = try createFileIEngine(factory)
        self.impl = impl
        accessor = impl.accessor
        let persistentFactory = PersistentFactory(prefix: "ramus_", plugins: factory.attributePlugins)
        persistentFactory.rebuild()
        if let file = getFile() {
            if ProjectReader.isProject(file) {
                try impl.openProject(file, ignoreFileVersion: isIgnoreUnregisteredPlugins)
            } else {
                try impl.open(file, ignoreFileVersion: isIgnoreUnregisteredPlugins)
            }
        }
        let jName = journalDirectoryName(impl.tmpPath)
        journalFactory = createJournalFactory(jName)
        journaledEngine = createJournaledEngine(factory, persistentFactory)
        let transactional = SuperEngineFactory.createTransactionalEngine(engine, journal: JournalEngineImpl(engine: journaledEngine),
                                                                         pluginFactory: factory)
        engine = transactional
        engine.setPluginProperty(pluginName: "Core", key: "PluginList", value: factory.plugins)
        engine.setPluginProperty(pluginName: "Core", key: "PluginFactory", value: factory)
    }

    /// Java `loadSuits(List<PluginProvider>)`: `SimpleAttributePluginSuit` first, then
    /// `additionalSuits`, then every provider in `PluginRegistry` not yet present.
    open func loadSuits(_ suits: inout [PluginProvider]) {
        let simple = PluginRegistry.providers.first { $0 is SimpleAttributePluginSuit } ?? SimpleAttributePluginSuit()
        suits.append(simple)
        suits.append(contentsOf: additionalSuits())
        AdditionalPluginLoader.loadAdditionalSuits(&suits)
    }

    private func createJournaledEngine(_ factory: PluginFactory, _ persistentFactory: PersistentFactory) -> JournaledEngine {
        if cached {
            let je = NoInitJournaledEngine(pluginFactory: factory, delegate: impl, rows: persistentFactory.rows,
                                           journalFactory: journalFactory, accessRules: accessor)
            let cachedEngine = CachedEngine(source: je)
            for plugin in factory.plugins { plugin.initialize(engine: cachedEngine, accessRules: accessor) }
            engine = cachedEngine
            return je
        }
        let je = JournaledEngine(pluginFactory: factory, delegate: impl, rows: persistentFactory.rows,
                                 journalFactory: journalFactory, accessRules: accessor)
        engine = je
        return je
    }

    /// Java anonymous `JournaledEngine` with an empty `initPlugins` (plugins are initialized on
    /// the `CachedEngine` instead).
    private final class NoInitJournaledEngine: JournaledEngine {
        override func initializePlugins(_ factory: PluginFactory, accessRules: AccessRules) {}
    }

    /// Java `createJournalFactory(File)`.
    open func createJournalFactory(_ directory: URL?) -> DirectoryJournalFactory {
        DirectoryJournalFactory(directory: directory)
    }

    /// Java `isIrnoreUnregisteredPlugins()` (sic): always false.
    open var isIgnoreUnregisteredPlugins: Bool { false }

    /// Java `createFileIEngine(PluginFactory)`: with a fresh session directory.
    open func createFileIEngine(_ factory: PluginFactory) throws -> FileIEngineImpl {
        FileIEngineImpl(id: 0, pluginFactory: factory, newSession: true)
    }

    /// Java `createNotSessionedFileIEngine(PluginFactory)`.
    open func createNotSessionedFileIEngine(_ factory: PluginFactory) throws -> FileIEngineImpl {
        FileIEngineImpl(id: 0, pluginFactory: factory, sessionPath: nil)
    }

    /// Java `getJournalDirectoryName(String tmp)`: journals live in the session directory.
    open func journalDirectoryName(_ tmp: URL?) -> URL? { tmp }

    /// Java `getFile()`.
    open func getFile() -> URL? { file }

    /// Java `getAdditionalSuits()`.
    open func additionalSuits() -> [PluginProvider] { [] }

    open func accessRules(named name: String?) -> AccessRules { accessor }
    open func engine(named name: String?) -> Engine { engine }
}

/// Java `LoadableDatabase`: opens `file` without a journal directory and with extra suits.
/// Java took a class-name list (`additionalSuits`) for reflection; Swift takes the providers.
open class LoadableDatabase: MemoryDatabase {
    private let extraSuits: [PluginProvider]

    public init(file: URL, additionalSuits: [PluginProvider] = []) throws {
        extraSuits = additionalSuits
        super.init(deferred: file)
        try super.createEngines()
    }

    open override func additionalSuits() -> [PluginProvider] { extraSuits }
    open override func journalDirectoryName(_ tmp: URL?) -> URL? { nil }
    /// Java: empty (the constructor calls `super.createEngines()` itself).
    open override func createEngines() throws {}
}

/// Java `FileDatabaseFactory`.
public enum FileDatabaseFactory {
    /// Java `createDatabase()` / `createDatabase(File)`.
    public static func createDatabase(_ file: URL? = nil) throws -> Database {
        try MemoryDatabase(file: file)
    }
}
