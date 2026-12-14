// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Connects the attribute editors' renderers (the Java plugins'
// TableCellRenderer/ValueGetter, ported in AttributeEditorModel.displayText) to the qualifier
// tables' `AttributeDisplayRegistry`.

import Foundation
import RamusCore

public extension AttributeFormatters {
    /// Placeholder types: the cell shows the localised type name (value edited in a dialog).
    static let placeholderTypes: Set<String> = ["Core.ElementList", "Core.File", "Core.HTMLText", "Core.Table"]

    /// Registers a cell formatter for every type of `registry` with `AttributeDisplayRegistry`,
    /// so qualifier tables render values exactly like the attribute editors (Java renderers:
    /// DecimalFormatWithFix numbers, dd.MM.yyyy dates, Yes/No booleans, currency patterns...).
    /// Call once at start-up (after other modules registered their editors).
    static func registerWithCellDisplay(registry: AttributeEditorRegistry = .shared) {
        for key in registry.registeredTypeKeys {
            let editor = registry.editor(forKey: key)
            let alignment: CellAlignment
            switch editor.alignment {
            case .leading: alignment = .leading
            case .trailing: alignment = .trailing
            case .center: alignment = .center
            }
            let placeholder = placeholderTypes.contains(key)
            AttributeDisplayRegistry.register(typeName: key, formatter: ClosureCellFormatter { value, ctx in
                let language = WorkspaceLanguage(rawValue: ctx.language.rawValue) ?? .en
                let c = AttributeEditingContext(engine: ctx.engine, attribute: ctx.attribute, element: ctx.element, language: language)
                return CellDisplay(text: editor.displayText(value, context: c), alignment: alignment, isPlaceholder: placeholder)
            })
        }
    }
}
