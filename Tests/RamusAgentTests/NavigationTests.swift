// Part of Ramus for macOS, GPL-3.0.
// Going down from a box picked in the sidebar: a fresh editor must select it and decompose it.

import Foundation
import XCTest
import RamusIDEF0
@testable import RamusAgent

final class NavigationTests: XCTestCase {
    func testDownFromFreshEditorSelection() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-nav-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let server = MCPServer(output: FileHandle.nullDevice)
        defer { server.session.close() }
        func call(_ n: String, _ a: JSONObject) -> JSONObject {
            let r = server.handle(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": n, "arguments": a]])
            let text = (((r?["result"] as? JSONObject)?["content"] as? [JSONObject])?.first?["text"] as? String) ?? ""
            return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSONObject ?? [:]
        }
        _ = call("new_model", ["name": "Nav", "top_activity": "Top", "path": dir.appendingPathComponent("n.rsf").path])
        _ = call("decompose", ["box": "A0", "children": ["One", "Two", "Three"]])
        let s = server.session
        let (a0, _) = try s.resolveFunction("A0")
        let (a2, _) = try s.resolveFunction("A2")
        let e = DiagramEditor(function: a0, measurer: CoreTextMeasurer(), headless: false)
        var asked: [EditorRequest] = []
        e.onRequest = { asked.append($0) }
        e.select(functionId: a2.elementId)
        e.down()
        XCTAssertTrue(asked.contains { if case .chooseDecompositionTemplate(let id) = $0 { return id == a2.elementId }; return false }, "\(asked)")
        e.close()
    }
}
