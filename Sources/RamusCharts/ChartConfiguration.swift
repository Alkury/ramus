// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the non-GUI logic of com.ramussoft.chart.gui.
// {ChartSourceSelectPanel,QualifierSourceSelectPanel,AbstractChartSetupEditor,
// charts.PieChartSetupEditor,charts.BarChartSetupEditor}: how the setup dialogs read a
// `ChartSource` into editor state and write it back.

import Foundation
import RamusCore

/// Editor state of the data-source part of the chart setup dialogs (Java
/// `ChartSourceSelectPanel`).
public struct ChartSourceSelection: Hashable {
    /// The "Source type" combo.
    public enum SourceType: String, Hashable, CaseIterable {
        /// "Items": check any elements of any qualifiers; each element is one data point.
        case elements
        /// "Table": radio-select one element and a `Core.Table` attribute; the rows of that
        /// element's table are the data points.
        case table

        /// Value stored in the `source-type` preference.
        public var preferenceValue: String {
            self == .elements ? ChartConstants.sourceTypeElements : ChartConstants.sourceTypeTable
        }
    }

    /// Checked elements of one qualifier (elements mode), in display order.
    public struct QualifierSelection: Hashable {
        public var qualifierId: Int
        public var elementIds: [Int]
        public init(qualifierId: Int, elementIds: [Int]) {
            self.qualifierId = qualifierId
            self.elementIds = elementIds
        }
    }

    public var sourceType: SourceType
    /// Elements mode: one entry per qualifier the user visited (possibly with no checks), in
    /// visiting order (Java kept an empty `<qualifier>` for visited-but-unchecked qualifiers).
    public var qualifierSelections: [QualifierSelection]
    /// Table mode: the element whose table rows are charted.
    public var tableOwnerElementId: Int?
    /// Table mode: the `Core.Table` attribute ("Table attribute" combo). Java's combo
    /// auto-selected the first table attribute, so this defaults to it.
    public var tableAttributeId: Int?

    public init(sourceType: SourceType = .elements, qualifierSelections: [QualifierSelection] = [],
                tableOwnerElementId: Int? = nil, tableAttributeId: Int? = nil) {
        self.sourceType = sourceType
        self.qualifierSelections = qualifierSelections
        self.tableOwnerElementId = tableOwnerElementId
        self.tableAttributeId = tableAttributeId
    }

    /// A fresh selection for a new chart (the create dialog): elements mode, nothing checked,
    /// table attribute = first `Core.Table` attribute.
    public static func new(engine: Engine) -> ChartSourceSelection {
        ChartSourceSelection(tableAttributeId: tableAttributes(engine: engine).first?.id)
    }

    /// Choices of the "Table attribute" combo: user attributes of type `Core.Table`.
    public static func tableAttributes(engine: Engine) -> [Attribute] {
        engine.attributes().filter { $0.attributeType.description == "Core.Table" }
    }

    /// Java `ChartSourceSelectPanel` constructor (`addTableAttributes` + `changeSourceForTable`).
    public init(source: ChartSource) {
        let engine = source.engine
        let std = ChartStandardAttributesRegistry.current
        let candidates = ChartSourceSelection.tableAttributes(engine: engine)
        var selected: Attribute?
        if let first = source.qualifierSources.first, let q = first.qualifier, q.isSystem {
            selected = std.attributeForTable(engine: engine, tableQualifier: q)
        }
        let tableAttribute = candidates.first { $0 == selected } ?? candidates.first

        if source.property(ChartConstants.sourceType) == ChartConstants.sourceTypeTable {
            let owner = source.qualifierSources.first?.filterSources.first?.value.flatMap { Int($0) }
            self.init(sourceType: .table, qualifierSelections: [], tableOwnerElementId: owner,
                      tableAttributeId: tableAttribute?.id)
            if let ownerId = owner, let e = engine.element(withId: ownerId) {
                qualifierSelections = [QualifierSelection(qualifierId: e.qualifierId, elementIds: [ownerId])]
            }
        } else {
            self.init(sourceType: .elements,
                      qualifierSelections: source.qualifierSources.map {
                          QualifierSelection(qualifierId: $0.qualifierId, elementIds: $0.elementSources.map { $0.elementId })
                      },
                      tableOwnerElementId: nil, tableAttributeId: tableAttribute?.id)
        }
    }

    /// Java: changing the source-type combo clears every qualifier source.
    public mutating func setSourceType(_ type: SourceType) {
        guard type != sourceType else { return }
        sourceType = type
        qualifierSelections = []
        tableOwnerElementId = nil
    }

    /// Elements mode: sets the checked elements of a qualifier (Java
    /// `QualifierSourceSelectPanel.save`). Table mode: the single radio-selected element
    /// becomes the table owner.
    public mutating func select(elementIds: [Int], inQualifier qualifierId: Int) {
        switch sourceType {
        case .elements:
            if let i = qualifierSelections.firstIndex(where: { $0.qualifierId == qualifierId }) {
                qualifierSelections[i].elementIds = elementIds
            } else {
                qualifierSelections.append(QualifierSelection(qualifierId: qualifierId, elementIds: elementIds))
            }
        case .table:
            if let first = elementIds.first {
                tableOwnerElementId = first
                qualifierSelections = [QualifierSelection(qualifierId: qualifierId, elementIds: [first])]
            }
        }
    }

    /// All selected element ids (elements mode) — handy for the UI.
    public var selectedElementIds: [Int] { qualifierSelections.flatMap { $0.elementIds } }

    /// Java `ChartSourceSelectPanel.save()` (+ `saveSelectedElements`): writes the selection
    /// into `source`.
    public func apply(to source: ChartSource) {
        let engine = source.engine
        source.setProperty(ChartConstants.sourceType, sourceType.preferenceValue)
        switch sourceType {
        case .elements:
            var result: [QualifierSource] = []
            for sel in qualifierSelections {
                let qs = source.qualifierSources.first { $0.qualifierId == sel.qualifierId } ?? source.createQualifierSource()
                qs.qualifierId = sel.qualifierId
                qs.elementSources = sel.elementIds.map { id in
                    let es = source.createElementSource(); es.elementId = id; return es
                }
                qs.elementsLoadType = QualifierSource.elementsLoadTypeSelected
                result.append(qs)
            }
            source.qualifierSources = result
        case .table:
            guard let ownerId = tableOwnerElementId else {
                source.qualifierSources = []
                return
            }
            let qs = source.createQualifierSource()
            qs.qualifierId = engine.element(withId: ownerId)?.qualifierId
                ?? qualifierSelections.first?.qualifierId ?? -1
            let es = source.createElementSource()
            es.elementId = ownerId
            // Java leaves the owner element source in place (it is saved in <elements>).
            qs.elementSources = [es]
            let std = ChartStandardAttributesRegistry.current
            if let attrId = tableAttributeId, let attribute = engine.attribute(withId: attrId) {
                let filter = source.createFilterSource()
                filter.attribute = std.tableElementIdAttribute(engine: engine)
                filter.value = String(ownerId)
                qs.filterSources = [filter]
                qs.qualifier = std.tableQualifier(engine: engine, attribute: attribute)
                qs.elementsLoadType = QualifierSource.elementsLoadTypeAll
            }
            source.qualifierSources = [qs]
        }
        source.fireAttributeListChanged()
    }
}

/// Editor state of the whole chart setup (Java `CreateChartDialog` / `ChartPreferencesDialog`
/// + the type's `ChartSetupEditor`).
public struct ChartConfiguration: Hashable {
    /// `"Pie"` or `"Bar"` (the "Chart type" combo; fixed after creation).
    public var chartType: String
    public var source: ChartSourceSelection

    // Pie editor ("Key:", "Value:" combos over all user attributes).
    public var pieKeyAttributeId: Int?
    public var pieValueAttributeId: Int?

    // Bar editor.
    /// "Key:" combo — attribute whose value names the category.
    public var barKeyAttributeId: Int?
    /// "Values:" attribute check list — one series per attribute, in list order.
    public var barValueAttributeIds: [Int]
    /// "Category axis label" text field (saved even when empty).
    public var barCategoryAxisLabel: String
    /// "Value axis label" text field (saved even when empty).
    public var barValueAxisLabel: String
    /// "Orientation:" combo (Vertical / Horizontal).
    public var barOrientation: ChartOrientation

    public init(chartType: String, source: ChartSourceSelection = ChartSourceSelection(),
                pieKeyAttributeId: Int? = nil, pieValueAttributeId: Int? = nil,
                barKeyAttributeId: Int? = nil, barValueAttributeIds: [Int] = [],
                barCategoryAxisLabel: String = "", barValueAxisLabel: String = "",
                barOrientation: ChartOrientation = .vertical) {
        self.chartType = chartType
        self.source = source
        self.pieKeyAttributeId = pieKeyAttributeId
        self.pieValueAttributeId = pieValueAttributeId
        self.barKeyAttributeId = barKeyAttributeId
        self.barValueAttributeIds = barValueAttributeIds
        self.barCategoryAxisLabel = barCategoryAxisLabel
        self.barValueAxisLabel = barValueAxisLabel
        self.barOrientation = barOrientation
    }

    /// Reads the editor state from a stored source (Java editors' `createComponent`).
    public init(source: ChartSource) {
        self.init(chartType: source.chartType ?? ChartConstants.typeBar,
                  source: ChartSourceSelection(source: source),
                  pieKeyAttributeId: source.attributeProperty(ChartConstants.pieAttributeKey)?.id,
                  pieValueAttributeId: source.attributeProperty(ChartConstants.pieAttributeValue)?.id,
                  barKeyAttributeId: source.attributeProperty(ChartConstants.barAttributeKey)?.id,
                  barValueAttributeIds: source.propertyAttributes(ChartConstants.barAttributeValuePrefix).map { $0.id },
                  barCategoryAxisLabel: source.property(ChartConstants.barCategoryAxisLabel) ?? "",
                  barValueAxisLabel: source.property(ChartConstants.barValueAxisLabel) ?? "",
                  barOrientation: ChartOrientation(preferenceValue: source.property(ChartConstants.barOrientation)))
    }

    /// Choices of the Key/Value combos and of the Values list (Java `engine.getAttributes()`).
    public static func attributeChoices(engine: Engine) -> [Attribute] { engine.attributes() }

    /// Java `<Type>ChartSetupEditor.save(element)` minus the stream write: type-specific
    /// preferences, then the source selection, then the chart type.
    public func apply(to source: ChartSource) {
        if chartType == ChartConstants.typePie {
            source.setAttributeProperty(ChartConstants.pieAttributeKey, attributeId: pieKeyAttributeId)
            source.setAttributeProperty(ChartConstants.pieAttributeValue, attributeId: pieValueAttributeId)
        } else if chartType == ChartConstants.typeBar {
            source.setAttributeProperty(ChartConstants.barAttributeKey, attributeId: barKeyAttributeId)
            source.setPropertyAttributeIds(ChartConstants.barAttributeValuePrefix, barValueAttributeIds)
            source.setProperty(ChartConstants.barCategoryAxisLabel, barCategoryAxisLabel)
            source.setProperty(ChartConstants.barValueAxisLabel, barValueAxisLabel)
            source.setProperty(ChartConstants.barOrientation, barOrientation.preferenceValue)
        }
        self.source.apply(to: source)
        source.chartType = chartType
    }

    /// Whether `ChartDataPlugin.createChart` would succeed (else Java showed
    /// "Please, setup the diagram first!").
    public var isSetUp: Bool {
        chartType == ChartConstants.typePie ? (pieKeyAttributeId != nil && pieValueAttributeId != nil)
                                            : barKeyAttributeId != nil
    }
}
