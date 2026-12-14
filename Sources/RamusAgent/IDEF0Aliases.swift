// Part of Ramus for macOS, GPL-3.0.
// RamusWorkspace and RamusIDEF0 both declare `FontSpec`; this file imports only RamusIDEF0 so the
// agent layer can name the diagram types unambiguously.

import RamusIDEF0

typealias DiagramFont = FontSpec
typealias DiagramColor = RGBA

import RamusCore

/// Model-qualifier ids, for code that must tell catalogs from IDEF0 models.
enum RamusIDEF0Bridge {
    static func modelIds(_ engine: Engine) -> [Int] { IDEF0Models.models(engine).map(\.id) }
}
