// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.{AbstractFilePlugin,
// FilePlugin,HTMLTextPlugin,HTMLPage}.
//
// File-like attributes keep their bytes in an engine stream
// `/elements/<elementId>/<attributeId>/Core/<fileName>` instead of a table.

import Foundation
import RamusCore

/// Java `AbstractFilePlugin`: value bytes live in the stream `filePath(elementId:attributeId:)`.
open class AbstractFilePlugin: AbstractAttributePlugin {
    final class Converter: AbstractAttributeConverter {
        let plugin: AbstractFilePlugin
        init(_ plugin: AbstractFilePlugin) { self.plugin = plugin }

        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            plugin.toObject(persistents, elementId: elementId, attributeId: attributeId, engine: engine)
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            plugin.toPersistents(object as? Data, elementId: elementId, attributeId: attributeId, engine: engine)
            return []
        }
    }

    open override var attributeConverter: AttributeConverter { Converter(self) }

    /// Java protected `toObject(List<Persistent>[], long, long, IEngine)`: the stream bytes.
    open func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Data? {
        engine.stream(path: filePath(elementId: elementId, attributeId: attributeId))
    }

    /// Java `getFilePath(long elementId, long attributeId)`.
    open func filePath(elementId: Int, attributeId: Int) -> String {
        "/elements/\(elementId)/\(attributeId)/Core/" + fileName
    }

    /// Java abstract `getFileName()`.
    open var fileName: String { preconditionFailure("\(type(of: self)).fileName is abstract") }

    /// Java protected `toPersistens(byte[], long, long, IEngine)`: writes or deletes the stream.
    open func toPersistents(_ object: Data?, elementId: Int, attributeId: Int, engine: IEngine) {
        let path = filePath(elementId: elementId, attributeId: attributeId)
        if let object = object {
            engine.setStream(path: path, data: object)
        } else {
            engine.deleteStream(path: path)
        }
    }

    open override var isComparable: Bool { false }
    open override var isSystem: Bool { false }
    open override var name: String { "Core" }
}

/// Java `FilePlugin` — "Core.File": value `FilePersistent` (metadata row) whose `data` holds the
/// file bytes (stream `.../Core/file`).
open class FilePlugin: AbstractFilePlugin {
    /// Java `PLUGIN_NAME` — plugin-property key under which the plugin registers itself.
    public static let PLUGIN_NAME = "Plugin.Core.File"

    final class FileConverter: AbstractAttributeConverter {
        let plugin: FilePlugin
        init(_ plugin: FilePlugin) { self.plugin = plugin }

        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            guard let p = persistents.first?.first as? FilePersistent else { return nil }
            p.data = plugin.toObject(persistents, elementId: elementId, attributeId: attributeId, engine: engine)
            return p
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            var res: [Persistent] = []
            if let p = object as? FilePersistent {
                res.append(p)
                plugin.toPersistents(p.data, elementId: elementId, attributeId: attributeId, engine: engine)
            } else {
                plugin.toPersistents(nil, elementId: elementId, attributeId: attributeId, engine: engine)
            }
            return [res]
        }
    }

    open override var attributePersistents: [Persistent.Type] { [FilePersistent.self] }
    open override var attributeConverter: AttributeConverter { FileConverter(self) }
    open override var typeName: String { "File" }
    open override var isSystem: Bool { false }
    open override var isComparable: Bool { false }
    open override var isLight: Bool { false }
    open override var name: String { "Core" }
    open override var fileName: String { "file" }
    open override var isHistorySupport: Bool { true }

    open override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        engine.setPluginProperty(pluginName: name, key: FilePlugin.PLUGIN_NAME, value: self)
    }
}

/// Java `HTMLPage`: value of "Core.HTMLText" — HTML bytes and the stream path they live at.
/// Equality: `data` + `path` (Java override); `isEmpty` is a transient flag.
public final class HTMLPage: Hashable, CustomStringConvertible {
    public var path: String?
    public var data: Data?
    /// Java transient `empty`.
    public var isEmpty: Bool = false

    /// Java `HTMLPage(byte[] data, String path)`.
    public init(data: Data?, path: String?) {
        self.data = data
        self.path = path
    }

    public static func == (lhs: HTMLPage, rhs: HTMLPage) -> Bool {
        lhs === rhs || (lhs.data == rhs.data && lhs.path == rhs.path)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(data)
        hasher.combine(path)
    }

    /// Java `toString()`: `new String(data)` (platform charset; UTF-8 on macOS).
    public var description: String {
        if let d = data { return String(decoding: d, as: UTF8.self) }
        return "HTMLPage@\(ObjectIdentifier(self).hashValue)"
    }
}

/// Java `HTMLTextPlugin` — "Core.HTMLText": value `HTMLPage` (stream `.../Core/index.html`).
open class HTMLTextPlugin: AbstractFilePlugin {
    final class HTMLConverter: AbstractAttributeConverter {
        let plugin: HTMLTextPlugin
        init(_ plugin: HTMLTextPlugin) { self.plugin = plugin }

        override func toObject(_ persistents: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
            guard let bs = plugin.toObject(persistents, elementId: elementId, attributeId: attributeId, engine: engine) else {
                return nil
            }
            return HTMLPage(data: bs, path: plugin.filePath(elementId: elementId, attributeId: attributeId))
        }

        override func toPersistents(_ object: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
            if let page = object as? HTMLPage {
                plugin.toPersistents(page.data, elementId: elementId, attributeId: attributeId, engine: engine)
            } else {
                plugin.toPersistents(nil, elementId: elementId, attributeId: attributeId, engine: engine)
            }
            return []
        }
    }

    open override var attributeConverter: AttributeConverter { HTMLConverter(self) }
    open override var typeName: String { "HTMLText" }
    open override var fileName: String { "index.html" }
    open override var isLight: Bool { false }
    open override var isHistorySupport: Bool { true }
}
