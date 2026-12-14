// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.Function (interface),
// com.ramussoft.pb.data.negine.NFunction (+ the anonymous subclasses created by NDataPlugin.getRowSet).

import Foundation
import RamusCore

/// Java `NFunction`: a functional block (box) of an IDEF0/DFD/DFDS model. The model root
/// ("A-0" context function) is an `NFunction` whose `isBase` is true; its children are the boxes of
/// the A0 diagram and so on: every function with children is a diagram ("decomposition").
open class NFunction: NRow {
    private static let VISUAL_DATA = 0, BACKGROUND = 1, FOREGROUND = 2, BOUNDS = 3, FONT = 4, STATUS = 5,
                       TYPE = 6, OWNER_ID = 7, DIAGRAM_TYPE = 8, AUTHOR = 9, CREATE_DATE = 10, REV_DATE = 11,
                       SYSTEM_REV_DATE = 12, LINK = 13, PAGE_SIZE = 14, TEXT_LABELS = 15

    /// Java `NFunction.PROPERTIES`: attribute names indexed by the constants above.
    public static let properties = [IDEF0Plugin.F_VISUAL_DATA, IDEF0Plugin.F_BACKGROUND, IDEF0Plugin.F_FOREGROUND,
                                    IDEF0Plugin.F_BOUNDS, IDEF0Plugin.F_FONT, IDEF0Plugin.F_STATUS, IDEF0Plugin.F_TYPE,
                                    IDEF0Plugin.F_OUNER_ID, IDEF0Plugin.F_DECOMPOSITION_TYPE, IDEF0Plugin.F_AUTHOR,
                                    IDEF0Plugin.F_CREATE_DATE, IDEF0Plugin.F_REV_DATE, IDEF0Plugin.F_SYSTEM_REV_DATE,
                                    IDEF0Plugin.F_LINK, IDEF0Plugin.F_PAGE_SIZE, IDEF0Plugin.F_TEXT_LABELS]

    private var sectorsBuffer: [NSector]?
    /// Replaces Java's anonymous `getQualifierId()` overrides (model id for rows of F_BASE_FUNCTIONS).
    var qualifierIdProvider: ((NFunction) -> Int)?

    public override init(dataPlugin: NDataPlugin, element: Element?, rowSet: HierarchicalRowSet,
                         attributes: [Attribute], objects: [Any?]) {
        super.init(dataPlugin: dataPlugin, element: element, rowSet: rowSet, attributes: attributes, objects: objects)
        rowType = RowType.function
    }

    public required init(element: Element?, rowSet: HierarchicalRowSet, attributes: [Attribute], objects: [Any?]) {
        preconditionFailure("NFunction requires a data plugin")
    }

    /// The model qualifier id (Java `getQualifierId()`).
    open override var qualifierId: Int { qualifierIdProvider?(self) ?? super.qualifierId }

    /// Java `isBase()`: true for the model root (context) function.
    open var isBase: Bool { false }

    // MARK: attribute plumbing

    open override func attributeValue(_ attribute: Attribute) -> Any? {
        if isBase { return engine.attributeValue(element: element, attribute: attribute) }
        return super.attributeValue(attribute)
    }

    private func functionAttribute(_ i: Int) -> Attribute? { dataPlugin.functionAttribute(i) }

    private func object(_ i: Int) -> Any? {
        guard let a = functionAttribute(i) else { return nil }
        return attributeValue(a)
    }

    private func setObject(_ i: Int, _ value: Any?) {
        guard let a = functionAttribute(i) else { return }
        if isBase { engine.setAttributeValue(element: element, attribute: a, value: value) }
        else { setAttributeValue(a, value) }
    }

    /// Java `setDefaultValues()`: default look of a new box (one user transaction).
    public func setDefaultValues() {
        let journaled = engine as? Journaled
        let inTransaction = journaled?.isUserTransactionStarted() ?? false
        if !inTransaction { journaled?.startUserTransaction() }
        sectorData = Data()
        background = IDEF0Defaults.functionalBlockColor
        foreground = IDEF0Defaults.functionalBlockTextColor
        bounds = FRectangle(IDEF0Defaults.defaultX, IDEF0Defaults.defaultY,
                            IDEF0Defaults.defaultWidth * 1.2, IDEF0Defaults.defaultHeight * 1.2)
        font = IDEF0Defaults.functionalBlockFont
        status = Status()
        if !inTransaction { journaled?.commitUserTransaction() }
    }

    // MARK: visual properties

    /// Java `getBounds()/setBounds()`: box rectangle on the parent's diagram. Reading a function
    /// without bounds writes the defaults first (Java behaviour). Setting re-sorts siblings so that
    /// numbering follows the left-to-right / top-to-bottom order.
    public var bounds: FRectangle {
        get {
            if let r = object(NFunction.BOUNDS) as? FRectangle { return r }
            setDefaultValues()
            return (object(NFunction.BOUNDS) as? FRectangle) ?? FRectangle()
        }
        set {
            setObject(NFunction.BOUNDS, newValue)
            if let p = parentRow as? NFunction, fId != super.id { p.sortChilds() }
        }
    }

    /// Bounds without the Java side effect of writing defaults (nil if never set).
    public var storedBounds: FRectangle? { object(NFunction.BOUNDS) as? FRectangle }

    public var background: RGBA? {
        get { object(NFunction.BACKGROUND) as? RGBA }
        set { setObject(NFunction.BACKGROUND, newValue) }
    }

    public var foreground: RGBA? {
        get { object(NFunction.FOREGROUND) as? RGBA }
        set { setObject(NFunction.FOREGROUND, newValue) }
    }

    public var status: Status {
        get { (object(NFunction.STATUS) as? Status) ?? Status() }
        set { setObject(NFunction.STATUS, newValue) }
    }

    public var font: FontSpec? {
        get { object(NFunction.FONT) as? FontSpec }
        set { setObject(NFunction.FONT, newValue) }
    }

    /// Java `getType()` (`FunctionType`, default `process`).
    public var type: Int {
        get { javaInt(object(NFunction.TYPE)) ?? FunctionType.process }
        set { setObject(NFunction.TYPE, newValue) }
    }

    /// Java `getSectorData()/setSectorData()`: the F_VISUAL_DATA blob (paint data of this function's
    /// diagram; format version in the first int).
    public var sectorData: Data? {
        get { object(NFunction.VISUAL_DATA) as? Data }
        set { setObject(NFunction.VISUAL_DATA, newValue) }
    }

    /// Java `getTextLabels()/setTextLabels()`: free texts of this function's diagram.
    public var textLabels: [TextLabelPersistent] {
        get { (object(NFunction.TEXT_LABELS) as? [TextLabelPersistent]) ?? [] }
        set { setObject(NFunction.TEXT_LABELS, newValue) }
    }

    /// Java `getDecompositionType()`: `DiagramType` of this function's diagram, -1 if unset (IDEF0).
    public var decompositionType: Int {
        get { javaInt(object(NFunction.DIAGRAM_TYPE)) ?? -1 }
        set {
            checkAllAttributes()
            setObject(NFunction.DIAGRAM_TYPE, newValue == 0 ? nil : newValue)
        }
    }

    // MARK: owner (IDEF0 "mechanism"/responsible, DFDS roles)

    private var nativeOwner: AbstractRow? {
        guard let id = javaInt(object(NFunction.OWNER_ID)) else { return nil }
        return dataPlugin.findRow(globalId: id)
    }

    /// Java `getOwner()`: explicit owner, the DFDS-role derived owner, or the parent's owner.
    public var owner: AbstractRow? {
        let owner = nativeOwner
        if type >= FunctionType.externalReference { return owner }
        if owner == nil {
            guard let par = parent as? NFunction else { return nil }
            var ow: AbstractRow?
            if par.decompositionType == DiagramType.dfds {
                for r in par.children {
                    guard let function = r as? NFunction else { continue }
                    if function.type == FunctionType.dfdsRole, let fo = function.owner, fo == self {
                        if let stream = dataPlugin.findRow(globalId: function.link) as? NStream {
                            let rows = stream.added
                            if rows.count > 1 {
                                ow = nil
                                break
                            } else if rows.count == 1 {
                                if ow != nil {
                                    ow = nil
                                    break
                                } else {
                                    ow = rows[0]
                                }
                            }
                        }
                    }
                }
            }
            if let ow = ow { return ow }
        }
        if owner == nil, let p = parentRow as? NFunction { return p.owner }
        return owner
    }

    /// Java `setOwner(Row)`: also fixes DFDS role owners and recompiles DFDS names.
    public func setOwner(_ owner: AbstractRow?) {
        var ow: NFunction?
        if type == FunctionType.dfdsRole {
            ow = (owner as? NFunction) ?? (self.owner as? NFunction)
        }
        setObject(NFunction.OWNER_ID, owner?.elementId)
        if let function = parent as? NFunction, function.decompositionType == DiagramType.dfds {
            var toUpdate: [NSector] = []
            if type == FunctionType.dfdsRole {
                if let ow = ow {
                    for sector in function.sectors {
                        if ow == sector.start.function || ow == sector.end.function,
                           !toUpdate.contains(where: { $0 === sector }) { toUpdate.append(sector) }
                    }
                }
            } else {
                for sector in function.sectors {
                    if sector.start.function == self || sector.end.function == self,
                       !toUpdate.contains(where: { $0 === sector }) { toUpdate.append(sector) }
                }
            }
            for sector in toUpdate { SectorRefactor.fixOwners(sector, dataPlugin) }
        }
        if let element = element, let q = engine.qualifier(withId: element.qualifierId) {
            for attribute in q.attributes where attribute.attributeType == DFDSNamePlugin.type {
                if let dfdsName = engine.attributeValue(element: element, attribute: attribute) as? DFDSName {
                    dataPlugin.compileDFDSName(dfdsName, function: self)
                }
            }
        }
    }

    /// Java `getOwners()`.
    public var owners: [AbstractRow] {
        if let function = parentRow as? NFunction, function.decompositionType == DiagramType.dfds {
            var res: [AbstractRow] = []
            for r in function.children {
                guard let function2 = r as? NFunction else { continue }
                if function2.type == FunctionType.dfdsRole, let o = function2.owner, o == self,
                   let stream = dataPlugin.findRow(globalId: function2.link) as? NStream {
                    for row in stream.added where !res.contains(where: { $0 == row }) { res.append(row) }
                }
            }
            return RowFactory.sortByName(res)
        }
        let s = dataPlugin.property(DataPluginConstants.propertyOuners) ?? ""
        let ids = s.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).compactMap { GlobalId.convert(String($0)) }
        let projection = MatrixProjectionIDEF0(type: IDEF0Side.bottom)
        var res: [AbstractRow] = []
        func addRow(_ row: AbstractRow) {
            if ids.contains(GlobalId.create(engine.qualifierId(forElement: row.elementId))) { res.append(row) }
        }
        for r in projection.left(self) {
            guard let stream = r as? NStream else { continue }
            let rows = stream.added
            if rows.isEmpty { addRow(stream) } else { rows.forEach(addRow) }
        }
        return RowFactory.sortByName(res)
    }

    // MARK: look propagation

    private func realDescendants() -> [NFunction] {
        dataPlugin.recChilds(of: self, element: true).compactMap { $0 as? NFunction }
            .filter { $0.type < FunctionType.externalReference }
    }

    /// Java `setLookForChildrens()`.
    public func setLookForChildrens() {
        for f in realDescendants() {
            f.font = font
            f.background = background
            f.foreground = foreground
        }
    }

    public func setLookForChildrensFont() { for f in realDescendants() { f.font = font } }
    public func setLookForChildrensForeground() { for f in realDescendants() { f.foreground = foreground } }
    public func setLookForChildrensBackground() { for f in realDescendants() { f.background = background } }

    // MARK: sectors

    /// Java `getSectors()`: the arrow segments drawn on this function's diagram (cached).
    public var sectors: [NSector] {
        if let s = sectorsBuffer { return s }
        let s = dataPlugin.sectors(of: self)
        sectorsBuffer = s
        return s
    }

    func addSectorToBuffer(_ s: NSector) {
        if sectorsBuffer != nil, !sectorsBuffer!.contains(where: { $0 === s }) { sectorsBuffer!.append(s) }
    }

    func removeSectorFromBuffer(_ s: NSector) { sectorsBuffer?.removeAll { $0 === s } }

    /// Java `clearSectorsBuffer()`.
    public func clearSectorsBuffer() { sectorsBuffer = nil }

    /// Java `remove()`: removes the sectors of its diagram, children, then itself.
    @discardableResult
    open override func remove() -> Bool {
        clearSectorsBuffer()
        for s in sectors { s.remove() }
        if engine.element(withId: elementId) == nil { return true }
        for c in children.reversed() { (c as? NFunction)?.remove() }
        return super.remove()
    }

    open override var isMoveable: Bool { false }
    open override var isRemoveable: Bool { isLocked ? false : super.isRemoveable }
    open override var isCanHaveChilds: Bool { false }

    public func lock() -> Bool { true }
    public func unlock() {}
    public var isLocked: Bool { false }

    /// Java `getFId()`: position of this box among siblings ordered by x, then y.
    private var fId: Int {
        guard let parentRow = parentRow else { return -1 }
        var res = 1
        let b = bounds
        for c in parentRow.children {
            guard let function = c as? NFunction else { continue }
            let fb = function.bounds
            if fb.x < b.x { res += 1 }
            else if fb.x == b.x, fb.y < b.y { res += 1 }
        }
        return res
    }

    /// Java `sortChilds()`: persists sibling order by box position.
    func sortChilds() {
        let os = children.compactMap { $0 as? NFunction }.enumerated().sorted { a, b in
            let fa = a.element.fId, fb = b.element.fId
            return fa != fb ? fa < fb : a.offset < b.offset
        }.map { $0.element }
        guard !os.isEmpty else { return }
        var hp = os[0].hierarchicalLink ?? HierarchicalLink()
        if hp.previousElementId != -1 {
            hp.previousElementId = -1
            os[0].setHierarchicalLink(hp)
        }
        for i in 1..<os.count {
            hp = os[i].hierarchicalLink ?? HierarchicalLink()
            if hp.previousElementId != os[i - 1].elementId {
                hp.previousElementId = os[i - 1].elementId
                os[i].setHierarchicalLink(hp)
            }
        }
    }

    // MARK: project / frame data

    /// The model root (Java walked `getParent()` up).
    public var modelRoot: NFunction {
        var f = self
        while let p = f.parent as? NFunction { f = p }
        return f
    }

    /// Java `getProjectOptions()/setProjectOptions()` (stored on the model root).
    public var projectOptions: ProjectOptions {
        get {
            let f = modelRoot
            guard let a = IDEF0Plugin.projectPreferencesAttribute(engine) else { return ProjectOptions() }
            return (f.attributeValue(a) as? ProjectOptions) ?? ProjectOptions()
        }
        set {
            guard let a = IDEF0Plugin.projectPreferencesAttribute(engine) else { return }
            modelRoot.setAttributeValue(a, newValue)
        }
    }

    private func checkAllAttributes() { IDEF0Plugin.checkIDEF0Attributes(engine: engine, qualifier: qualifier) }

    /// Java `getAuthor()` (inherited from parents / project).
    public var author: String? {
        get {
            if let a = object(NFunction.AUTHOR) as? String { return a }
            if let p = parentRow as? NFunction { return p.author }
            return projectOptions.projectAutor
        }
        set {
            checkAllAttributes()
            setObject(NFunction.AUTHOR, newValue)
        }
    }

    public var createDate: Date? {
        get {
            if let d = object(NFunction.CREATE_DATE) as? Date { return d }
            if let p = parentRow as? NFunction { return p.createDate }
            return projectOptions.dateCreateDate
        }
        set {
            checkAllAttributes()
            setObject(NFunction.CREATE_DATE, newValue)
        }
    }

    public var revDate: Date? {
        get {
            if let d = object(NFunction.REV_DATE) as? Date { return d }
            if let d = systemRevDate { return d }
            if let p = parentRow as? NFunction { return p.revDate }
            return projectOptions.dateChangeDate
        }
        set {
            checkAllAttributes()
            setObject(NFunction.REV_DATE, newValue)
        }
    }

    public var systemRevDate: Date? {
        get {
            if let d = object(NFunction.SYSTEM_REV_DATE) as? Date { return d }
            return (parentRow as? NFunction)?.systemRevDate
        }
        set {
            checkAllAttributes()
            setObject(NFunction.SYSTEM_REV_DATE, newValue)
        }
    }

    /// Java `getLink()/setLink()`: linked stream / row element id (-1 none). DFD external
    /// references, data stores and DFDS roles take their name from the linked row.
    public var link: Int {
        get { javaInt(object(NFunction.LINK)) ?? -1 }
        set {
            checkAllAttributes()
            setObject(NFunction.LINK, newValue)
        }
    }

    /// Java `getPageSize()/setPageSize()`: "A4", "A3", "A4x2"... (falls back to the project size).
    public var pageSize: String? {
        get { (object(NFunction.PAGE_SIZE) as? String) ?? projectOptions.diagramSize }
        set {
            if let size = projectOptions.diagramSize, size == newValue { setObject(NFunction.PAGE_SIZE, nil) }
            else { setObject(NFunction.PAGE_SIZE, newValue) }
        }
    }

    // MARK: names

    /// Java `getName()`: the linked row's name if linked, else the native name.
    open override var name: String {
        if let row = dataPlugin.findRow(globalId: link) { return row.name }
        return super.name
    }

    /// Java `getNativeName()`.
    public var nativeName: String { super.name }

    /// Java `setName(String)`: writes the linked row, a DFDSName ("short\nlong") or the text name.
    open override func setName(_ name: String) {
        if let row = dataPlugin.findRow(globalId: link) {
            row.setName(name)
            return
        }
        if let attribute = engine.attribute(withId: rowSet.qualifier.attributeForName),
           attribute.attributeType.description == "IDEF0.DFDSName" {
            let dfdsName = DFDSName()
            if let r = name.firstIndex(of: "\n") {
                dfdsName.shortName = String(name[..<r])
                dfdsName.longName = String(name[name.index(after: r)...])
            } else {
                dfdsName.shortName = name
                dfdsName.longName = ""
            }
            setNameObject(dfdsName)
        } else {
            super.setName(name)
        }
    }

    /// Java `setNativeName(String)`.
    public func setNativeName(_ name: String) { super.setName(name) }

    /// Java `getId()`: 1-based number among the *real* (non DFD object) siblings.
    open override var id: Int {
        guard let parent = parent else { return 0 }
        var i = 0
        for r in parent.children {
            if let child = r as? NFunction, child.type < FunctionType.externalReference { i += 1 }
            if r === self { break }
        }
        return i
    }

    /// Java `isHaveRealChilds()`.
    public var isHaveRealChilds: Bool { realChildCount > 0 }

    /// Java `getRealChildCount()`.
    public var realChildCount: Int {
        children.filter { (($0 as? NFunction)?.type ?? Int.max) < FunctionType.externalReference }.count
    }

    /// Java `getRealChildAt(int)`.
    public func realChild(at i: Int) -> NFunction? {
        let real = children.compactMap { $0 as? NFunction }.filter { $0.type < FunctionType.externalReference }
        return i >= 0 && i < real.count ? real[i] : nil
    }

    /// Child functions (boxes of this function's diagram, DFD objects included), in order.
    public var childFunctions: [NFunction] { children.compactMap { $0 as? NFunction } }

    /// Java `getTerm()` (DFDS term attribute value).
    public var term: String? {
        guard let trm = projectOptions.termAttribute else { return nil }
        for attr in rowAttributes where attr.id == trm {
            if let n = attributeValue(attr) { return "\(n)" }
        }
        return nil
    }
}

/// Java's anonymous root `NFunction` of a model row set (the context function "A-0").
final class NBaseFunction: NFunction {
    let model: Qualifier
    init(dataPlugin: NDataPlugin, element: Element?, rowSet: HierarchicalRowSet, attributes: [Attribute],
         objects: [Any?], model: Qualifier) {
        self.model = model
        super.init(dataPlugin: dataPlugin, element: element, rowSet: rowSet, attributes: attributes, objects: objects)
    }

    required init(element: Element?, rowSet: HierarchicalRowSet, attributes: [Attribute], objects: [Any?]) {
        preconditionFailure("NBaseFunction requires a data plugin")
    }

    override var name: String { rowSet.qualifier.name }
    override var isBase: Bool { true }
    override var isElement: Bool { false }
    override var qualifierId: Int { model.id }
}
