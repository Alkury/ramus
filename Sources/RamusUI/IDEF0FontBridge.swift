// Part of Ramus for macOS, GPL-3.0.
// RamusWorkspace and RamusIDEF0 both declare FontSpec; this file sees only the IDEF0 one.
import RamusIDEF0

enum IDEF0FontBridge {
    /// Defaults for new boxes and arrows (application settings ▸ Diagrams).
    static func applyDefaults(blockFill: [Int]?, blockText: [Int]?, arrow: [Int]?,
                              blockFont: (String, Int, Int)?, arrowFont: (String, Int, Int)?) {
        func rgba(_ v: [Int]?) -> RGBA? { v.map { RGBA(r: $0[0], g: $0[1], b: $0[2], a: $0[3]) } }
        if let c = rgba(blockFill) { IDEF0Defaults.functionalBlockColor = c }
        if let c = rgba(blockText) { IDEF0Defaults.functionalBlockTextColor = c }
        if let c = rgba(arrow) { IDEF0Defaults.arrowColor = c }
        if let f = blockFont { IDEF0Defaults.functionalBlockFont = FontSpec(name: f.0, style: f.1, size: f.2) }
        if let f = arrowFont { IDEF0Defaults.arrowFont = FontSpec(name: f.0, style: f.1, size: f.2) }
    }
}
