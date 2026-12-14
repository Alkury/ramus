// Part of Ramus for macOS, GPL-3.0.
// Design tool: validates the icon set against the legacy bitmaps and renders design artefacts.
//   ramus-design-tool <outDir> [legacyRepoRoot]

import AppKit
import RamusDesign
import SwiftUI

let args = CommandLine.arguments
let outDir = URL(fileURLWithPath: args.count > 1 ? args[1] : "design-out")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

@MainActor func png<V: View>(_ view: V, scale: CGFloat = 2, to name: String) throws {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let cg = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
    let rep = NSBitmapImageRep(cgImage: cg)
    try rep.representation(using: .png, properties: [:])!.write(to: outDir.appendingPathComponent(name))
    print("wrote \(name) \(cg.width)x\(cg.height)")
}

try MainActor.assumeIsolated {
    // 1. Every SF Symbol name must exist on this OS.
    var bad = 0
    for icon in RamusIcon.allCases {
        if let name = icon.systemName, NSImage(systemSymbolName: name, accessibilityDescription: nil) == nil {
            print("MISSING SF SYMBOL: \(icon.rawValue) -> \(name)"); bad += 1
        }
    }
    print("icons: \(RamusIcon.allCases.count), missing symbols: \(bad)")

    // 2. Every legacy bitmap must be superseded by some RamusIcon.
    if args.count > 2 {
        let covered = Set(RamusIcon.allCases.flatMap(\.legacyNames).map { ($0 as NSString).lastPathComponent })
        let root = URL(fileURLWithPath: args[2])
        var uncovered = Set<String>()
        if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let url as URL in e where ["png", "gif"].contains(url.pathExtension) {
                let path = url.path
                if path.contains("/src/main/resources/"), !covered.contains(url.lastPathComponent) {
                    uncovered.insert(url.lastPathComponent)
                }
            }
        }
        print("legacy bitmaps without a replacement: \(uncovered.sorted())")
    }

    // 3. Artefacts.
    try png(RamusAppIcon().frame(width: 1024, height: 1024), scale: 1, to: "AppIcon-1024.png")
    try png(RamusIconGallery().frame(width: 1300).background(Color.white)
        .environment(\.colorScheme, .light), to: "icons-light.png")
    try png(RamusIconGallery().frame(width: 1300).background(Color(white: 0.11))
        .environment(\.colorScheme, .dark), to: "icons-dark.png")
}
