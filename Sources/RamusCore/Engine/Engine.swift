// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.Engine.

import Foundation

/// High-level engine contract (Java `Engine extends IEngine`): typed attribute values via
/// plugin converters, listeners, plugin properties, property files and streams.
///
/// The engine that the application hands around is usually a `TransactionalEngine`
/// (Java: dynamic proxy from `SuperEngineFactory`) which also conforms to `Journaled`:
/// use `engine as? Journaled` where Java wrote `(Journaled) engine`, and
/// `engine.functionalInterface(SomeProtocol.self)` where Java cast to a plugin's
/// functional interface.
public protocol Engine: IEngine {
    // MARK: Typed values
    /// Java `getElements(Qualifier, List<Attribute>)`: element -> values (same order as `attributes`).
    func elements(qualifier: Qualifier, attributes: [Attribute]) -> [Element: [Any?]]
    /// Java `getAttribute(Element, Attribute)`; `element == nil` -> attribute property value.
    func attributeValue(element: Element?, attribute: Attribute) -> Any?
    /// Java `setAttribute(Element, Attribute, Object)`.
    func setAttributeValue(element: Element?, attribute: Attribute, value: Any?)
    /// Java `toUserValue(Attribute, Element, Object)`: human-readable form of a value.
    func toUserValue(attribute: Attribute, element: Element?, value: Any?) -> Any?
    /// Java `findElements(long, Attribute, Object)`.
    func findElements(qualifierId: Int, attribute: Attribute, value: Any?) -> [Element]
    /// Java `replaceElements(Element[], Element)`: re-point references from `oldElements` to `newElement`.
    func replaceElements(_ oldElements: [Element], with newElement: Element)

    // MARK: Listeners (qualifier nil == "all qualifiers")
    func addAttributeListener(_ listener: AttributeListener)
    func removeAttributeListener(_ listener: AttributeListener)
    /// Java `getAttributeListeners()`.
    func attributeListeners() -> [AttributeListener]
    func addElementListener(_ listener: ElementListener, qualifier: Qualifier?)
    func removeElementListener(_ listener: ElementListener, qualifier: Qualifier?)
    /// Java `getElementListeners(Qualifier)`.
    func elementListeners(qualifier: Qualifier?) -> [ElementListener]
    func addQualifierListener(_ listener: QualifierListener)
    func removeQualifierListener(_ listener: QualifierListener)
    /// Java `getQualifierListeners()`.
    func qualifierListeners() -> [QualifierListener]
    func addElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?)
    func removeElementAttributeListener(_ listener: ElementAttributeListener, qualifier: Qualifier?)
    /// Java `getElementAttributeListeners(long)`; `qualifierId == -1` -> the "all" list.
    func elementAttributeListeners(qualifierId: Int) -> [ElementAttributeListener]
    func addStreamListener(_ listener: StreamListener)
    func removeStreamListener(_ listener: StreamListener)
    /// Java `getStreamListeners()`.
    func streamListeners() -> [StreamListener]
    func addFormulaListener(_ listener: FormulaListener)
    func removeFormulaListener(_ listener: FormulaListener)
    /// Java `getFormulaListeners()`.
    func formulaListeners() -> [FormulaListener]
    func addBranchListener(_ listener: BranchListener)
    func removeBranchListener(_ listener: BranchListener)
    /// Java `getBranchListeners()`.
    func branchListeners() -> [BranchListener]

    // MARK: Plugin properties (in-memory, per engine; keyed "/plugin/key")
    /// Java `setPluginProperty(String, String, Object)`; `nil` removes.
    func setPluginProperty(pluginName: String, key: String, value: Any?)
    /// Java `getPluginProperty(String, String)`.
    func pluginProperty(pluginName: String, key: String) -> Any?

    // MARK: Streams & properties
    /// Java `getProperties(String)`: Java XML properties stored in stream `path` (empty if none).
    func properties(path: String) -> [String: String]
    /// Java `setProperties(String, Properties)`.
    func setProperties(path: String, _ properties: [String: String])
    /// Java `getOutputStream(String)`: buffer written to the stream on `close()`. Not journaled.
    func outputStream(path: String) -> EngineOutputStream
    /// Java `getInputStream(String)`; nil if the stream does not exist.
    func inputStream(path: String) -> InputStream?
    /// Java `setUndoableStream(String, byte[])`: like `setStream` but journaled (undoable).
    func setUndoableStream(path: String, data: Data?)

    // MARK: Composition
    /// Java `getDeligate()`: the wrapped low-level engine, if any.
    var delegate: IEngine? { get }
    /// Replaces Java's `getAllImplementationClasseNames()` + proxy casting: returns the object
    /// implementing a plugin functional interface (`Plugin.functionalInterface`), or `self`
    /// if the engine itself conforms. Use the generic `functionalInterface(_:)` helper.
    func functionalInterface(ofType type: Any.Type) -> Any?
}

public extension Engine {
    /// `engine.functionalInterface(ReportQuery.self)` == Java `(ReportQuery) engine`.
    func functionalInterface<T>(_ type: T.Type) -> T? {
        functionalInterface(ofType: type) as? T
    }

    /// Convenience: the `Journaled` facet (Java `(Journaled) engine`).
    var journaled: Journaled? { self as? Journaled }
}

/// Java's anonymous `ByteArrayOutputStream` returned by `AbstractEngine.getOutputStream`:
/// collects bytes and stores them with `setStream` once on `close()`.
public final class EngineOutputStream {
    public private(set) var data = Data()
    private var closed = false
    private let commit: (Data) -> Void

    public init(commit: @escaping (Data) -> Void) { self.commit = commit }

    public func write(_ bytes: Data) { data.append(bytes) }
    public func write(_ string: String) { data.append(contentsOf: Array(string.utf8)) }

    /// Writes the collected bytes to the engine (only the first call has an effect).
    public func close() {
        if !closed {
            closed = true
            commit(data)
        }
    }
}
