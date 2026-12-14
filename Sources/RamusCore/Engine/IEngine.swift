// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.common.IEngine.
//
// Naming: Java `getX()` -> Swift `x()`; lookups by id -> `x(withId:)`; Java `long`/`int` -> `Int`;
// `byte[]` -> `Data`; `List<Persistent>[]` -> `[[Persistent]]`; methods that returned `null`
// return optionals. Every method keeps a "Java:" note when the name differs.
//
// Threading: engines are NOT thread-safe; use one engine stack from one thread/queue
// (the UI uses the main thread). Java misuse RuntimeExceptions (e.g. deleting branch 0)
// are preconditions in Swift; I/O errors are thrown by the concrete engine's open/save API.

import Foundation

/// Low-level storage contract (Java `IEngine`): qualifiers, attributes, elements, raw
/// (persistent) attribute values, streams, sequences, formulas and branches.
public protocol IEngine: AnyObject {
    // MARK: Qualifiers
    /// Java `createQualifier()`.
    func createQualifier() -> Qualifier
    /// Java `createQualifier(long)`; `id == -1` lets the engine choose.
    func createQualifier(id: Int) -> Qualifier
    /// Java `createSystemQualifier()`.
    func createSystemQualifier() -> Qualifier
    /// Java `createSystemQualifier(long)`.
    func createSystemQualifier(id: Int) -> Qualifier
    /// Java `getQualifier(long)`.
    func qualifier(withId id: Int) -> Qualifier?
    /// Java `getQualifiers()` — non-system qualifiers.
    func qualifiers() -> [Qualifier]
    /// Java `getSystemQualifiers()` (deprecated in Java, still widely used).
    func systemQualifiers() -> [Qualifier]
    /// Java `getSystemQualifier(String)`.
    func systemQualifier(named name: String) -> Qualifier?
    /// Java `getQualifierByName(String)`.
    func qualifier(named name: String) -> Qualifier?
    /// Java `updateQualifier(Qualifier)` — identified by `qualifier.id`.
    func updateQualifier(_ qualifier: Qualifier)
    /// Java `deleteQualifier(long)`.
    func deleteQualifier(id: Int)

    // MARK: Attributes
    /// Java `createAttribute(AttributeType)`.
    func createAttribute(_ type: AttributeType) -> Attribute
    /// Java `createAttribute(long, AttributeType)`; `id == -1` lets the engine choose.
    func createAttribute(id: Int, type: AttributeType) -> Attribute
    /// Java `createSystemAttribute(AttributeType)`.
    func createSystemAttribute(_ type: AttributeType) -> Attribute
    /// Java `getAttribute(long)`.
    func attribute(withId id: Int) -> Attribute?
    /// Java `getAttributes()` — non-system attributes.
    func attributes() -> [Attribute]
    /// Java `getSystemAttributes()` (deprecated in Java).
    func systemAttributes() -> [Attribute]
    /// Java `getAttributeByName(String)`.
    func attribute(named name: String) -> Attribute?
    /// Java `getSystemAttribute(String)`.
    func systemAttribute(named name: String) -> Attribute?
    /// Java `updateAttribute(Attribute)`.
    func updateAttribute(_ attribute: Attribute)
    /// Java `deleteAttribute(long)` — also removes it from all qualifiers.
    func deleteAttribute(id: Int)
    /// Java `getAttributeTypes()`.
    func attributeTypes() -> [AttributeType]
    /// Java `getSystemAttributeTypes()`.
    func systemAttributeTypes() -> [AttributeType]

    // MARK: Elements
    /// Java `createElement(long qualifierId)`.
    func createElement(qualifierId: Int) -> Element
    /// Java `createElement(long qualifierId, long elementId)`; `elementId == -1` -> auto.
    func createElement(qualifierId: Int, elementId: Int) -> Element
    /// Java `getElement(long)`.
    func element(withId id: Int) -> Element?
    /// Java `getElement(String, long)`.
    func element(named name: String, qualifierId: Int) -> Element?
    /// Java `getElements(long qualifierId)`.
    func elements(qualifierId: Int) -> [Element]
    /// Java `getElements(long, Attribute, FindObject[])`.
    func elements(qualifierId: Int, attribute: Attribute, findObjects: [FindObject]) -> [Element]
    /// Java `getElementCountForQualifier(long)`.
    func elementCount(qualifierId: Int) -> Int
    /// Java `getQualifierIdForElement(long)`; -1 if unknown.
    func qualifierId(forElement elementId: Int) -> Int
    /// Java `deleteElement(long)` — also removes its attribute data.
    func deleteElement(id: Int)
    /// Java `setElementQualifier(long, long)`.
    func setElementQualifier(elementId: Int, qualifierId: Int)

    // MARK: Raw attribute data
    /// Java `getBinaryElements(long, long[])`: per element, per attribute, per table.
    func binaryElements(qualifierId: Int, attributeIds: [Int]) -> [Element: [[[Persistent]]]]
    /// Java `getBinaryAttribute(long, long)`; `elementId == -1` -> attribute property.
    func binaryAttribute(elementId: Int, attributeId: Int) -> [[Persistent]]
    /// Java `getBinaryBranchAttribute(long, long, long)`.
    func binaryBranchAttribute(elementId: Int, attributeId: Int, branchId: Int) -> [[Persistent]]
    /// Java `setBinaryAttribute(long, long, Transaction)`; returns true if this is a new
    /// value for the branch (used by undo of re-branched data).
    @discardableResult
    func setBinaryAttribute(elementId: Int, attributeId: Int, transaction: Transaction) -> Bool
    /// Java `getAttributeWhatWillBeDeleted(long elementId)`.
    func attributeWhatWillBeDeleted(elementId: Int) -> [Transaction]
    /// Java `getAttributesWhatWillBeDeleted(long, List<Attribute>)`.
    func attributesWhatWillBeDeleted(elementId: Int, attributes: [Attribute]) -> [Transaction]
    /// Java `getAttributePropertyWhatWillBeDeleted(long)`.
    func attributePropertyWhatWillBeDeleted(attributeId: Int) -> Transaction
    /// Java `getAttributeWhatWillBeDeleted(long qualifierId, long attributeId)`.
    func attributeWhatWillBeDeleted(qualifierId: Int, attributeId: Int) -> [Element: Transaction]

    // MARK: Engine identity
    /// Java `getId()` (0 = ordinary engine, 1 = IDEF0, ...).
    var id: Int { get }

    // MARK: Streams (named binary blobs, e.g. "/user/gui/..." or "/elements/767/17/report.1.xml")
    /// Java `getStreamNames()`.
    func streamNames() -> [String]
    /// Java `deleteStream(String)`; true if it existed.
    @discardableResult
    func deleteStream(path: String) -> Bool
    /// Java `getStream(String)`.
    func stream(path: String) -> Data?
    /// Java `setStream(String, byte[])`.
    func setStream(path: String, data: Data?)

    // MARK: Sequences
    /// Java `nextValue(String)`: next unique value; creates the sequence if missing.
    func nextValue(sequence: String) -> Int

    // MARK: Formulas
    /// Java `setCalculateInfo(CalculateInfo)`.
    func setCalculateInfo(_ info: CalculateInfo)
    /// Java `getCalculateInfo(long, long)`.
    func calculateInfo(elementId: Int, attributeId: Int) -> CalculateInfo?
    /// Java `getDependences(long, long, boolean)`.
    func dependences(elementId: Int, attributeId: Int, autoRecalculate: Bool) -> [CalculateInfo]
    /// Java `findCalculateInfos(String reg, boolean)` — `pattern` is an SQL LIKE pattern.
    func findCalculateInfos(like pattern: String, autoRecalculate: Bool) -> [CalculateInfo]

    // MARK: Branches
    /// Java `createBranch(long parent, String reason, int type, String module)`; creates and
    /// activates a branch, returns its id.
    @discardableResult
    func createBranch(parent: Int, reason: String?, type: Int, module: String?) -> Int
    /// Java `createBranch(long parentBranchId, long branchId, String, int, String)`.
    func createBranch(parent: Int, branchId: Int, reason: String?, type: Int, module: String?)
    /// Java `deleteBranch(long)`; branch 0 can not be deleted.
    func deleteBranch(_ branchId: Int)
    /// Java `getActiveBranch()`.
    var activeBranch: Int { get }
    /// Java `setActiveBranch(long)`.
    func setActiveBranch(_ branchId: Int)
    /// Java `getRootBranch()`.
    func rootBranch() -> Branch
    /// Java `updateBranch(Branch)` — only `reason` is updated.
    func updateBranch(_ branch: Branch)
}
