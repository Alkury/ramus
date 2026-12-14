// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.format.ProjectReader (and the
// version check of FileIEngineImpl.openProject / checkProjectVersion).
//
// Loads a YAML project tree (see ProjectWriter) into an empty storage engine, keeping
// every numeric id (they are decoded from the stable ids).

import Foundation

/// Storage operations the reader needs beyond `IEngine` (Java called them on `IEngineImpl`
/// directly). `IEngineImpl` should conform; for any other engine the reader falls back
/// to plain `IEngine` calls (see `ProjectReader`).
public protocol ProjectReaderEngine: IEngine {
    /// Java `IEngineImpl.setSequenceValue(String, long)`: the next `nextValue(sequence:)`
    /// returns `value`.
    func setSequenceValue(_ sequence: String, _ value: Int)
    /// Java `IEngineImpl.createAttribute(long, AttributeType, boolean system)`.
    func createAttribute(id: Int, type: AttributeType, system: Bool) -> Attribute
    /// Java `IEngineImpl.setElementName(long, String)` (the cached element name column).
    func setElementName(elementId: Int, name: String)
}

public final class ProjectReader {
    private let engine: IEngine
    private let codec: PersistentCodec
    private let factory: PluginFactory
    private var attributes: [String: Attribute] = [:]
    private var deferredProperties: [(String, YamlValue)] = []
    private var links = Set<String>()
    /// Messages Java printed to `System.err` (unknown attribute refs ...).
    public private(set) var warnings: [String] = []

    public init(engine: IEngine, pluginFactory: PluginFactory) {
        self.engine = engine
        self.factory = pluginFactory
        self.codec = PersistentCodec(engine: engine)
    }

    // MARK: static helpers

    /// Java `readProject(File)`: the parsed `project.ramus`.
    public static func readProject(_ url: URL) throws -> YamlMap {
        try readDocument(directoryOf(url).appendingPathComponent(ProjectWriter.projectFile))
    }

    /// Java `isProject(File)`: a directory holding `project.ramus` (or that file itself).
    public static func isProject(_ url: URL) -> Bool {
        let dir = directoryOf(url)
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir) && isDir.boolValue
            && ProjectWriter.isFile(dir.appendingPathComponent(ProjectWriter.projectFile))
    }

    /// Java `directoryOf(File)`.
    public static func directoryOf(_ url: URL) -> URL {
        url.lastPathComponent == ProjectWriter.projectFile ? url.deletingLastPathComponent() : url
    }

    /// Java `FileIEngineImpl.checkProjectVersion`: refuses projects that need a newer
    /// application or a plugin this build lacks.
    public static func checkProjectVersion(_ project: YamlMap, plugins: [Plugin],
                                           applicationVersion: String = Metadata.applicationVersion) throws {
        if let minimum = project["minimum-version"]?.javaString,
           FileIEngineImpl.isOlderVersion(minimum, applicationVersion) {
            throw FileMinimumVersionError(requiredVersion: minimum)
        }
        guard let required = project["plugins"]?.listValue else { return }
        let names = plugins.map { p -> String in
            if let ap = p as? AttributePlugin { return "Attribute." + ap.name + "." + ap.typeName }
            return p.name
        }
        for r in required {
            let name = r.javaString ?? "null"
            if !names.contains(name) { throw FileVersionError(missingPlugin: name) }
        }
    }

    // MARK: reading

    /// Java `read(File directory)`.
    public func read(from directory: URL) throws {
        let project = try ProjectReader.readProject(directory)
        try checkSchema(project)
        readSequences(project)

        try readAttributes(directory)

        var deferred: [DeferredValues] = []
        let qualifiers = directory.appendingPathComponent(ProjectWriter.qualifiersDir)
        if let files = try? FileManager.default.contentsOfDirectory(atPath: qualifiers.path) {
            for name in files.sorted(by: JavaChars.less) where name.hasSuffix(".yaml") {
                deferred.append(try readQualifier(qualifiers.appendingPathComponent(name)))
            }
        }

        for (ref, value) in deferredProperties { try applyProperty(ref, value) }
        for values in deferred { try values.apply(self) }

        try readStreams(directory, ProjectWriter.streamsFile)
        try readStreams(directory, ProjectWriter.localDir + "/" + ProjectWriter.streamsFile)
    }

    private func checkSchema(_ project: YamlMap) throws {
        guard let version = project["schema"]?.numberAsInt else {
            throw FormatError.io("No schema field in \(ProjectWriter.projectFile)")
        }
        if version != ProjectWriter.schemaVersion {
            throw FormatError.io("Format version \(version) is not supported, expected \(ProjectWriter.schemaVersion)")
        }
    }

    private func readSequences(_ project: YamlMap) {
        guard let sequences = project["sequences"]?.mapValue else { return }
        for (name, value) in sequences.entries {
            guard let v = value.numberAsInt else { continue }
            if let e = engine as? ProjectReaderEngine {
                e.setSequenceValue(name, v)
            } else {
                // Fallback: advance the counter until the next value is `v`.
                var guardCount = 0
                while engine.nextValue(sequence: name) < v - 1 && guardCount < 10_000_000 { guardCount += 1 }
            }
        }
    }

    private func readAttributes(_ directory: URL) throws {
        let document = try ProjectReader.readDocument(directory.appendingPathComponent(ProjectWriter.attributesFile))
        guard let rows = document["attributes"]?.listValue else { return }
        for row in rows {
            guard let map = row.mapValue else { throw FormatError.invalid("Expected a map in attributes, not \(row)") }
            let ref = text(map, "ref") ?? "null"
            let id = try StableIds.toNumericId(PersistentCodec.attribute, text(map, "id") ?? "")
            let system = map["system"]?.boolValue == true
            let type = try ProjectReader.parseType(text(map, "type"), comparable: map["comparable"]?.boolValue == true)

            let attribute: Attribute
            if let e = engine as? ProjectReaderEngine {
                attribute = e.createAttribute(id: id, type: type, system: system)
            } else {
                attribute = engine.createAttribute(id: id, type: type)
                attribute.isSystem = system
            }
            attribute.name = text(map, "name") ?? ""
            engine.updateAttribute(attribute)
            attributes[ref] = attribute

            if let p = map["properties"], !p.isNull { deferredProperties.append((ref, p)) }
        }
    }

    private func readQualifier(_ file: URL) throws -> DeferredValues {
        let document = try ProjectReader.readDocument(file)
        let id = try StableIds.toNumericId(PersistentCodec.qualifier, text(document, "id") ?? "")
        let system = document["system"]?.boolValue == true

        let qualifier = system ? engine.createSystemQualifier(id: id) : engine.createQualifier(id: id)
        qualifier.name = text(document, "name") ?? ""
        qualifier.attributes = resolve(document["attributes"]?.listValue)
        qualifier.systemAttributes = resolve(document["system-attributes"]?.listValue)
        if let nameAttribute = text(document, "name-attribute"), let forName = attributes[nameAttribute] {
            qualifier.attributeForName = forName.id
        }
        engine.updateQualifier(qualifier)
        return try readElements(qualifier, document["elements"]?.listValue)
    }

    private func readElements(_ qualifier: Qualifier, _ rows: [YamlValue]?) throws -> DeferredValues {
        let deferred = DeferredValues()
        guard let rows = rows else { return deferred }
        for row in rows {
            guard let map = row.mapValue else { throw FormatError.invalid("Expected a map in elements, not \(row)") }
            let id = try StableIds.toNumericId(PersistentCodec.element, text(map, "id") ?? "")
            let element = engine.createElement(qualifierId: qualifier.id, elementId: id)
            if let name = text(map, "name"), !name.isEmpty {
                (engine as? ProjectReaderEngine)?.setElementName(elementId: id, name: name)
            }
            if let values = map["values"]?.mapValue { deferred.add(element, values) }
        }
        return deferred
    }

    private final class DeferredValues {
        var items: [(Element, YamlMap)] = []
        func add(_ element: Element, _ values: YamlMap) { items.append((element, values)) }
        func apply(_ reader: ProjectReader) throws {
            for (element, values) in items {
                for (ref, value) in values.entries { try reader.applyValue(element, ref, value) }
            }
        }
    }

    private func applyProperty(_ ref: String, _ value: YamlValue) throws {
        guard let attribute = attributes[ref],
              let plugin = factory.attributePlugin(for: attribute.attributeType) else { return }
        try apply(attribute, plugin.attributePropertyPersistents, value, elementId: -1)
    }

    private func applyValue(_ element: Element, _ ref: String, _ value: YamlValue) throws {
        guard let attribute = attributes[ref] else {
            warnings.append("Skipped a value of the unknown attribute \"\(ref)\" of element \(element.id)")
            return
        }
        guard let plugin = factory.attributePlugin(for: attribute.attributeType) else { return }
        try apply(attribute, plugin.attributePersistents, value, elementId: element.id)
    }

    private func apply(_ attribute: Attribute, _ classes: [Persistent.Type], _ value: YamlValue,
                       elementId: Int) throws {
        if classes.isEmpty { return }
        let elementList = elementId >= 0 && attribute.attributeType.description == "Core.ElementList"
        let tables = ProjectReader.asTables(value, classes.count)
        for i in 0..<classes.count where i < tables.count {
            let transaction = Transaction()
            for row in tables[i] {
                let persistent: Persistent
                do {
                    persistent = try codec.fromValue(classes[i], row)
                } catch {
                    throw FormatError.invalid("Attribute \"\(attribute.name)\" of type \(attribute.attributeType) (table \(i + 1) of \(classes.count)): \(error.localizedDescription)")
                }
                persistent.valueBranchId = 0
                if elementList && !isNewLink(attribute, persistent) { continue }
                transaction.save.append(persistent)
            }
            if !transaction.save.isEmpty {
                engine.setBinaryAttribute(elementId: elementId, attributeId: attribute.id, transaction: transaction)
            }
        }
    }

    private func isNewLink(_ attribute: Attribute, _ p: Persistent) -> Bool {
        let first = ProjectReader.javaObjectString(p.value(forField: "element1Id"))
        let second = ProjectReader.javaObjectString(p.value(forField: "element2Id"))
        return links.insert("\(attribute.id):\(first):\(second)").inserted
    }

    private static func javaObjectString(_ v: PersistentValue) -> String {
        v.isNull ? "null" : v.description
    }

    private static func asTables(_ value: YamlValue, _ tableCount: Int) -> [[YamlValue]] {
        if tableCount == 1 {
            if case .list(let l) = value { return [l] }
            return [[value]]
        }
        guard case .list(let l) = value else { return [] }
        return l.map { if case .list(let t) = $0 { return t } else { return [$0] } }
    }

    private func resolve(_ refs: [YamlValue]?) -> [Attribute] {
        var result: [Attribute] = []
        for ref in refs ?? [] {
            let key = ref.javaString ?? "null"
            if let a = attributes[key] { result.append(a) } else {
                warnings.append("No attribute \"\(key)\", mentioned by a qualifier")
            }
        }
        return result
    }

    private func readStreams(_ directory: URL, _ manifestPath: String) throws {
        let manifest = directory.appendingPathComponent(manifestPath)
        guard ProjectWriter.isFile(manifest) else { return }
        let document = try ProjectReader.readDocument(manifest)

        for row in ProjectReader.list(document, "properties") {
            guard let map = row.mapValue else { continue }
            if let data = ProjectReader.readBytes(directory, text(map, "file")) {
                engine.setStream(path: ProjectWriter.propertiesPrefix + (text(map, "path") ?? "null"), data: data)
            }
        }
        for row in ProjectReader.list(document, "attachments") {
            guard let map = row.mapValue, let attribute = attributes[text(map, "attribute") ?? "null"] else { continue }
            let elementId = try StableIds.toNumericId(PersistentCodec.element, text(map, "element") ?? "")
            if let data = ProjectReader.readBytes(directory, text(map, "file")) {
                engine.setStream(path: ProjectWriter.elementsPrefix + "\(elementId)/\(attribute.id)/" + (text(map, "name") ?? "null"),
                                 data: data)
            }
        }
        for key in ["other", "streams"] {
            for row in ProjectReader.list(document, key) {
                guard let map = row.mapValue else { continue }
                if let data = ProjectReader.readBytes(directory, text(map, "file")) {
                    engine.setStream(path: text(map, "path") ?? "null", data: data)
                }
            }
        }
    }

    private static func list(_ document: YamlMap, _ key: String) -> [YamlValue] {
        document[key]?.listValue ?? []
    }

    private static func readBytes(_ directory: URL, _ path: String?) -> Data? {
        guard let path = path else { return nil }
        let file = directory.appendingPathComponent(path)
        guard ProjectWriter.isFile(file) else { return nil }
        return try? Data(contentsOf: file)
    }

    static func parseType(_ value: String?, comparable: Bool) throws -> AttributeType {
        guard let value = value, let dot = value.firstIndex(of: "."), dot != value.startIndex else {
            throw FormatError.io("Expected a type spelled \"Plugin.Type\", not \"\(value ?? "null")\"")
        }
        return AttributeType(pluginName: String(value[..<dot]), typeName: String(value[value.index(after: dot)...]),
                             isComparable: comparable)
    }

    private func text(_ map: YamlMap, _ key: String) -> String? {
        map[key]?.javaString
    }

    static func readDocument(_ file: URL) throws -> YamlMap {
        guard ProjectWriter.isFile(file) else { throw FormatError.io("Not found: \(file.path)") }
        let data: Data
        do { data = try Data(contentsOf: file) } catch { throw FormatError.io("Can not read \(file.path)") }
        do {
            return try YamlFormat.read(data)
        } catch let e as FormatError {
            throw FormatError.invalid("\(file.lastPathComponent): \(e.localizedDescription)")
        }
    }
}
