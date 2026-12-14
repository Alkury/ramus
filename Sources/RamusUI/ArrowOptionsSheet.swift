// Part of Ramus for macOS, GPL-3.0.
// Arrow options (Java ArrowOptionstDialog): name, label visibility, the catalog items the arrow
// carries (its stream), colour, line style and font — applied as one undo step.

import AppKit
import RamusCore
import RamusDesign
import RamusIDEF0
import SwiftUI

struct ArrowOptionsSheet: View {
    let host: DiagramEditorHost
    let sectorId: Int
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var showText = true
    @State private var color = Color.black
    @State private var width = 1.0
    @State private var dashed = false
    @State private var fontSize = 10
    @State private var rows: [Int] = []
    @State private var catalogId: Int?
    private var engine: Engine? { host.editor?.engine }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Form {
                    Section("Arrow") {
                        TextField("Name", text: $name)
                        Toggle("Show label", isOn: $showText)
                    }
                    Section("Appearance") {
                        ColorPicker("Colour", selection: $color, supportsOpacity: false)
                        Picker("Line", selection: $width) {
                            Text("Thin").tag(1.0); Text("Medium").tag(2.0); Text("Thick").tag(3.0)
                        }
                        .pickerStyle(.segmented)
                        Toggle("Dashed", isOn: $dashed)
                        Stepper("Label size: \(fontSize) pt", value: $fontSize, in: 6...36)
                    }
                }
                .formStyle(.grouped)
                .frame(width: 300)
                Divider()
                itemsPane
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("OK") { apply(); dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.glassProminent)
            }
            .padding(RamusTheme.Space.l)
        }
        .frame(width: 660, height: 460)
        .onAppear(perform: load)
    }

    /// The catalog items carried by the arrow (Java "Stream" tab).
    var itemsPane: some View {
        let catalogs = (engine?.qualifiers() ?? []).filter { !$0.isSystem && !IDEF0Models.models(engine!).contains($0) }
        return VStack(alignment: .leading, spacing: RamusTheme.Space.s) {
            Text("Carries items").font(.subheadline.weight(.medium))
            Picker("Catalog", selection: $catalogId) {
                Text("Choose a catalog").tag(Int?.none)
                ForEach(catalogs, id: \.id) { Text($0.name).tag(Int?.some($0.id)) }
            }
            .labelsHidden()
            List {
                if let q = catalogId, let e = engine {
                    ForEach(e.elements(qualifierId: q), id: \.id) { el in
                        Toggle(el.name, isOn: Binding(get: { rows.contains(el.id) },
                                                      set: { on in if on { rows.append(el.id) } else { rows.removeAll { $0 == el.id } } }))
                    }
                }
            }
            if !rows.isEmpty {
                Text("\(rows.count) item(s) linked").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(RamusTheme.Space.l)
    }

    func load() {
        guard let e = host.editor, let ps = e.refactor.sectors.first(where: { $0.sector.elementId == sectorId }) else { return }
        name = ps.labelText
        showText = ps.isShowText
        color = Color(red: Double(ps.color.red) / 255, green: Double(ps.color.green) / 255, blue: Double(ps.color.blue) / 255)
        if case let .basic(w, _, _, _, d, _) = ps.stroke { width = max(1, min(3, w.rounded())); dashed = !(d ?? []).isEmpty }
        fontSize = ps.font.size
        rows = (ps.stream?.added ?? []).map(\.elementId)
        if let first = rows.first, let qid = engine?.element(withId: first)?.qualifierId { catalogId = qid }
    }

    func apply() {
        guard let e = host.editor, let ps = e.refactor.sectors.first(where: { $0.sector.elementId == sectorId }) else { return }
        var o = ArrowOptions()
        if name != ps.labelText { o.arrowName = name }
        o.showText = showText
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? .black
        o.color = RGBA(r: Int(ns.redComponent * 255), g: Int(ns.greenComponent * 255), b: Int(ns.blueComponent * 255))
        o.stroke = .basic(width: width, endCap: 2, lineJoin: 0, miterLimit: 10, dash: dashed ? [8, 5] : nil, dashPhase: 0)
        o.font = FontSpec(name: ps.font.name, style: ps.font.style, size: fontSize)
        o.rowIds = rows
        e.applyArrowOptions(sectorId: sectorId, o)
    }
}
