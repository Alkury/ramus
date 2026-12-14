// Part of Ramus for macOS, GPL-3.0.
// The application icon, drawn in code so it can be re-rendered at any size.
// Motif: an IDEF0 activity box with its four ICOM arrows; the output forks like a branch
// ("ramus" is Latin for branch).

import SwiftUI

public struct RamusAppIcon: View {
    public init() {}

    public var body: some View {
        Canvas { ctx, size in
            let u = size.width / 1024
            // macOS icon grid: 824pt tile centred in a 1024pt canvas.
            let tile = CGRect(x: 100 * u, y: 100 * u, width: 824 * u, height: 824 * u)
            let tilePath = Path(roundedRect: tile, cornerRadius: 186 * u, style: .continuous)

            // Drop shadow under the tile.
            var shadow = ctx
            shadow.addFilter(.shadow(color: .black.opacity(0.32), radius: 22 * u, x: 0, y: 12 * u))
            shadow.fill(tilePath, with: .color(.black))

            // Background: deep green glass.
            ctx.fill(tilePath, with: .linearGradient(
                Gradient(colors: [Color(red: 0.16, green: 0.80, blue: 0.56),
                                  Color(red: 0.04, green: 0.47, blue: 0.40),
                                  Color(red: 0.02, green: 0.25, blue: 0.30)]),
                startPoint: CGPoint(x: tile.minX, y: tile.minY),
                endPoint: CGPoint(x: tile.maxX, y: tile.maxY)))

            var inner = ctx
            inner.clip(to: tilePath)

            // Soft light from the top-left, as on a thick glass slab.
            inner.fill(tilePath,
                       with: .radialGradient(Gradient(colors: [.white.opacity(0.30), .white.opacity(0)]),
                                             center: CGPoint(x: 380 * u, y: 110 * u),
                                             startRadius: 0, endRadius: 620 * u))

            // Faint diagram grid.
            var grid = Path()
            stride(from: tile.minX, through: tile.maxX, by: 103 * u).forEach {
                grid.move(to: CGPoint(x: $0, y: tile.minY)); grid.addLine(to: CGPoint(x: $0, y: tile.maxY))
            }
            stride(from: tile.minY, through: tile.maxY, by: 103 * u).forEach {
                grid.move(to: CGPoint(x: tile.minX, y: $0)); grid.addLine(to: CGPoint(x: tile.maxX, y: $0))
            }
            inner.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 2 * u)

            // Arrows.
            let stroke = StrokeStyle(lineWidth: 30 * u, lineCap: .round, lineJoin: .round)
            let box = CGRect(x: 352 * u, y: 392 * u, width: 320 * u, height: 240 * u)
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * u, y: y * u) }
            func head(at tip: CGPoint, angle: CGFloat) -> Path {
                var h = Path()
                let l = 54 * u
                h.move(to: CGPoint(x: tip.x + cos(angle + 2.5) * l, y: tip.y + sin(angle + 2.5) * l))
                h.addLine(to: tip)
                h.addLine(to: CGPoint(x: tip.x + cos(angle - 2.5) * l, y: tip.y + sin(angle - 2.5) * l))
                return h
            }
            var arrows = Path()
            // Input (left → box)
            arrows.move(to: p(170, 512)); arrows.addLine(to: p(322, 512))
            arrows.addPath(head(at: p(326, 512), angle: 0))
            // Control (top → box)
            arrows.move(to: p(512, 190)); arrows.addLine(to: p(512, 362))
            arrows.addPath(head(at: p(512, 366), angle: .pi / 2))
            // Mechanism (bottom → box)
            arrows.move(to: p(512, 834)); arrows.addLine(to: p(512, 662))
            arrows.addPath(head(at: p(512, 658), angle: -.pi / 2))
            // Output forks: one branch straight, one rising.
            arrows.move(to: p(672, 512)); arrows.addLine(to: p(846, 512))
            arrows.addPath(head(at: p(850, 512), angle: 0))
            arrows.move(to: p(736, 512))
            arrows.addQuadCurve(to: p(800, 448), control: p(800, 512))
            arrows.addLine(to: p(800, 330))
            arrows.addPath(head(at: p(800, 326), angle: -.pi / 2))
            inner.stroke(arrows, with: .color(.white.opacity(0.92)), style: stroke)

            // The activity box: bright glass with a specular top edge.
            let boxPath = Path(roundedRect: box, cornerRadius: 46 * u, style: .continuous)
            var boxShadow = inner
            boxShadow.addFilter(.shadow(color: .black.opacity(0.28), radius: 26 * u, x: 0, y: 16 * u))
            boxShadow.fill(boxPath, with: .color(.white))
            inner.fill(boxPath, with: .linearGradient(
                Gradient(colors: [.white, Color(red: 0.86, green: 0.96, blue: 0.92)]),
                startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)))
            // Node number tick, as in "A0".
            var tick = Path()
            tick.move(to: p(560, 584)); tick.addLine(to: p(626, 584))
            inner.stroke(tick, with: .color(Color(red: 0.04, green: 0.47, blue: 0.40).opacity(0.85)),
                         style: StrokeStyle(lineWidth: 22 * u, lineCap: .round))

            // Rim light.
            ctx.stroke(tilePath.strokedPath(.init(lineWidth: 3 * u)),
                       with: .linearGradient(Gradient(colors: [.white.opacity(0.55), .white.opacity(0.05)]),
                                             startPoint: CGPoint(x: tile.midX, y: tile.minY),
                                             endPoint: CGPoint(x: tile.midX, y: tile.maxY)))
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Contact sheet of every icon — used by the design tool and by Settings ▸ About.
public struct RamusIconGallery: View {
    public init() {}
    private let columns = Array(repeating: GridItem(.fixed(118), spacing: 8), count: 10)

    public var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(RamusIcon.allCases) { icon in
                VStack(spacing: 8) {
                    RamusIconView(icon)
                        .font(.system(size: 24, weight: .regular))
                        .frame(height: 34)
                        .foregroundStyle(icon.systemName == nil ? AnyShapeStyle(RamusTheme.Palette.accent)
                                                                : AnyShapeStyle(.primary))
                    Text(icon.rawValue)
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(width: 118, height: 76)
                .background(.quaternary.opacity(0.45),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(20)
    }
}
