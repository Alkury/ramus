// Part of Ramus for macOS, GPL-3.0.
// The MCP tool list: names, descriptions and JSON schemas, each bound to an AgentSession call.

import Foundation

public struct Tool {
    public let name: String
    let title: String
    let description: String
    let properties: JSONObject
    let required: [String]
    let readOnly: Bool
    let run: (AgentSession, JSONObject) throws -> Any

    var descriptor: JSONObject {
        var schema: JSONObject = ["type": "object", "properties": properties]
        if !required.isEmpty { schema["required"] = required }
        return ["name": name, "title": title, "description": description, "inputSchema": schema,
                "annotations": ["title": title, "readOnlyHint": readOnly, "destructiveHint": name.hasPrefix("delete"),
                                "openWorldHint": false]]
    }
}

enum ToolCatalog {
    // Schema fragments.
    static func str(_ d: String) -> JSONObject { ["type": "string", "description": d] }
    static func num(_ d: String) -> JSONObject { ["type": "number", "description": d] }
    static func int(_ d: String) -> JSONObject { ["type": "integer", "description": d] }
    static func bool(_ d: String) -> JSONObject { ["type": "boolean", "description": d] }
    static func ref(_ d: String) -> JSONObject { ["type": ["integer", "string"], "description": d] }
    static func arr(_ items: JSONObject, _ d: String) -> JSONObject { ["type": "array", "items": items, "description": d] }
    static let anyRef: JSONObject = ["type": ["integer", "string"]]

    static let end: JSONObject = [
        "description": "Arrow end: {\"box\": id|code, \"side\": input|control|mechanism|output} or {\"border\": left|top|bottom|right} or {\"arrow\": id} (branch/join). Optional \"at\": 0..1 position along the side/arrow.",
        "type": ["object", "integer", "string"],
        "properties": [
            "box": ["type": ["integer", "string"], "description": "Box id or node code"],
            "side": ["type": "string", "enum": ["input", "control", "mechanism", "output", "left", "top", "bottom", "right"]],
            "border": ["type": "string", "enum": ["left", "top", "bottom", "right"]],
            "arrow": ["type": "integer"],
            "at": ["type": "number", "minimum": 0, "maximum": 1],
        ] as JSONObject,
    ]

    static let tools: [Tool] = [
        // Documents
        Tool(name: "open_model", title: "Open model", description: "Open an existing Ramus .rsf file. Closes the current one without saving.",
             properties: ["path": str("Path to the .rsf file")], required: ["path"], readOnly: true) { s, a in
            try s.open(path: J.string(a["path"]) ?? "")
        },
        Tool(name: "new_model", title: "New model",
             description: "Create a new document with one model and its top activity A0 on the context diagram A-0. Saved immediately if path is given.",
             properties: ["name": str("Model name, e.g. \"Order fulfilment\""),
                          "type": ["type": "string", "enum": ["IDEF0", "DFD", "DFDS"], "description": "Notation of the context diagram (default IDEF0)"],
                          "top_activity": str("Name of the A0 box (default: the model name)"),
                          "author": str("Frame AUTHOR (e.g. student name)"), "project": str("Frame PROJECT"),
                          "used_at": str("Frame USED AT (organisation, group)"), "definition": str("Purpose / viewpoint text"),
                          "path": str("Where to save the .rsf (optional)")],
             required: ["name"], readOnly: false) { s, a in
            try s.newModel(path: J.string(a["path"]), name: J.string(a["name"]) ?? "Model", type: J.string(a["type"]) ?? "IDEF0",
                           topActivity: J.string(a["top_activity"]),
                           projectInfo: ModelFactory.ProjectInfo(author: J.string(a["author"]) ?? "", projectName: J.string(a["project"]) ?? "",
                                                          usedAt: J.string(a["used_at"]) ?? "", definition: J.string(a["definition"]) ?? ""))
        },
        Tool(name: "set_frame_info", title: "Frame fields",
             description: "Fill the IDEF0 frame: AUTHOR, PROJECT, USED AT, definition (whole model) and STATUS (one diagram, or all if no diagram is given). Long values wrap inside their cells.",
             properties: ["model": ref("Model id or name (optional)"), "diagram": ref("Diagram for STATUS only (optional)"),
                          "author": str("AUTHOR"), "project": str("PROJECT"), "used_at": str("USED AT"), "definition": str("Definition"),
                          "status": ["type": "string", "enum": ["working", "draft", "recommended", "publication"]]],
             required: [], readOnly: false) { s, a in
            try s.setFrameInfo(model: a["model"], diagram: a["diagram"], author: J.string(a["author"]), project: J.string(a["project"]),
                               usedAt: J.string(a["used_at"]), definition: J.string(a["definition"]), status: J.string(a["status"]))
        },
        Tool(name: "add_model", title: "Add model", description: "Add another model (with its A0 box) to the open document.",
             properties: ["name": str("Model name"), "type": ["type": "string", "enum": ["IDEF0", "DFD", "DFDS"]],
                          "top_activity": str("Name of the A0 box")],
             required: ["name"], readOnly: false) { s, a in
            try s.createModel(name: J.string(a["name"]) ?? "Model", type: J.string(a["type"]) ?? "IDEF0", topActivity: J.string(a["top_activity"]))
        },
        Tool(name: "save_model", title: "Save", description: "Save the document as .rsf (to its path, or to a new path).",
             properties: ["path": str("Optional new path")], required: [], readOnly: false) { s, a in
            try s.save(path: J.string(a["path"]))
        },
        Tool(name: "model_info", title: "Document info", description: "Path, models, classifier count and undo state of the open document.",
             properties: [:], required: [], readOnly: true) { s, _ in try s.info() },

        // Structure
        Tool(name: "get_tree", title: "Activity tree",
             description: "The decomposition tree of every model (or one): ids, node codes (A0, A1, A12…), names, which boxes have child diagrams.",
             properties: ["model": ref("Model id or name (optional)")], required: [], readOnly: true) { s, a in
            ["models": try s.tree(model: a["model"])]
        },
        Tool(name: "get_diagram", title: "Read diagram",
             description: "Structured content of one diagram: boxes (id, code, name, bounds), arrows (id, name, from/to as box+side, border with ICOM code, or junction; polyline), notes and rule issues. Use this instead of pictures.",
             properties: ["diagram": ref("Diagram as the id or node code of the box it decomposes (\"A-0\" = context, \"A0\", \"A12\")"),
                          "model": ref("Model id or name when codes repeat across models")],
             required: ["diagram"], readOnly: true) { s, a in
            try s.describeDiagram(a["diagram"], model: a["model"])
        },
        Tool(name: "validate", title: "Check model",
             description: "IDEF0 checks on every diagram: boxes without output or control, unnamed boxes/arrows, box counts outside 3–6, overlaps.",
             properties: ["model": ref("Model id or name (optional)")], required: [], readOnly: true) { s, a in
            try s.validateModel(a["model"])
        },

        // Editing diagrams
        Tool(name: "add_box", title: "Add box",
             description: "Add an activity box (or DFD external entity / data store, DFDS role) to a diagram. Position is chosen automatically when x/y are omitted.",
             properties: ["diagram": ref("Diagram (id or code of the decomposed box)"), "name": str("Box name"),
                          "kind": ["type": "string", "enum": ["activity", "external_entity", "data_store", "role"]],
                          "x": num("Left, diagram units"), "y": num("Top"), "w": num("Width (default 132)"), "h": num("Height (default 66)")],
             required: ["diagram", "name"], readOnly: false) { s, a in
            try s.addBox(diagram: a["diagram"], name: J.string(a["name"]) ?? "", kind: J.string(a["kind"]),
                         x: J.double(a["x"]), y: J.double(a["y"]), w: J.double(a["w"]), h: J.double(a["h"]))
        },
        Tool(name: "decompose", title: "Decompose box",
             description: "Create the child diagram of a box with named sub-activities placed on the IDEF0 staircase. Arrows already attached to the box become ICOM stubs on the new diagram's border.",
             properties: ["box": ref("Box id or code"), "children": arr(["type": "string"], "Names of the sub-activities, in order (3–6 recommended)"),
                          "type": ["type": "string", "enum": ["IDEF0", "DFD", "DFDS"]],
                          "template": ["type": "string", "enum": ["simple", "classic", "detailed"], "description": "Layout template (default simple)"]],
             required: ["box"], readOnly: false) { s, a in
            try s.decompose(box: a["box"], children: (a["children"] as? [Any])?.compactMap(J.string) ?? [], count: J.int(a["count"]),
                            type: J.string(a["type"]), template: J.string(a["template"]))
        },
        Tool(name: "add_level", title: "Add level",
             description: "Insert a level: a new box with the same name, look, arrows and diagram replaces the box; the box keeps only it (as '(context)').",
             properties: ["box": ref("Box id or code")], required: ["box"], readOnly: false) { s, a in try s.addLevel(box: a["box"]) },
        Tool(name: "remove_level", title: "Remove level",
             description: "Remove a level: a box whose diagram holds exactly one box takes that box's diagram back.",
             properties: ["box": ref("Box id or code")], required: ["box"], readOnly: false) { s, a in try s.removeLevel(box: a["box"]) },
        Tool(name: "connect", title: "Draw arrow",
             description: "Draw an arrow on a diagram between box sides, the frame border or existing arrows, routed by Ramus. Name it to create/reuse the data/resource stream.",
             properties: ["diagram": ref("Diagram containing both ends"), "from": end, "to": end, "name": str("Arrow label")],
             required: ["diagram", "from", "to"], readOnly: false) { s, a in
            try s.connect(diagram: a["diagram"], from: a["from"], to: a["to"], name: J.string(a["name"]))
        },
        Tool(name: "rename", title: "Rename", description: "Rename a box (id or code) or an arrow (id).",
             properties: ["target": ref("Box id/code or arrow id"), "name": str("New name")], required: ["target", "name"], readOnly: false) { s, a in
            try s.rename(a["target"], name: J.string(a["name"]) ?? "")
        },
        Tool(name: "move_box", title: "Move / resize box", description: "Set a box's position and/or size; attached arrows follow.",
             properties: ["box": ref("Box id or code"), "x": num("Left"), "y": num("Top"), "w": num("Width"), "h": num("Height")],
             required: ["box"], readOnly: false) { s, a in
            try s.moveBox(a["box"], x: J.double(a["x"]), y: J.double(a["y"]), w: J.double(a["w"]), h: J.double(a["h"]))
        },
        Tool(name: "layout_diagram", title: "Auto-layout",
             description: "Arrange the boxes of a diagram on the IDEF0 staircase in node order and straighten arrows.",
             properties: ["diagram": ref("Diagram id or code")], required: ["diagram"], readOnly: false) { s, a in
            try s.layout(diagram: a["diagram"])
        },
        Tool(name: "tidy_labels", title: "Tidy arrow labels",
             description: "Clean a diagram up: move different arrows that run on top of each other onto lines of their own (branches of one arrow may share a line), then re-size and re-place every arrow label next to its arrow, away from boxes, other labels and lines.",
             properties: ["diagram": ref("Diagram id or code")], required: ["diagram"], readOnly: false) { s, a in
            try s.tidyLabels(diagram: a["diagram"])
        },
        Tool(name: "delete", title: "Delete", description: "Delete boxes (with their arrows) or arrows, by id/code.",
             properties: ["targets": arr(anyRef, "Box ids/codes and/or arrow ids")], required: ["targets"], readOnly: false) { s, a in
            try s.delete(a["targets"] as? [Any] ?? [a["targets"] as Any])
        },
        Tool(name: "set_style", title: "Style",
             description: "Colours and font of boxes or arrows. Colours as #RRGGBB or names (green, yellow…).",
             properties: ["targets": arr(anyRef, "Box ids/codes and/or arrow ids"), "fill": str("Box background"),
                          "text_color": str("Box text colour"), "line_color": str("Arrow colour"),
                          "font_size": int("Font size"), "bold": bool("Bold text")],
             required: ["targets"], readOnly: false) { s, a in
            try s.setStyle(a["targets"] as? [Any] ?? [], fill: a["fill"], textColor: a["text_color"], lineColor: a["line_color"],
                           fontSize: J.int(a["font_size"]), bold: J.bool(a["bold"]))
        },
        Tool(name: "add_note", title: "Add note", description: "Free text on a diagram (e.g. purpose and viewpoint on A-0).",
             properties: ["diagram": ref("Diagram"), "text": str("Text"), "x": num("Left"), "y": num("Top")],
             required: ["diagram", "text", "x", "y"], readOnly: false) { s, a in
            try s.addNote(diagram: a["diagram"], text: J.string(a["text"]) ?? "", x: J.double(a["x"]) ?? 20, y: J.double(a["y"]) ?? 20)
        },
        Tool(name: "link_arrow_items", title: "Link arrow to items",
             description: "Attach classifier items to an arrow (what the arrow carries: documents, resources…), or detach them.",
             properties: ["arrow": int("Arrow id"), "items": arr(["type": "integer"], "Item ids"), "remove": bool("Detach instead")],
             required: ["arrow", "items"], readOnly: false) { s, a in
            try s.linkItems(arrow: J.int(a["arrow"]) ?? -1, items: (a["items"] as? [Any] ?? []).compactMap(J.int), remove: J.bool(a["remove"]) ?? false)
        },
        Tool(name: "undo", title: "Undo", description: "Undo the last change.", properties: [:], required: [], readOnly: false) { s, _ in try s.undo() },
        Tool(name: "redo", title: "Redo", description: "Redo the last undone change.", properties: [:], required: [], readOnly: false) { s, _ in try s.redo() },

        // Output
        Tool(name: "render_diagram", title: "Render SVG",
             description: "Vector picture of a diagram with its IDEF0 frame. Pass path to write a file (recommended) instead of returning the SVG text.",
             properties: ["diagram": ref("Diagram id or code"), "path": str("Output .svg path")], required: ["diagram"], readOnly: true) { s, a in
            try s.renderSVG(diagram: a["diagram"], path: J.string(a["path"]))
        },

        // Classifiers
        Tool(name: "list_classifiers", title: "Classifiers", description: "The classifier (catalog) tree: ids, names, item counts.",
             properties: [:], required: [], readOnly: true) { s, _ in ["classifiers": try s.listClassifiers()] },
        Tool(name: "create_classifier", title: "New classifier",
             description: "Create a classifier (e.g. Roles, Documents, Systems) with optional extra attributes.",
             properties: ["name": str("Name"),
                          "attributes": arr(["type": "object", "properties": ["name": ["type": "string"],
                                                                              "type": ["type": "string", "description": "text, number, integer, date, boolean, html, currency, variant, file"]]],
                                            "Extra columns")],
             required: ["name"], readOnly: false) { s, a in
            try s.createClassifier(name: J.string(a["name"]) ?? "", attributes: a["attributes"] as? [JSONObject] ?? [])
        },
        Tool(name: "add_attribute", title: "Add attribute", description: "Add a column (attribute) to a classifier.",
             properties: ["classifier": ref("Classifier id or name"), "name": str("Attribute name"),
                          "type": str("text, number, integer, date, boolean, html, currency, variant, file")],
             required: ["classifier", "name"], readOnly: false) { s, a in
            try s.addAttribute(classifier: a["classifier"], name: J.string(a["name"]) ?? "", type: J.string(a["type"]))
        },
        Tool(name: "list_items", title: "Classifier items", description: "Items of a classifier as a tree (id, code, name, parent, attribute values).",
             properties: ["classifier": ref("Classifier id or name")], required: ["classifier"], readOnly: true) { s, a in
            try s.listItems(classifier: a["classifier"])
        },
        Tool(name: "add_items", title: "Add items",
             description: "Add items to a classifier in one call; parent may be an id or the name of an item added earlier in the same call.",
             properties: ["classifier": ref("Classifier id or name"),
                          "items": arr(["type": "object", "properties": ["name": ["type": "string"], "parent": anyRef,
                                                                         "values": ["type": "object", "description": "attribute name → value"]],
                                        "required": ["name"]], "Items to add, parents before children")],
             required: ["classifier", "items"], readOnly: false) { s, a in
            try s.addItems(classifier: a["classifier"], items: a["items"] as? [JSONObject] ?? [])
        },
        Tool(name: "set_item_values", title: "Set item values", description: "Set attribute values of an item (attribute name or id → value as text).",
             properties: ["item": int("Item id"), "values": ["type": "object", "description": "attribute → value"]],
             required: ["item", "values"], readOnly: false) { s, a in
            try s.setValues(item: J.int(a["item"]) ?? -1, values: a["values"] as? JSONObject ?? [:])
        },
        Tool(name: "delete_items", title: "Delete items", description: "Delete classifier items (children before parents).",
             properties: ["classifier": ref("Classifier id or name"), "ids": arr(["type": "integer"], "Item ids")],
             required: ["classifier", "ids"], readOnly: false) { s, a in
            try s.deleteItems(classifier: a["classifier"], ids: (a["ids"] as? [Any] ?? []).compactMap(J.int))
        },
        Tool(name: "export_classifier_xlsx", title: "Export to Excel", description: "Write a classifier's table to an .xlsx file.",
             properties: ["classifier": ref("Classifier id or name"), "path": str("Output .xlsx path")],
             required: ["classifier", "path"], readOnly: true) { s, a in
            try s.exportClassifier(a["classifier"], path: J.string(a["path"]) ?? "")
        },

        Tool(name: "export_catalogs", title: "Export catalogs",
             description: "Write the chosen catalogs (attributes, item tree, values) to a new .rsf file — Java's File ▸ Export Catalogs.",
             properties: ["catalogs": arr(anyRef, "Classifier ids or names"), "path": str("Output .rsf path")],
             required: ["catalogs", "path"], readOnly: true) { s, a in
            try s.exportCatalogs((a["catalogs"] as? [Any]) ?? [], path: J.string(a["path"]) ?? "")
        },
        Tool(name: "import_catalogs", title: "Import catalogs",
             description: "Copy catalogs from another .rsf into the open model, matching catalogs, attributes and items by name.",
             properties: ["path": str("Source .rsf"), "catalogs": arr(anyRef, "Names to import (default: all)"),
                          "update_existing": bool("Update items that already exist (default true) or skip them")],
             required: ["path"], readOnly: false) { s, a in
            try s.importCatalogs(path: J.string(a["path"]) ?? "", names: (a["catalogs"] as? [Any])?.compactMap(J.string),
                                 updateExisting: J.bool(a["update_existing"]) ?? true)
        },

        // Reports
        Tool(name: "list_reports", title: "Reports", description: "Reports stored in the model.",
             properties: [:], required: [], readOnly: true) { s, _ in ["reports": try s.listReports()] },
        Tool(name: "run_report", title: "Run report", description: "Run a stored report and return or save its HTML.",
             properties: ["report": ref("Report id or name"), "path": str("Output .html path (optional)")],
             required: ["report"], readOnly: true) { s, a in
            try s.runReport(a["report"], path: J.string(a["path"]))
        },
    ]
}

/// Public lookup of tools for hosts (the command-line launcher, the app).
public enum ToolCatalogAccess {
    public static var names: [String] { ToolCatalog.tools.map(\.name) }
    public static func tool(_ name: String) -> Tool { ToolCatalog.tools.first { $0.name == name }! }
}
