// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.format.StableIds.
//
// Stable, short, typo-resistant identifiers for the YAML project tree. A numeric id below
// 2^30 is run through a 4-round Feistel permutation keyed by the id kind ("element",
// "qualifier", "attribute") and written as 6 Crockford-like base-32 characters; larger ids
// use the "wide" form `_` + `Long.toString(id, 32)`. All arithmetic reproduces Java `int`
// wrap-around semantics bit for bit (UInt32 + wrapping operators), so ids written by the
// Java and the Swift implementation are identical.

import Foundation

public enum StableIds {
    static let alphabet: [Character] = Array("0123456789abcdefghjkmnpqrstvwxyz")
    private static let alphabetUnits: [UInt16] = Array("0123456789abcdefghjkmnpqrstvwxyz".utf16)

    private static let digits: [Int] = {
        var d = [Int](repeating: -1, count: 128)
        for (i, c) in alphabetUnits.enumerated() { d[Int(c)] = i }
        return d
    }()

    private static let halfBits: UInt32 = 15
    private static let halfMask: UInt32 = (1 << 15) - 1
    private static let domain: Int = 1 << 30
    private static let rounds = 4
    private static let idLength = 6
    private static let widePrefix: Character = "_"
    private static let maxSlugLength = 48

    /// Java `StableIds.of(String kind, long numericId)`.
    public static func of(_ kind: String, _ numericId: Int) -> String {
        precondition(numericId >= 0, "Expected a non-negative key, not \(numericId)")
        if numericId >= domain {
            return String(widePrefix) + String(numericId, radix: 32)
        }
        return encode(encrypt(UInt32(numericId), key(kind)))
    }

    /// Java `StableIds.toNumericId(String kind, String id)`; throws on malformed ids.
    public static func toNumericId(_ kind: String, _ id: String) throws -> Int {
        guard !id.isEmpty else { throw FormatError.invalid("Empty identifier") }
        if id.first == widePrefix {
            guard let v = Int(id.dropFirst(), radix: 32) else {
                throw FormatError.invalid("Illegal wide identifier \"\(id)\"")
            }
            return v
        }
        return Int(decrypt(try decode(id), key(kind)))
    }

    private static func encrypt(_ value: UInt32, _ key: UInt32) -> UInt32 {
        var left = (value >> halfBits) & halfMask
        var right = value & halfMask
        for i in 0..<rounds {
            let next = left ^ round(right, key, UInt32(i))
            left = right
            right = next
        }
        return join(left, right)
    }

    private static func decrypt(_ value: UInt32, _ key: UInt32) -> UInt32 {
        var left = (value >> halfBits) & halfMask
        var right = value & halfMask
        for i in stride(from: rounds - 1, through: 0, by: -1) {
            let previous = right ^ round(left, key, UInt32(i))
            right = left
            left = previous
        }
        return join(left, right)
    }

    private static func join(_ left: UInt32, _ right: UInt32) -> UInt32 {
        ((left & halfMask) << halfBits) | (right & halfMask)
    }

    private static func round(_ value: UInt32, _ key: UInt32, _ index: UInt32) -> UInt32 {
        var h = value &* 0x9e37_79b1 &+ key &+ index &* 0x7f4a_7c15
        h ^= h >> 15
        h = h &* 0x85eb_ca6b
        h ^= h >> 13
        return h & halfMask
    }

    /// FNV-1a over UTF-16 code units (Java `charAt`).
    private static func key(_ kind: String) -> UInt32 {
        var hash: UInt32 = 0x811c_9dc5
        for c in kind.utf16 {
            hash ^= UInt32(c)
            hash = hash &* 0x0100_0193
        }
        return hash
    }

    private static func encode(_ value: UInt32) -> String {
        var chars = [Character](repeating: "0", count: idLength)
        var rest = value
        for i in stride(from: idLength - 1, through: 0, by: -1) {
            chars[i] = alphabet[Int(rest & 31)]
            rest >>= 5
        }
        return String(chars)
    }

    private static func decode(_ id: String) throws -> UInt32 {
        let units = Array(id.utf16)
        guard units.count == idLength else {
            throw FormatError.invalid("Expected \(idLength) characters, not \"\(id)\"")
        }
        var value: UInt32 = 0
        for u in units {
            let digit = u < 128 ? digits[Int(u)] : -1
            guard digit >= 0 else {
                throw FormatError.invalid("Illegal character \"\(String(utf16CodeUnits: [u], count: 1))\" in identifier \"\(id)\"")
            }
            value = (value << 5) | UInt32(digit)
        }
        return value
    }

    /// Java `StableIds.slug(String)`: NFC, lower-cased (Locale.ROOT), letters/digits kept,
    /// runs of anything else collapsed into one `-`, at most 48 UTF-16 units.
    public static func slug(_ name: String?) -> String {
        guard let name = name else { return "unnamed" }
        let normalized = Array(name.precomposedStringWithCanonicalMapping.lowercased().utf16)
        var sb: [UInt16] = []
        var lastDash = false
        var i = 0
        while i < normalized.count && sb.count < maxSlugLength {
            let c = normalized[i]
            if JavaChars.isLetterOrDigit(c) {
                sb.append(c)
                lastDash = false
            } else if !lastDash && !sb.isEmpty {
                sb.append(0x2D)
                lastDash = true
            }
            i += 1
        }
        while let last = sb.last, last == 0x2D { sb.removeLast() }
        return sb.isEmpty ? "unnamed" : String(decoding: sb, as: UTF16.self)
    }

    /// Java `StableIds.fileName(kind, name, numericId)`.
    public static func fileName(_ kind: String, _ name: String?, _ numericId: Int) -> String {
        slug(name) + "--" + of(kind, numericId)
    }
}

/// Errors of the YAML project format (Java threw `IOException` / `IllegalArgumentException`).
public enum FormatError: Error, LocalizedError, Equatable {
    case io(String)
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .io(let m), .invalid(let m): return m
        }
    }
}

/// Java `Character` predicates on a single UTF-16 code unit (surrogates are never letters).
enum JavaChars {
    static func scalar(_ c: UInt16) -> Unicode.Scalar? { Unicode.Scalar(UInt32(c)) }

    static func isLetter(_ c: UInt16) -> Bool {
        guard let s = scalar(c) else { return false }
        switch s.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter: return true
        default: return false
        }
    }

    static func isDigit(_ c: UInt16) -> Bool {
        guard let s = scalar(c) else { return false }
        return s.properties.generalCategory == .decimalNumber
    }

    static func isLetterOrDigit(_ c: UInt16) -> Bool { isLetter(c) || isDigit(c) }

    /// Java `String.compareTo`: lexicographic over UTF-16 code units.
    static func less(_ a: String, _ b: String) -> Bool {
        var ia = a.utf16.makeIterator()
        var ib = b.utf16.makeIterator()
        while true {
            switch (ia.next(), ib.next()) {
            case (nil, nil): return false
            case (nil, _): return true
            case (_, nil): return false
            case let (x?, y?): if x != y { return x < y }
            }
        }
    }
}
