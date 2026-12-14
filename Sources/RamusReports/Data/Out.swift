// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.data.Out (the report output stream) and of the "doc" object
// of JSSP scripts (JSSPReportEngine.SimpleOut).

import Foundation
import RamusCore
import RamusEval

/// Java `HTMLPage` (value of a "Core.HTMLText" attribute): an HTML document inserted into a
/// report with its styles merged. The attributes module's value type should conform; values
/// of any type with a `data: Data?` property and "HTMLPage" in its type name are also accepted.
public protocol ReportHTMLPage {
    var htmlData: Data? { get }
}

/// Java `Out extends PrintStream`: collects the report text; `print(Any?)` formats numbers,
/// dates, lists and HTML pages like Java. Subclass and override `print(_:)` to decorate
/// values (the Java web server turned rows, codes and qualifiers into links this way).
open class Out {
    /// Text printed so far (Java: the inner `ByteArrayOutputStream`).
    public private(set) var buffer = ""
    /// Styles collected from inserted HTML pages.
    public private(set) var styles: [Style] = []
    private let counter = StyleCounter()
    /// Java `DecimalFormatWithFix` (default locale).
    public var numberFormat: EvalNumberFormat = .forLocale(Locale.current)
    /// Java `DateFormat.getDateInstance()`.
    public var dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .none
        return f
    }()

    public init() {}

    /// Appends raw text (Java `PrintStream.print(String)`).
    public func write(_ text: String) { buffer += text }

    /// Java `Out.print(Object)`.
    open func print(_ object: Any?) {
        guard let object else { return }
        switch object {
        case let s as String:
            write(s)
        case let s as Substring:
            write(String(s))
        case is Bool:
            write(JavaSupport.toString(object))
        case let d as Double:
            write((try? numberFormat.format(d)) ?? JavaSupport.javaDoubleString(d))
        case let f as Float:
            write((try? numberFormat.format(Double(f))) ?? String(f))
        case let d as Date:
            write(dateFormatter.string(from: d))
        case let rows as Rows:
            printList(rows.rows)
        case let page as ReportHTMLPage:
            if let data = page.htmlData { printHTMLPage(HTMLSource(data: data)) }
        case let source as HTMLSource:
            printHTMLPage(source)
        default:
            if let i = JavaSupport.int(object), !(object is String), !(object is PersistentValue) {
                write(numberFormat.format(Int64(i)))
            } else if let list = JavaSupport.list(object) {
                printList(list)
            } else if let data = Self.htmlPageData(object) {
                printHTMLPage(HTMLSource(data: data))
            } else {
                write(JavaSupport.toString(object))
            }
        }
    }

    private func printList(_ list: [Any?]) {
        var first = true
        for o in list {
            if first { first = false } else { print("; ") }
            print(o)
        }
    }

    /// Reflection fallback for HTMLPage values of the attributes module.
    static func htmlPageData(_ object: Any) -> Data? {
        guard String(describing: type(of: object)).contains("HTMLPage") else { return nil }
        for child in Mirror(reflecting: object).children where child.label == "data" {
            if let d = child.value as? Data { return d }
            if let d = child.value as? Data? { return d }
        }
        return nil
    }

    /// Java `println(Object)`.
    public func println(_ object: Any?) {
        print(object)
        write("\n")
    }

    /// Java `println()`.
    public func println() { write("\n") }

    /// Java `printHTMLPage(Source)`: prints the body of an HTML page, merging its `<style>`
    /// rules into this report's styles with renamed classes.
    public func printHTMLPage(_ source: HTMLSource) {
        var text = ""
        for tag in source.startTags("style") {
            text += source.substring(tag.end, source.contentEnd(tag))
        }
        let rights = Style.styles(text: text, currents: &styles, counter: counter)
        let all = source.startTags()
        guard let bodyIndex = all.firstIndex(where: { $0.name == "body" }) else { return }
        let body = all[bodyIndex]
        let document = HTMLOutputDocument(source)
        for tag in all[(bodyIndex + 1)...] {
            Self.replaceAttributes(tag, document, rights)
        }
        write(document.text(from: body.end, to: source.contentEnd(body)))
    }

    private static func replaceAttributes(_ startTag: HTMLTag, _ document: HTMLOutputDocument, _ rights: [ReplaceRight]) {
        let cl = startTag.attribute("class")
        let styleAttr = startTag.attribute("style")
        var c: String? = cl?.source
        let s = Style(attribute: styleAttr?.value ?? (styleAttr == nil ? nil : ""))
        for right in rights where !right.isStyled && startTag.name == right.tag {
            if right.isDefault && cl == nil {
                c = "class=\"" + (right.newName ?? "") + "\""
            } else if !right.isDefault && cl != nil {
                if (right.oldName ?? "").caseInsensitiveCompare(cl?.value ?? "") == .orderedSame {
                    c = "class=\"" + (right.newName ?? "") + "\""
                }
            } else {
                s.replaceRights(rights)
            }
        }
        var tag = "<" + startTag.name
        if let c {
            tag += " " + c
        }
        if s.attributeCount > 0 {
            tag += " style ='" + s.toAttributeValue() + "'"
        }
        for a in startTag.attributes
        where a.name.caseInsensitiveCompare("style") != .orderedSame && a.name.caseInsensitiveCompare("class") != .orderedSame {
            tag += " " + a.source
        }
        tag += ">"
        document.replace(startTag.begin, startTag.end, with: tag)
    }

    /// Java `realWrite(boolean printHeadBodyTags)`: the final document. With head/body
    /// tags: `<html><head><style>` + collected styles + the body of the printed text (or the
    /// whole text wrapped in `<body>`).
    public func realWrite(printHeadBodyTags: Bool = true) -> String {
        guard printHeadBodyTags else { return buffer }
        var out = "<html>\n<head>\n<style>\n"
        for style in styles { out += style.description + "\n" }
        out += "</style>\n</head>\n"
        let source = HTMLSource(buffer)
        if let body = source.startTags("body").first {
            out += source.substring(body.begin, source.elementEnd(body)) + "\n"
        } else {
            out += "<body>\n" + buffer + "\n</body>\n"
        }
        out += "</html>\n"
        return out
    }

    /// Java `realWriteWithHTMLUpdate()`: for script output that is already a full HTML page,
    /// inserts the collected styles into its first `<style>` element (or a new one in
    /// `<head>`); otherwise behaves like `realWrite()`.
    public func realWriteWithHTMLUpdate() -> String {
        let source = HTMLSource(buffer)
        guard let html = source.startTags("html").first else { return realWrite() }
        let document = HTMLOutputDocument(source)
        var style = styles.map(\.description).joined()
        if let st = source.startTags("style").first {
            document.insert(at: source.contentEnd(st), style)
        } else {
            style = "\n<style>\n" + style + "</style>\n"
            if let head = source.startTags("head").first {
                document.insert(at: source.contentEnd(head), style)
            } else {
                // Java failed here (IndexOutOfBoundsException); add a head instead.
                document.insert(at: html.end, "\n<head>" + style + "</head>\n")
            }
        }
        return document.text()
    }
}

/// Java `JSSPReportEngine.SimpleOut`: the `doc` / `document` / `out` object of JSSP scripts.
public final class SimpleOut {
    public let out: Out
    public init(_ out: Out) { self.out = out }
    public func print(_ object: Any?) { out.print(object) }
    public func println(_ object: Any?) { out.println(object) }
    public func write(_ object: Any?) { out.print(object) }
}
