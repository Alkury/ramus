// Part of Ramus for macOS, GPL-3.0.
// Ramus ▸ About Ramus.

import RamusDesign
import SwiftUI

public struct RamusAboutView: View {
    public init() {}

    var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "3.0.0"
        return String(localized: "Version \(v)")
    }

    public var body: some View {
        VStack(spacing: RamusTheme.Space.m) {
            RamusAppIcon().frame(width: 112, height: 112)
            Text("Ramus 3.0").font(.largeTitle.weight(.semibold))
            Text("IDEF0 and DFD modeller for macOS").foregroundStyle(.secondary)
            Text(version).font(.callout).foregroundStyle(.secondary)
            Divider().padding(.vertical, RamusTheme.Space.s)
            LabeledContent("macOS version by") {
                Link("tg @alkury", destination: URL(string: "https://t.me/alkury")!)
            }
            LabeledContent("Original Ramus by") {
                Link("Vitaliy Yakovchuk", destination: URL(string: "https://github.com/Vitaliy-Yakovchuk/ramus")!)
            }
            LabeledContent("Source code") {
                Link("github.com/Alkury/ramus", destination: URL(string: "https://github.com/Alkury/ramus")!)
            }
            Text("Free software under the GNU General Public License v3.")
                .font(.caption).foregroundStyle(.secondary).padding(.top, RamusTheme.Space.s)
        }
        .padding(RamusTheme.Space.xxl)
        .frame(width: 380)
    }
}
