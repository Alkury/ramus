// Part of Ramus for macOS, GPL-3.0.
// Sample content mirroring the bundled "Enterprise activity" model; used by previews and the
// design preview app until a real document is attached.

import SwiftUI

public enum RamusSample {
    static let green = Color(red: 0.20, green: 0.86, blue: 0.38)
    static let red = Color(red: 0.90, green: 0.16, blue: 0.14)

    public static func populate(_ m: ShellModel) {
        m.tree[.models] = [
            TreeNode(id: "m", title: "Enterprise activity", number: "A-0", icon: .idef0Model, children: [
                TreeNode(id: "a0", title: "Enterprise activity", number: "A0", icon: .functionBox, children: [
                    TreeNode(id: "a1", title: "Administrative processes", number: "A1", icon: .functionBox),
                    TreeNode(id: "a2", title: "Support processes", number: "A2", icon: .functionBox),
                    TreeNode(id: "a3", title: "Basic processes", number: "A3", icon: .functionBox),
                ]),
            ]),
        ]
        m.tree[.classifiers] = [
            TreeNode(id: "c1", title: "Information", number: "1", icon: .folder, children: [
                TreeNode(id: "c11", title: "Documents", number: "1.1", icon: .qualifier),
                TreeNode(id: "c12", title: "Electronic information sources", number: "1.2", icon: .qualifier),
                TreeNode(id: "c13", title: "The information in any form", number: "1.3", icon: .qualifier),
            ]),
            TreeNode(id: "c2", title: "Resources", number: "2", icon: .folder, children: [
                TreeNode(id: "c21", title: "Manpower", number: "2.1", icon: .qualifier),
                TreeNode(id: "c22", title: "Technical resources", number: "2.2", icon: .qualifier),
                TreeNode(id: "c23", title: "Material resources", number: "2.3", icon: .qualifier),
                TreeNode(id: "c24", title: "Financial streams", number: "2.4", icon: .qualifier),
            ]),
            TreeNode(id: "c3", title: "Infrastructure", number: "3", icon: .folder, children: [
                TreeNode(id: "c31", title: "Constructions", number: "3.1", icon: .qualifier),
                TreeNode(id: "c32", title: "Technics", number: "3.2", icon: .qualifier),
                TreeNode(id: "c33", title: "Software", number: "3.3", icon: .qualifier),
            ]),
        ]
        m.openDiagrams = [a0, context]
        m.activeDiagramID = "a0"
        m.selection = ["b1"]
        m.selectedNode = "a0"
        m.canUndo = true
        m.inspectorTitle = "Administrative processes"
        m.inspectorFields = [
            .init(id: "name", title: "Name", value: .text("Administrative processes")),
            .init(id: "bg", title: "Background Color", value: .color(green)),
            .init(id: "fg", title: "Foreground Color", value: .color(.black)),
            .init(id: "font", title: "Font", value: .font("SF Pro 13")),
            .init(id: "type", title: "Activity Block Type", value: .choice("Operation", options: ["Operation", "Process", "Process Part", "Action", "Complex"])),
            .init(id: "owner", title: "Owner", value: .reference("")),
            .init(id: "status", title: "Status", value: .choice("Working", options: ["Working", "Draft", "Recommended", "Publication"])),
        ]
        m.description = "Management, planning and regulation of enterprise activity."
    }

    static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    public static var a0: DiagramScene {
        var sheet = DiagramScene.Sheet()
        sheet.date = "18.11.2019"; sheet.revision = "18.11.2019"; sheet.node = "A0"
        sheet.title = "Enterprise activity"; sheet.number = "2"; sheet.context = "■"
        let boxes: [DiagramScene.Box] = [
            .init(id: "b1", frame: CGRect(x: 190, y: 70, width: 150, height: 110), title: "Administrative processes", nodeNumber: "A1", fill: green),
            .init(id: "b2", frame: CGRect(x: 400, y: 345, width: 150, height: 62), title: "Support processes", nodeNumber: "A2", fill: green, hasChildren: false),
            .init(id: "b3", frame: CGRect(x: 630, y: 230, width: 150, height: 72), title: "Basic processes", nodeNumber: "A3", fill: green),
        ]
        let arrows: [DiagramScene.Arrow] = [
            .init(id: "c1", points: [p(215, 0), p(215, 70)], color: red),
            .init(id: "c2", points: [p(255, 0), p(255, 70)], color: red),
            .init(id: "c3", points: [p(295, 0), p(295, 70)], color: red),
            .init(id: "i1", points: [p(0, 95), p(190, 95)], width: 2.2),
            .init(id: "i2", points: [p(0, 122), p(190, 122)]),
            .init(id: "i3", points: [p(120, 122), p(120, 265), p(630, 265)], junctions: [p(120, 122)]),
            .init(id: "i4", points: [p(0, 285), p(630, 285)]),
            .init(id: "o1", points: [p(340, 85), p(1000, 85)], color: red, width: 1.8),
            .init(id: "o2", points: [p(340, 100), p(1000, 100)]),
            .init(id: "o3", points: [p(340, 122), p(700, 122), p(700, 230)], color: red),
            .init(id: "o4", points: [p(340, 145), p(480, 145), p(480, 345)], color: red.opacity(0.75)),
            .init(id: "o5", points: [p(340, 160), p(440, 160), p(440, 240), p(630, 240)]),
            .init(id: "fb", points: [p(780, 280), p(810, 280), p(810, 330), p(150, 330), p(150, 150), p(190, 150)], dash: [7, 5]),
            .init(id: "o6", points: [p(780, 245), p(1000, 245)], width: 1.8),
            .init(id: "o7", points: [p(780, 262), p(1000, 262)]),
            .init(id: "s1", points: [p(550, 375), p(670, 375), p(670, 302)], color: .teal),
            .init(id: "m1", points: [p(255, 500), p(255, 180)], color: .blue),
            .init(id: "m2", points: [p(255, 460), p(475, 460), p(475, 407)], color: .blue, junctions: [p(255, 460)]),
            .init(id: "m3", points: [p(475, 460), p(710, 460), p(710, 302)], color: .blue, junctions: [p(475, 460)]),
        ]
        let labels: [DiagramScene.Label] = [
            .init(id: "l1", frame: CGRect(x: 55, y: 18, width: 110, height: 34), text: "Decisions of proprietors", color: red, tilde: [p(150, 36), p(180, 36), p(190, 46), p(215, 46)]),
            .init(id: "l2", frame: CGRect(x: 330, y: 12, width: 120, height: 34), text: "Regulatory legal documents", color: red, tilde: [p(328, 26), p(310, 26), p(304, 34), p(295, 34)]),
            .init(id: "l3", frame: CGRect(x: 30, y: 58, width: 110, height: 32), text: "Entering cash flow", tilde: [p(125, 84), p(150, 84), p(155, 95)]),
            .init(id: "l4", frame: CGRect(x: 30, y: 300, width: 110, height: 32), text: "Material resources"),
            .init(id: "l5", frame: CGRect(x: 700, y: 0, width: 220, height: 64), text: "Model of processes; Coding and classification system; System of a regulation of processes and procedures", color: red, tilde: [p(880, 62), p(890, 72), p(884, 78), p(892, 85)]),
            .init(id: "l6", frame: CGRect(x: 380, y: 205, width: 120, height: 34), text: "Plan of indirect expenses", color: red),
            .init(id: "l7", frame: CGRect(x: 860, y: 205, width: 100, height: 20), text: "Sold goods", tilde: [p(900, 225), p(905, 235), p(898, 240), p(903, 245)]),
            .init(id: "l8", frame: CGRect(x: 850, y: 280, width: 120, height: 34), text: "Accompanying notes"),
            .init(id: "l9", frame: CGRect(x: 265, y: 430, width: 60, height: 18), text: "Staff", color: .blue),
            .init(id: "l10", frame: CGRect(x: 565, y: 385, width: 110, height: 50), text: "Means of transport; The industrial equipment", color: .teal),
            .init(id: "l11", frame: CGRect(x: 700, y: 135, width: 110, height: 34), text: "Production targets", color: red),
            .init(id: "l12", frame: CGRect(x: 760, y: 108, width: 100, height: 34), text: "Leaving cash flow"),
        ]
        return DiagramScene(id: "a0", sheet: sheet, boxes: boxes, arrows: arrows, labels: labels)
    }

    public static var context: DiagramScene {
        var sheet = DiagramScene.Sheet()
        sheet.node = "A-0"; sheet.title = "Enterprise activity"; sheet.number = "1"
        return DiagramScene(id: "ctx", sheet: sheet, boxes: [
            .init(id: "b0", frame: CGRect(x: 410, y: 220, width: 180, height: 100), title: "Enterprise activity", nodeNumber: "A0", fill: green),
        ], arrows: [
            .init(id: "x1", points: [p(0, 250), p(410, 250)], width: 2.2),
            .init(id: "x2", points: [p(590, 250), p(1000, 250)], color: red),
            .init(id: "x3", points: [p(500, 0), p(500, 220)], color: red),
            .init(id: "x4", points: [p(500, 520), p(500, 320)], color: .blue),
        ], labels: [])
    }
}
