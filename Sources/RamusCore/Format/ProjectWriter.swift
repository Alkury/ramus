// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.format.ProjectWriter (and the
// plugin/sequence gathering of FileIEngineImpl.saveProject).
//
// Writes a model as a directory of YAML files (the "YAML project tree"):
//
//   project.ramus        schema version, application, plugins, sequence counters
//   attributes.yaml      every attribute (ref, stable id, name, type, properties)
//   streams.yaml         manifest of properties/, attachments/ and streams/
//   qualifiers/*.yaml    one file per qualifier with its elements and their values
//   properties/ attachments/ streams/   raw stream bytes
//   .local/              per-user UI state ("/user/..." streams), git-ignored
//   .gitignore
//
// Output is deterministic and byte-identical to the Java writer. Files whose content did
// not change are not touched; files the model no longer produces are removed.

import Foundation

public final class ProjectWriter {
    public static let schemaVersion = 4
    public static let projectFile = "project.ramus"
    static let attributesFile = "attributes.yaml"
    static let streamsFile = "streams.yaml"
    static let qualifiersDir = "qualifiers"
    static let propertiesDir = "properties"
    static let attachmentsDir = "attachments"
    static let otherDir = "streams"
    static let localDir = ".local"
    static let propertiesPrefix = "/properties/"
    static let elementsPrefix = "/elements/"
    static let userPrefix = "/user/"

    private let engine: IEngine
    private let codec: PersistentCodec
    private var attributeRefs: [Int: String] = [:]
    private var written = Set<String>()
    private let sequences: [String]
    private let requiredPlugins: [String]
    private let applicationName: String
    private let applicationVersion: String
    private let minimumVersion: String?

    public init(engine: IEngine, sequences: [String], requiredPlugins: [String],
                applicationName: String, applicationVersion: String, minimumVersion: String?) {
        self.engine = engine
        self.codec = PersistentCodec(engine: engine)
        self.sequences = sequences
        self.requiredPlugins = requiredPlugins
        self.applicationName = applicationName
        self.applicationVersion = applicationVersion
        self.minimumVersion = minimumVersion
    }

    /// What `FileIEngineImpl.saveProject` passes in Java: the sequences of every plugin,
    /// the plugins critical to open the file (attribute plugins only when some attribute
    /// uses their type, named `Attribute.<Plugin>.<Type>`), and the `Metadata` versions.
    public convenience init(engine: IEngine, pluginFactory: PluginFactory) {
        let sequences = pluginFactory.plugins.flatMap { $0.sequences }
        self.init(engine: engine, sequences: sequences,
                  requiredPlugins: ProjectWriter.requiredPlugins(engine: engine, plugins: pluginFactory.plugins),
                  applicationName: Metadata.applicationName,
                  applicationVersion: Metadata.applicationVersion,
                  minimumVersion: Metadata.fileOpenMinimumVersion)
    }

    /// Java `FileIEngineImpl.getPluginNames` filtered by `isCriticatToOpenFile`.
    public static func requiredPlugins(engine: IEngine, plugins: [Plugin]) -> [String] {
        var used = Set<String>()
        for a in engine.attributes() + engine.systemAttributes() {
            used.insert(a.attributeType.pluginName + "." + a.attributeType.typeName)
        }
        var names: [String] = []
        for plugin in plugins {
            if let ap = plugin as? AttributePlugin {
                if used.contains(ap.name + "." + ap.typeName), plugin.isCriticalToOpenFile {
                    names.append("Attribute." + ap.name + "." + ap.typeName)
                }
            } else if plugin.isCriticalToOpenFile {
                names.append(plugin.name)
            }
        }
        return names
    }

    /// Java `write(File directory)`.
    public func write(to directory: URL) throws {
        try ProjectWriter.mkdirs(directory)
        buildAttributeRefs()

        try writeDocument(directory, ProjectWriter.projectFile, project())
        try writeDocument(directory, ProjectWriter.attributesFile, attributesDocument())
        try writeStreams(directory)

        for q in sortedQualifiers() {
            let name = ProjectWriter.qualifiersDir + "/"
                + StableIds.fileName(PersistentCodec.qualifier, q.name, q.id) + ".yaml"
            try writeDocument(directory, name, qualifierDocument(q))
        }

        try writeGitignore(directory)
        removeStaleFiles(directory)
    }

    // MARK: attributes

    private func buildAttributeRefs() {
        var byName: [String: [Attribute]] = [:]
        for a in allAttributes() { byName[a.name, default: []].append(a) }
        for (name, list) in byName {
            let unique = list.count == 1 && !name.isEmpty
            for a in list {
                let id = StableIds.of(PersistentCodec.attribute, a.id)
                attributeRefs[a.id] = unique ? name : name + "#" + id
            }
        }
    }

    private func allAttributes() -> [Attribute] {
        (engine.attributes() + engine.systemAttributes()).sorted { $0.id < $1.id }
    }

    func attributeRef(_ a: Attribute) -> String {
        attributeRefs[a.id] ?? StableIds.of(PersistentCodec.attribute, a.id)
    }

    private func project() -> YamlMap {
        var d = YamlMap()
        d["schema"] = .int(ProjectWriter.schemaVersion)
        d["application"] = .string(applicationName)
        d["application-version"] = .string(applicationVersion)
        if let m = minimumVersion { d["minimum-version"] = .string(m) }
        if !requiredPlugins.isEmpty {
            d["plugins"] = .list(requiredPlugins.sorted(by: JavaChars.less).map(YamlValue.string))
        }
        var values = YamlMap()
        for s in sequences { values[s] = .int(engine.nextValue(sequence: s)) }
        if !values.isEmpty { d["sequences"] = .map(values.sortedByKey()) }
        return d
    }

    private func attributesDocument() -> YamlMap {
        var rows: [YamlValue] = []
        for a in allAttributes() {
            var row = YamlMap()
            row["ref"] = .string(attributeRef(a))
            row["id"] = .string(StableIds.of(PersistentCodec.attribute, a.id))
            row["name"] = .string(a.name)
            row["type"] = .string(a.attributeType.description)
            if a.attributeType.isComparable { row["comparable"] = .bool(true) }
            if a.isSystem { row["system"] = .bool(true) }
            if let p = value(elementId: -1, attributeId: a.id) { row["properties"] = p }
            rows.append(.map(row))
        }
        var d = YamlMap()
        d["schema"] = .int(ProjectWriter.schemaVersion)
        d["attributes"] = .list(rows)
        return d
    }

    // MARK: qualifiers

    private func qualifierDocument(_ q: Qualifier) -> YamlMap {
        var d = YamlMap()
        d["schema"] = .int(ProjectWriter.schemaVersion)
        d["id"] = .string(StableIds.of(PersistentCodec.qualifier, q.id))
        d["name"] = .string(q.name)
        if q.isSystem { d["system"] = .bool(true) }
        if q.attributeForName >= 0, let forName = engine.attribute(withId: q.attributeForName) {
            d["name-attribute"] = .string(attributeRef(forName))
        }
        d["attributes"] = .list(q.attributes.map { .string(attributeRef($0)) })
        let system = q.systemAttributes.map { attributeRef($0) }.sorted(by: JavaChars.less)
        if !system.isEmpty { d["system-attributes"] = .list(system.map(YamlValue.string)) }
        d["elements"] = .list(elements(q))
        return d
    }

    private func elements(_ q: Qualifier) -> [YamlValue] {
        let all = engine.elements(qualifierId: q.id).sorted { $0.id < $1.id }
        let attributes = q.attributes + q.systemAttributes
        var rows: [YamlValue] = []
        for e in all {
            var row = YamlMap()
            row["id"] = .string(StableIds.of(PersistentCodec.element, e.id))
            if !e.name.isEmpty { row["name"] = .string(e.name) }
            var values = YamlMap()
            for a in attributes {
                if let v = value(elementId: e.id, attributeId: a.id) { values[attributeRef(a)] = v }
            }
            if !values.isEmpty { row["values"] = .map(values.sortedByKey()) }
            rows.append(.map(row))
        }
        return rows
    }

    private func value(elementId: Int, attributeId: Int) -> YamlValue? {
        let lists = engine.binaryAttribute(elementId: elementId, attributeId: attributeId)
        if lists.isEmpty { return nil }
        var tables: [[YamlValue]] = []
        var empty = true
        for list in lists {
            var rows: [YamlValue] = []
            for p in list {
                rows.append(codec.toValue(p))
                empty = false
            }
            tables.append(rows)
        }
        if empty { return nil }
        if tables.count == 1 {
            return tables[0].count == 1 ? tables[0][0] : .list(tables[0])
        }
        return .list(tables.map(YamlValue.list))
    }

    private func sortedQualifiers() -> [Qualifier] {
        (engine.qualifiers() + engine.systemQualifiers()).sorted { $0.id < $1.id }
    }

    // MARK: streams

    private func writeStreams(_ directory: URL) throws {
        var properties: [YamlValue] = []
        var attachments: [YamlValue] = []
        var other: [YamlValue] = []
        var local: [YamlValue] = []

        for name in engine.streamNames().sorted(by: JavaChars.less) {
            guard let data = engine.stream(path: name) else { continue }
            if name.hasPrefix(ProjectWriter.userPrefix) {
                let file = ProjectWriter.localDir + "/user/"
                    + ProjectWriter.safePath(String(name.dropFirst(ProjectWriter.userPrefix.count)))
                local.append(.map(YamlMap([("path", .string(name)), ("file", .string(file))])))
                try writeBytes(directory, file, data)
            } else if name.hasPrefix(ProjectWriter.propertiesPrefix) {
                let relative = String(name.dropFirst(ProjectWriter.propertiesPrefix.count))
                let file = ProjectWriter.propertiesDir + "/" + ProjectWriter.safePath(relative)
                properties.append(.map(YamlMap([("path", .string(relative)), ("file", .string(file))])))
                try writeBytes(directory, file, data)
            } else if var row = attachmentRow(name) {
                let file = ProjectWriter.attachmentsDir + "/" + row["element"]!.stringValue!
                    + "/" + ProjectWriter.safeSegment(row["attribute"]!.stringValue!)
                    + "/" + ProjectWriter.safeSegment(row["name"]!.stringValue!)
                row["file"] = .string(file)
                attachments.append(.map(row))
                try writeBytes(directory, file, data)
            } else {
                let file = ProjectWriter.otherDir + "/" + ProjectWriter.safePath(name)
                other.append(.map(YamlMap([("path", .string(name)), ("file", .string(file))])))
                try writeBytes(directory, file, data)
            }
        }

        var d = YamlMap()
        d["schema"] = .int(ProjectWriter.schemaVersion)
        if !properties.isEmpty { d["properties"] = .list(properties) }
        if !attachments.isEmpty { d["attachments"] = .list(attachments) }
        if !other.isEmpty { d["other"] = .list(other) }
        try writeDocument(directory, ProjectWriter.streamsFile, d)

        var localDocument = YamlMap()
        localDocument["schema"] = .int(ProjectWriter.schemaVersion)
        localDocument["streams"] = .list(local)
        try writeDocument(directory, ProjectWriter.localDir + "/" + ProjectWriter.streamsFile, localDocument)
    }

    private func attachmentRow(_ name: String) -> YamlMap? {
        guard name.hasPrefix(ProjectWriter.elementsPrefix) else { return nil }
        let rest = Array(name.utf16.dropFirst(ProjectWriter.elementsPrefix.utf16.count))
        guard let firstSlash = rest.firstIndex(of: 0x2F) else { return nil }
        guard let secondSlash = rest[(firstSlash + 1)...].firstIndex(of: 0x2F) else { return nil }
        let s = { (r: ArraySlice<UInt16>) in String(decoding: r, as: UTF16.self) }
        guard let elementId = ProjectWriter.parseJavaLong(s(rest[..<firstSlash])),
              let attributeId = ProjectWriter.parseJavaLong(s(rest[(firstSlash + 1)..<secondSlash]))
        else { return nil }
        guard let attribute = engine.attribute(withId: attributeId),
              engine.element(withId: elementId) != nil else { return nil }
        guard elementId >= 0 else { return nil } // StableIds.of would reject it (Java throws)
        var row = YamlMap()
        row["element"] = .string(StableIds.of(PersistentCodec.element, elementId))
        row["attribute"] = .string(attributeRef(attribute))
        row["name"] = .string(s(rest[(secondSlash + 1)...]))
        return row
    }

    /// Java `Long.parseLong`: optional sign, ASCII digits only.
    static func parseJavaLong(_ s: String) -> Int? {
        guard !s.isEmpty else { return nil }
        var body = Substring(s)
        if body.first == "+" || body.first == "-" { body = body.dropFirst() }
        guard !body.isEmpty, body.utf8.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        return Int(s)
    }

    // MARK: files

    private func writeGitignore(_ directory: URL) throws {
        let file = directory.appendingPathComponent(".gitignore")
        let rule = ProjectWriter.localDir + "/"
        guard let existing = try? Data(contentsOf: file), ProjectWriter.isFile(file) else {
            try writeBytes(directory, ".gitignore", Data((rule + "\n").utf8))
            return
        }
        let text = String(decoding: existing, as: UTF8.self)
        for line in text.components(separatedBy: "\n") {
            let t = ProjectWriter.javaTrim(line)
            if t == rule || t == ProjectWriter.localDir { return }
        }
        let separator = text.isEmpty || text.hasSuffix("\n") ? "" : "\n"
        try writeBytes(directory, ".gitignore", Data((text + separator + rule + "\n").utf8))
    }

    /// Java `String.trim()`: strips code units <= U+0020.
    static func javaTrim(_ s: String) -> String {
        let u = Array(s.utf16)
        var a = 0
        var b = u.count
        while a < b && u[a] <= 0x20 { a += 1 }
        while b > a && u[b - 1] <= 0x20 { b -= 1 }
        return String(decoding: u[a..<b], as: UTF16.self)
    }

    private func removeStaleFiles(_ directory: URL) {
        for dir in [ProjectWriter.qualifiersDir, ProjectWriter.propertiesDir, ProjectWriter.attachmentsDir,
                    ProjectWriter.otherDir, ProjectWriter.localDir] {
            removeStaleFiles(directory.appendingPathComponent(dir), dir)
        }
    }

    private func removeStaleFiles(_ file: URL, _ path: String) {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: file.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            guard let children = try? fm.contentsOfDirectory(atPath: file.path) else { return }
            for child in children.sorted(by: JavaChars.less) {
                removeStaleFiles(file.appendingPathComponent(child), path + "/" + child)
            }
            // Java File.delete() on a directory only succeeds when it is empty.
            if (try? fm.contentsOfDirectory(atPath: file.path))?.isEmpty == true {
                try? fm.removeItem(at: file)
            }
        } else if !written.contains(path) {
            try? fm.removeItem(at: file)
        }
    }

    /// Java `safeSegment`.
    static func safeSegment(_ value: String) -> String {
        var out: [UInt16] = []
        for c in value.utf16 {
            out.append(JavaChars.isLetterOrDigit(c) || c == 0x2E || c == 0x2D || c == 0x5F ? c : 0x2D)
        }
        return out.isEmpty ? "unnamed" : String(decoding: out, as: UTF16.self)
    }

    /// Java `safePath`.
    static func safePath(_ value: String) -> String {
        var sb = ""
        for segment in ProjectWriter.javaSplit(value, "/") {
            if segment.isEmpty || segment == "." || segment == ".." { continue }
            if !sb.isEmpty { sb += "/" }
            sb += safeSegment(segment)
        }
        return sb.isEmpty ? "unnamed" : sb
    }

    /// Java `String.split(String)`: trailing empty strings removed.
    static func javaSplit(_ s: String, _ sep: Character) -> [String] {
        var parts = s.split(separator: sep, omittingEmptySubsequences: false).map(String.init)
        while let last = parts.last, last.isEmpty, parts.count > 0 { parts.removeLast() }
        return parts
    }

    private func writeDocument(_ directory: URL, _ path: String, _ document: YamlMap) throws {
        try writeBytes(directory, path, YamlFormat.write(document))
    }

    private func writeBytes(_ directory: URL, _ path: String, _ data: Data) throws {
        let file = directory.appendingPathComponent(path)
        // Leave an unchanged file alone: no new mtime, nothing for tools to notice.
        if !(ProjectWriter.isFile(file) && (try? Data(contentsOf: file)) == data) {
            try ProjectWriter.posixWrite(directory.path, path, data)
        }
        written.insert(path)
    }

    /// Creates the parents of and writes `root/relative` through POSIX calls. Foundation's
    /// URL / FileManager APIs hand macOS the decomposed (NFD) file-system representation;
    /// Java writes names as given (NFC, from `StableIds.slug`), and so must we for the
    /// trees to be identical.
    static func posixWrite(_ root: String, _ relative: String, _ data: Data) throws {
        let parts = relative.split(separator: "/").map(String.init)
        var dir = root
        for part in parts.dropLast() {
            dir += "/" + part
            if mkdir(dir, 0o755) != 0 && errno != EEXIST {
                throw FormatError.io("Can not create directory \(dir)")
            }
        }
        let full = root + "/" + relative
        let fd = open(full, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard fd >= 0 else { throw FormatError.io("Can not write \(full): \(String(cString: strerror(errno)))") }
        defer { _ = Foundation.close(fd) }
        try data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) in
            var offset = 0
            while offset < buf.count {
                let n = Foundation.write(fd, buf.baseAddress! + offset, buf.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw FormatError.io("Can not write \(full): \(String(cString: strerror(errno)))")
                }
                offset += n
            }
        }
    }

    static func isFile(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue
    }

    static func mkdirs(_ directory: URL) throws {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw FormatError.io("Can not create directory \(directory.path)")
        }
    }
}
