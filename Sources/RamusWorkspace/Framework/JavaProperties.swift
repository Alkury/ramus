// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: java.util.Properties load/store as used by
// com.ramussoft.gui.common.prefrence.Options (options.conf, visuals/*.conf) and by the
// *.properties string tables.

import Foundation

/// Reader/writer for the Java `.properties` text format (ISO-8859-1 with `\uXXXX` escapes).
/// Used for the localisation tables and for the legacy Java `options.conf` files.
public enum JavaProperties {
    /// Parses `.properties` text (logical lines, `\` continuations, `=`/`:`/whitespace
    /// separators, `#`/`!` comments, `\t \n \r \f \uXXXX` escapes). Later keys win.
    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            var line = String(lines[i].drop(while: { $0 == " " || $0 == "\t" || $0 == "\u{000C}" }))
            i += 1
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("!") { continue }
            while trailingBackslashes(line) % 2 == 1 {
                line.removeLast()
                if i < lines.count {
                    line += String(lines[i].drop(while: { $0 == " " || $0 == "\t" }))
                    i += 1
                } else { break }
            }
            let chars = Array(line)
            var key = ""
            var j = 0
            while j < chars.count {
                let c = chars[j]
                if c == "\\" && j + 1 < chars.count {
                    key.append(c); key.append(chars[j + 1]); j += 2; continue
                }
                if c == "=" || c == ":" || c == " " || c == "\t" { break }
                key.append(c); j += 1
            }
            while j < chars.count && (chars[j] == " " || chars[j] == "\t") { j += 1 }
            if j < chars.count && (chars[j] == "=" || chars[j] == ":") { j += 1 }
            while j < chars.count && (chars[j] == " " || chars[j] == "\t") { j += 1 }
            let value = String(chars[j...])
            result[unescape(key)] = unescape(value)
        }
        return result
    }

    private static func trailingBackslashes(_ s: String) -> Int {
        var n = 0
        for c in s.reversed() { if c == "\\" { n += 1 } else { break } }
        return n
    }

    /// Decodes Java escapes.
    public static func unescape(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = ""
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c != "\\" || i + 1 >= chars.count { out.append(c); i += 1; continue }
            let n = chars[i + 1]
            switch n {
            case "t": out.append("\t"); i += 2
            case "n": out.append("\n"); i += 2
            case "r": out.append("\r"); i += 2
            case "f": out.append("\u{000C}"); i += 2
            case "u":
                if i + 5 < chars.count, let v = UInt32(String(chars[(i + 2)...(i + 5)]), radix: 16) {
                    // Surrogate pairs come as two escapes.
                    if (0xD800...0xDBFF).contains(v), i + 11 < chars.count, chars[i + 6] == "\\", chars[i + 7] == "u",
                       let lo = UInt32(String(chars[(i + 8)...(i + 11)]), radix: 16), (0xDC00...0xDFFF).contains(lo) {
                        let scalar = 0x10000 + ((v - 0xD800) << 10) + (lo - 0xDC00)
                        if let u = Unicode.Scalar(scalar) { out.unicodeScalars.append(u) }
                        i += 12
                    } else {
                        if let u = Unicode.Scalar(v) { out.unicodeScalars.append(u) }
                        i += 6
                    }
                } else { out.append("u"); i += 2 }
            default: out.append(n); i += 2
            }
        }
        return out
    }

    /// Java `Properties.store` escaping (keys also escape spaces).
    public static func escape(_ s: String, isKey: Bool) -> String {
        var out = ""
        for (index, u) in s.unicodeScalars.enumerated() {
            switch u {
            case "\\": out += "\\\\"
            case "\t": out += "\\t"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\u{000C}": out += "\\f"
            case "=", ":", "#", "!": out += "\\" + String(u)
            case " ":
                out += (isKey || index == 0) ? "\\ " : " "
            default:
                if u.value < 0x20 || u.value > 0x7E {
                    if u.value > 0xFFFF {
                        for unit in String(u).utf16 { out += String(format: "\\u%04X", unit) }
                    } else {
                        out += String(format: "\\u%04X", u.value)
                    }
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out
    }

    /// Serializes like `Properties.store(out, comments)` (keys sorted for stable output).
    public static func serialize(_ properties: [String: String], comment: String? = nil) -> String {
        var text = ""
        if let comment = comment { text += "#" + comment + "\n" }
        for key in properties.keys.sorted() {
            text += escape(key, isKey: true) + "=" + escape(properties[key] ?? "", isKey: false) + "\n"
        }
        return text
    }

    /// Reads a properties file (ISO-8859-1); empty if missing.
    public static func load(contentsOf url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        let text = String(data: data, encoding: .isoLatin1) ?? String(decoding: data, as: UTF8.self)
        return parse(text)
    }

    /// Writes a properties file (ISO-8859-1, everything else escaped).
    public static func store(_ properties: [String: String], to url: URL, comment: String? = nil) throws {
        let text = serialize(properties, comment: comment)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url, options: .atomic)
    }
}
