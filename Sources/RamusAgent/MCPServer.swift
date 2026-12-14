// Part of Ramus for macOS, GPL-3.0.
// Model Context Protocol server (JSON-RPC 2.0, newline-delimited over stdio) exposing AgentSession.

import Foundation

public final class MCPServer {
    public static let version = "3.0.0"
    static let protocolVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]

    let session = AgentSession()
    private let output: FileHandle

    /// `output` receives protocol messages only; everything libraries print must go elsewhere.
    public init(output: FileHandle) { self.output = output }

    public static let instructions = """
    Ramus builds business-process models in IDEF0 and DFD notation and saves them as .rsf files \
    (compatible with Ramus for Java/Windows).

    Workflow: open_model or new_model → get_tree / get_diagram to see the structure → edit with \
    add_box, connect, decompose, rename, delete → validate → save_model. Every edit is one undo step \
    (undo / redo).

    Addressing: boxes and diagrams are given by id or by node code ("A0", "A12"; "A-0" is the context \
    diagram). A diagram is the decomposition of its parent box, so the diagram of A1 shows A11, A12…. \
    Arrows are given by id (from get_diagram).

    IDEF0 arrow rules: an arrow starts at a box output (right side), the left/top/bottom frame border, \
    or an existing arrow (branch); it ends at a box input (left), control (top) or mechanism (bottom), \
    the right frame border, or an existing arrow (join). Every box needs at least one control and one \
    output. Arrows drawn to a box before it is decomposed appear as ICOM stubs (I1, C1, O1, M1) on its \
    child diagram — connect them there with {"border": …}.

    Presentation rules (follow them so diagrams read like a teacher expects):
    - Fill the frame with set_frame_info (or new_model author/project/used_at): long values wrap inside \
    their cells automatically.
    - Name boxes with a verb phrase and arrows with a short noun phrase (2–4 words); labels are sized to \
    their text at 10 pt and placed beside their own arrow, never across a box or another label, with as \
    few line crossings as possible.
    - Different arrows must never run on top of each other: two outputs of one box, or two controls \
    from the top, need lines of their own. Only branches of one arrow (same name, split at a junction) \
    may share a line. get_diagram/validate report merged arrows; tidy_labels moves them apart.
    - After moving boxes or adding many arrows, call tidy_labels on the diagram (it separates merged \
    arrows, then re-places labels); keep 3–6 boxes per \
    diagram and let decompose/layout_diagram place them on the IDEF0 staircase.
    - Run validate before save_model and fix every issue it reports.

    get_diagram returns boxes, arrows (from/to as box+side, border or junction), coordinates in diagram \
    units and an "issues" list; prefer it over rendering. render_diagram writes an SVG when a picture is \
    actually needed.
    """

    // MARK: Loop

    public func run() {
        while let line = readLine(strippingNewline: true) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            guard let data = trimmed.data(using: .utf8),
                  let msg = try? JSONSerialization.jsonObject(with: data) else {
                send(["jsonrpc": "2.0", "id": NSNull(), "error": ["code": -32700, "message": "Parse error"]])
                continue
            }
            if let batch = msg as? [JSONObject] {
                let replies = batch.compactMap(handle)
                if !replies.isEmpty { sendRaw(J.encode(replies)) }
            } else if let obj = msg as? JSONObject, let reply = handle(obj) {
                send(reply)
            }
        }
        session.close()
    }

    func send(_ o: JSONObject) { sendRaw(J.encode(o)) }

    func sendRaw(_ s: String) {
        output.write(Data((s + "\n").utf8))
    }

    /// Handles one message; nil for notifications.
    public func handle(_ msg: JSONObject) -> JSONObject? {
        let id = msg["id"]
        guard let method = msg["method"] as? String else {
            return id == nil ? nil : error(id, -32600, "Invalid request")
        }
        let params = msg["params"] as? JSONObject ?? [:]
        let isNotification = id == nil || id is NSNull && msg.keys.contains("id") == false
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? Self.protocolVersions[0]
            return result(id, [
                "protocolVersion": Self.protocolVersions.contains(asked) ? asked : Self.protocolVersions[0],
                "capabilities": ["tools": ["listChanged": false]],
                "serverInfo": ["name": "ramus", "title": "Ramus (IDEF0 / DFD modeller)", "version": Self.version],
                "instructions": Self.instructions,
            ])
        case "notifications/initialized", "notifications/cancelled", "initialized":
            return nil
        case "ping":
            return result(id, [:])
        case "tools/list":
            return result(id, ["tools": ToolCatalog.tools.map(\.descriptor)])
        case "tools/call":
            guard let name = params["name"] as? String else { return error(id, -32602, "Missing tool name") }
            let args = params["arguments"] as? JSONObject ?? [:]
            guard let tool = ToolCatalog.tools.first(where: { $0.name == name }) else {
                return error(id, -32602, "Unknown tool: \(name)")
            }
            return result(id, call(tool, args))
        default:
            return isNotification ? nil : error(id, -32601, "Method not found: \(method)")
        }
    }

    public func call(_ tool: Tool, _ args: JSONObject) -> JSONObject {
        do {
            let value = try tool.run(session, args)
            // SVG and HTML are returned as their own text block so clients can use them directly.
            if let o = value as? JSONObject, let svg = o["svg"] as? String {
                var meta = o; meta["svg"] = nil
                return ["content": [["type": "text", "text": J.encode(meta)], ["type": "text", "text": svg]]]
            }
            if let o = value as? JSONObject, let html = o["html"] as? String {
                var meta = o; meta["html"] = nil
                return ["content": [["type": "text", "text": J.encode(meta)], ["type": "text", "text": html]]]
            }
            var r: JSONObject = ["content": [["type": "text", "text": J.encode(value)]]]
            if let o = value as? JSONObject { r["structuredContent"] = o }
            return r
        } catch {
            let text = (error as? AgentError)?.message ?? String(describing: error)
            return ["content": [["type": "text", "text": text]], "isError": true]
        }
    }

    func result(_ id: Any?, _ r: JSONObject) -> JSONObject { ["jsonrpc": "2.0", "id": id ?? NSNull(), "result": r] }

    func error(_ id: Any?, _ code: Int, _ message: String) -> JSONObject {
        ["jsonrpc": "2.0", "id": id ?? NSNull(), "error": ["code": code, "message": message]]
    }
}
