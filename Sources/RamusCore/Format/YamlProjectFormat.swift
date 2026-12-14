// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the YAML-project parts of
// com.ramussoft.core.impl.FileIEngineImpl (openProject, checkProjectVersion, saveProject).

import Foundation

/// Connects `FileIEngineImpl.openProject/saveProject` to `ProjectReader`/`ProjectWriter`.
/// Call `YamlProjectFormat.install()` once at start-up (the app, ramus-cli, tests).
public final class YamlProjectFormat: ProjectFormat {
    public init() {}

    /// Installs the format as `FileIEngineImpl.projectFormat` (idempotent).
    public static func install() {
        if !(FileIEngineImpl.projectFormat is YamlProjectFormat) {
            FileIEngineImpl.projectFormat = YamlProjectFormat()
        }
    }

    public func isProject(_ url: URL) -> Bool { ProjectReader.isProject(url) }

    public func read(into engine: FileIEngineImpl, from url: URL, ignoreFileVersion: Bool) throws {
        let directory = ProjectReader.directoryOf(url)
        let description = try ProjectReader.readProject(directory)
        if !ignoreFileVersion {
            try ProjectReader.checkProjectVersion(description, plugins: engine.pluginFactory.plugins)
        }
        try ProjectReader(engine: engine, pluginFactory: engine.pluginFactory).read(from: directory)
    }

    public func write(engine: FileIEngineImpl, to url: URL) throws {
        try ProjectWriter(engine: engine, pluginFactory: engine.pluginFactory)
            .write(to: ProjectReader.directoryOf(url))
    }
}

/// `IEngineImpl` provides the three storage calls the reader needs (Java called them on
/// `IEngineImpl` directly).
extension IEngineImpl: ProjectReaderEngine {}
