// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk. GPL-3.0.
// Java QualifierImporterImpl + StandardFilePlugin Import/Export Catalogs: catalogs (with their
// attributes, item hierarchy and values) copied from one model to another. Export is an import
// into a new, empty document that is then saved as .rsf — exactly as Java did it.

import Foundation
import RamusAttributes
import RamusCore

public enum CatalogTransfer {
    public struct Options {
        /// Java "If an item exists": update it (true, default) or skip it.
        public var updateExisting = true
        public init(updateExisting: Bool = true) { self.updateExisting = updateExisting }
    }

    public struct Report {
        public var catalogs: [String] = []
        public var created = 0
        public var updated = 0
        public var skippedAttributes: [String] = []
    }

    /// Attribute types whose values are copied as they are (no references to other elements).
    static let plainTypes: Set<String> = ["Text", "Double", "Long", "Date", "Boolean", "Variant", "Currency", "HTMLText", "File", "Price"]

    /// Copies `qualifiers` of `source` into `destination` (matching catalogs, attributes and items by
    /// name). One undo step in the destination.
    @discardableResult
    public static func copy(_ qualifiers: [Qualifier], from source: Engine, to destination: Engine & Journaled,
                            rules: AccessRules, options: Options = Options()) throws -> Report {
        var report = Report()
        let own = !destination.isUserTransactionStarted()
        if own { destination.startUserTransaction() }
        defer { if own && destination.isUserTransactionStarted() { destination.commitUserTransaction() } }

        var qMap: [Int: Qualifier] = [:]
        var aMap: [Int: Attribute] = [:]
        var eMap: [Int: Element] = [:]
        var created = Set<Int>()

        // 1. Catalogs (by name) with their attributes.
        for sq in qualifiers {
            let existing = destination.qualifiers().first { !$0.isSystem && $0.name == sq.name }
            let dq = try existing ?? ModelFactory.createCatalog(engine: destination, accessRules: rules, name: sq.name)
            let fresh = destination.qualifier(withId: dq.id) ?? dq
            for sa in sq.attributes {
                let type = sa.attributeType
                guard plainTypes.contains(type.typeName) || type.typeName == "OtherElement" else {
                    report.skippedAttributes.append("\(sq.name).\(sa.name) (\(type.typeName))")
                    continue
                }
                let da = aMap[sa.id] ?? fresh.attributes.first { $0.name == sa.name && $0.attributeType.typeName == type.typeName }
                    ?? destination.attributes().first { $0.name == sa.name && $0.attributeType == type }
                    ?? {
                        let a = destination.createAttribute(type)
                        a.name = sa.name
                        destination.updateAttribute(a)
                        return a
                    }()
                aMap[sa.id] = da
                if !fresh.attributes.contains(where: { $0.id == da.id }) { fresh.attributes.append(da) }
                if sq.attributeForName == sa.id { fresh.attributeForName = da.id }
            }
            destination.updateQualifier(fresh)
            qMap[sq.id] = fresh
            report.catalogs.append(sq.name)
        }

        // 2. Items: existing ones are matched by name, the others created.
        for sq in qualifiers {
            guard let dq = qMap[sq.id] else { continue }
            let nameAttr = sq.attributes.first { $0.id == sq.attributeForName }
            for se in source.elements(qualifierId: sq.id) {
                let name = nameAttr.flatMap { source.attributeValue(element: se, attribute: $0) as? String } ?? se.name
                if !name.isEmpty, let existing = destination.element(named: name, qualifierId: dq.id) {
                    eMap[se.id] = existing
                } else {
                    let de = destination.createElement(qualifierId: dq.id)
                    eMap[se.id] = de
                    created.insert(se.id)
                }
            }
        }

        // 3. Hierarchy of the created items (Java copied HierarchicalPersistent, remapping ids).
        let sh = StandardAttributesPlugin.hierarchicalAttribute(source)
        let dh = StandardAttributesPlugin.hierarchicalAttribute(destination)
        for sq in qualifiers {
            for se in source.elements(qualifierId: sq.id) where created.contains(se.id) {
                guard let de = eMap[se.id], let hp = source.attributeValue(element: se, attribute: sh) as? HierarchicalPersistent else { continue }
                let set = HierarchicalPersistent()
                set.previousElementId = eMap[hp.previousElementId]?.id ?? -1
                set.parentElementId = eMap[hp.parentElementId]?.id ?? -1
                destination.setAttributeValue(element: de, attribute: dh, value: set)
            }
        }

        // 4. Values.
        for sq in qualifiers {
            for se in source.elements(qualifierId: sq.id) {
                guard let de = eMap[se.id] else { continue }
                let isNew = created.contains(se.id)
                guard isNew || options.updateExisting else { continue }
                if isNew { report.created += 1 } else { report.updated += 1 }
                for sa in sq.attributes {
                    guard let da = aMap[sa.id] else { continue }
                    let v = source.attributeValue(element: se, attribute: sa)
                    if sa.attributeType.typeName == "OtherElement" {
                        // References survive only when the referenced item was copied too.
                        let mapped = (v as? Int).flatMap { eMap[$0]?.id }
                        destination.setAttributeValue(element: de, attribute: da, value: mapped)
                    } else if v != nil {
                        destination.setAttributeValue(element: de, attribute: da, value: v)
                    }
                }
            }
        }
        return report
    }

    /// Java "Export Catalogs": the chosen catalogs written to a new .rsf file.
    @discardableResult
    public static func export(_ qualifiers: [Qualifier], from source: Engine, to url: URL) throws -> Report {
        RamusRuntime.registerAll()
        let doc = try RamusDocument.new()
        defer { doc.close() }
        let r = try copy(qualifiers, from: source, to: doc.engine, rules: doc.accessRules)
        try doc.save(to: url)
        return r
    }

    /// Java "Import Catalogs": user catalogs available in another .rsf file.
    public static func catalogs(in url: URL) throws -> (document: RamusDocument, catalogs: [Qualifier]) {
        let (doc, _) = try RamusRuntime.open(url)
        let models = Set(RamusIDEF0Bridge.modelIds(doc.engine))
        let list = doc.engine.qualifiers().filter { !$0.isSystem && !models.contains($0.id) }
        return (doc, list)
    }
}
