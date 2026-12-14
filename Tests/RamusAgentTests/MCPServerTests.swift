// Part of Ramus for macOS, GPL-3.0.
// End-to-end tests of the MCP server as an agent drives it: build a model, decompose, connect ICOM
// stubs, branch, classifiers, validation, SVG, save and reopen — plus reading a real fixture.

import Foundation
import XCTest
import RamusIDEF0
@testable import RamusAgent

final class MCPServerTests: XCTestCase {
    var server: MCPServer!
    var dir: URL!

    override func setUp() {
        super.setUp()
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ramus-mcp-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        server = MCPServer(output: FileHandle.nullDevice)
    }

    override func tearDown() {
        server.session.close()
        try? FileManager.default.removeItem(at: dir)
        super.tearDown()
    }

    @discardableResult
    func call(_ name: String, _ args: JSONObject = [:], file: StaticString = #filePath, line: UInt = #line) throws -> JSONObject {
        let r = server.handle(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": name, "arguments": args]])
        let result = try XCTUnwrap(r?["result"] as? JSONObject, file: file, line: line)
        let text = ((result["content"] as? [JSONObject])?.first?["text"] as? String) ?? ""
        XCTAssertNil(result["isError"], "\(name): \(text)", file: file, line: line)
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSONObject ?? [:]
    }

    func callError(_ name: String, _ args: JSONObject) -> String? {
        let r = server.handle(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": name, "arguments": args]])
        let result = r?["result"] as? JSONObject
        guard result?["isError"] as? Bool == true else { return nil }
        return (result?["content"] as? [JSONObject])?.first?["text"] as? String
    }

    func testProtocolHandshake() throws {
        let r = try XCTUnwrap(server.handle(["jsonrpc": "2.0", "id": 0, "method": "initialize",
                                             "params": ["protocolVersion": "2025-06-18", "capabilities": [:] as JSONObject]]))
        let res = try XCTUnwrap(r["result"] as? JSONObject)
        XCTAssertEqual(res["protocolVersion"] as? String, "2025-06-18")
        XCTAssertNil(server.handle(["jsonrpc": "2.0", "method": "notifications/initialized"]))
        let tools = try XCTUnwrap((server.handle(["jsonrpc": "2.0", "id": 2, "method": "tools/list"])?["result"] as? JSONObject)?["tools"] as? [JSONObject])
        XCTAssertGreaterThanOrEqual(tools.count, 30)
        for t in tools { XCTAssertNotNil(t["inputSchema"] as? JSONObject, "\(t["name"] ?? "")") }
        let unknown = try XCTUnwrap(server.handle(["jsonrpc": "2.0", "id": 3, "method": "nope"]))
        XCTAssertEqual((unknown["error"] as? JSONObject)?["code"] as? Int, -32601)
    }

    func testBuildModelLikeAnAgent() throws {
        let path = dir.appendingPathComponent("orders.rsf").path
        try call("new_model", ["name": "Order fulfilment", "top_activity": "Fulfil customer orders", "path": path])
        try call("connect", ["diagram": "A-0", "from": ["border": "left"], "to": ["box": "A0", "side": "input"], "name": "Customer order"])
        try call("connect", ["diagram": "A-0", "from": ["border": "top"], "to": ["box": "A0", "side": "control"], "name": "Sales policy"])
        try call("connect", ["diagram": "A-0", "from": ["border": "bottom"], "to": ["box": "A0", "side": "mechanism"], "name": "Staff"])
        try call("connect", ["diagram": "A-0", "from": ["box": "A0"], "to": ["border": "right"], "name": "Shipped order"])

        let d = try call("decompose", ["box": "A0", "children": ["Accept order", "Pick and pack", "Ship order"]])
        let boxes = try XCTUnwrap(d["boxes"] as? [JSONObject])
        XCTAssertEqual(boxes.map { $0["code"] as? String }, ["A1", "A2", "A3"])
        let stubs = (d["arrows"] as? [JSONObject] ?? []).filter { (($0["to"] as? JSONObject)?["open"] as? Bool) == true
            || (($0["from"] as? JSONObject)?["open"] as? Bool) == true }
        XCTAssertEqual(stubs.count, 4, "ICOM stubs of the four boundary arrows")

        // Stubs are continued, not duplicated.
        let c1 = try call("connect", ["diagram": "A0", "from": ["border": "left"], "to": ["box": "A1", "side": "input"], "name": "Customer order"])
        XCTAssertEqual((c1["created_ids"] as? [Int])?.count, 1)
        try call("connect", ["diagram": "A0", "from": ["box": "A1"], "to": ["box": "A2", "side": "input"], "name": "Confirmed order"])
        try call("connect", ["diagram": "A0", "from": ["box": "A2"], "to": ["box": "A3", "side": "input"], "name": "Packed goods"])
        try call("connect", ["diagram": "A0", "from": ["box": "A3"], "to": ["border": "right"], "name": "Shipped order"])
        try call("connect", ["diagram": "A0", "from": ["border": "top"], "to": ["box": "A1", "side": "control"], "name": "Sales policy"])
        // Same name again from the same border: a branch through a junction.
        let br = try call("connect", ["diagram": "A0", "from": ["border": "top"], "to": ["box": "A2", "side": "control"], "name": "Sales policy"])
        XCTAssertNotNil(((br["arrow"] as? JSONObject)?["from"] as? JSONObject)?["junction"])
        try call("connect", ["diagram": "A0", "from": ["border": "top"], "to": ["box": "A3", "side": "control"], "name": "Sales policy"])
        try call("connect", ["diagram": "A0", "from": ["border": "bottom"], "to": ["box": "A2", "side": "mechanism"], "name": "Staff"])

        // IDEF0 rule enforced with a helpful message.
        let err = try XCTUnwrap(callError("connect", ["diagram": "A0", "from": ["box": "A2", "side": "input"], "to": ["box": "A3", "side": "input"]]))
        XCTAssertTrue(err.contains("output"), err)

        let v = try call("validate")
        XCTAssertEqual(v["ok"] as? Bool, true, "\(v)")

        // Labels fit their text.
        let a0 = try call("get_diagram", ["diagram": "A0"])
        for a in a0["arrows"] as? [JSONObject] ?? [] {
            guard let l = a["label"] as? JSONObject else { continue }
            let name = a["name"] as? String ?? ""
            XCTAssertGreaterThan((l["w"] as? NSNumber)?.doubleValue ?? 0, Double(name.count) * 2.5, "label of \(name)")
        }

        // Classifier with an attribute and nested items.
        try call("create_classifier", ["name": "Roles", "attributes": [["name": "Headcount", "type": "integer"]]])
        try call("add_items", ["classifier": "Roles", "items": [["name": "Warehouse"], ["name": "Picker", "parent": "Warehouse", "values": ["Headcount": "12"]],
                                                                 ["name": "Driver", "values": ["Headcount": 4]]]])
        let items = try call("list_items", ["classifier": "Roles"])
        let list = try XCTUnwrap(items["items"] as? [JSONObject])
        XCTAssertEqual(list.map { $0["name"] as? String }, ["Warehouse", "Picker", "Driver"])
        XCTAssertNotNil(list[1]["parent"])
        XCTAssertNil(list[2]["parent"])
        XCTAssertEqual((list[1]["values"] as? JSONObject)?["Headcount"] as? String, "12")

        // Undo / redo of the last edit.
        try call("undo"); try call("redo")

        let svg = dir.appendingPathComponent("A0.svg").path
        try call("render_diagram", ["diagram": "A0", "path": svg])
        let text = try String(contentsOfFile: svg, encoding: .utf8)
        XCTAssertTrue(text.contains("Pick and pack") && text.contains("Sales policy") && text.hasPrefix("<svg"))

        try call("save_model")
        try call("open_model", ["path": path])
        let tree = try call("get_tree")
        let json = String(decoding: try JSONSerialization.data(withJSONObject: tree), as: UTF8.self)
        XCTAssertTrue(json.contains("Ship order") && json.contains("\"A3\""))
        let reread = try call("get_diagram", ["diagram": "A0"])
        XCTAssertEqual((reread["arrows"] as? [JSONObject])?.count, (a0["arrows"] as? [JSONObject])?.count)
    }

    /// Several outputs of one box start on a shared bend line; tidy_labels must give each its own.
    func testTidySeparatesMergedArrows() throws {
        let path = dir.appendingPathComponent("merge.rsf").path
        try call("new_model", ["name": "Merge", "top_activity": "Repair", "path": path])
        try call("connect", ["diagram": "A-0", "from": ["border": "top"], "to": ["box": "A0", "side": "control"], "name": "Rules"])
        try call("decompose", ["box": "A0", "children": ["Accept", "Fix", "Test"]])
        try call("connect", ["diagram": "A0", "from": ["border": "top"], "to": ["box": "A1", "side": "control"], "name": "Rules"])
        try call("connect", ["diagram": "A0", "from": ["box": "A1"], "to": ["box": "A2", "side": "input"], "name": "Device"])
        try call("connect", ["diagram": "A0", "from": ["box": "A2"], "to": ["box": "A3", "side": "input"], "name": "Fixed device"])
        try call("connect", ["diagram": "A0", "from": ["box": "A3"], "to": ["border": "right"], "name": "Repaired device"])
        try call("connect", ["diagram": "A0", "from": ["box": "A3"], "to": ["border": "right"], "name": "Test report"])
        try call("connect", ["diagram": "A0", "from": ["box": "A3"], "to": ["box": "A2", "side": "control"], "name": "Test remarks"])
        try call("tidy_labels", ["diagram": "A0"])
        let d = try call("get_diagram", ["diagram": "A0"])
        let arrows = try XCTUnwrap(d["arrows"] as? [JSONObject])
        let geometry = arrows.map { a -> (id: Int, name: String, pts: [FloatPoint]) in
            let pts = (a["points"] as? [[Double]] ?? []).map { FloatPoint($0[0], $0[1]) }
            return (a["id"] as? Int ?? 0, a["name"] as? String ?? "", pts)
        }
        XCTAssertTrue(AgentSession.merges(AgentSession.segments(geometry)).isEmpty, "\(arrows)")
        let issues = (d["issues"] as? [String]) ?? []
        XCTAssertFalse(issues.contains { $0.contains("on top of each other") }, "\(issues)")
    }

    func testReadsRealFixture() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Fixtures/Enterprise activity.rsf")
        try call("open_model", ["path": fixture.path])
        let d = try call("get_diagram", ["diagram": "A0"])
        let names = (d["boxes"] as? [JSONObject] ?? []).compactMap { $0["name"] as? String }
        XCTAssertEqual(Set(names), ["Administrative processes", "Support processes", "Basic processes"])
        XCTAssertEqual((d["arrows"] as? [JSONObject])?.count, 29)
        let cls = try call("list_classifiers")
        XCTAssertTrue(String(describing: cls).contains("Manpower"))
        let roles = try call("list_items", ["classifier": "Manpower"])
        XCTAssertEqual((roles["items"] as? [JSONObject])?.count, 13)
        try call("render_diagram", ["diagram": "A0", "path": dir.appendingPathComponent("ea.svg").path])
    }
}
