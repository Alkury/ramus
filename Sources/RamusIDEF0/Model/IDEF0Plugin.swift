// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.idef0.{IDEF0Plugin,IDEF0PluginProvider,
// IDEF0FunctionFilter}.

import Foundation
import RamusAttributes
import RamusCore

/// Java `IDEF0Plugin`: creates/looks up the IDEF0 system qualifiers and attributes and publishes
/// them as engine plugin properties ("IDEF0", <name>).
///
/// Storage layout of a model (all names are system qualifier / attribute names in the file):
/// * every IDEF0 *model* is a user qualifier whose system attributes include `F_VISUAL_DATA`
///   (see `isFunction`); its elements are the functional blocks (boxes), arranged in a
///   Core.Hierarchical tree;
/// * `F_BASE_FUNCTIONS` holds one element per model (the model's root "A-0" context function),
///   linked to the model qualifier by `F_BASE_FUNCTION_QUALIFIER_ID`;
/// * `F_SECTORS` holds the arrow segments ("sectors") of all diagrams; `F_STREAMS` the arrow
///   names ("streams") with their added rows.
public final class IDEF0Plugin: AbstractPlugin {
    private static let idef0 = "IDEF0"

    public static let F_PAGE_SIZE = "F_PAGE_SIZE"
    public static let F_TEXT_LABELS = "F_TEXT_LABELS"
    public static let F_VISUAL_DATA = "F_VISUAL_DATA"
    public static let F_BACKGROUND = "F_BACKGROUND"
    public static let F_FOREGROUND = "F_FOREGROUND"
    public static let F_BOUNDS = "F_BOUNDS"
    public static let F_FONT = "F_FONT"
    public static let F_STATUS = "F_STATUS"
    public static let F_TYPE = "F_TYPE"
    public static let F_OUNER_ID = "F_OUNER_ID"
    public static let F_DECOMPOSITION_TYPE = "F_DECOMPOSITION_TYPE"
    public static let F_SECTOR_FUNCTION = "F_FUNCTION_SECTOR"
    public static let F_SECTOR_STREAM = "F_SECTOR_STREAM"
    public static let F_SECTOR_POINTS = "F_SECTOR_POINTS"
    public static let F_SECTOR_PROPERTIES = "F_SECTOR_PROPERTIES"
    public static let F_SECTOR_ATTRIBUTE = "F_SECTOR_ATTRIBUTE"
    public static let F_SECTOR_BORDER_START = "F_SECTOR_BORDER_START"
    public static let F_SECTOR_BORDER_END = "F_SECTOR_BORDER_END"
    public static let F_SECTORS = "F_SECTORS"
    public static let F_STREAMS = "F_STREAMS"
    public static let F_STREAM_NAME = "F_STREAM_NAME"
    public static let F_STREAM_ADDED = "F_STREAM_ADDED"
    public static let F_AUTHOR = "F_AUTHOR"
    public static let F_CREATE_DATE = "F_CREATE_DATE"
    public static let F_REV_DATE = "F_REV_DATE"
    public static let F_SYSTEM_REV_DATE = "F_SYSTEM_REV_DATE"
    public static let F_BASE_FUNCTIONS = "F_BASE_FUNCTIONS"
    public static let F_PROJECT_PREFERENCES = "F_PROJECT_PREFERENCES"
    public static let F_BASE_FUNCTION_QUALIFIER_ID = "F_BASE_FUNCTION_QUALIFIER_ID"
    public static let F_LINK = "F_LINK"
    public static let F_MODEL_TREE = "F_MODEL_TREE"

    private static let PLUGIN = "IDEF0_PLUGIN"
    private static let CROSSPOINTS = "F_QUALIFIER_CROSSPOINT"
    private static let CROSSPOINTS_SEQUENCE = "crosspoint_sequence"
    private static let ORDINATES_SEQUENCE = "ordinates__sequence"
    private static let CROSSPOINT_ID_ATTRIBUTE = "F_CROSSPOINT_ID_ATTRIBUTE"

    private var functionAttributes: [Attribute] = []
    private var visualAttributes: [Attribute] = []
    private var justCreated = false
    private var baseFunctionQualifierId: Attribute!
    private var baseFunctions: Qualifier!
    private var projectPreferencesAttribute: Attribute!
    private var modelTreeListener: ElementAttributeListener?

    public override init() { super.init() }

    public override var name: String { IDEF0Plugin.idef0 }
    public override var requiredPlugins: [String] { ["Core"] }
    public override var sequences: [String] { [IDEF0Plugin.CROSSPOINTS_SEQUENCE, IDEF0Plugin.ORDINATES_SEQUENCE] }

    public override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        engine.setPluginProperty(pluginName: IDEF0Plugin.idef0, key: IDEF0Plugin.PLUGIN, value: self)

        // Legacy crosspoint qualifier: move its counter into the sequence and drop it.
        if let crosspoints = getQualifier(IDEF0Plugin.CROSSPOINTS) {
            let elements = engine.elements(qualifierId: crosspoints.id)
            let crosspointId = engine.systemAttribute(named: IDEF0Plugin.CROSSPOINT_ID_ATTRIBUTE)
            if let element = elements.first {
                if let a = crosspointId, let long1 = javaInt(engine.attributeValue(element: element, attribute: a)) {
                    while long1 > engine.nextValue(sequence: IDEF0Plugin.CROSSPOINTS_SEQUENCE) {}
                }
                engine.deleteElement(id: element.id)
            }
            crosspoints.systemAttributes.removeAll()
            engine.updateQualifier(crosspoints)
            if let a = crosspointId { engine.deleteAttribute(id: a.id) }
            engine.deleteQualifier(id: crosspoints.id)
        }

        let t = { (plugin: String, type: String, comparable: Bool) in
            AttributeType(pluginName: plugin, typeName: type, isComparable: comparable)
        }
        functionAttributes.append(createAttribute(IDEF0Plugin.F_VISUAL_DATA, t(IDEF0Plugin.idef0, "VisualData", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_PAGE_SIZE, t("Core", "Text", true)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_TEXT_LABELS, t(IDEF0Plugin.idef0, "TextLabel", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_BACKGROUND, t(IDEF0Plugin.idef0, "Color", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_FOREGROUND, t(IDEF0Plugin.idef0, "Color", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_BOUNDS, t(IDEF0Plugin.idef0, "FRectangle", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_FONT, t(IDEF0Plugin.idef0, "Font", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_STATUS, t(IDEF0Plugin.idef0, "Status", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_TYPE, t(IDEF0Plugin.idef0, "Type", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_OUNER_ID, t(IDEF0Plugin.idef0, "OunerId", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_DECOMPOSITION_TYPE, t(IDEF0Plugin.idef0, "DecompositionType", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_AUTHOR, t("Core", "Text", true)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_CREATE_DATE, t("Core", "Date", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_REV_DATE, t("Core", "Date", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_SYSTEM_REV_DATE, t("Core", "Date", false)))
        functionAttributes.append(createAttribute(IDEF0Plugin.F_LINK, t("Core", "Long", false)))

        let sectorFunction = createAttribute(IDEF0Plugin.F_SECTOR_FUNCTION, t("Core", "OtherElement", false))
        let sStream = createAttribute(IDEF0Plugin.F_SECTOR_STREAM, t("Core", "OtherElement", false))
        let sPoints = createAttribute(IDEF0Plugin.F_SECTOR_POINTS, t(IDEF0Plugin.idef0, "SectorPoint", false))
        let sProperties = createAttribute(IDEF0Plugin.F_SECTOR_PROPERTIES, t(IDEF0Plugin.idef0, "SectorProperties", false))
        let sStreamName = createAttribute(IDEF0Plugin.F_STREAM_NAME, t("Core", "Text", true))
        let aSector = createAttribute(IDEF0Plugin.F_SECTOR_ATTRIBUTE, t(IDEF0Plugin.idef0, "Sector", false))
        let aSectorBorderStart = createAttribute(IDEF0Plugin.F_SECTOR_BORDER_START, t(IDEF0Plugin.idef0, "SectorBorder", false))
        let aSectorBorderEnd = createAttribute(IDEF0Plugin.F_SECTOR_BORDER_END, t(IDEF0Plugin.idef0, "SectorBorder", false))
        let aStreamAdded = createAttribute(IDEF0Plugin.F_STREAM_ADDED, t(IDEF0Plugin.idef0, "AnyToAny", false))
        baseFunctionQualifierId = createAttribute(IDEF0Plugin.F_BASE_FUNCTION_QUALIFIER_ID, t("Core", "Long", true))

        visualAttributes = [IDEF0Plugin.F_BOUNDS, IDEF0Plugin.F_FONT, IDEF0Plugin.F_BACKGROUND, IDEF0Plugin.F_FOREGROUND]
            .compactMap { IDEF0Plugin.attribute(engine, $0) }

        let sectors = createQualifier(IDEF0Plugin.F_SECTORS)
        if justCreated {
            sectors.systemAttributes.append(aSector)
            sectors.systemAttributes.append(aSectorBorderStart)
            sectors.systemAttributes.append(aSectorBorderEnd)
            sectors.systemAttributes.append(sectorFunction)
        }

        let streams = createQualifier(IDEF0Plugin.F_STREAMS)
        var updateSectors = false
        let hierarchical = CoreAttributesBridge.hierarchicalAttribute(engine)

        if justCreated {
            if let p = CoreAttributesBridge.otherElementProperty(for: sStream, engine: engine,
                                                                 qualifier: sectors.id, qualifierAttribute: sStreamName.id) {
                engine.setAttributeValue(element: nil, attribute: sStream, value: p)
            }
            streams.systemAttributes.append(aStreamAdded)
            if let h = hierarchical { streams.systemAttributes.append(h) }
            streams.systemAttributes.append(sStreamName)
            streams.attributeForName = sStreamName.id
            engine.updateQualifier(streams)
            sectors.systemAttributes.insert(sStream, at: 0)
            if let h = hierarchical { sectors.systemAttributes.append(h) }
            updateSectors = true
        }

        if sectors.systemAttributes.firstIndex(of: sStream) != 0 {
            sectors.systemAttributes.removeAll { $0 == sStream }
            sectors.systemAttributes.insert(sStream, at: 0)
            updateSectors = true
        }

        if !sectors.systemAttributes.contains(sPoints) {
            sectors.systemAttributes.append(sPoints)
            sectors.systemAttributes.append(sProperties)
            updateSectors = true
        }

        if updateSectors { engine.updateQualifier(sectors) }

        projectPreferencesAttribute = createAttribute(IDEF0Plugin.F_PROJECT_PREFERENCES,
                                                      t(IDEF0Plugin.idef0, "ProjectPreferences", false))

        baseFunctions = createQualifier(IDEF0Plugin.F_BASE_FUNCTIONS)
        if justCreated {
            baseFunctions.systemAttributes.append(baseFunctionQualifierId)
            if let h = hierarchical { baseFunctions.systemAttributes.append(h) }
            baseFunctions.systemAttributes.append(projectPreferencesAttribute)
            engine.updateQualifier(baseFunctions)
            IDEF0Plugin.installFunctionAttributes(baseFunctions, engine: engine)
        } else {
            if !baseFunctions.systemAttributes.contains(projectPreferencesAttribute) {
                baseFunctions.systemAttributes.append(projectPreferencesAttribute)
                engine.updateQualifier(baseFunctions)
            }
            IDEF0Plugin.checkIDEF0Attributes(engine: engine, qualifier: baseFunctions)
        }

        let modelTree = createQualifier(IDEF0Plugin.F_MODEL_TREE)
        let nameAttribute = CoreAttributesBridge.attributeNameAttribute(engine)
        let qualifierIdAttribute = CoreAttributesBridge.attributeQualifierId(engine)
        if justCreated {
            if let h = hierarchical { modelTree.systemAttributes.append(h) }
            if let q = qualifierIdAttribute { modelTree.systemAttributes.append(q) }
            if let n = nameAttribute {
                modelTree.attributes.append(n)
                modelTree.attributeForName = n.id
            }
            engine.updateQualifier(modelTree)
            checkModelTree(modelTree)
        }
        if !CoreAttributesBridge.isDisableAutoupdate(engine), let name = nameAttribute, let qid = qualifierIdAttribute {
            let l = ModelTreeNameListener(engine: engine, name: name, qualifierId: qid)
            modelTreeListener = l
            engine.addElementAttributeListener(l, qualifier: modelTree)
        }
    }

    /// Java anonymous listener: renaming a model-tree node renames the model qualifier.
    private final class ModelTreeNameListener: ElementAttributeListener {
        weak var engine: (any Engine)?
        let name: Attribute
        let qualifierId: Attribute
        init(engine: Engine, name: Attribute, qualifierId: Attribute) {
            self.engine = engine
            self.name = name
            self.qualifierId = qualifierId
        }
        func attributeChanged(_ event: AttributeEvent) {
            guard !event.isJournaled, let engine = engine, let a = event.attribute, a == name,
                  let id = javaInt(engine.attributeValue(element: event.element, attribute: qualifierId)),
                  let model = engine.qualifier(withId: id) else { return }
            model.name = event.newValue.map { "\($0)" } ?? "null"
            engine.updateQualifier(model)
        }
    }

    /// Java `checkModelTree`: adds a model-tree row for every model qualifier lacking one.
    private func checkModelTree(_ modelTree: Qualifier) {
        var models = engine.qualifiers().filter { IDEF0Plugin.isFunction($0) }
        models.sort { StringCollator.compare($0.name, $1.name) < 0 }
        guard let attribute = CoreAttributesBridge.attributeQualifierId(engine) else { return }
        let rowSet = HierarchicalRowSet(engine: engine, qualifier: modelTree, attributes: [attribute], readOnly: true)
        for row in rowSet.allRows() {
            if let id = javaInt(row.attributeValue(attribute)), let i = models.lastIndex(where: { $0.id == id }) {
                models.remove(at: i)
            }
        }
        for model in models {
            let row = rowSet.createRow(parent: nil)
            row.setName(model.name)
            row.setAttributeValue(attribute, model.id)
        }
        rowSet.close()
    }

    // MARK: creation helpers

    private func createQualifier(_ name: String) -> Qualifier {
        justCreated = false
        if let q = getQualifier(name) { return q }
        justCreated = true
        let q = engine.createSystemQualifier()
        q.name = name
        engine.updateQualifier(q)
        engine.setPluginProperty(pluginName: self.name, key: name, value: q)
        return q
    }

    private func getQualifier(_ name: String) -> Qualifier? {
        guard let q = engine.systemQualifier(named: name) else { return nil }
        engine.setPluginProperty(pluginName: self.name, key: name, value: q)
        return q
    }

    private func createAttribute(_ attributeName: String, _ type: AttributeType) -> Attribute {
        if let a = engine.systemAttribute(named: attributeName) {
            engine.setPluginProperty(pluginName: name, key: attributeName, value: a)
            return a
        }
        let a = engine.createSystemAttribute(type)
        a.name = attributeName
        engine.updateAttribute(a)
        engine.setPluginProperty(pluginName: name, key: attributeName, value: a)
        justCreated = true
        return a
    }

    private static func plugin(_ engine: Engine) -> IDEF0Plugin? {
        engine.pluginProperty(pluginName: idef0, key: PLUGIN) as? IDEF0Plugin
    }

    // MARK: public static API (Java static helpers)

    /// Java `findElementForBaseFunction(long, Engine)`: the F_BASE_FUNCTIONS element of a model.
    public static func findElementForBaseFunction(_ qualifierId: Int, engine: Engine) -> Element? {
        guard let p = plugin(engine) else { return nil }
        for element in engine.elements(qualifierId: p.baseFunctions.id) {
            if javaInt(engine.attributeValue(element: element, attribute: p.baseFunctionQualifierId)) == qualifierId {
                return element
            }
        }
        return nil
    }

    /// Java `installFunctionAttributes`: turns a qualifier into an IDEF0 model (adds the function
    /// attributes and the F_BASE_FUNCTIONS element). Traps if it already is one (Java threw).
    public static func installFunctionAttributes(_ qualifier: Qualifier, engine: Engine) {
        precondition(!isFunction(qualifier), "Qualifier is allready function.")
        guard let p = plugin(engine) else { return }
        qualifier.systemAttributes.append(contentsOf: p.functionAttributes)
        engine.updateQualifier(qualifier)
        let e = engine.createElement(qualifierId: p.baseFunctions.id)
        engine.setAttributeValue(element: e, attribute: p.baseFunctionQualifierId, value: qualifier.id)
        if let h = CoreAttributesBridge.hierarchicalAttribute(engine) {
            engine.setAttributeValue(element: e, attribute: h, value: CoreAttributesBridge.newHierarchical(engine))
        }
    }

    /// Java `isFunction(Qualifier)`: true for IDEF0 model qualifiers (have a VisualData attribute).
    public static func isFunction(_ qualifier: Qualifier) -> Bool {
        qualifier.systemAttributes.contains { $0.attributeType.typeName == "VisualData" }
    }

    public static func sectorFunctionAttribute(_ e: Engine) -> Attribute? { attribute(e, F_SECTOR_FUNCTION) }
    public static func sectorStreamAttribute(_ e: Engine) -> Attribute? { attribute(e, F_SECTOR_STREAM) }
    public static func baseStreamQualifier(_ e: Engine) -> Qualifier? {
        e.pluginProperty(pluginName: idef0, key: F_STREAMS) as? Qualifier
    }
    public static func baseSectorQualifier(_ e: Engine) -> Qualifier? {
        e.pluginProperty(pluginName: idef0, key: F_SECTORS) as? Qualifier
    }
    /// Java `getNextCrosspointId`.
    public static func nextCrosspointId(_ e: Engine) -> Int { e.nextValue(sequence: CROSSPOINTS_SEQUENCE) }
    /// Java `getNextOrdinateId`.
    public static func nextOrdinateId(_ e: Engine) -> Int { e.nextValue(sequence: ORDINATES_SEQUENCE) }
    public static func functionTextLabelsAttribute(_ e: Engine) -> Attribute? { attribute(e, F_TEXT_LABELS) }
    public static func functionVisualDataAttribute(_ e: Engine) -> Attribute? { attribute(e, F_VISUAL_DATA) }
    public static func pageSizeAttribute(_ e: Engine) -> Attribute? { attribute(e, F_PAGE_SIZE) }
    /// Java `getBaseFunctions(Engine)`: the F_BASE_FUNCTIONS qualifier.
    public static func baseFunctions(_ e: Engine) -> Qualifier? { plugin(e)?.baseFunctions }

    /// Java `getBaseQualifiers(Engine)`: all IDEF0 model qualifiers (in engine order).
    public static func baseQualifiers(_ e: Engine) -> [Qualifier] { e.qualifiers().filter { isFunction($0) } }

    public static func projectPreferencesAttribute(_ e: Engine) -> Attribute? { attribute(e, F_PROJECT_PREFERENCES) }

    /// Java `getBaseQualifier(Engine, Element)`.
    public static func baseQualifier(_ e: Engine, element: Element) -> Qualifier? {
        baseQualifierId(e, element: element).flatMap { e.qualifier(withId: $0) }
    }

    /// Java `getBaseQualifierId(Engine, Element)`.
    public static func baseQualifierId(_ e: Engine, element: Element) -> Int? {
        guard let a = attribute(e, F_BASE_FUNCTION_QUALIFIER_ID) else { return nil }
        return javaInt(e.attributeValue(element: element, attribute: a))
    }

    /// Java `getAttribute(Engine, String)`.
    public static func attribute(_ e: Engine, _ name: String) -> Attribute? {
        e.pluginProperty(pluginName: idef0, key: name) as? Attribute
    }

    /// Java `isStreams`.
    public static func isStreams(_ e: Engine, _ qualifier: Qualifier) -> Bool {
        baseStreamQualifier(e).map { $0 == qualifier } ?? false
    }

    public static func streamAddedAttribute(_ e: Engine) -> Attribute? { attribute(e, F_STREAM_ADDED) }

    /// Java `checkIDEF0Attributes`: adds missing function attributes to a model qualifier.
    public static func checkIDEF0Attributes(engine: Engine, qualifier: Qualifier?) {
        guard let qualifier = qualifier, let p = plugin(engine) else { return }
        var update = false
        for a in p.functionAttributes where !qualifier.systemAttributes.contains(a) {
            qualifier.systemAttributes.append(a)
            update = true
        }
        if update { engine.updateQualifier(qualifier) }
    }

    private static func functionAttribute(_ e: Engine, _ name: String) -> Attribute? {
        plugin(e)?.functionAttributes.first { $0.name == name }
    }

    public static func backgroundColorAttribute(_ e: Engine) -> Attribute? { functionAttribute(e, F_BACKGROUND) }
    public static func foregroundColorAttribute(_ e: Engine) -> Attribute? { functionAttribute(e, F_FOREGROUND) }
    public static func fontAttribute(_ e: Engine) -> Attribute? { functionAttribute(e, F_FONT) }
    public static func functionTypeAttribute(_ e: Engine) -> Attribute? { functionAttribute(e, F_TYPE) }
    public static func functionOunerAttribute(_ e: Engine) -> Attribute? { functionAttribute(e, F_OUNER_ID) }
    public static func streamAttribute(_ e: Engine) -> Attribute? { attribute(e, F_SECTOR_STREAM) }
    public static func sectorBorderStartAttribute(_ e: Engine) -> Attribute? { attribute(e, F_SECTOR_BORDER_START) }
    public static func sectorBorderEndAttribute(_ e: Engine) -> Attribute? { attribute(e, F_SECTOR_BORDER_END) }
    public static func baseFunctionQualifierIdAttribute(_ e: Engine) -> Attribute? { attribute(e, F_BASE_FUNCTION_QUALIFIER_ID) }
    public static func decompositionTypeAttribute(_ e: Engine) -> Attribute? { attribute(e, F_DECOMPOSITION_TYPE) }
    public static func linkAttribute(_ e: Engine) -> Attribute? { attribute(e, F_LINK) }
    public static func modelTree(_ e: Engine) -> Qualifier? {
        e.pluginProperty(pluginName: idef0, key: F_MODEL_TREE) as? Qualifier
    }

    /// Java `addVisualAttributes` (does not update the qualifier in storage).
    public static func addVisualAttributes(_ e: Engine, _ qualifier: Qualifier) {
        qualifier.systemAttributes.append(contentsOf: plugin(e)?.visualAttributes ?? [])
    }

    /// Java `removeVisualAttributes`.
    public static func removeVisualAttributes(_ e: Engine, _ qualifier: Qualifier) {
        let v = plugin(e)?.visualAttributes ?? []
        qualifier.systemAttributes.removeAll { v.contains($0) }
    }

    /// Java `hasVisualAttributes(Engine, Element)`.
    public static func hasVisualAttributes(_ e: Engine, element: Element) -> Bool {
        e.qualifier(withId: element.qualifierId).map { hasVisualAttributes(e, qualifier: $0) } ?? false
    }

    /// Java `hasVisualAttributes(Engine, Qualifier)`.
    public static func hasVisualAttributes(_ e: Engine, qualifier: Qualifier) -> Bool {
        qualifier.systemAttributes.contains { $0.attributeType.typeName == "FRectangle" }
    }

    /// Java `getDefaultRectangleVisualOptions`: nil if no visual options.
    public static func defaultRectangleVisualOptions(_ e: Engine, element: Element) -> RectangleVisualOptions? {
        guard hasVisualAttributes(e, element: element), let b = attribute(e, F_BOUNDS),
              let bounds = e.attributeValue(element: element, attribute: b) as? FRectangle else { return nil }
        var ops = RectangleVisualOptions(bounds: bounds)
        ops.background = attribute(e, F_BACKGROUND).flatMap { e.attributeValue(element: element, attribute: $0) as? RGBA }
        ops.foreground = attribute(e, F_FOREGROUND).flatMap { e.attributeValue(element: element, attribute: $0) as? RGBA }
        ops.font = attribute(e, F_FONT).flatMap { e.attributeValue(element: element, attribute: $0) as? FontSpec }
        return ops
    }

    /// Java `setDefaultRectangleVisualOptions`.
    public static func setDefaultRectangleVisualOptions(_ e: Engine, element: Element, _ ops: RectangleVisualOptions) {
        guard let qualifier = e.qualifier(withId: element.qualifierId) else { return }
        if !hasVisualAttributes(e, qualifier: qualifier) {
            addVisualAttributes(e, qualifier)
            e.updateQualifier(qualifier)
        }
        if let a = attribute(e, F_BOUNDS) { e.setAttributeValue(element: element, attribute: a, value: ops.bounds) }
        if let a = attribute(e, F_BACKGROUND) { e.setAttributeValue(element: element, attribute: a, value: ops.background) }
        if let a = attribute(e, F_FOREGROUND) { e.setAttributeValue(element: element, attribute: a, value: ops.foreground) }
        if let a = attribute(e, F_FONT) { e.setAttributeValue(element: element, attribute: a, value: ops.font) }
    }
}

/// Java `IDEF0PluginProvider`: the 16 IDEF0 system attribute plugins + `IDEF0Plugin`.
public final class IDEF0PluginProvider: AttributePluginProvider {
    public override init() { super.init() }

    public override func attributePlugins() -> [AttributePlugin] { [] }

    public override func systemAttributePlugins() -> [AttributePlugin] {
        [FRectanglePlugin(), StatusPlugin(), FontPlugin(), FunctionOwnerPlugin(), FunctionTypePlugin(),
         VisualDataPlugin(), ColorPlugin(), AnyToAnyPlugin(), SectorPlugin(), SectorBorderPlugin(),
         ProjectPreferencesPlugin(), DecompositionTypePlugin(), SectorPointPlugin(), SectorPropertiesPlugin(),
         DFDSNamePlugin(), TextLabelPlugin()]
    }

    public override func plugins() -> [Plugin] {
        var res = super.plugins()
        res.append(IDEF0Plugin())
        return res
    }
}

/// Java `IDEF0FunctionFilter` is a GUI element filter; not needed by the data layer.

/// Module entry point.
public enum RamusIDEF0 {
    /// Registers `IDEF0PluginProvider` with RamusCore's `PluginRegistry` (idempotent).
    public static func registerPlugins() {
        PluginRegistry.register(IDEF0PluginProvider())
    }
}
