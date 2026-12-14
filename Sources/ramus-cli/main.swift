// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: ramus-core-demo (com.ramussoft.demo.RsfToYaml,
// com.ramussoft.demo.YamlToRsf and the rsfToYaml / yamlToRsf Gradle tasks).
//
//   ramus-cli rsf-to-yaml <file.rsf> <directory>   .rsf -> YAML project tree
//   ramus-cli yaml-to-rsf <directory> <file.rsf>   YAML project tree -> .rsf
//   ramus-cli info <file.rsf | directory>          qualifier / attribute / element counts
//
// Option: --ignore-plugins  open files that name plugins this build does not have
// (Java's ignoreFileVersion).

import Foundation
import RamusCore

setvbuf(stdout, nil, _IOLBF, 0)

func usage() -> Never {
    let text = """
    Usage:
      ramus-cli rsf-to-yaml [--ignore-plugins] <file.rsf> <directory>
      ramus-cli yaml-to-rsf [--ignore-plugins] <directory> <file.rsf>
      ramus-cli info [--ignore-plugins] <file.rsf | directory>

    """
    FileHandle.standardError.write(Data(text.utf8))
    exit(2)
}

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func isDirectory(_ url: URL) -> Bool {
    var d: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &d) && d.boolValue
}

func isFile(_ url: URL) -> Bool {
    var d: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &d) && !d.boolValue
}

/// Java `FileDatabaseFactory.createDatabase(file)` -> `MemoryDatabase`: the full engine stack
/// (storage, journaled engine with every plugin initialized, transactional engine), no
/// session directory. A YAML project or an `.rsf`, as `ProjectReader.isProject` decides.
func open(_ url: URL, ignorePlugins: Bool) throws -> RamusDocument {
    CLIModules.register()
    YamlProjectFormat.install()
    return try RamusDocument.open(url: url, ignoreFileVersion: ignorePlugins, session: false)
}

func rsfToYaml(_ args: [String], ignorePlugins: Bool) throws {
    guard args.count == 2 else { usage() }
    let source = URL(fileURLWithPath: args[0])
    guard isFile(source) else { fail("File not found: \(source.path)", code: 2) }
    let target = URL(fileURLWithPath: args[1])
    let doc = try open(source, ignorePlugins: ignorePlugins)
    defer { doc.close() }
    try doc.storage.saveProject(target)
    print("Written to \(target.standardizedFileURL.path)")
}

func yamlToRsf(_ args: [String], ignorePlugins: Bool) throws {
    guard args.count == 2 else { usage() }
    let source = URL(fileURLWithPath: args[0])
    guard isDirectory(ProjectReader.directoryOf(source)) else { fail("Directory not found: \(source.path)", code: 2) }
    guard ProjectReader.isProject(source) else {
        fail("Not a project (no \(ProjectWriter.projectFile)): \(source.path)", code: 2)
    }
    let target = URL(fileURLWithPath: args[1])
    let doc = try open(source, ignorePlugins: ignorePlugins)
    defer { doc.close() }
    try doc.storage.saveToFile(target)
    print("Written \(target.standardizedFileURL.path)")
}

func info(_ args: [String], ignorePlugins: Bool) throws {
    guard args.count == 1 else { usage() }
    let source = URL(fileURLWithPath: args[0])
    guard isFile(source) || ProjectReader.isProject(source) else { fail("Not found: \(source.path)", code: 2) }
    let doc = try open(source, ignorePlugins: ignorePlugins)
    defer { doc.close() }
    let engine = doc.storage
    let qualifiers = engine.qualifiers().sorted { $0.id < $1.id }
    let systemQualifiers = engine.systemQualifiers().sorted { $0.id < $1.id }
    var total = 0
    var lines: [String] = []
    for q in qualifiers + systemQualifiers {
        let n = engine.elements(qualifierId: q.id).count
        total += n
        lines.append("  \(q.isSystem ? "[system] " : "")\(q.name): \(n)")
    }
    print("file: \(source.lastPathComponent)")
    print("qualifiers: \(qualifiers.count)")
    print("system-qualifiers: \(systemQualifiers.count)")
    print("attributes: \(engine.attributes().count)")
    print("system-attributes: \(engine.systemAttributes().count)")
    print("elements: \(total)")
    print("streams: \(engine.streamNames().count)")
    print("elements-by-qualifier:")
    lines.forEach { print($0) }
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { usage() }
arguments.removeFirst()
let ignorePlugins = arguments.contains("--ignore-plugins")
arguments.removeAll { $0 == "--ignore-plugins" }

do {
    switch command {
    case "rsf-to-yaml": try rsfToYaml(arguments, ignorePlugins: ignorePlugins)
    case "yaml-to-rsf": try yamlToRsf(arguments, ignorePlugins: ignorePlugins)
    case "info": try info(arguments, ignorePlugins: ignorePlugins)
    default: usage()
    }
} catch {
    fail("Error: \(error.localizedDescription)")
}
