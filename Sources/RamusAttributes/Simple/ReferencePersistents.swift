// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.attribute.simple.{HierarchicalPersistent,
// IconPersistent,OtherElementPersistent,OtherElementPropertyPersistent,ElementListPersistent,
// ElementListPropertyPersistent,FilePersistent,PricePersistent,TableGroupablePropertyPersistent}.

import Foundation
import RamusCore

/// Java `HierarchicalPersistent` — `@Table(name = "hierarchicals", type = ONE_TO_MANY)`: the
/// position of an element in its qualifier's tree (`parentElementId`, `previousElementId`;
/// `-1` = none) plus an optional icon id.
///
/// Equality/hash are Java's override: `iconId`, `parentElementId`, `previousElementId` only.
public final class HierarchicalPersistent: AbstractPersistent, Hashable {
    /// `@Long(id = 2)`: previous sibling, `-1` if this is the first element on its level.
    public var previousElementId: Int = 0
    /// `@Long(id = 3)`: parent element, `-1` for top level.
    public var parentElementId: Int = 0
    /// `@Long(id = 4)`. Java kept a primitive `long iconId = -1` behind a boxed getter/setter and
    /// mapped `setIconId(null)` to `-1`; the `didSet` reproduces that (never nil after a set).
    public var iconId: Int? = -1 {
        didSet { if iconId == nil { iconId = -1 } }
    }

    public required init() { super.init() }

    /// Java copy constructor `HierarchicalPersistent(HierarchicalPersistent)`: copies only
    /// previous/parent/icon (not the autoset ids or the branch), exactly like Java.
    public convenience init(_ old: HierarchicalPersistent) {
        self.init()
        previousElementId = old.previousElementId
        parentElementId = old.parentElementId
        iconId = old.iconId
    }

    /// Convenience: `parent`/`previous` in one call.
    public convenience init(parentElementId: Int, previousElementId: Int) {
        self.init()
        self.parentElementId = parentElementId
        self.previousElementId = previousElementId
    }

    public override class var schema: PersistentSchema {
        .define(HierarchicalPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.HierarchicalPersistent",
                table: "hierarchicals", type: .oneToMany, fields: [
                    .long("previousElementId", id: 2, \.previousElementId),
                    .long("parentElementId", id: 3, \.parentElementId),
                    .long("iconId", id: 4, \.iconId),
                ])
    }

    public static func == (lhs: HierarchicalPersistent, rhs: HierarchicalPersistent) -> Bool {
        if lhs === rhs { return true }
        return lhs.iconId == rhs.iconId && lhs.parentElementId == rhs.parentElementId
            && lhs.previousElementId == rhs.previousElementId
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(iconId)
        hasher.combine(parentElementId)
        hasher.combine(previousElementId)
    }

    /// Java `toString()`: `"Parent: {0}, Prev: {1}"`.
    public override var description: String {
        "Parent: \(parentElementId), Prev: \(previousElementId)"
    }
}

/// Java `IconPersistent` — `@Table(name = "icons")` (ONE_TO_ONE): an icon image (PNG/GIF bytes,
/// plain `Data` — no AppKit) and its name. Equality: `icon` bytes + `name`; ordered by name.
public final class IconPersistent: AbstractPersistent, Hashable, Comparable {
    /// `@Binary(id = 2)`.
    public var icon: Data?
    /// `@Text(id = 3)`.
    public var name: String?

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(IconPersistent.self, javaClass: "com.ramussoft.core.attribute.simple.IconPersistent",
                table: "icons", type: .oneToOne, fields: [
                    .binary("icon", id: 2, \.icon),
                    .text("name", id: 3, \.name),
                ])
    }

    public static func == (lhs: IconPersistent, rhs: IconPersistent) -> Bool {
        if lhs === rhs { return true }
        return lhs.icon == rhs.icon && lhs.name == rhs.name
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(icon)
        hasher.combine(name)
    }

    /// Java `compareTo`: `name.compareTo(o.name)` (UTF-16 order; Java NPE on nil -> nil first).
    public static func < (lhs: IconPersistent, rhs: IconPersistent) -> Bool {
        JavaString.compare(lhs.name ?? "", rhs.name ?? "") < 0
    }
}

/// Java `OtherElementPersistent` — `@Table(name = "other_elements", type = ONE_TO_MANY)`: a
/// reference to an element of another qualifier.
public final class OtherElementPersistent: AbstractPersistent {
    /// `@Long(id = 2, primary = true)`.
    public var otherElement: Int = 0

    public required init() { super.init() }

    /// Java `OtherElementPersistent(long)`.
    public convenience init(otherElement: Int) {
        self.init()
        self.otherElement = otherElement
    }

    public override class var schema: PersistentSchema {
        .define(OtherElementPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.OtherElementPersistent",
                table: "other_elements", type: .oneToMany, fields: [
                    .long("otherElement", id: 2, \.otherElement, primary: true),
                ])
    }
}

/// Java `OtherElementPropertyPersistent` — `@Table(name = "other_element_properties",
/// type = ONE_TO_MANY)`: which qualifier an OtherElement attribute points to, and which of its
/// attributes is shown.
public final class OtherElementPropertyPersistent: Persistent {
    /// `@Attribute(id = 0, autoset = true, primary = true)`.
    public var attribute: Int = 0
    /// `@Long(id = 1)`; `-1` = not set.
    public var qualifier: Int = -1
    /// `@Long(id = 2)`.
    public var qualifierAttribute: Int = 0

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(OtherElementPropertyPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.OtherElementPropertyPersistent",
                table: "other_element_properties", type: .oneToMany, fields: [
                    .attribute("attribute", id: 0, \.attribute, autoset: true, primary: true),
                    .long("qualifier", id: 1, \.qualifier),
                    .long("qualifierAttribute", id: 2, \.qualifierAttribute),
                ])
    }
}

/// Java `ElementListPersistent` — `@Table(name = "element_lists", type = MANY_TO_MANY)`: one
/// link between an element of `qualifier1` (`element1Id`) and one of `qualifier2` (`element2Id`).
///
/// Equality is Java's override (`connectionType`, `element1Id`, `element2Id`); ordering is by
/// `element1Id`, then `element2Id`; `description` is the connection type (or "").
public final class ElementListPersistent: Persistent, Hashable, Comparable {
    /// `@Attribute(id = 1, autoset = true, primary = true)` — Java property `attributeId`.
    public var attributeId: Int = -1
    /// `@Element(id = 2, autoset = false, primary = true)`.
    public var element1Id: Int = -1
    /// `@Element(id = 3, autoset = false, primary = true)`.
    public var element2Id: Int = -1
    /// `@Text(id = 4)`.
    public var connectionType: String?

    public required init() { super.init() }

    /// Java `ElementListPersistent(long element1, long element2)`.
    public convenience init(element1Id: Int, element2Id: Int) {
        self.init()
        self.element1Id = element1Id
        self.element2Id = element2Id
    }

    public override class var schema: PersistentSchema {
        .define(ElementListPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.ElementListPersistent",
                table: "element_lists", type: .manyToMany, fields: [
                    .attribute("attributeId", id: 1, \.attributeId, autoset: true, primary: true),
                    .element("element1Id", id: 2, \.element1Id, autoset: false, primary: true),
                    .element("element2Id", id: 3, \.element2Id, autoset: false, primary: true),
                    .text("connectionType", id: 4, \.connectionType),
                ])
    }

    public static func == (lhs: ElementListPersistent, rhs: ElementListPersistent) -> Bool {
        if lhs === rhs { return true }
        return lhs.connectionType == rhs.connectionType && lhs.element1Id == rhs.element1Id
            && lhs.element2Id == rhs.element2Id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(connectionType)
        hasher.combine(element1Id)
        hasher.combine(element2Id)
    }

    public static func < (lhs: ElementListPersistent, rhs: ElementListPersistent) -> Bool {
        if lhs.element1Id != rhs.element1Id { return lhs.element1Id < rhs.element1Id }
        return lhs.element2Id < rhs.element2Id
    }

    /// Java `toString()`.
    public override var description: String { connectionType ?? "" }
}

/// Java `ElementListPropertyPersistent` — `@Table(name = "element_list_properties",
/// type = ONE_TO_MANY)`: the two qualifiers an ElementList attribute links.
public final class ElementListPropertyPersistent: Persistent {
    /// `@Attribute(id = 0, autoset = true, primary = true)` — Java property `attributeId`.
    public var attributeId: Int = -1
    /// `@Qualifier(id = 1)`.
    public var qualifier1: Int = -1
    /// `@Qualifier(id = 2)`.
    public var qualifier2: Int = -1
    /// `@Text(id = 3)`.
    public var connectionTypes: String?

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(ElementListPropertyPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.ElementListPropertyPersistent",
                table: "element_list_properties", type: .oneToMany, fields: [
                    .attribute("attributeId", id: 0, \.attributeId, autoset: true, primary: true),
                    .qualifier("qualifier1", id: 1, \.qualifier1),
                    .qualifier("qualifier2", id: 2, \.qualifier2),
                    .text("connectionTypes", id: 3, \.connectionTypes),
                ])
    }
}

/// Java `FilePersistent` — `@Table(name = "attached_files")` (ONE_TO_ONE): metadata of an attached
/// file. The bytes live in the stream `AbstractFilePlugin.filePath(...)`; `data` is a transient
/// (not persisted) carrier filled by `FilePlugin`'s converter.
public final class FilePersistent: AbstractPersistent, Hashable {
    /// Not a column (Java getter without annotation).
    public var data: Data?
    /// `@Text(id = 2)`.
    public var path: String?
    /// `@Text(id = 3)`.
    public var name: String?
    /// `@Date(id = 4)`.
    public var lastModifiedTime: Date?
    /// `@Date(id = 5)`.
    public var uploadTime: Date?

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(FilePersistent.self, javaClass: "com.ramussoft.core.attribute.simple.FilePersistent",
                table: "attached_files", type: .oneToOne, fields: [
                    .text("path", id: 2, \.path),
                    .text("name", id: 3, \.name),
                    .date("lastModifiedTime", id: 4, \.lastModifiedTime),
                    .date("uploadTime", id: 5, \.uploadTime),
                ])
    }

    /// Java `equals`: lastModifiedTime, name, path, uploadTime (not `data`).
    public static func == (lhs: FilePersistent, rhs: FilePersistent) -> Bool {
        if lhs === rhs { return true }
        return lhs.lastModifiedTime == rhs.lastModifiedTime && lhs.name == rhs.name
            && lhs.path == rhs.path && lhs.uploadTime == rhs.uploadTime
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(lastModifiedTime)
        hasher.combine(name)
        hasher.combine(path)
        hasher.combine(uploadTime)
    }

    /// Java `toString()`: the file name.
    public override var description: String { name ?? "null" }
}

/// Java `PricePersistent` — `@Table(name = "prices", type = ONE_TO_MANY)`: one price valid from
/// `startDate`. Ordered by `startDate` (nil first).
public final class PricePersistent: AbstractPersistent, Comparable {
    /// `@Double(id = 2)` (boxed in Java).
    public var value: Double?
    /// `@Date(id = 3)`.
    public var startDate: Date?
    /// `@Integer(id = 4, primary = true)`.
    public var position: Int = 0

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(PricePersistent.self, javaClass: "com.ramussoft.core.attribute.simple.PricePersistent",
                table: "prices", type: .oneToMany, fields: [
                    .double("value", id: 2, \.value),
                    .date("startDate", id: 3, \.startDate),
                    .integer("position", id: 4, \.position, primary: true),
                ])
    }

    /// Java `compareTo` as a three-way result.
    public func compare(to o: PricePersistent) -> Int {
        if o.startDate == nil && startDate == nil { return 0 }
        guard let s = startDate else { return -1 }
        guard let os = o.startDate else { return 1 }
        return s < os ? -1 : (s > os ? 1 : 0)
    }

    public static func < (lhs: PricePersistent, rhs: PricePersistent) -> Bool { lhs.compare(to: rhs) < 0 }
    /// Identity (Java did not override `equals`).
    public static func == (lhs: PricePersistent, rhs: PricePersistent) -> Bool { lhs === rhs }
}

/// Java `TableGroupablePropertyPersistent` — `@Table(name = "table_column_groups",
/// type = ONE_TO_MANY)`: column-group headers of a Table attribute.
public final class TableGroupablePropertyPersistent: Persistent {
    /// `@Attribute(id = 0, autoset = true, primary = true)`.
    public var attribute: Int = 0
    /// `@Attribute(id = 1, autoset = false, primary = true)`.
    public var otherAttribute: Int = 0
    /// `@Text(id = 2)`.
    public var name: String?
    /// `@Text(id = 3)` ("reserved just in case").
    public var subName: String?

    public required init() { super.init() }

    public override class var schema: PersistentSchema {
        .define(TableGroupablePropertyPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.TableGroupablePropertyPersistent",
                table: "table_column_groups", type: .oneToMany, fields: [
                    .attribute("attribute", id: 0, \.attribute, autoset: true, primary: true),
                    .attribute("otherAttribute", id: 1, \.otherAttribute, autoset: false, primary: true),
                    .text("name", id: 2, \.name),
                    .text("subName", id: 3, \.subName),
                ])
    }
}
