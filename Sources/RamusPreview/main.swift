// Part of Ramus for macOS, GPL-3.0. Design preview: the shell with sample content.
import AppKit
import RamusDesign
import SwiftUI

struct PreviewApp: App {
    @State private var model: ShellModel = { let m = ShellModel(); RamusSample.populate(m); return m }()
    init() { NSApplication.shared.setActivationPolicy(.regular); NSApplication.shared.activate() }
    var body: some Scene {
        WindowGroup("Ramus") {
            RamusShellView(model: model)
                .tint(RamusTheme.Palette.accent)
                .frame(minWidth: 1100, minHeight: 720)
        }
        .defaultSize(width: 1440, height: 900)
    }
}
PreviewApp.main()
