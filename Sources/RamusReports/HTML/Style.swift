// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.html.{Style, StyleHead, ReplaceRight}: merging the CSS of an
// HTML page inserted into a report (a "Core.HTMLText" attribute value or another report)
// into the report's own style sheet, renaming classes to unique "rsfcN" names.

import Foundation

/// Java `Style.Counter`: generator of new class names.
public final class StyleCounter {
    private var c = 0
    public init() {}
    public func next() -> String {
        c += 1
        return "rsfc\(c)"
    }
}

/// Java `ReplaceRight`: how a tag/class or a styled type must be renamed.
final class ReplaceRight {
    var tag: String?
    var oldName: String?
    var newName: String?
    var newType: String?
    var oldType: String?
    var isDefault = false
    var style: Style?

    var isStyled: Bool { tag == nil }
}

/// Java `StyleHead`: a selector ("p", "td.x", "@font-face", "@page x:first").
final class StyleHead: CustomStringConvertible {
    private(set) var isDefault = false
    private var tagValue: String?
    var name: String?
    private(set) var isStyled = false
    var type: String?
    private(set) var prefix: String?
    var parent: StyleHead?

    init(_ head: String) {
        if head.first == "@" {
            isStyled = true
            let st = head.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            name = st.first
            if st.count > 1 {
                isDefault = false
                let st1 = st[1].split(separator: ":", omittingEmptySubsequences: true).map(String.init)
                type = st1.first
                if st1.count > 1 { prefix = st1[1] }
            } else {
                isDefault = true
            }
        } else {
            isStyled = false
            let st = head.split(separator: ".", omittingEmptySubsequences: true).map(String.init)
            tagValue = st.first ?? ""
            if st.count > 1 {
                name = st[1]
                isDefault = false
            } else {
                isDefault = true
            }
        }
    }

    /// Java `getTag()` (lower case).
    var tag: String { (tagValue ?? "").lowercased() }

    var description: String {
        if let parent { return (parent.name ?? "null") + " " + (parent.type ?? "null") + ":" + (prefix ?? "null") }
        if isStyled {
            guard let type else { return name ?? "null" }
            guard let prefix else { return (name ?? "null") + " " + type }
            return (name ?? "null") + " " + type + ":" + prefix
        }
        guard let name else { return tagValue ?? "" }
        return (tagValue ?? "") + "." + name
    }
}

/// Java `Style`: one CSS rule (selectors + declarations), or the declarations of a `style`
/// attribute.
public final class Style: CustomStringConvertible {
    final class Attr {
        var name: String
        var value: String
        init(_ name: String, _ value: String) { self.name = name; self.value = value }
        init(copy a: Attr) { name = a.name; value = a.value }
        init(declaration: String) {
            let st = declaration.split(separator: ":", omittingEmptySubsequences: true).map(String.init)
            name = (st.first ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            value = st.count > 1 ? st[1] : ""
        }
        var description: String { "\t" + name + ":" + value + ";" }
    }

    fileprivate var attributes: [Attr] = []
    fileprivate var heads: [StyleHead] = []

    fileprivate init() {}

    /// Java `Style(String attr)`: parses a `style="a:b; c:d"` attribute.
    init(attribute attr: String?) {
        guard let attr, !attr.isEmpty else { return }
        for token in attr.split(separator: ";", omittingEmptySubsequences: true) {
            attributes.append(Attr(declaration: String(token)))
        }
    }

    var headList: [StyleHead] { heads }

    func addAttribute(_ name: String, _ value: String) { attributes.append(Attr(name, value)) }
    fileprivate func addHead(_ head: String) { heads.append(StyleHead(head)) }
    fileprivate func addHead(_ head: StyleHead) { heads.append(head) }

    var attributeCount: Int { attributes.count }

    /// Java `toAttributeValue()`.
    func toAttributeValue() -> String {
        attributes.map { $0.name + ":" + $0.value + ";" }.joined()
    }

    public var description: String {
        var res = ""
        for head in heads {
            if res.isEmpty { res += head.description } else { res += ", " + head.description }
        }
        res += "\n{\n"
        for a in attributes { res += a.description + "\n" }
        res += "}\n"
        return res
    }

    /// Java `equals`: the attribute vectors are equal — Java's inner `Attribute` class has no
    /// `equals`, so only identical objects or two styles without declarations are equal.
    func javaEquals(_ other: Style) -> Bool {
        if other === self { return true }
        guard attributes.count == other.attributes.count else { return false }
        for i in 0..<attributes.count where attributes[i] !== other.attributes[i] { return false }
        return true
    }

    fileprivate var isStyledStyle: Bool { heads.contains { $0.isStyled } }

    /// Java `replaceRights(Vector<ReplaceRight>)`.
    func replaceRights(_ rights: [ReplaceRight]) {
        for right in rights where right.isStyled {
            var atr: Attr?
            for a in attributes where a.name.caseInsensitiveCompare(right.newName ?? "") == .orderedSame { atr = a }
            if right.isDefault {
                if atr == nil { addDefAttr(right) }
            } else if let atr, atr.value == right.oldType {
                atr.value = right.newType ?? ""
            }
        }
    }

    private func addDefAttr(_ right: ReplaceRight) {
        guard let s = right.style else { return }
        for a in s.attributes where !attributes.contains(where: { $0.name == a.name }) {
            attributes.append(Attr(copy: a))
        }
    }

    /// Java `Style.getStyles(text, currents, counter)`: parses the CSS `text`, appends the new
    /// rules to `currents` (renaming their selectors) and returns the renaming rules for tags.
    static func styles(text: String, currents: inout [Style], counter: StyleCounter) -> [ReplaceRight] {
        let parser = StyleParser()
        parser.parse(text)
        var result: [ReplaceRight] = []
        for added in parser.styles {
            added.replaceRights(result)
            let present = currents.first { $0.javaEquals(added) && !$0.isStyledStyle }
            if let present {
                for h in added.heads {
                    createRight(&result, h, added, counter)
                    present.addHead(h)
                }
            } else {
                for h in added.heads { createRight(&result, h, added, counter) }
                currents.append(added)
            }
        }
        return result
    }

    private static func createRight(_ heads: inout [ReplaceRight], _ oldHead: StyleHead, _ style: Style,
                                    _ counter: StyleCounter) {
        if oldHead.parent != nil { return }
        let h = ReplaceRight()
        heads.append(h)
        let cl = counter.next()
        if oldHead.isStyled {
            h.newName = oldHead.name.map { String($0.dropFirst()) }
            h.newType = cl
            if !oldHead.isDefault { h.oldType = oldHead.type } else { h.isDefault = true }
            oldHead.type = cl
            h.style = style
        } else {
            h.tag = oldHead.tag
            h.newName = cl
            if !oldHead.isDefault { h.oldName = oldHead.name } else { h.isDefault = true }
            oldHead.name = cl
        }
    }

    /// Java `Style.StyleParser`: a character state machine over the CSS text.
    private final class StyleParser {
        private var isTagComment = false
        private var isTag = false
        private var isComment = 0
        private(set) var styles: [Style] = []
        private var style: Style?
        private var head = ""
        private var isHead = false
        private var isBody = false
        private var isName = false
        private var isValue = false
        private var isL = false
        private var isL1 = false
        private var value = ""
        private var name = ""
        private var isS = false
        private var bHead: String?

        init() { addStyle() }

        func parse(_ text: String) {
            for c in text { parse(c) }
            initStyles()
        }

        private func isBed(_ head: StyleHead) -> Bool {
            head.description.contains { $0 == ">" || $0 == "<" }
        }

        private func isStyleBed(_ style: Style) -> Bool {
            style.heads.removeAll { isBed($0) }
            return style.heads.isEmpty
        }

        private func addStyle() {
            if let b = bHead {
                style?.addHead(b)
                bHead = nil
            }
            if let style, isStyleBed(style) {
                styles.removeAll { $0 === style }
            }
            let s = Style()
            style = s
            styles.append(s)
        }

        private func isP(_ c: Character) -> Bool {
            c == "\n" || c == "\r" || c == "\u{0C}" || c == "\t" || c == "," || c == " " || c == "\r\n"
        }

        private func parse(_ c: Character) {
            if !isBody && c == "<" {
                isTag = true
                return
            }
            if isTag {
                if c == "!" {
                    isTagComment = true
                    isTag = false
                    return
                }
                isTag = false
            }
            if isTagComment {
                if c == "-" { return }
                isTagComment = false
            }
            if isComment > 0 {
                if isComment == 1 {
                    if c == "*" { isComment = 2; return }
                    else if c == "/" { isComment = 3; return }
                    else { isComment = 0 }
                } else if isComment == 2 {
                    if c == "*" { isComment = 4 }
                    return
                } else if isComment == 3 {
                    if c == "\n" || c == "\r\n" { isComment = 0 }
                    return
                } else if isComment == 4 {
                    if c == "/" { isComment = 0 }
                    return
                }
            } else if !isBody && c == "/" {
                isComment = 1
                return
            }

            if isBody {
                if isName {
                    if isP(c) { return }
                    if c != ":" {
                        name.append(c)
                    } else {
                        isValue = true
                        value = ""
                        isL = false
                        isL1 = false
                        isName = false
                    }
                } else if isValue {
                    if isL {
                        if c == "\"" { isL = false }
                    } else if isL1 {
                        if c == "'" { isL1 = false }
                    } else if c == "'" {
                        isL1 = true
                    } else if c == "\"" {
                        isL = true
                    } else if c == ";" {
                        addAttribute()
                        isValue = false
                        return
                    } else if c == "}" {
                        addAttribute()
                        isValue = false
                        isBody = false
                        addStyle()
                        return
                    }
                    value.append(c)
                } else {
                    if isP(c) { return }
                    if c == "}" {
                        isBody = false
                        addStyle()
                        return
                    }
                    isName = true
                    name.append(c)
                }
                return
            }

            if !isHead {
                if isP(c) {
                    if c == "," { isS = true }
                    return
                }
                if c != "{" {
                    head.append(c)
                    isHead = true
                }
            } else {
                if isP(c) || c == "{" {
                    if c == "," { isS = true }
                    isHead = false
                    addHead()
                } else {
                    head.append(c)
                }
            }
            if c == "{" {
                isBody = true
                isName = false
                isValue = false
                name = ""
                value = ""
                isS = false
            }
        }

        private func addAttribute() {
            style?.addAttribute(name, value)
            name = ""
            value = ""
        }

        private func addHead() {
            if let b = bHead {
                if !isS {
                    style?.addHead(b + " " + head)
                    bHead = nil
                } else {
                    style?.addHead(b)
                    bHead = head
                }
            } else {
                bHead = head
            }
            head = ""
        }

        private func initStyles() {
            if let b = bHead {
                style?.addHead(b)
                bHead = nil
            }
            if let s = style {
                if isStyleBed(s) { styles.removeAll { $0 === s } }
                style = nil
            }
            for s in styles {
                guard let h = s.heads.first(where: { $0.isStyled }), h.prefix == nil else { continue }
                for s1 in styles {
                    if let h1 = s1.heads.first(where: { $0.isStyled }), h1.prefix != nil,
                       (h1.type ?? "").caseInsensitiveCompare(h.type ?? "") == .orderedSame {
                        h1.parent = h
                    }
                }
            }
        }
    }
}
