// Part of Ramus for macOS, GPL-3.0.
// Plain view-state values the presentational layer draws. The RamusUI module builds these from
// the engine (RamusCore / RamusIDEF0); nothing here knows about the backend.

import SwiftUI

public struct TreeNode: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var number: String
    public var icon: RamusIcon
    public var children: [TreeNode]?

    public init(id: String, title: String, number: String = "", icon: RamusIcon, children: [TreeNode]? = nil) {
        self.id = id; self.title = title; self.number = number; self.icon = icon; self.children = children
    }
}

public enum Workspace: String, CaseIterable, Identifiable, Sendable {
    case models, classifiers, elements, reports, charts
    public var id: String { rawValue }
    public var title: LocalizedStringKey {
        switch self {
        case .models: "Models"
        case .classifiers: "Classifiers"
        case .elements: "Elements"
        case .reports: "Reports"
        case .charts: "Charts"
        }
    }
    public var icon: RamusIcon {
        switch self {
        case .models: .workspaceModels
        case .classifiers: .workspaceClassifiers
        case .elements: .workspaceElements
        case .reports: .workspaceReports
        case .charts: .workspaceCharts
        }
    }
}

public enum DiagramTool: String, CaseIterable, Identifiable, Sendable {
    case cursor, function, arrow, tilde, text, externalReference, dataStore, role
    public var id: String { rawValue }
    public var icon: RamusIcon {
        switch self {
        case .cursor: .cursor
        case .function: .functionBox
        case .arrow: .arrow
        case .tilde: .tilde
        case .text: .text
        case .externalReference: .externalReference
        case .dataStore: .dataStore
        case .role: .dfdsRole
        }
    }
    public var title: LocalizedStringKey {
        switch self {
        case .cursor: "Select"
        case .function: "Activity Box"
        case .arrow: "Arrow"
        case .tilde: "Squiggle"
        case .text: "Text"
        case .externalReference: "External Entity"
        case .dataStore: "Data Store"
        case .role: "Role"
        }
    }
    public var shortcut: KeyEquivalent {
        switch self {
        case .cursor: "v"
        case .function: "b"
        case .arrow: "a"
        case .tilde: "s"
        case .text: "t"
        case .externalReference: "e"
        case .dataStore: "d"
        case .role: "r"
        }
    }
    /// Tools that exist only in DFD / DFDS notations.
    public var isDFDOnly: Bool { self == .externalReference || self == .dataStore || self == .role }
}

// MARK: - Diagram scene

public struct DiagramScene: Identifiable, Sendable {
    public struct Box: Identifiable, Sendable {
        public enum Kind: Sendable { case function, externalReference, dataStore, role }
        public var id: String
        public var kind: Kind
        public var frame: CGRect
        public var title: String
        public var nodeNumber: String
        public var fill: Color
        public var textColor: Color
        public var font: Font
        public var hasChildren: Bool

        public init(id: String, kind: Kind = .function, frame: CGRect, title: String, nodeNumber: String,
                    fill: Color, textColor: Color = .black, font: Font = .system(size: 13),
                    hasChildren: Bool = true) {
            self.id = id; self.kind = kind; self.frame = frame; self.title = title
            self.nodeNumber = nodeNumber; self.fill = fill; self.textColor = textColor
            self.font = font; self.hasChildren = hasChildren
        }
    }

    public struct Arrow: Identifiable, Sendable {
        public enum Head: Sendable { case none, arrow, tunnelRound, tunnelSquare }
        public var id: String
        public var points: [CGPoint]
        public var color: Color
        public var width: CGFloat
        public var dash: [CGFloat]
        public var end: Head
        /// Junction dots (branch / join points) on this arrow.
        public var junctions: [CGPoint]

        public init(id: String, points: [CGPoint], color: Color = .primary, width: CGFloat = 1.2,
                    dash: [CGFloat] = [], end: Head = .arrow, junctions: [CGPoint] = []) {
            self.id = id; self.points = points; self.color = color; self.width = width
            self.dash = dash; self.end = end; self.junctions = junctions
        }
    }

    public struct Label: Identifiable, Sendable {
        public var id: String
        public var frame: CGRect
        public var text: String
        public var color: Color
        public var font: Font
        public var alignment: TextAlignment
        /// Squiggle polyline that ties the label to its arrow, if shown.
        public var tilde: [CGPoint]

        public init(id: String, frame: CGRect, text: String, color: Color = .primary,
                    font: Font = .system(size: 12), alignment: TextAlignment = .leading, tilde: [CGPoint] = []) {
            self.id = id; self.frame = frame; self.text = text; self.color = color
            self.font = font; self.alignment = alignment; self.tilde = tilde
        }
    }

    /// The IDEF0 "kit" frame around a diagram.
    public struct Sheet: Sendable {
        public var usedAt = ""
        public var author = ""
        public var project = ""
        public var date = ""
        public var revision = ""
        public var notes = "1 2 3 4 5 6 7 8 9 10"
        public var status = 0            // 0 working, 1 draft, 2 recommended, 3 publication
        public var reader = ""
        public var readerDate = ""
        public var context = "TOP"
        public var node = "A0"
        public var title = ""
        public var number = ""
        public init() {}
    }

    public var id: String
    public var size: CGSize
    public var sheet: Sheet
    public var boxes: [Box]
    public var arrows: [Arrow]
    public var labels: [Label]

    public init(id: String, size: CGSize = CGSize(width: 1000, height: 560), sheet: Sheet = Sheet(),
                boxes: [Box] = [], arrows: [Arrow] = [], labels: [Label] = []) {
        self.id = id; self.size = size; self.sheet = sheet
        self.boxes = boxes; self.arrows = arrows; self.labels = labels
    }
}

public struct InspectorField: Identifiable, Sendable {
    public enum Value: Sendable {
        case text(String)
        case multiline(String)
        case color(Color)
        case font(String)
        case choice(String, options: [String])
        case toggle(Bool)
        case number(Double)
        case reference(String)
    }
    public var id: String
    public var title: String
    public var value: Value
    public init(id: String, title: String, value: Value) { self.id = id; self.title = title; self.value = value }
}
