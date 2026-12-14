// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.gui.attribute.icon.{IconFactory,
// IconPreviewPanel} and AbstractTableView.SetElementIconAction.

import Foundation
import Observation
import RamusCore
import RamusAttributes

// MARK: - ZIP reading (icon archives)

/// Minimal reader of ZIP archives (stored and deflated entries), enough for the icon archives
/// (`icons.zip`, user `*.zip` in the icons folder).
public enum IconArchiveReader {
    public struct Entry {
        public var name: String
        public var data: Data
    }

    public enum ReadError: Error { case notAZip, unsupportedCompression(Int), corrupt }

    public static func entries(of data: Data) throws -> [Entry] {
        let bytes = [UInt8](data)
        func u16(_ o: Int) -> Int { o + 1 < bytes.count ? Int(bytes[o]) | Int(bytes[o + 1]) << 8 : 0 }
        func u32(_ o: Int) -> Int { o + 3 < bytes.count ? u16(o) | u16(o + 2) << 16 : 0 }
        // End of central directory.
        guard bytes.count >= 22 else { throw ReadError.notAZip }
        var eocd = -1
        var i = bytes.count - 22
        while i >= max(0, bytes.count - 65_557) {
            if u32(i) == 0x06054b50 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ReadError.notAZip }
        let count = u16(eocd + 10)
        var p = u32(eocd + 16)
        var res: [Entry] = []
        for _ in 0..<count {
            guard u32(p) == 0x02014b50 else { throw ReadError.corrupt }
            let method = u16(p + 10)
            let compSize = u32(p + 20)
            let nameLen = u16(p + 28), extraLen = u16(p + 30), commentLen = u16(p + 32)
            let local = u32(p + 42)
            let nameBytes = Array(bytes[(p + 46)..<min(bytes.count, p + 46 + nameLen)])
            let name = String(decoding: nameBytes, as: UTF8.self)
            p += 46 + nameLen + extraLen + commentLen
            if name.hasSuffix("/") { continue }
            guard u32(local) == 0x04034b50 else { throw ReadError.corrupt }
            let start = local + 30 + u16(local + 26) + u16(local + 28)
            guard start + compSize <= bytes.count else { throw ReadError.corrupt }
            let raw = Data(bytes[start..<(start + compSize)])
            switch method {
            case 0: res.append(Entry(name: name, data: raw))
            case 8:
                guard let d = try? (raw as NSData).decompressed(using: .zlib) as Data else { throw ReadError.corrupt }
                res.append(Entry(name: name, data: d))
            default: throw ReadError.unsupportedCompression(method)
            }
        }
        return res
    }
}

// MARK: - Library

/// The icon chooser ("IconPreviewDialog.Title"): a list of icons with names, first entry
/// `EmptyIcon` (removes the icon). Icons come from every `*.zip` (PNG/GIF entries) in the icons
/// folder — Java: `<preferences>/icons`, seeded with the bundled `icons.zip` — sorted by name.
/// F5 reloads.
@Observable
public final class IconLibraryModel {
    /// Folders scanned for `*.zip` archives and loose `*.png`/`*.gif` files.
    public var directories: [URL]
    /// Extra archives (e.g. the bundled `icons.zip` resource of the app).
    public var archives: [URL]
    public private(set) var icons: [IconImage] = []
    public var selectedIndex: Int?
    public let language: WorkspaceLanguage

    public init(directories: [URL] = [], archives: [URL] = [], language: WorkspaceLanguage = WorkspaceStrings.defaultLanguage) {
        self.directories = directories
        self.archives = archives
        self.language = language
        reload()
    }

    /// Title of the first entry (no icon).
    public var emptyIconTitle: String { WorkspaceStrings.string("EmptyIcon", language: language) }
    public var dialogTitle: String { WorkspaceStrings.string("IconPreviewDialog.Title", language: language) }

    private static func isImage(_ name: String) -> Bool {
        let l = name.lowercased()
        return l.hasSuffix(".png") || l.hasSuffix(".gif")
    }

    /// Java `loadImages` (F5).
    public func reload() {
        var list: [IconImage] = []
        var zips = archives
        for dir in directories {
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                if f.pathExtension.lowercased() == "zip" { zips.append(f) } else if IconLibraryModel.isImage(f.lastPathComponent),
                    let d = try? Data(contentsOf: f) { list.append(IconImage(name: f.lastPathComponent, data: d)) }
            }
        }
        for z in zips {
            guard let d = try? Data(contentsOf: z), let entries = try? IconArchiveReader.entries(of: d) else { continue }
            for e in entries where IconLibraryModel.isImage(e.name) { list.append(IconImage(name: e.name, data: e.data)) }
        }
        icons = list.sorted { $0.name < $1.name }
    }

    /// Adds an image to the library folder (first directory) as a loose file.
    public func importImage(_ data: Data, name: String) throws {
        guard let dir = directories.first else { return }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: dir.appendingPathComponent(name))
        reload()
    }

    /// Selection result: nil = cancelled, `.some(nil)` = "EmptyIcon" (Java returned an empty
    /// IconPersistent), `.some(icon)` = chosen icon. Row 0 is the empty icon.
    public func selection(row: Int) -> IconImage?? {
        if row == 0 { return .some(nil) }
        guard icons.indices.contains(row - 1) else { return nil }
        return .some(icons[row - 1])
    }
}

// MARK: - Assignment (IconFactory)

/// Engine side of icons: the icons qualifier (`IconsQualifier`) stores every used icon once
/// (`IconsAttribute`), elements point to it via `HierarchicalPersistent.iconId`; per-qualifier
/// default icons (leaf/open/closed) are space separated qualifier ids stored on the icon element.
public enum IconAssignment {
    public enum DefaultIconKind { case leaf, open, closed }

    private static func kindAttribute(_ engine: Engine, _ kind: DefaultIconKind) -> Attribute? {
        switch kind {
        case .leaf: return StandardAttributesPlugin.leafIconsAttribute(engine)
        case .open: return StandardAttributesPlugin.openIconsAttribute(engine)
        case .closed: return StandardAttributesPlugin.closedIconsAttribute(engine)
        }
    }

    /// Java `getIconIndex`: element id of the icon in the icons qualifier (created when missing);
    /// -1 for no icon.
    public static func iconIndex(engine: Engine, icon: IconImage?) -> Int {
        guard let icon = icon, let q = StandardAttributesPlugin.iconsQualifier(engine),
              let a = StandardAttributesPlugin.iconsAttribute(engine) else { return -1 }
        for (e, values) in engine.elements(qualifier: q, attributes: [a]) {
            if (values.first as? IconPersistent)?.name == icon.name { return e.id }
        }
        let e = engine.createElement(qualifierId: q.id)
        let p = IconPersistent()
        p.name = icon.name
        p.icon = icon.data
        engine.setAttributeValue(element: e, attribute: a, value: p)
        return e.id
    }

    /// `SetElementIcon` (Cmd+I, set-icon.png): sets the icon of elements (one undo step).
    /// `icon == nil` removes it.
    public static func setIcon(engine: Engine, icon: IconImage?, elements: [Element]) {
        let h = StandardAttributesPlugin.hierarchicalAttribute(engine)
        withAttributeTransaction(engine) {
            let index = iconIndex(engine: engine, icon: icon)
            for e in elements {
                let old = engine.attributeValue(element: e, attribute: h) as? HierarchicalPersistent
                let hp = old.map { HierarchicalPersistent($0) } ?? HierarchicalPersistent(parentElementId: -1, previousElementId: -1)
                hp.iconId = index
                engine.setAttributeValue(element: e, attribute: h, value: hp)
            }
        }
    }

    /// Java `setLeafIcon/setOpenIcon/setClosedIcon` (qualifier preferences, inside its transaction).
    public static func setDefaultIcon(engine: Engine, icon: IconImage?, qualifier: Qualifier, kind: DefaultIconKind) {
        guard let attribute = kindAttribute(engine, kind), let q = StandardAttributesPlugin.iconsQualifier(engine) else { return }
        let index = iconIndex(engine: engine, icon: icon)
        let sId = String(qualifier.id)
        for (e, values) in engine.elements(qualifier: q, attributes: [attribute]) {
            let c = (values.first as? String) ?? ""
            let tokens = c.split(separator: " ").map(String.init)
            if tokens.contains(sId) {
                engine.setAttributeValue(element: e, attribute: attribute, value: tokens.filter { $0 != sId }.map { $0 + " " }.joined())
            }
        }
        if icon != nil, let e = engine.element(withId: index) {
            let c = (engine.attributeValue(element: e, attribute: attribute) as? String) ?? ""
            let tokens = c.split(separator: " ").map(String.init)
            if !tokens.contains(sId) {
                engine.setAttributeValue(element: e, attribute: attribute, value: (tokens + [sId]).map { $0 + " " }.joined())
            }
        }
    }

    /// Java `getIcons`: icon element id -> icon.
    public static func icons(engine: Engine) -> [Int: IconImage] {
        guard let q = StandardAttributesPlugin.iconsQualifier(engine), let a = StandardAttributesPlugin.iconsAttribute(engine) else { return [:] }
        var res: [Int: IconImage] = [:]
        for (e, values) in engine.elements(qualifier: q, attributes: [a]) {
            if let p = values.first as? IconPersistent, let d = p.icon { res[e.id] = IconImage(name: p.name ?? "", data: d) }
        }
        return res
    }

    /// Java `getLeafIcons/getOpenIcons/getClosedIcons`: qualifier id -> default icon.
    public static func defaultIcons(engine: Engine, kind: DefaultIconKind) -> [Int: IconImage] {
        guard let q = StandardAttributesPlugin.iconsQualifier(engine), let iconsAttribute = StandardAttributesPlugin.iconsAttribute(engine),
              let attribute = kindAttribute(engine, kind) else { return [:] }
        var res: [Int: IconImage] = [:]
        for (_, values) in engine.elements(qualifier: q, attributes: [iconsAttribute, attribute]) {
            guard values.count == 2, let p = values[0] as? IconPersistent, let d = p.icon, let ids = values[1] as? String else { continue }
            for t in ids.split(separator: " ") { if let id = Int(t) { res[id] = IconImage(name: p.name ?? "", data: d) } }
        }
        return res
    }

    /// Icon of an element: its own icon, else the qualifier default for leaf/open/closed state
    /// (RowTreeTable renderer); nil = the standard tree icon.
    public static func icon(engine: Engine, element: Element, hasChildren: Bool, expanded: Bool) -> IconImage? {
        let h = StandardAttributesPlugin.hierarchicalAttribute(engine)
        if let hp = engine.attributeValue(element: element, attribute: h) as? HierarchicalPersistent, let id = hp.iconId, id >= 0,
           let i = icons(engine: engine)[id] { return i }
        let kind: DefaultIconKind = !hasChildren ? .leaf : (expanded ? .open : .closed)
        return defaultIcons(engine: engine, kind: kind)[element.qualifierId]
    }
}
