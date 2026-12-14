// Part of Ramus for macOS, GPL-3.0.
// "Classic preview": the diagrams exactly as Ramus for Java/Windows showed them (cream paper,
// black lines, the original frame), page by page — for teachers used to the original look.

import AppKit
import RamusDesign
import RamusIDEF0
import SwiftUI

struct ClassicPreview: View {
    let session: DocumentSession
    @State private var index = 0
    @Environment(\.dismiss) private var dismiss

    /// Java's default diagram paper (MovingArea background).
    static let paper = Color(red: 1, green: 1, blue: 0.9)

    var pages: [NFunction] { session.printableFunctions(.wholeModel) }

    var body: some View {
        let fs = pages
        VStack(spacing: 0) {
            HStack(spacing: RamusTheme.Space.m) {
                Text("Classic Preview").font(.headline)
                Text("As in Ramus for Windows").foregroundStyle(.secondary)
                Spacer()
                Button { index = max(0, index - 1) } label: { Image(systemName: "chevron.left") }
                    .disabled(index == 0).keyboardShortcut(.leftArrow, modifiers: [])
                Text(fs.isEmpty ? "–" : "\(index + 1) / \(fs.count)").monospacedDigit().frame(minWidth: 54)
                Button { index = min(fs.count - 1, index + 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(index >= fs.count - 1).keyboardShortcut(.rightArrow, modifiers: [])
                Button { DiagramPrinting.print(session, scope: .wholeModel) } label: { Label("Print…", ramus: .print) }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(RamusTheme.Space.m)
            Divider()
            if fs.indices.contains(index) {
                ClassicPage(function: fs[index])
                    .id(fs[index].elementId)
                    .padding(RamusTheme.Space.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(white: 0.55))
            }
        }
        .frame(minWidth: 1000, minHeight: 720)
        .environment(\.colorScheme, .light)
        .onAppear {
            if let id = session.model.activeDiagramID, let i = fs.firstIndex(where: { "f\($0.elementId)" == id }) { index = i }
        }
    }
}

struct ClassicPage: View {
    let function: NFunction

    var body: some View {
        let e = DiagramEditor(function: function, measurer: CoreTextMeasurer(), headless: true)
        let page = CGSize(width: e.clientWidth, height: e.metrics.topPart + e.clientHeight + e.metrics.bottomPart)
        let model = e.renderModel, kit = e.frameKit, top = e.metrics.topPart, bottom = e.metrics.bottomPart
        let _ = e.close()
        GeometryReader { geo in
            let s = min(geo.size.width / page.width, geo.size.height / page.height)
            DiagramPage(model: model, kit: kit, top: top, bottom: bottom, showsGrid: false, classic: true)
                .frame(width: page.width, height: page.height)
                .background(ClassicPreview.paper)
                .scaleEffect(s, anchor: .topLeading)
                .frame(width: page.width * s, height: page.height * s, alignment: .topLeading)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

public extension DocumentSession {
    /// PNGs of every diagram in the classic (and modern light) look — smoke tests.
    func renderClassicPages(to dir: URL) throws -> [String] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var out: [String] = []
        for (id, f) in functions.sorted(by: { $0.key < $1.key }) where f.isHaveRealChilds || parents[id] == nil {
            for classic in [true, false] {
                let e = DiagramEditor(function: f, measurer: CoreTextMeasurer(), headless: true)
                let page = CGSize(width: e.clientWidth, height: e.metrics.topPart + e.clientHeight + e.metrics.bottomPart)
                let v = DiagramPage(model: e.renderModel, kit: e.frameKit, top: e.metrics.topPart, bottom: e.metrics.bottomPart,
                                    showsGrid: false, classic: classic)
                    .frame(width: page.width, height: page.height)
                    .background(classic ? ClassicPreview.paper : RamusTheme.Palette.canvas)
                    .environment(\.colorScheme, .light)
                e.close()
                let r = ImageRenderer(content: v); r.scale = 2
                guard let cg = r.cgImage, let d = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
                let name = "\(FunctionCodes.idef0Kod(f))-\(classic ? "classic" : "modern").png"
                try d.write(to: dir.appendingPathComponent(name)); out.append(name)
            }
        }
        return out
    }
}
