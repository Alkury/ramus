// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.{Plugin,AbstractPlugin,
// PluginProvider,PluginFactory,AdditionalPluginLoader}.

import Foundation

/// Java `Plugin`: a module extension bound to one engine. Plugin instances are stateful
/// (they keep the engine from `initialize`), so a `PluginProvider` creates fresh instances
/// per engine. Subclass `AbstractPlugin` instead of conforming directly.
public protocol Plugin: AnyObject {
    /// Java `getName()` — plugin name, e.g. `"Core"`, `"IDEF0"`; also the
    /// `AttributeType.pluginName` of attribute plugins.
    var name: String { get }
    /// Java `getElementDeleteStatus(long qualifierId, long attributeId, IEngine)` — asked
    /// before removing an attribute from a qualifier.
    func elementDeleteStatus(qualifierId: Int, attributeId: Int, engine: IEngine) -> DeleteStatus?
    /// Java `getAttributeDeleteStatus(long, IEngine)`.
    func attributeDeleteStatus(attributeId: Int, engine: IEngine) -> DeleteStatus?
    /// Java `canDeleteElements(long[], IEngine)`.
    func canDeleteElements(_ elementIds: [Int], engine: IEngine) -> Bool
    /// Java `getQualifierDeleteStatus(long, IEngine)`.
    func qualifierDeleteStatus(qualifierId: Int, engine: IEngine) -> DeleteStatus?
    /// Java `init(Engine, AccessRules)` (renamed: `init` is a Swift keyword).
    func initialize(engine: Engine, accessRules: AccessRules)
    /// Java `getRequiredPlugins()`.
    var requiredPlugins: [String] { get }
    /// Java `getSequences()` — sequence names the plugin uses (saved with the file).
    var sequences: [String] { get }
    /// Java `getElementsDeleteStatus(long[], IEngine)`.
    func elementsDeleteStatus(elementIds: [Int], engine: IEngine) -> DeleteStatus?
    /// Java `replaceElements(Engine, Element[], Element)`.
    func replaceElements(engine: Engine, oldElements: [Element], newElement: Element)
    /// Java `getFunctionalInterface()`: a protocol type (e.g. `ReportQuery.self`) that the
    /// application engine should expose; nil if none.
    var functionalInterface: Any.Type? { get }
    /// Java `createFunctionalInterfaceObject(Engine, IEngine)`.
    func createFunctionalInterfaceObject(engine: Engine, iEngine: IEngine) -> Any?
    /// Java `isCriticatToOpenFile()` (sic): file can't be opened without this plugin.
    var isCriticalToOpenFile: Bool { get }
    /// Java `getGroups()`.
    var groups: [String] { get }
}

/// Java `AbstractPlugin`: neutral defaults; keeps `engine` and `rules` from `initialize`.
/// Subclasses must override `name`.
open class AbstractPlugin: Plugin {
    /// Set by `initialize` (Java protected `engine`). Strong like Java; the engine stack and its
    /// plugins live and die together (call `PluginFactory.clear()` on close to break the cycle).
    public var engine: Engine!
    /// Java protected `rules`.
    public var rules: AccessRules!

    public init() {}

    open var name: String { preconditionFailure("\(type(of: self)).name is abstract") }
    open func elementDeleteStatus(qualifierId: Int, attributeId: Int, engine: IEngine) -> DeleteStatus? { nil }
    open func attributeDeleteStatus(attributeId: Int, engine: IEngine) -> DeleteStatus? { nil }
    open func canDeleteElements(_ elementIds: [Int], engine: IEngine) -> Bool { true }
    open func qualifierDeleteStatus(qualifierId: Int, engine: IEngine) -> DeleteStatus? { nil }
    open func initialize(engine: Engine, accessRules: AccessRules) {
        self.engine = engine
        self.rules = accessRules
    }
    open var requiredPlugins: [String] { [] }
    open var sequences: [String] { [] }
    open func elementsDeleteStatus(elementIds: [Int], engine: IEngine) -> DeleteStatus? { nil }
    open func replaceElements(engine: Engine, oldElements: [Element], newElement: Element) {}
    open var functionalInterface: Any.Type? { nil }
    open func createFunctionalInterfaceObject(engine: Engine, iEngine: IEngine) -> Any? { nil }
    open var isCriticalToOpenFile: Bool { true }
    open var groups: [String] { [] }
}

/// Java `PluginProvider` ("suit"): supplies a module's plugins.
public protocol PluginProvider: AnyObject {
    /// Java `getPlugins()`. Must return **new** plugin instances on every call (each engine
    /// initializes its own instances).
    func plugins() -> [Plugin]
}

/// Java `PluginFactory`: indexes plugins of one engine stack; resolves attribute plugins and
/// converters by `AttributeType`; owns the `PersistentRegistry` of all their persistents.
public final class PluginFactory {
    public private(set) var plugins: [Plugin]
    public private(set) var attributePlugins: [AttributePlugin] = []
    private var byType: [AttributeType: AttributePlugin] = [:]
    private var converters: [AttributeType: AttributeConverter] = [:]
    private var types: [AttributeType] = []
    private var systemTypes: [AttributeType] = []
    /// All persistent classes of all attribute plugins (validated on construction).
    public let persistentRegistry = PersistentRegistry()

    /// Java `PluginFactory(List<Plugin>)`.
    public init(plugins: [Plugin]) {
        self.plugins = plugins
        for plugin in plugins {
            guard let ap = plugin as? AttributePlugin else { continue }
            attributePlugins.append(ap)
            let t = AttributeType(pluginName: ap.name, typeName: ap.typeName, isComparable: ap.isComparable,
                                  isLight: ap.isLight, isHistorySupport: ap.isHistorySupport)
            byType[t] = ap
            converters[t] = ap.attributeConverter
            if ap.isSystem { systemTypes.append(t) } else { types.append(t) }
            for p in ap.persistents { persistentRegistry.register(p) }
        }
    }

    /// Convenience: `PluginFactory(providers: PluginRegistry.providers)`.
    public convenience init(providers: [PluginProvider]) {
        self.init(plugins: providers.flatMap { $0.plugins() })
    }

    /// Java `getAttributeConverter(AttributeType)`. Traps for an unregistered type (Java NPE);
    /// use `attributePlugin(for:)` first if the type may be unknown.
    public func attributeConverter(for type: AttributeType) -> AttributeConverter {
        guard let c = converters[type] else { preconditionFailure("No attribute plugin registered for \(type)") }
        return c
    }

    /// Java `getAttributePlugin(AttributeType)`.
    public func attributePlugin(for type: AttributeType) -> AttributePlugin? { byType[type] }

    /// Java `getAttributeTypes()`.
    public func attributeTypes() -> [AttributeType] { types }
    /// Java `getSystemAttributeTypes()`.
    public func systemAttributeTypes() -> [AttributeType] { systemTypes }

    /// First plugin with `name` (non-attribute plugins included).
    public func plugin(named name: String) -> Plugin? { plugins.first { $0.name == name } }

    /// Java `clear()`: drops all references (breaks plugin <-> engine cycles on close).
    public func clear() {
        plugins = []
        attributePlugins = []
        byType = [:]
        converters = [:]
        types = []
        systemTypes = []
    }
}

/// Java `ServiceLoader` replacement: explicit, process-wide registration done at app start
/// (each module exposes e.g. `RamusIDEF0.register()` which calls `PluginRegistry.register`).
/// Thread-safe.
public enum PluginRegistry {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var registered: [PluginProvider] = []

    /// Registers a provider once (same instance or same class registered twice is ignored).
    public static func register(_ provider: PluginProvider) {
        lock.lock(); defer { lock.unlock() }
        if registered.contains(where: { $0 === provider || type(of: $0) == type(of: provider) }) { return }
        registered.append(provider)
    }

    /// Providers in registration order.
    public static var providers: [PluginProvider] {
        lock.lock(); defer { lock.unlock() }
        return registered
    }

    /// Fresh plugin instances from every registered provider.
    public static func makePlugins() -> [Plugin] { providers.flatMap { $0.plugins() } }

    /// For tests.
    public static func removeAll() {
        lock.lock(); defer { lock.unlock() }
        registered.removeAll()
    }
}

/// Generic `ServiceLoader` replacement for other provider kinds (GUI plugin providers,
/// report connection providers, element load filters, ...).
public enum ServiceRegistry {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var services: [ObjectIdentifier: [Any]] = [:]

    /// `ServiceRegistry.register(MyGUIProvider(), as: GUIPluginProvider.self)`.
    public static func register<T>(_ service: T, as type: T.Type) {
        lock.lock(); defer { lock.unlock() }
        services[ObjectIdentifier(type), default: []].append(service)
    }

    /// Java `ServiceLoader.load(T.class)` iteration.
    public static func services<T>(of type: T.Type) -> [T] {
        lock.lock(); defer { lock.unlock() }
        return (services[ObjectIdentifier(type)] ?? []).compactMap { $0 as? T }
    }

    public static func removeAll<T>(of type: T.Type) {
        lock.lock(); defer { lock.unlock() }
        services[ObjectIdentifier(type)] = nil
    }
}

/// Java `AdditionalPluginLoader`.
public enum AdditionalPluginLoader {
    /// Java `loadAdditionalSuits(List<PluginProvider>)`: appends all registered providers
    /// not already in `providers`.
    public static func loadAdditionalSuits(_ providers: inout [PluginProvider]) {
        for p in PluginRegistry.providers where !providers.contains(where: { $0 === p }) {
            providers.append(p)
        }
    }

    /// Java `loadProviders(Class)`.
    public static func loadProviders<T>(_ type: T.Type) -> [T] { ServiceRegistry.services(of: type) }
}
