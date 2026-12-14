// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Test helpers: opening Fixtures/*.rsf and creating empty documents with the IDEF0 plugins.

import Foundation
import XCTest
import RamusCore
import RamusAttributes
@testable import RamusIDEF0

enum IDEF0TestSupport {
    static var packageRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    static var fixtures: [URL] {
        let dir = packageRoot.appendingPathComponent("Fixtures")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "rsf" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func fixture(_ name: String) -> URL {
        packageRoot.appendingPathComponent("Fixtures").appendingPathComponent(name)
    }

    static var providers: [PluginProvider] { [SimpleAttributePluginSuit(), IDEF0PluginProvider()] }

    static func open(_ url: URL) throws -> RamusDocument {
        try RamusDocument.open(url: url, providers: providers, ignoreFileVersion: true, session: false)
    }

    static func newDocument() -> RamusDocument {
        RamusDocument.new(providers: providers, session: false)
    }
}
