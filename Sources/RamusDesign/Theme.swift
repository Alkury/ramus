// Part of Ramus for macOS, GPL-3.0.
// Design tokens for the macOS 27 look: Liquid Glass chrome over a calm, paper-like canvas.

import SwiftUI

public enum RamusTheme {

    // MARK: Spacing (4-pt grid)

    public enum Space {
        public static let xxs: CGFloat = 2
        public static let xs: CGFloat = 4
        public static let s: CGFloat = 8
        public static let m: CGFloat = 12
        public static let l: CGFloat = 16
        public static let xl: CGFloat = 24
        public static let xxl: CGFloat = 32
    }

    // MARK: Corner radii (concentric with the macOS 27 window radius)

    public enum Radius {
        public static let control: CGFloat = 8
        public static let card: CGFloat = 12
        public static let panel: CGFloat = 16
        public static let sheet: CGFloat = 22
    }

    // MARK: Motion — critically damped by default, bounce only after a flick

    public enum Motion {
        public static let standard = Animation.spring(response: 0.35, dampingFraction: 1.0)
        public static let quick = Animation.spring(response: 0.22, dampingFraction: 1.0)
        public static let momentum = Animation.spring(response: 0.4, dampingFraction: 0.8)
    }

    // MARK: Semantic colours

    public enum Palette {
        /// Brand accent — the "branch" green of Ramus, tuned for both appearances.
        public static let accent = Color(light: .init(red: 0.09, green: 0.62, blue: 0.42, alpha: 1),
                                         dark: .init(red: 0.25, green: 0.82, blue: 0.58, alpha: 1))

        /// Diagram paper. The legacy app used a hard-coded pale yellow; we keep a hint of
        /// warmth in light mode and a deep neutral in dark mode.
        public static let canvas = Color(light: .init(red: 0.992, green: 0.988, blue: 0.972, alpha: 1),
                                         dark: .init(red: 0.105, green: 0.11, blue: 0.125, alpha: 1))
        public static let canvasGrid = Color.primary.opacity(0.06)
        public static let frameLine = Color.primary.opacity(0.55)
        public static let frameText = Color.primary.opacity(0.75)

        public static let selection = Color.accentColor
        public static let selectionHalo = Color.accentColor.opacity(0.22)

        /// ICOM roles, used for hints, inspectors and legends (not for user-coloured arrows).
        public static let input = Color.blue
        public static let control = Color.red
        public static let output = Color.green
        public static let mechanism = Color.purple
    }

    // MARK: Typography

    public enum Typography {
        public static let panelTitle = Font.headline
        public static let rowTitle = Font.body
        public static let rowDetail = Font.callout
        public static let code = Font.system(.callout, design: .monospaced)
        public static let nodeNumber = Font.system(.caption, design: .monospaced).weight(.medium)
    }
}

public extension Color {
    /// A colour that resolves differently in light and dark appearance.
    init(light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .vibrantDark, .accessibilityHighContrastDarkAqua,
                                        .accessibilityHighContrastVibrantDark]) != nil ? dark : light
        })
    }
}

// MARK: - Glass helpers

public extension View {
    /// Floating Liquid Glass panel (tool palettes, HUDs over the canvas).
    func ramusGlassPanel(cornerRadius: CGFloat = RamusTheme.Radius.panel) -> some View {
        self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Interactive glass capsule for a single floating control.
    func ramusGlassCapsule() -> some View {
        self.glassEffect(.regular.interactive(), in: .capsule)
    }

    /// Standard inset card used inside inspectors and settings.
    func ramusCard() -> some View {
        self
            .padding(RamusTheme.Space.m)
            .background(.quaternary.opacity(0.5),
                        in: RoundedRectangle(cornerRadius: RamusTheme.Radius.card, style: .continuous))
    }
}
