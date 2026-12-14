// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.impl.FileIEngineImpl.

import Foundation
import ZIPFoundation

/// Hook for the YAML project directory format (owned by `Sources/RamusCore/Format/`).
/// `FileIEngineImpl.openProject/saveProject` delegate to `FileIEngineImpl.projectFormat`.
public protocol ProjectFormat: AnyObject {
    /// Java `ProjectReader.isProject(File)`.
    func isProject(_ url: URL) -> Bool
    /// Java `FileIEngineImpl.openProject` body (version check + `ProjectReader.read`).
    func read(into engine: FileIEngineImpl, from url: URL, ignoreFileVersion: Bool) throws
    /// Java `FileIEngineImpl.saveProject` body (`ProjectWriter.write`).
    func write(engine: FileIEngineImpl, to url: URL) throws
}

/// Java `FileIEngineImpl`: `IEngineImpl` backed by an `.rsf` file (ZIP of XML table dumps)
/// with a session (temp) directory for extracted/changed streams and journals.
open class FileIEngineImpl: IEngineImpl {
    /// Java `SEQUENCES` constant.
    public static let sequencesPath = "data/sequences.xml"
    public static let applicationMetadataPath = "data/application_metadata.xml"
    /// Java `ZIP_ENTRY_TIME` (1980-06-01 12:00 UTC); stored as local DOS time like Java.
    public static let zipEntryTime = Date(timeIntervalSince1970: 328_708_800)

    /// Installed by the Format module; nil -> `openProject/saveProject` throw.
    nonisolated(unsafe) public static var projectFormat: ProjectFormat?

    /// Java `getTmpPath()` — session directory (journals live here); nil = no session.
    public let tmpPath: URL?
    /// Java `getFile()` — the opened/saved file.
    public private(set) var file: URL?
    /// Java `isClearSessionPath()/setClearSessionPath`.
    public var clearSessionPath: Bool = true

    private var archive: Archive?
    private var archiveEntries: [String: Entry] = [:]
    private var archiveOrder: [String] = []
    private var fileTmpPath: URL?
    /// Java `extractedFiles` (sorted by key when written).
    private var extractedFiles: [String: URL] = [:]
    /// Streams of an engine without session directory (Java dropped them).
    private var memoryFiles: [String: Data] = [:]
    private var deletedPaths: [String] = []
    private var lockHandle: FileHandle?
    private var lockURL: URL?

    /// Java `FileIEngineImpl(int id, JDBCTemplate, PluginFactory[, String sessionPath])`.
    /// `sessionPath == nil` -> no session directory (Java's `null` variant).
    public init(id: Int, pluginFactory: PluginFactory, sessionPath: URL? = nil) {
        self.tmpPath = sessionPath
        super.init(id: id, pluginFactory: pluginFactory)
        if let p = sessionPath {
            fileTmpPath = p.appendingPathComponent("cache", isDirectory: true)
            try? FileManager.default.createDirectory(at: p, withIntermediateDirectories: true)
            lockSession()
        }
    }

    /// Java `FileIEngineImpl(int id, JDBCTemplate, PluginFactory)`: creates a fresh session
    /// directory under `sessionsPath`.
    public convenience init(id: Int, pluginFactory: PluginFactory, newSession: Bool) {
        self.init(id: id, pluginFactory: pluginFactory, sessionPath: newSession ? FileIEngineImpl.newSessionDirectory() : nil)
    }

    /// Java `getSessionsPath()`.
    public static var sessionsPath: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent(Metadata.applicationName, isDirectory: true)
            .appendingPathComponent("sessions", isDirectory: true)
    }

    /// `sessions/<millis><random>`.
    public static func newSessionDirectory() -> URL {
        let name = "\(Int(Date().timeIntervalSince1970 * 1000))\(Int.random(in: 0...1000))"
        let url = sessionsPath.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func lockSession() {
        guard let p = tmpPath else { return }
        let url = p.appendingPathComponent(".lock")
        if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
        lockURL = url
        if let h = try? FileHandle(forUpdating: url) {
            _ = flock(h.fileDescriptor, LOCK_EX | LOCK_NB)
            lockHandle = h
        }
    }

    private func writeFileNameToLock(_ url: URL, reset: Bool) {
        guard let h = lockHandle else { return }
        if reset { try? h.truncate(atOffset: 0) }
        _ = try? h.seekToEnd()
        h.write(Data(url.path.utf8))
    }

    /// True if another process holds the session lock (Java used `FileChannel.lock`).
    public static func isSessionLocked(_ session: URL) -> Bool {
        let url = session.appendingPathComponent(".lock")
        guard let h = try? FileHandle(forUpdating: url) else { return false }
        defer { try? h.close() }
        if flock(h.fileDescriptor, LOCK_EX | LOCK_NB) != 0 { return true }
        flock(h.fileDescriptor, LOCK_UN)
        return false
    }

    /// The file path recorded in a session's `.lock` (the document being edited).
    public static func sessionSourceFile(_ session: URL) -> URL? {
        guard let d = FileManager.default.contents(atPath: session.appendingPathComponent(".lock").path),
              let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return URL(fileURLWithPath: s)
    }

    // MARK: - open

    /// Java `open(File, boolean ignoreFileVersion)`: loads an `.rsf`.
    open func open(_ url: URL, ignoreFileVersion: Bool) throws {
        precondition(archive == nil, "Engine has opened file \(String(describing: file))")
        file = url
        if let tmp = tmpPath {
            let copy = tmp.appendingPathComponent("source.rms")
            if copy.standardizedFileURL != url.standardizedFileURL {
                try? FileManager.default.removeItem(at: copy)
                try FileManager.default.copyItem(at: url, to: copy)
                writeFileNameToLock(url, reset: false)
            }
        }
        try openArchive(url)
        var metadata: FileMetadata?
        if !ignoreFileVersion { metadata = try checkFileVersion() }
        loadSequences()
        for n in ["branches", "attributes_data_metadata", "attributes_history", "qualifiers_history",
                  "formulas_data_metadata", "formula_dependences_data_metadata", "qualifiers", "attributes",
                  "qualifiers_attributes", "elements", "application_preferencies", "streams", "formulas",
                  "formula_dependences"] {
            loadTable(dir: "", name: n)
        }
        openPersistentTables()
        loadForeignTables()
        if let m = metadata { deleteOrphanFileAttachments(m) }
    }

    private func openArchive(_ url: URL) throws {
        let a = try Archive(url: url, accessMode: .read)
        archive = a
        archiveEntries = [:]
        archiveOrder = []
        for e in a {
            archiveEntries[e.path] = e
            archiveOrder.append(e.path)
        }
    }

    private func entryData(_ path: String) -> Data? {
        guard let a = archive, let e = archiveEntries[path] else { return nil }
        var d = Data()
        do { _ = try a.extract(e, skipCRC32: true) { d.append($0) } } catch { return nil }
        return d
    }

    /// Java `checkFileVersion()`.
    private func checkFileVersion() throws -> FileMetadata? {
        guard let d = entryData(FileIEngineImpl.applicationMetadataPath) else { return nil }
        let m = FileMetadata(properties: PropertiesXml.load(d))
        if FileIEngineImpl.isOlderVersion(m.fileOpenMinimumVersion, Metadata.applicationVersion) {
            throw FileMinimumVersionError(requiredVersion: m.fileOpenMinimumVersion ?? "")
        }
        let names = Set(allPluginNames())
        for fp in m.plugins where !names.contains(fp) { throw FileVersionError(missingPlugin: fp) }
        return m
    }

    /// Java `getAllPluginNames`.
    func allPluginNames() -> [String] {
        pluginFactory.plugins.map { p in
            if let ap = p as? AttributePlugin { return "Attribute." + p.name + "." + ap.typeName }
            return p.name
        }
    }

    /// Java `getPluginNames`: attribute plugins only when an attribute of their type exists.
    private func pluginNames() -> [(plugin: Plugin, name: String)] {
        let tb = database.table(prefix + "attributes")!
        var used = Set<AttributeType>()
        for id in tb.rowIds() {
            used.insert(AttributeType(pluginName: (tb.value(id, "ATTRIBUTE_TYPE_PLUGIN_NAME").string ?? "").trimmingCharacters(in: .whitespaces),
                                      typeName: (tb.value(id, "ATTRIBUTE_TYPE_NAME").string ?? "").trimmingCharacters(in: .whitespaces)))
        }
        var res: [(Plugin, String)] = []
        for p in pluginFactory.plugins {
            if let ap = p as? AttributePlugin {
                if used.contains(AttributeType(pluginName: ap.name, typeName: ap.typeName)) {
                    res.append((p, "Attribute." + p.name + "." + ap.typeName))
                }
            } else {
                res.append((p, p.name))
            }
        }
        return res
    }

    private func loadSequences() {
        guard let d = entryData(FileIEngineImpl.sequencesPath) else { return }
        for (k, v) in PropertiesXml.load(d) {
            database.createSequence(prefix + k, start: Int(v.trimmingCharacters(in: .whitespaces)) ?? 1)
        }
    }

    private func loadTable(dir: String, name: String) {
        guard let tb = database.table(prefix + name),
              let d = entryData("data/" + dir + name + ".xml"),
              let dump = TableXML.parse(d) else { return }
        TableXML.load(dump, into: tb)
    }

    /// Java `openPersistentTables()`.
    private func openPersistentTables() {
        for row in persistentFactory.rows where row.persistentType != nil {
            loadTable(dir: row.pluginName + "/", name: String(row.tableName.dropFirst(prefix.count)))
        }
    }

    /// Swift addition: tables of plugins that are not registered are loaded verbatim (columns
    /// from the file) and written back unchanged, with their persistents metadata.
    private func loadForeignTables() {
        guard let pd = entryData("data/persistents.xml").flatMap(TableXML.parse) else { return }
        let fd = entryData("data/persistent_fields.xml").flatMap(TableXML.parse)
        func col(_ dump: TableDump, _ name: String) -> String? { dump.fields.first { $0.name.uppercased() == name }?.id }
        let known = Set(persistentFactory.rows.map { $0.className })
        let knownTables = Set(persistentFactory.rows.map { $0.tableName.lowercased() })
        for r in pd.rows {
            func v(_ n: String) -> String { col(pd, n).flatMap { r[$0] }?.trimmingCharacters(in: .whitespaces) ?? "" }
            let className = v("CLASS_NAME"), tableName = v("TABLE_NAME")
            guard !className.isEmpty, !known.contains(className), !knownTables.contains(tableName.lowercased()) else { continue }
            let row = PersistentRow()
            row.className = className
            row.tableName = tableName
            row.tableType = TableType(rawValue: Int(v("TABLE_TYPE")) ?? 0) ?? .oneToOne
            row.pluginName = v("PLUGIN_NAME")
            row.typeName = v("TYPE_NAME")
            let fileId = v("PERSISTENT_ID")
            if let fd = fd {
                for fr in fd.rows where col(fd, "PERSISTENT_ID").flatMap({ fr[$0] }) == fileId {
                    func fv(_ n: String) -> String { col(fd, n).flatMap { fr[$0] }?.trimmingCharacters(in: .whitespaces) ?? "" }
                    let f = PersistentField()
                    f.name = fv("FIELD_NAME")
                    f.databaseName = fv("FIELD_DATABASE_NAME")
                    f.fieldId = Int(fv("FIELD_ID")) ?? 0
                    f.type = PersistentFieldType(rawValue: Int(fv("FIELD_TYPE")) ?? 3) ?? .long
                    f.isAutoset = fv("FIELD_AUTOSET").lowercased() == "true"
                    f.isPrimary = fv("FIELD_PRIMARY").lowercased() == "true"
                    row.fields.append(f)
                }
            }
            let shortName = String(tableName.dropFirst(prefix.count))
            let dump = entryData("data/" + row.pluginName + "/" + shortName + ".xml").flatMap(TableXML.parse)
            let columns: [SQLColumn] = dump.map { $0.fields.map { SQLColumn($0.name, SQLType(fileTypeName: $0.typeName) ?? .clob) } }
                ?? row.fields.map { SQLColumn($0.databaseName, SQLType($0.type)) }
            let tb = database.createTable(tableName, columns)
            if let d = dump { TableXML.load(d, into: tb) }
            persistentFactory.rows.append(row)
        }
        persistentFactory.assignIds()
    }

    /// Java `deleteOrphanFileAttachments(FileMetadata)`.
    private func deleteOrphanFileAttachments(_ m: FileMetadata) {
        guard let v = m.applicationVersion, FileIEngineImpl.isOlderVersion("2.0.1", v) else { return }
        let streams = Set(streamNames())
        let fileType = AttributeType(pluginName: "Core", typeName: "File")
        for q in qualifiers() {
            for a in q.attributes where a.attributeType == fileType {
                for e in elements(qualifierId: q.id) {
                    let path = "/elements/\(e.id)/\(a.id)/Core/file"
                    if streams.contains(path) {
                        let data = binaryAttribute(elementId: e.id, attributeId: a.id)
                        if data.count == 1 && data[0].isEmpty { deleteStream(path: path) }
                    }
                }
            }
        }
    }

    // MARK: - YAML project

    /// Java `openProject(File, boolean)`: loads a YAML project directory via `projectFormat`.
    open func openProject(_ url: URL, ignoreFileVersion: Bool) throws {
        guard let f = FileIEngineImpl.projectFormat else { throw RamusRuntimeError("Project format is not available") }
        precondition(archive == nil && file == nil, "Engine has opened file \(String(describing: file))")
        file = url
        try f.read(into: self, from: url, ignoreFileVersion: ignoreFileVersion)
        writeFileNameToLock(url, reset: false)
    }

    /// Java `saveProject(File)`.
    open func saveProject(_ url: URL) throws {
        guard let f = FileIEngineImpl.projectFormat else { throw RamusRuntimeError("Project format is not available") }
        try f.write(engine: self, to: url)
        file = url
        writeFileNameToLock(url, reset: true)
    }

    // MARK: - save

    /// Java `saveToFile(File)`: writes `<file>.part`, then replaces `file`.
    open func saveToFile(_ url: URL) throws {
        let part = URL(fileURLWithPath: url.path + ".part")
        try? FileManager.default.removeItem(at: part)
        try writeArchive(to: part)
        archive = nil
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        try FileManager.default.moveItem(at: part, to: url)
        file = url
        try openArchive(url)
        writeFileNameToLock(url, reset: true)
    }

    /// Java `writeToStream(OutputStream)`: the `.rsf` bytes.
    open func rsfData() throws -> Data {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-\(UUID().uuidString).rsf")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try writeArchive(to: tmp)
        return try Data(contentsOf: tmp)
    }

    /// The `(entry name, bytes)` list Java's `writeToStream` produces, in order.
    open func rsfEntries() -> [(name: String, data: Data)] {
        var out: [(String, Data)] = []
        out.append((FileIEngineImpl.applicationMetadataPath,
                    (try? PropertiesXml.store(createMetadata(), comment: "Ramus file metadata")) ?? Data()))
        var seq: [String: String] = [:]
        for p in pluginFactory.plugins { for k in p.sequences { seq[k] = String(nextValue(sequence: k)) } }
        out.append((FileIEngineImpl.sequencesPath, (try? PropertiesXml.store(seq, comment: "Sequence list file")) ?? Data()))
        syncPersistentMetadataTables()
        func table(_ dir: String, _ n: String, skip: (([String: SQLValue]) -> Bool)? = nil) {
            guard let tb = database.table(prefix + n) else { return }
            out.append(("data/" + dir + n + ".xml", TableXML.write(table: tb, fileTableName: n, prefix: prefix, skipRow: skip)))
        }
        for n in ["application_preferencies", "attributes", "elements", "qualifiers", "persistents", "persistent_fields",
                  "qualifiers_attributes", "streams", "formulas", "formula_dependences"] { table("", n) }
        table("", "branches") { $0["BRANCH_ID"]?.int == 0 }
        for n in ["attributes_history", "qualifiers_history", "formulas_data_metadata",
                  "formula_dependences_data_metadata", "attributes_data_metadata"] { table("", n) }
        let pt = database.table(prefix + "persistents")!
        for id in pt.rowIds() {
            let plugin = (pt.value(id, "PLUGIN_NAME").string ?? "").trimmingCharacters(in: .whitespaces)
            let tn = (pt.value(id, "TABLE_NAME").string ?? "").trimmingCharacters(in: .whitespaces)
            table(plugin + "/", String(tn.dropFirst(prefix.count)))
        }
        var written = Set<String>()
        var files: [String: () -> Data?] = [:]
        for (k, u) in extractedFiles { files[k] = { try? Data(contentsOf: u) } }
        for (k, d) in memoryFiles { files[k] = { d } }
        for k in files.keys.sorted(by: { JavaFormat.compareUTF16($0, $1) < 0 }) {
            if k.hasPrefix("/data") {
                print("WARNiNG: file will not be save: \(k), becource it started with /data")
                continue
            }
            let name = k.hasPrefix("/") ? String(k.dropFirst()) : k
            out.append((name, files[k]!() ?? Data()))
            written.insert(k)
        }
        for name in archiveOrder {
            if name.hasPrefix("/data") || name.hasPrefix("data") || deletedPaths.contains(name) || deletedPaths.contains("/" + name)
                || files[name] != nil || files["/" + name] != nil { continue }
            if let d = entryData(name) { out.append((name, d)) }
        }
        return out
    }

    private func writeArchive(to url: URL) throws {
        let entries = rsfEntries()
        let a = try Archive(url: url, accessMode: .create)
        for (name, data) in entries {
            try a.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count),
                           modificationDate: FileIEngineImpl.zipEntryTime, compressionMethod: .deflate) { pos, size in
                data.subdata(in: Int(pos)..<Int(pos) + size)
            }
        }
    }

    /// Java `createMetadata()`.
    private func createMetadata() -> [String: String] {
        var ps: [String: String] = [:]
        ps["ApplicationName"] = Metadata.applicationName
        ps["ApplicationVersion"] = Metadata.applicationVersion
        ps["FileOpenMinimumVersion"] = Metadata.fileOpenMinimumVersion
        var id = 0
        for (p, n) in pluginNames() where p.isCriticalToOpenFile {
            ps["Plugin_\(id)"] = n
            id += 1
        }
        ps["PluginCount"] = String(id)
        return ps
    }

    /// Fills the `persistents` / `persistent_fields` tables from `persistentFactory.rows`
    /// (Java's `PersistentFactory.store`).
    public func syncPersistentMetadataTables() {
        persistentFactory.assignIds()
        let pt = database.table(prefix + "persistents")!, ft = database.table(prefix + "persistent_fields")!
        pt.removeAll()
        ft.removeAll()
        for r in persistentFactory.rows {
            pt.insert(["PERSISTENT_ID": .int(r.id), "TABLE_NAME": .text(r.tableName), "TABLE_TYPE": .int(r.tableType.rawValue),
                       "CLASS_NAME": .text(r.className), "PLUGIN_NAME": .text(r.pluginName), "TYPE_NAME": .text(r.typeName)])
            for f in r.fields {
                ft.insert(["PERSISTENT_FIELD_ID": .int(f.id), "PERSISTENT_ID": .int(r.id), "FIELD_NAME": .text(f.name),
                           "FIELD_DATABASE_NAME": .text(f.databaseName), "FIELD_ID": .int(f.fieldId),
                           "FIELD_TYPE": .int(f.type.rawValue), "FIELD_AUTOSET": .bool(f.isAutoset),
                           "FIELD_PRIMARY": .bool(f.isPrimary)])
            }
        }
    }

    // MARK: - streams

    /// Java `deleteStreamBytes(String)`.
    open override func deleteStreamBytes(_ path: String) -> Bool {
        if let f = extractedFiles[path] {
            if (try? FileManager.default.removeItem(at: f)) == nil && FileManager.default.fileExists(atPath: f.path) { return false }
        }
        deletedPaths.append(path)
        extractedFiles[path] = nil
        memoryFiles[path] = nil
        return true
    }

    /// Java `writeStream(String, byte[])`. Without a session directory the bytes are kept in
    /// memory (Java silently dropped them).
    open override func writeStream(_ path: String, _ data: Data) {
        deletedPaths.removeAll { $0 == path }
        guard let base = fileTmpPath else { memoryFiles[path] = data; return }
        let url = URL(fileURLWithPath: base.path + path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try data.write(to: url) } catch { preconditionFailure("Can not write stream \(path): \(error)") }
        extractedFiles[path] = url
    }

    /// Java `getRealPath(String)`.
    private func realPath(_ path: String) -> String? {
        guard path.hasPrefix("/elements/") else { return path }
        guard let sb = currentStreamBranch(path) else { return nil }
        return sb == 0 ? path : "/branches/\(sb)" + path
    }

    /// `created_branch_id` of the stream row visible in the active branch.
    private func currentStreamBranch(_ path: String) -> Int? {
        let b = activeBranchId
        let tb = database.table(prefix + "streams")!
        let ids = tb.select(where: [("STREAM_ID", .text(path))])
        guard let m = ids.compactMap({ tb.value($0, "CREATED_BRANCH_ID").int }).filter({ $0 <= b }).max() else { return nil }
        return ids.first { tb.value($0, "CREATED_BRANCH_ID").int == m && (tb.value($0, "REMOVED_BRANCH_ID").int ?? Int.max) > b }
            .map { _ in m }
    }

    open override func stream(path: String) -> Data? {
        realPath(path).flatMap(streamFromFile)
    }

    /// Java `getStreamFromFile(String)`: raw read, no branch logic.
    public func streamFromFile(_ path: String) -> Data? {
        if deletedPaths.contains(path) { return nil }
        if let d = memoryFiles[path] { return d }
        if let f = extractedFiles[path] { return try? Data(contentsOf: f) }
        let ep = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard let d = entryData(ep) else { return nil }
        if let base = fileTmpPath {
            let url = URL(fileURLWithPath: base.path + path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if (try? d.write(to: url)) != nil { extractedFiles[path] = url }
        }
        return d
    }

    @discardableResult
    open override func deleteStream(path: String) -> Bool {
        let branch = activeBranch
        let tb = database.table(prefix + "streams")!
        guard let stored = currentStreamBranch(path) else { return false }
        if stored == branch {
            let r = deleteStreamBytes(path)
            tb.delete(tb.select(where: [("STREAM_ID", .text(path)), ("CREATED_BRANCH_ID", .int(branch))]))
            return r
        }
        tb.update(tb.select(where: [("STREAM_ID", .text(path)), ("CREATED_BRANCH_ID", .int(stored))]),
                  ["REMOVED_BRANCH_ID": .int(branch)])
        return false
    }

    open override func setStream(path: String, data: Data?) {
        precondition(path.hasPrefix("/"), "Path should start with / symbol.")
        let branch = activeBranchId
        let tb = database.table(prefix + "streams")!
        if branch == 0 || !path.hasPrefix("/elements/") {
            guard let data = data else {
                if deleteStreamBytes(path) { tb.delete(tb.select(where: [("STREAM_ID", .text(path))])) }
                return
            }
            writeStream(path, data)
            if tb.select(where: [("STREAM_ID", .text(path))]).isEmpty { tb.insert(["STREAM_ID": .text(path)]) }
            return
        }
        let ids = tb.select(where: [("STREAM_ID", .text(path))])
        let visible = ids.filter { (tb.value($0, "REMOVED_BRANCH_ID").int ?? Int.max) > branch }
        if let m = visible.compactMap({ tb.value($0, "CREATED_BRANCH_ID").int }).filter({ $0 <= branch }).max() {
            if m == branch {
                if let data = data {
                    writeStream("/branches/\(branch)" + path, data)
                } else {
                    tb.delete(tb.select(where: [("STREAM_ID", .text(path)), ("CREATED_BRANCH_ID", .int(branch))]))
                    _ = deleteStreamBytes("/branches/\(branch)" + path)
                }
            } else {
                tb.update(tb.select(where: [("STREAM_ID", .text(path)), ("CREATED_BRANCH_ID", .int(m))]),
                          ["REMOVED_BRANCH_ID": .int(branch)])
                if let data = data {
                    tb.insert(["STREAM_ID": .text(path), "CREATED_BRANCH_ID": .int(branch)])
                    writeStream("/branches/\(branch)" + path, data)
                }
            }
        } else if let data = data {
            tb.insert(["STREAM_ID": .text(path), "CREATED_BRANCH_ID": .int(branch)])
            writeStream("/branches/\(branch)" + path, data)
        }
    }

    /// Java `getFileForPath(String)`.
    public func fileForPath(_ path: String) -> URL? {
        guard let r = realPath(path) else { return nil }
        _ = streamFromFile(r)
        return extractedFiles[r]
    }

    /// Java `recoveryStreams()`: re-registers streams already extracted in the session cache.
    open func recoveryStreams() {
        guard let base = fileTmpPath, let en = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isRegularFileKey])
        else { return }
        let prefixPath = base.standardizedFileURL.path
        for case let u as URL in en {
            guard (try? u.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            var key = String(u.standardizedFileURL.path.dropFirst(prefixPath.count))
            if !key.hasPrefix("/") { key = "/" + key }
            extractedFiles[key] = u
        }
    }

    /// Java `close()`.
    open func close() throws {
        archive = nil
        if clearSessionPath {
            if let h = lockHandle { flock(h.fileDescriptor, LOCK_UN); try? h.close() }
            lockHandle = nil
            if let p = tmpPath { try? FileManager.default.removeItem(at: p) }
        } else if let h = lockHandle {
            flock(h.fileDescriptor, LOCK_UN)
            try? h.close()
            lockHandle = nil
        }
        fileTmpPath = nil
        accessor.clearAccessors()
    }

    /// Java `isOlderVersion(String minimumVersion, String currentVersion)`: true when
    /// `currentVersion` is older than `minimumVersion` (a shorter current version with an
    /// equal prefix counts as older, exactly like Java).
    public static func isOlderVersion(_ minimumVersion: String?, _ currentVersion: String) -> Bool {
        guard let minimumVersion = minimumVersion else { return false }
        let minimum = minimumVersion.split(separator: ".").map { Int($0) ?? 0 }
        let current = currentVersion.split(separator: ".").map { Int($0) ?? 0 }
        for (i, m) in minimum.enumerated() {
            if i >= current.count { return true }
            if m > current[i] { return true }
            if m < current[i] { return false }
        }
        return false
    }
}
