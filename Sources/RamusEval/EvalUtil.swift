// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.eval.Util: translation between user formulas ([Attribute],
// [Element.Attribute], [Qualifier.Element.Attribute]) and stored formulas (A<id>, A<id>A<id>,
// E<id>A<id>), binding variables to model values, writing results, and ordering of
// qualifier formulas.

import Foundation
import RamusCore

public final class EvalUtil {
    public static let EVAL = "Eval"
    public static let UTILS = "Utils"
    public static let attributePrefix = "A"
    public static let elementPrefix = "E"
    /// Variable bound to the element being calculated.
    public static let elementVariable = "ELEMENT"

    public let model: FormulaModel?
    /// Script function host (Java created it lazily from the engine's streams).
    public var scriptHolders: ScriptHolders?

    public init(model: FormulaModel?, scriptHolders: ScriptHolders? = nil) {
        self.model = model
        self.scriptHolders = scriptHolders
    }

    private func engine() throws -> FormulaModel { try required(model) }

    // MARK: user <-> stored formulas

    /// `compile(Qualifier, String)`: qualifier formula from user names to attribute ids.
    public func compile(qualifier: FormulaQualifier, userFunction: String) throws -> String {
        let engine = try engine()
        var hash: [String: String] = [:]
        for attr in qualifier.formulaAttributes {
            if attr.attributeTypeString == "Core.Table" {
                let table = try required(engine.systemQualifier(named: "TableQualifier_\(attr.id)"))
                for tAttr in table.formulaAttributes {
                    hash[EvalUtil.toCanonicalValue(attr.name + "." + tAttr.name)] =
                        EvalUtil.tableAttributeToValue(attr.id, tAttr.id)
                }
            }
            hash[EvalUtil.toCanonicalValue(attr.name)] = EvalUtil.attributeIdToValue(attr.id)
        }
        let eval = try Eval(userFunction)
        try eval.replaceValueNames { oldName in
            if oldName == EvalUtil.elementVariable { return oldName }
            if let name = hash[oldName] { return name }
            return try self.compileValue(element: nil, value: oldName, qualifier: nil)
        }
        return try eval.formulaText()
    }

    /// `[` + value with `]` escaped + `]`.
    public static func toCanonicalValue(_ value: String) -> String {
        var sb = "["
        for c in value {
            if c == "]" { sb += "\\]" } else { sb.append(c) }
        }
        sb += "]"
        return sb
    }

    public static func replaceDots(_ value: String) -> String {
        value.replacingOccurrences(of: ".", with: "\\.")
    }

    /// Strips the brackets and `\]` escapes of a canonical value.
    public static func toUserValue(_ value: String) -> String {
        let u = Array(value.utf16)
        if u.count > 0 && u[0] != 0x5B { return value }
        var sb: [UInt16] = []
        let len = u.count - 1
        var i = 1
        while i < len {
            let c = u[i]
            if c == 0x5C {
                if u[i + 1] == 0x5D {
                    sb.append(u[i + 1])
                    i += 1
                } else {
                    sb.append(c)
                }
            } else {
                sb.append(c)
            }
            i += 1
        }
        return String(decoding: sb, as: UTF16.self)
    }

    /// `decompile(Qualifier, String)`: qualifier formula from ids back to user names.
    public func decompile(qualifier: FormulaQualifier, function: String) throws -> String {
        let engine = try engine()
        var hash: [String: String] = [:]
        for attr in qualifier.formulaAttributes {
            if attr.attributeTypeString == "Core.Table" {
                let table = try required(engine.systemQualifier(named: "TableQualifier_\(attr.id)"))
                for tAttr in table.formulaAttributes {
                    hash[EvalUtil.tableAttributeToValue(attr.id, tAttr.id)] =
                        EvalUtil.toCanonicalValue(attr.name + "." + tAttr.name)
                }
            }
            hash[EvalUtil.attributeIdToValue(attr.id)] = EvalUtil.toCanonicalValue(attr.name)
        }
        let eval = try Eval(function)
        try eval.replaceValueNames { oldName in
            if oldName == EvalUtil.elementVariable { return oldName }
            let name = hash[oldName]
            if name == nil && oldName.hasPrefix(EvalUtil.elementPrefix) {
                let metaValue = try required(try self.toMetaValue(oldName))
                let element = try required(engine.element(id: metaValue.elementId))
                let attribute = try required(engine.attribute(id: metaValue.attributeId))
                let q = try required(engine.qualifier(id: element.qualifierId))
                return EvalUtil.toCanonicalValue(q.name + "." + element.name + "." + attribute.name)
            }
            return name
        }
        return try eval.formulaText()
    }

    /// `decompile(String formula, Element)`: element formula (CalculateInfo) to user names.
    public func decompile(formula: String, element: FormulaElement?) throws -> String {
        let eval = try Eval(formula)
        try eval.replaceValueNames { try self.decompileValue(element: element, oldName: $0) }
        return try eval.formulaText()
    }

    func decompileValue(element: FormulaElement?, oldName: String) throws -> String {
        let engine = try engine()
        let value = try required(try toMetaValue(oldName))
        let attribute = try required(engine.attribute(id: value.attributeId))
        if let element, value.elementId == element.id {
            return EvalUtil.toCanonicalValue(attribute.name)
        }
        let e = try required(engine.element(id: value.elementId))
        if e.name.utf16.count == 0 {
            return EvalUtil.toCanonicalValue(EvalUtil.elementPrefix + String(e.id) + "." + attribute.name)
        }
        if let element, e.qualifierId == element.qualifierId {
            return EvalUtil.toCanonicalValue(e.name + "." + attribute.name)
        }
        let qualifier = try required(engine.qualifier(id: e.qualifierId))
        return EvalUtil.toCanonicalValue(EvalUtil.replaceDots(qualifier.name) + "."
            + EvalUtil.replaceDots(e.name) + "." + EvalUtil.replaceDots(attribute.name))
    }

    /// `compile(String text, Element, Attribute)`: element formula from user names to E<id>A<id>.
    public func compile(text: String, element: FormulaElement?, attribute: FormulaAttribute?) throws -> String {
        let eval = try Eval(text)
        try eval.replaceValueNames { try self.compileValue(element: element, value: $0, qualifier: nil) }
        return try eval.formulaText()
    }

    /// `compileValue(Element, String, Qualifier)`. Throws UnknownValuesError for names that do
    /// not resolve (and, as in Java, NPE/NumberFormat errors for some malformed paths).
    public func compileValue(element: FormulaElement?, value: String, qualifier aQualifier: FormulaQualifier?) throws -> String {
        if !value.hasPrefix("[") { throw UnknownValuesError(values: [value]) }
        let engine = try engine()
        let oldName = EvalUtil.toUserValue(value)
        let u = Array(oldName.utf16)
        var list: [String] = []
        var i = 0
        var qualifier = aQualifier
        if let element { qualifier = engine.qualifier(id: element.qualifierId) }
        while i < u.count {
            var sb: [UInt16] = []
            while i < u.count {
                var c = u[i]
                if c == 0x2E { break }
                if c == 0x5C {
                    i += 1
                    if i < u.count { c = u[i] }
                }
                sb.append(c)
                i += 1
            }
            i += 1
            list.append(String(decoding: sb, as: UTF16.self))
        }
        if list.count == 1 {
            if let attr = try getAttribute(try required(qualifier), list[0]) {
                return EvalUtil.elementPrefix + String(try required(element).id) + EvalUtil.attributePrefix + String(attr.id)
            }
        } else if list.count == 2 {
            var e: FormulaElement?
            if qualifier == nil {
                let s = list[0]
                if s.hasPrefix(EvalUtil.elementPrefix) && s.utf16.count > 1 {
                    let id = try EvalUtil.javaParseLong(String(s.dropFirst()))
                    e = engine.element(id: id)
                    if let e { qualifier = engine.qualifier(id: e.qualifierId) }
                }
            }
            if e == nil { e = engine.element(named: list[0], qualifierId: try required(qualifier).id) }
            if e == nil && EvalUtil.isElementLink(list[0]) {
                e = engine.element(id: try EvalUtil.javaParseLong(String(list[0].dropFirst())))
                if let e { qualifier = engine.qualifier(id: e.qualifierId) }
            }
            if let e, let attr = try getAttribute(try required(qualifier), list[1]) {
                return EvalUtil.elementPrefix + String(e.id) + EvalUtil.attributePrefix + String(attr.id)
            }
        } else if list.count == 3 {
            if let q = engine.qualifier(named: list[0]),
               let e = engine.element(named: list[1], qualifierId: q.id),
               let attr = try getAttribute(q, list[2]) {
                return EvalUtil.elementPrefix + String(e.id) + EvalUtil.attributePrefix + String(attr.id)
            }
        }
        throw UnknownValuesError(values: [oldName])
    }

    static func isElementLink(_ name: String) -> Bool {
        let u = Array(name.utf16)
        if u.count < 2 { return false }
        if !name.hasPrefix(elementPrefix) { return false }
        for c in u.dropFirst() {
            guard let s = Unicode.Scalar(c), s.properties.generalCategory == .decimalNumber else { return false }
        }
        return true
    }

    func getAttribute(_ qualifier: FormulaQualifier, _ attributeName: String) throws -> FormulaAttribute? {
        qualifier.formulaAttributes.first { $0.name == attributeName }
    }

    // MARK: id encoding

    public static func attributeIdToValue(_ id: Int) -> String { attributePrefix + String(id) }

    public static func tableAttributeToValue(_ tableAttributeId: Int, _ attributeId: Int) -> String {
        attributePrefix + String(tableAttributeId) + attributePrefix + String(attributeId)
    }

    public static func elementIdToValue(_ elementId: Int, _ attributeId: Int) -> String {
        elementPrefix + String(elementId) + attributePrefix + String(attributeId)
    }

    public func toValue(elementId: Int, attributeId: Int) -> String { EvalUtil.elementIdToValue(elementId, attributeId) }

    public func toValue(attributeId: Int) -> String { EvalUtil.attributeIdToValue(attributeId) }

    /// `toMetaValues`: nil entries for names that are not `E<id>A<id>`.
    public func toMetaValues(_ values: [String]) throws -> [MetaValue?] {
        try values.map { try toMetaValue($0) }
    }

    /// `toMetaValue`: nil for ELEMENT and names not starting with "E"; throws (Java
    /// StringIndexOutOfBounds/NumberFormat) for malformed "E..." names.
    public func toMetaValue(_ value: String) throws -> MetaValue? {
        try EvalUtil.toMetaValue(value)
    }

    public static func toMetaValue(_ value: String) throws -> MetaValue? {
        if value == elementVariable { return nil }
        guard value.hasPrefix(elementPrefix) else { return nil }
        let u = Array(value.utf16)
        guard let end = u.firstIndex(of: 0x41) else { // 'A'
            throw EvalError.indexOutOfRange(-1 - 1)
        }
        let e = try javaParseLong(String(decoding: u[1..<end], as: UTF16.self))
        let a = try javaParseLong(String(decoding: u[(end + 1)...], as: UTF16.self))
        return MetaValue(elementId: e, attributeId: a)
    }

    /// java.lang.Long.parseLong(String)
    static func javaParseLong(_ s: String) throws -> Int {
        let fail = EvalError(.numberFormat, "For input string: \"\(s)\"")
        var scalars = Array(s.unicodeScalars)
        if scalars.isEmpty { throw fail }
        var negative = false
        if scalars[0] == "-" || scalars[0] == "+" {
            negative = scalars[0] == "-"
            scalars.removeFirst()
            if scalars.isEmpty { throw fail }
        }
        var result: Int = 0
        for sc in scalars {
            guard sc.properties.generalCategory == .decimalNumber,
                  let v = Character(sc).wholeNumberValue else { throw fail }
            let (m, o1) = result.multipliedReportingOverflow(by: 10)
            let (r, o2) = negative ? m.subtractingReportingOverflow(Int(v)) : m.addingReportingOverflow(Int(v))
            if o1 || o2 { throw fail }
            result = r
        }
        return result
    }

    public func isAttributePresent(_ eval: Eval, attributeId: Int) -> Bool {
        eval.getValues().contains(EvalUtil.attributeIdToValue(attributeId))
    }

    // MARK: binding values

    /// `fillAttributes(eval, qualifier, element, tableAttribute, tableQualifier, tableElement, toUserValue)`.
    public func fillAttributes(_ eval: Eval, qualifier: FormulaQualifier, element: FormulaElement,
                               tableAttribute: FormulaAttribute?, tableQualifier: FormulaQualifier?,
                               tableElement: FormulaElement?, toUserValue: Bool) throws {
        let engine = try engine()
        for value in eval.getValues() {
            for attribute in qualifier.formulaAttributes where value == EvalUtil.attributeIdToValue(attribute.id) {
                eval.setValue(value, EObject(any: engine.attributeValue(element: element, attribute: attribute),
                                             element: element, attribute: attribute, model: engine,
                                             toUserValue: toUserValue))
            }
            if let tableAttribute {
                for attribute in try required(tableQualifier).formulaAttributes
                where value == EvalUtil.tableAttributeToValue(tableAttribute.id, attribute.id) {
                    let te = try required(tableElement)
                    eval.setValue(value, EObject(any: engine.attributeValue(element: te, attribute: attribute),
                                                 element: te, attribute: attribute, model: engine,
                                                 toUserValue: toUserValue))
                }
            }
        }
        try fillMetaValues(eval, toUserValue: toUserValue)
        for value in eval.getValues() where value == EvalUtil.elementVariable {
            eval.setValue(value, EObject(any: tableElement ?? element))
        }
        eval.fillEmpty()
    }

    /// `fillMetaValues`: binds every `E<id>A<id>` variable and every non-builtin function
    /// (to the script function of the same name).
    public func fillMetaValues(_ eval: Eval, toUserValue: Bool = true) throws {
        let engine = try engine()
        let values = eval.getValues()
        let mv = try toMetaValues(values)
        for (i, metaValue) in mv.enumerated() {
            guard let metaValue else { continue }
            let attribute = engine.attribute(id: metaValue.attributeId)
            let element2 = engine.element(id: metaValue.elementId)
            guard let attribute, let element2 else { throw EvalError(.nullPointer, nil) }
            eval.setValue(values[i], EObject(any: engine.attributeValue(element: element2, attribute: attribute),
                                             element: element2, attribute: attribute, model: engine,
                                             toUserValue: toUserValue))
        }
        for functionName in eval.getFunctions() {
            eval.setFunction(functionName, ScriptFunction(util: self, functionName: functionName))
        }
    }

    /// `fillAttributes(eval, element, sources, values, toUserValue)`: binds `A<id>` from
    /// prefetched values.
    public func fillAttributes(_ eval: Eval, element: FormulaElement, sources: [FormulaAttribute],
                               values: [Any?], toUserValue: Bool) throws {
        let engine = try engine()
        for value in eval.getValues() {
            for i in 0..<values.count {
                let attribute = sources[i]
                if value == EvalUtil.attributeIdToValue(attribute.id) {
                    eval.setValue(value, EObject(any: values[i], element: element, attribute: attribute,
                                                 model: engine, toUserValue: toUserValue))
                    break
                }
            }
        }
        try fillMetaValues(eval, toUserValue: toUserValue)
    }

    // MARK: results

    /// `fillResult(attributeId, Exception, element)`: a failed formula writes its error message
    /// into Core.Text attributes and null into anything else.
    public func fillResult(attributeId: Int, error: Error, element: FormulaElement) throws {
        let engine = try engine()
        let attribute = try required(engine.attribute(id: attributeId))
        var object: Any?
        if attribute.typePluginName == "Core" && attribute.typeName == "Text" {
            object = error.evalMessage
        }
        try engine.setAttributeValue(element: element, attribute: attribute, value: object)
    }

    /// `fillResult(attributeId, Eval, element)`: evaluates and stores the result converted to the
    /// Core attribute type (Text/Long/Double/Boolean/Date). Returns the raw result.
    @discardableResult
    public func fillResult(attributeId: Int, eval: Eval, element: FormulaElement) throws -> EObject {
        let object = try eval.calculate()
        var value: Any? = object.anyValue
        let engine = try engine()
        let attribute = try required(engine.attribute(id: attributeId))
        if attribute.typePluginName == "Core" && value != nil {
            switch attribute.typeName {
            case "Text": value = try object.stringValue()
            case "Long": value = Int(try object.longValue())
            case "Double": value = try object.doubleValue()
            case "Boolean": value = try object.booleanValue()
            case "Date": value = try object.dateValue()
            default: break
            }
        }
        try engine.setAttributeValue(element: element, attribute: attribute, value: value)
        return object
    }

    /// Attributes of `qualifier` referenced as `A<id>` in `eval`, in variable order.
    public func getAttributes(qualifier: FormulaQualifier, eval: Eval) -> [FormulaAttribute] {
        var result: [FormulaAttribute] = []
        for value in eval.getValues() {
            for attr in qualifier.formulaAttributes where value == EvalUtil.attributeIdToValue(attr.id) {
                result.append(attr)
            }
        }
        return result
    }

    public func addAttributes(sources: inout [FormulaAttribute], eval: Eval, attributes: [FormulaAttribute]) {
        let values = eval.getValues()
        for attribute in attributes where !sources.contains(where: { $0.id == attribute.id }) {
            if values.contains(EvalUtil.attributeIdToValue(attribute.id)) {
                sources.append(attribute)
            }
        }
    }

    /// Columns `A<qualifierAttributeId>A<id>` of a table attribute referenced by `eval`.
    public func getTableAttributes(tableQualifier: FormulaQualifier?, qualifierAttributeId: Int,
                                   eval: Eval) throws -> [FormulaAttribute] {
        let engine = try engine()
        var res: [FormulaAttribute] = []
        let start = EvalUtil.attributePrefix + String(qualifierAttributeId) + EvalUtil.attributePrefix
        let sLength = start.utf16.count
        for value in eval.getValues() where value.utf16.count > sLength && value.hasPrefix(start) {
            let id = try EvalUtil.javaParseLong(String(value.dropFirst(start.count)))
            res.append(try required(engine.attribute(id: id)))
        }
        return res
    }

    /// `createAndFillEval(CalculateInfo, toUserValue)`: compiles an element formula and binds
    /// all its `E<id>A<id>` references.
    public func createAndFillEval(_ info: CalculateInfo, toUserValue: Bool) throws -> Eval {
        let engine = try engine()
        var elements: [Int: FormulaElement] = [:]
        var qualifiers: [Int: FormulaQualifier] = [:]
        let eval = try Eval(info.formula ?? "")
        for value in eval.getValues() {
            let metaValue = try required(try toMetaValue(value))
            let element: FormulaElement
            if let e = elements[metaValue.elementId] { element = e } else {
                element = try required(engine.element(id: metaValue.elementId))
                elements[metaValue.elementId] = element
            }
            let qualifier: FormulaQualifier
            if let q = qualifiers[element.qualifierId] { qualifier = q } else {
                qualifier = try required(engine.qualifier(id: element.qualifierId))
                qualifiers[element.qualifierId] = qualifier
            }
            let attribute = try required(qualifier.formulaAttributes.last { $0.id == metaValue.attributeId })
            eval.setValue(value, EObject(any: engine.attributeValue(element: element, attribute: attribute),
                                         element: element, attribute: attribute, model: engine,
                                         toUserValue: toUserValue))
        }
        for functionName in eval.getFunctions() {
            eval.setFunction(functionName, ScriptFunction(util: self, functionName: functionName))
        }
        return eval
    }

    // MARK: ordering of qualifier formulas

    /// Port of Util.FEval.compareTo — formula `x` goes before `y` when `y` reads x's target
    /// attribute. (The table branch reproduces the Java code, including its use of the table
    /// attribute id twice in the second check.) Not a total order, so the result depends on the
    /// sort algorithm; `sort` reproduces java.util.Arrays.sort (ComparableTimSort).
    struct FEval {
        let fp: FunctionPersistent
        let eval: Eval

        func compare(to o: FEval) -> Int {
            if FEval.isIn(fp.qualifierAttributeId, o.eval) { return -1 }
            if FEval.isIn(o.fp.qualifierAttributeId, eval) { return 1 }
            if FEval.inTable(fp.qualifierAttributeId, fp.qualifierTableAttributeId, o.eval) { return -1 }
            if FEval.inTable(o.fp.qualifierTableAttributeId, o.fp.qualifierTableAttributeId, eval) { return 1 }
            return 0
        }

        static func isIn(_ qualifierAttributeId: Int, _ eval: Eval) -> Bool {
            eval.getValues().contains(EvalUtil.attributePrefix + String(qualifierAttributeId))
        }

        static func inTable(_ qualifierAttributeId: Int, _ qualifierTableAttributeId: Int, _ eval: Eval) -> Bool {
            eval.getValues().contains(EvalUtil.attributePrefix + String(qualifierAttributeId)
                + EvalUtil.attributePrefix + String(qualifierTableAttributeId))
        }
    }

    /// `Util.sort(List<FunctionPersistent>)`: reorders `functions` in calculation order and returns
    /// the compiled formulas in the same order.
    public func sort(_ functions: inout [FunctionPersistent]) throws -> [Eval] {
        var evals = try functions.map { FEval(fp: $0, eval: try Eval(try required($0.function))) }
        JavaTimSort.sort(&evals) { $0.compare(to: $1) }
        functions = evals.map { $0.fp }
        return evals.map { $0.eval }
    }

    // MARK: scripts

    public func isFunctionExists(_ function: String) -> Bool {
        scriptHolders?.isFunctionExists(function) ?? false
    }

    /// Engine plugin property ("Scripting", "Disable") == Boolean.TRUE.
    public var isDisableScripts: Bool {
        guard let object = model?.pluginProperty(plugin: "Scripting", key: "Disable") else { return false }
        return (object as? Bool) == true
    }

    /// Port of Util.ScriptFunction: calls a function defined by project scripts.
    final class ScriptFunction: EvalFunction {
        weak var util: EvalUtil?
        let functionName: String
        init(util: EvalUtil, functionName: String) {
            self.util = util
            self.functionName = functionName
        }
        func calculate(_ params: [EObject?]) throws -> EObject? {
            guard let util else { return EObject(.null) }
            if util.isDisableScripts { return EObject(.null) }
            guard let holders = util.scriptHolders else { return EObject(.null) }
            return holders.tryInvoke(functionName, params)
        }
    }
}

/// java.util.Arrays.sort(Object[]) = ComparableTimSort. Arrays shorter than 32 use a binary
/// insertion sort after extending the initial run, which is reproduced exactly (the order
/// matters because qualifier-formula comparison is not transitive). Longer arrays use the full
/// TimSort merge procedure simplified to a stable merge of insertion-sorted runs.
enum JavaTimSort {
    static func sort<T>(_ a: inout [T], _ compare: (T, T) -> Int) {
        let n = a.count
        if n < 2 { return }
        if n < 32 {
            let initRunLen = countRunAndMakeAscending(&a, 0, n, compare)
            binarySort(&a, 0, n, initRunLen, compare)
            return
        }
        // Stable fallback for large inputs (qualifiers rarely have 32+ formulas).
        let minRun = minRunLength(n)
        var runs: [(Int, Int)] = []
        var lo = 0
        while lo < n {
            var runLen = countRunAndMakeAscending(&a, lo, n, compare)
            if runLen < minRun {
                let force = min(n - lo, minRun)
                binarySort(&a, lo, lo + force, lo + runLen, compare)
                runLen = force
            }
            runs.append((lo, runLen))
            lo += runLen
        }
        while runs.count > 1 {
            var merged: [(Int, Int)] = []
            var i = 0
            while i < runs.count {
                if i + 1 < runs.count {
                    let (b1, l1) = runs[i], (_, l2) = runs[i + 1]
                    merge(&a, b1, l1, l2, compare)
                    merged.append((b1, l1 + l2))
                    i += 2
                } else {
                    merged.append(runs[i])
                    i += 1
                }
            }
            runs = merged
        }
    }

    private static func merge<T>(_ a: inout [T], _ base: Int, _ len1: Int, _ len2: Int, _ compare: (T, T) -> Int) {
        let left = Array(a[base..<(base + len1)])
        let right = Array(a[(base + len1)..<(base + len1 + len2)])
        var i = 0, j = 0, k = base
        while i < left.count && j < right.count {
            if compare(right[j], left[i]) < 0 { a[k] = right[j]; j += 1 } else { a[k] = left[i]; i += 1 }
            k += 1
        }
        while i < left.count { a[k] = left[i]; i += 1; k += 1 }
        while j < right.count { a[k] = right[j]; j += 1; k += 1 }
    }

    private static func minRunLength(_ n: Int) -> Int {
        var n = n
        var r = 0
        while n >= 32 {
            r |= (n & 1)
            n >>= 1
        }
        return n + r
    }

    static func countRunAndMakeAscending<T>(_ a: inout [T], _ lo: Int, _ hi: Int, _ compare: (T, T) -> Int) -> Int {
        var runHi = lo + 1
        if runHi == hi { return 1 }
        if compare(a[runHi], a[lo]) < 0 {
            runHi += 1
            while runHi < hi && compare(a[runHi], a[runHi - 1]) < 0 { runHi += 1 }
            a[lo..<runHi].reverse()
        } else {
            runHi += 1
            while runHi < hi && compare(a[runHi], a[runHi - 1]) >= 0 { runHi += 1 }
        }
        return runHi - lo
    }

    static func binarySort<T>(_ a: inout [T], _ lo: Int, _ hi: Int, _ startIn: Int, _ compare: (T, T) -> Int) {
        var start = startIn
        if start == lo { start += 1 }
        while start < hi {
            let pivot = a[start]
            var left = lo
            var right = start
            while left < right {
                let mid = (left + right) >> 1
                if compare(pivot, a[mid]) < 0 { right = mid } else { left = mid + 1 }
            }
            var k = start
            while k > left {
                a[k] = a[k - 1]
                k -= 1
            }
            a[left] = pivot
            start += 1
        }
    }
}
