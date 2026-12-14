# Ramus MCP server (`ramus-mcp`)

`ramus-mcp` lets AI agents read and build Ramus models — IDEF0/DFD diagrams, classifiers,
reports — through the Model Context Protocol. It runs the same engine as the app, headless: agents
work with ids, node codes and structured JSON, not screenshots or mouse coordinates.

It ships inside the app: `Ramus.app/Contents/MacOS/ramus-mcp`.

## Connect a client

Claude Code:

```bash
claude mcp add ramus -- /Applications/Ramus.app/Contents/MacOS/ramus-mcp
```

Any client that takes a JSON config (Claude Desktop, Cursor, …):

```json
{
  "mcpServers": {
    "ramus": { "command": "/Applications/Ramus.app/Contents/MacOS/ramus-mcp" }
  }
}
```

Optional: `--open <file.rsf>` opens a model at start-up.

If the same file is open in the Ramus window and has no unsaved edits there, the window reloads
automatically each time the agent calls `save_model`, so you can watch the model being built.

## Tools

| Group | Tools |
|---|---|
| Documents | `open_model`, `new_model`, `add_model`, `save_model`, `model_info` |
| Reading | `get_tree`, `get_diagram`, `validate` |
| Diagrams | `add_box`, `decompose`, `connect`, `rename`, `move_box`, `layout_diagram`, `tidy_labels`, `delete`, `set_style`, `add_note`, `link_arrow_items`, `undo`, `redo` |
| Output | `render_diagram` (SVG with the IDEF0 frame) |
| Classifiers | `list_classifiers`, `create_classifier`, `add_attribute`, `list_items`, `add_items`, `set_item_values`, `delete_items`, `export_classifier_xlsx` |
| Reports | `list_reports`, `run_report` |

Every edit is one undo step.

### Addressing

- **Diagrams and boxes:** an element id, or a node code — `A-0` (context), `A0`, `A12`. The diagram
  of a box is its decomposition: `get_diagram {"diagram": "A1"}` shows A11, A12, ….
- **Arrows:** ids returned by `get_diagram` / `connect`.
- **Classifiers:** id or name. **Items:** id; within one `add_items` call a parent can be named.

### Arrow ends (`connect`)

```json
{"box": "A2", "side": "control"}     // input | control | mechanism | output
{"border": "left"}                   // left | top | bottom | right (frame)
{"arrow": 42}                        // branch from / join into an existing arrow
```

Optional `"at": 0..1` picks the position along the side; by default a free spot is chosen.

IDEF0 rules (enforced by the editor, explained in the error): arrows start at an output, the
left/top/bottom border or an arrow, and end at an input/control/mechanism, the right border or an
arrow.

Arrows drawn to a box before it is decomposed appear on its child diagram as ICOM stubs
(`"to": {"open": true}`). `connect` with `{"border": …}` and the same name **continues the stub**
instead of drawing a second arrow; connecting the same name again from the same border **branches**
through a junction.

### Typical session

```text
new_model      {"name": "Order fulfilment", "top_activity": "Fulfil customer orders", "path": "~/orders.rsf"}
connect        {"diagram": "A-0", "from": {"border": "left"},  "to": {"box": "A0", "side": "input"},     "name": "Customer order"}
connect        {"diagram": "A-0", "from": {"border": "top"},   "to": {"box": "A0", "side": "control"},   "name": "Sales policy"}
connect        {"diagram": "A-0", "from": {"border": "bottom"},"to": {"box": "A0", "side": "mechanism"}, "name": "Staff"}
connect        {"diagram": "A-0", "from": {"box": "A0"},       "to": {"border": "right"},                "name": "Shipped order"}
decompose      {"box": "A0", "children": ["Accept order", "Pick and pack", "Ship order"]}
connect        {"diagram": "A0", "from": {"border": "left"}, "to": {"box": "A1", "side": "input"}, "name": "Customer order"}
connect        {"diagram": "A0", "from": {"box": "A1"}, "to": {"box": "A2", "side": "input"}, "name": "Confirmed order"}
…
tidy_labels    {"diagram": "A0"}
validate       {}
save_model     {}
render_diagram {"diagram": "A0", "path": "~/A0.svg"}
```

### Clean diagrams

- Different arrows never run on top of each other. Two outputs of one box, or two controls from the
  top, get lines of their own; only branches of one arrow (same name, split at a junction) share a line.
- Labels sit beside their own arrow, never on a box, another label or a line; when there is no free
  spot beside the arrow, the label moves to free space nearby and is joined to it with a tilde.
- `tidy_labels` does both: it moves merged arrows apart (each move is tried and kept only if the
  diagram gets cleaner, never through a box), then re-places every label. `get_diagram` and
  `validate` report merged arrows as issues.

### What `get_diagram` returns

```json
{
  "diagram": {"id": 14, "node": "A0", "title": "Fulfil customer orders", "type": "IDEF0", "width": 800, "height": 444.0},
  "boxes":  [{"id": 27, "code": "A1", "name": "Accept order", "x": 108, "y": 60, "w": 156, "h": 87.4, "decomposed": false}],
  "arrows": [{"id": 15, "name": "Customer order", "from": {"border": "left"}, "to": {"box": 27, "side": "input"},
              "points": [[7, 103.5], [108, 103.5]], "label": {"x": 11, "y": 86.5, "w": 92, "h": 14.1}}],
  "issues": ["A3 'Ship order' has no output"]
}
```

Coordinates are diagram units (A4 page: 800 × 444 drawing area), origin top-left, y down.

## Protocol

JSON-RPC 2.0, one message per line on stdin/stdout (MCP stdio transport), protocol versions
2025-06-18, 2025-03-26 and 2024-11-05. Only protocol messages are written to stdout; diagnostics go
to stderr. Tool failures are returned as results with `isError: true` and a message that says how to
fix the call.

Tests: `Tests/RamusAgentTests/MCPServerTests.swift` builds a model the way an agent does and reads a
real fixture.
