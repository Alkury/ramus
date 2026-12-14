// Part of Ramus for macOS, GPL-3.0.
import AppKit
import RamusUI
import SwiftUI

struct RamusApplication: App {
    private let initialURL: URL? = CommandLine.arguments.dropFirst().first { $0.hasSuffix(".rsf") }
        .map { URL(fileURLWithPath: $0) }

    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        WindowGroup("Ramus") {
            RamusRootView(initialURL: initialURL)
                // Files opened from Finder (and paths given at launch) arrive as open-document
                // events: let this window take them instead of swallowing the launch window.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .handlesExternalEvents(matching: ["*"])
        .defaultSize(width: 1440, height: 900)
        .commands {
            RamusCommands()
            CommandGroup(replacing: .appInfo) { AboutButton() }
        }
        Window("About Ramus", id: "about") { RamusAboutView() }
            .windowResizability(.contentSize)
        Settings { RamusSettingsView() }
    }
}
let argv = CommandLine.arguments
if let i = argv.firstIndex(of: "--render"), argv.count > i + 2 {
    // Headless: Ramus --render <model.rsf> <outDir> [--dark]
    MainActor.assumeIsolated {
        do {
            let s = DocumentSession()
            try s.open(URL(fileURLWithPath: argv[i + 1]))
            for line in try s.renderAllDiagrams(to: URL(fileURLWithPath: argv[i + 2]), dark: argv.contains("--dark")) { print(line) }
            if argv.contains("--pdf"), let data = s.diagramsPDF(.wholeModel) {
                try data.write(to: URL(fileURLWithPath: argv[i + 2]).appendingPathComponent("model.pdf"))
                print("model.pdf \(data.count) bytes")
            }
            if argv.contains("--classic") { for n in try s.renderClassicPages(to: URL(fileURLWithPath: argv[i + 2])) { print(n) } }
            if argv.contains("--editor") { for n in try s.renderEditorPages(to: URL(fileURLWithPath: argv[i + 2]), dark: argv.contains("--dark")) { print(n) } }
            if argv.contains("--tables") { for line in s.dumpClassifiers() { print(line) } }
            s.closeDocument()
        } catch { print("error: \(error)"); exit(1) }
    }
    exit(0)
}
if let i = argv.firstIndex(of: "--nav-smoke"), argv.count > i + 2 {
    MainActor.assumeIsolated {
        do { for line in try NavigationSmoke.run(model: URL(fileURLWithPath: argv[i + 1]), node: argv[i + 2]) { print(line) } }
        catch { print("error: \(error)"); exit(1) }
    }
    exit(0)
}
if let i = argv.firstIndex(of: "--server-smoke"), argv.count > i + 1 {
    // Headless: share a model with the light server, connect as a client and read it through the UI layer.
    MainActor.assumeIsolated {
        do { for line in try ServerSmoke.run(model: URL(fileURLWithPath: argv[i + 1])) { print(line) } }
        catch { print("error: \(error)"); exit(1) }
    }
    exit(0)
}
@_silgen_name("_NSGetArgc") func _NSGetArgc() -> UnsafeMutablePointer<Int32>
@_silgen_name("_NSGetArgv") func _NSGetArgv() -> UnsafeMutablePointer<UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?>

// A model path given on the command line is opened by the root view; hide it from AppKit, which
// would otherwise turn it into a launch-time "open document" event and skip the main window.
do {
    let argc = _NSGetArgc(), argv = _NSGetArgv().pointee!
    var kept = 0
    for i in 0..<Int(argc.pointee) {
        let a = String(cString: argv[i]!)
        if i > 0 && a.hasSuffix(".rsf") && !a.hasPrefix("-") { continue }
        argv[kept] = argv[i]
        kept += 1
    }
    argc.pointee = Int32(kept)
}
struct AboutButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Button("About Ramus") { openWindow(id: "about") } }
}

RamusApplication.main()
