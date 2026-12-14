// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.JSSPToJsConverter: turns a JSSP page (HTML with <% code %>
// and <%= expression %> tags) into JavaScript that prints the page through `doc.print`.
// Line breaks are preserved one-to-one, so script error line numbers refer to the page.

import Foundation

/// Java `JSSPToJsConverter`.
public struct JSSPToJsConverter {
    public let code: String

    public init(_ code: String) { self.code = code }

    /// Java `convert()`.
    public func convert() -> String {
        let s = Array(code.utf16)
        var result = ""
        var from = 0
        var i = 0
        while i + 1 < s.count {
            if s[i] == 60 /* < */ && s[i + 1] == 37 /* % */ {
                var end = i + 2
                var found = false
                while end + 1 < s.count {
                    if s[end] == 37 && s[end + 1] == 62 /* %> */ { found = true; break }
                    end += 1
                }
                guard found else { break }
                let tagEnd = end + 2
                addLines(&result, s, from, i)
                from = tagEnd
                let script = String(decoding: s[i..<tagEnd], as: UTF16.self)
                let scriptUnits = s[i..<tagEnd]
                if scriptUnits.count > 4 {
                    let inner = Array(scriptUnits)
                    if inner[2] == 61 /* = */ {
                        result += "doc.print("
                        result += String(decoding: inner[3..<(inner.count - 2)], as: UTF16.self)
                        result += ");"
                    } else if inner.count >= 6, inner[2] == 45, inner[3] == 45 {
                        // <%-- comment --%>: Jericho reported it as a "%--" tag and Java emitted
                        // the comment text as code (a syntax error); it is dropped here.
                        result += String(repeating: "\n", count: script.filter { $0 == "\n" }.count)
                    } else {
                        result += String(decoding: inner[2..<(inner.count - 2)], as: UTF16.self)
                    }
                }
                i = tagEnd
                continue
            }
            i += 1
        }
        addLines(&result, s, from, s.count)
        return result
    }

    /// Java `addLines`: a `doc.print("...")` per source line.
    private func addLines(_ result: inout String, _ s: [UInt16], _ from: Int, _ to: Int) {
        let length = to - from
        result += "doc.print(\""
        var i = 0
        var segment: [UInt16] = []
        func flush() {
            result += String(decoding: segment, as: UTF16.self)
            segment.removeAll(keepingCapacity: true)
        }
        while i < length {
            let c = s[from + i]
            if c != 13 /* \r */ {
                if c == 10 /* \n */ {
                    flush()
                    result += "\\n\");\n"
                    if i == length - 1 { return }
                    result += "doc.print(\""
                } else if c == 92 || c == 34 || c == 39 { // \ " '
                    segment.append(92)
                    segment.append(c)
                } else if c == 9 {
                    segment.append(92)
                    segment.append(116) // \t
                } else if c == 0x2028 || c == 0x2029 {
                    // Not allowed raw in some JavaScript parsers.
                    flush()
                    result += c == 0x2028 ? "\\u2028" : "\\u2029"
                } else {
                    segment.append(c)
                }
            }
            i += 1
        }
        flush()
        result += "\");"
    }
}
