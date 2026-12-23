import Foundation

/// Any JSON value. Setpoint keeps the web app's data exactly as it is (fields the iPhone app doesn't use yet are kept
/// untouched), so a backup can go back to the web app, and both apps can later share one account.
enum JSONValue: Codable, Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        // the commonest first: each wrong guess throws an error, which is slow
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .number(let n):
            // whole numbers go out without ".0", like JavaScript writes them
            if n.rounded() == n, abs(n) < 9e15 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case .string(let s): try c.encode(s)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        }
    }

    var number: Double? { if case .number(let n) = self { return n }; return nil }
    var string: String? { if case .string(let s) = self { return s }; return nil }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var array: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    var object: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    subscript(key: String) -> JSONValue? { object?[key] }
}

// MARK: - Reading and writing it fast

/// All of your data goes in and out as JSON text (the file, the engine, sync), and Swift's own decoder takes a
/// noticeable moment over a year of food: it tries each value as every type in turn. These read and write the text
/// directly, many times faster, with the same result (UITests/JSONTests.swift holds them to that).
extension JSONValue {
    /// nil when it isn't JSON.
    static func parse(_ data: Data) -> JSONValue? {
        data.withUnsafeBytes { raw -> JSONValue? in
            var r = JSONReader(bytes: raw.bindMemory(to: UInt8.self))
            guard let v = r.value(depth: 0) else { return nil }
            r.skipSpace()
            return r.atEnd ? v : nil
        }
    }
    static func parse(_ text: String) -> JSONValue? { parse(Data(text.utf8)) }

    /// The JSON text, or nil if a number can't be written (not a real number). sorted: the same value always gives
    /// the same text.
    func encoded(sorted: Bool = false) -> Data? {
        var out: [UInt8] = []
        out.reserveCapacity(1024)
        return write(&out, sorted) ? Data(out) : nil
    }
    var jsonText: String? { encoded().map { String(decoding: $0, as: UTF8.self) } }

    private func write(_ out: inout [UInt8], _ sorted: Bool) -> Bool {
        switch self {
        case .null: out.append(contentsOf: "null".utf8)
        case .bool(let b): out.append(contentsOf: (b ? "true" : "false").utf8)
        case .number(let n):
            guard n.isFinite else { return false }
            // whole numbers go out without ".0", like JavaScript writes them
            if n.rounded() == n, abs(n) < 9e15 { out.append(contentsOf: String(Int64(n)).utf8) } else { out.append(contentsOf: n.description.utf8) }
        case .string(let s): Self.write(s, &out)
        case .array(let a):
            out.append(0x5B)
            for (i, v) in a.enumerated() {
                if i > 0 { out.append(0x2C) }
                guard v.write(&out, sorted) else { return false }
            }
            out.append(0x5D)
        case .object(let o):
            out.append(0x7B)
            var first = true
            if sorted {
                for k in o.keys.sorted() {
                    if !first { out.append(0x2C) }
                    first = false
                    Self.write(k, &out); out.append(0x3A)
                    guard o[k]!.write(&out, sorted) else { return false }
                }
            } else {
                for (k, v) in o {
                    if !first { out.append(0x2C) }
                    first = false
                    Self.write(k, &out); out.append(0x3A)
                    guard v.write(&out, sorted) else { return false }
                }
            }
            out.append(0x7D)
        }
        return true
    }
    private static func write(_ s: String, _ out: inout [UInt8]) {
        out.append(0x22)
        var s = s
        s.withUTF8 { b in
            if !b.contains(where: { $0 < 0x20 || $0 == 0x22 || $0 == 0x5C }) { out.append(contentsOf: b); return }
            for c in b {
                switch c {
                case 0x22: out.append(0x5C); out.append(0x22)
                case 0x5C: out.append(0x5C); out.append(0x5C)
                case 0x0A: out.append(0x5C); out.append(0x6E)
                case 0x0D: out.append(0x5C); out.append(0x72)
                case 0x09: out.append(0x5C); out.append(0x74)
                case 0..<0x20:
                    let hex = String(c, radix: 16)
                    out.append(contentsOf: ("\\u" + String(repeating: "0", count: 4 - hex.utf8.count) + hex).utf8)
                default: out.append(c)
                }
            }
        }
        out.append(0x22)
    }
}

/// Reads JSON text from start to end, once.
private struct JSONReader {
    let bytes: UnsafeBufferPointer<UInt8>
    var i = 0
    init(bytes: UnsafeBufferPointer<UInt8>) { self.bytes = bytes }
    var atEnd: Bool { i >= bytes.count }

    mutating func skipSpace() {
        while i < bytes.count, bytes[i] == 0x20 || bytes[i] == 0x0A || bytes[i] == 0x0D || bytes[i] == 0x09 { i += 1 }
    }
    /// The next byte that isn't a space, if it's this one.
    private mutating func take(_ c: UInt8) -> Bool {
        skipSpace()
        guard i < bytes.count, bytes[i] == c else { return false }
        i += 1
        return true
    }
    private mutating func word(_ w: StaticString, _ v: JSONValue) -> JSONValue? {
        let n = w.utf8CodeUnitCount
        guard i + n <= bytes.count else { return nil }
        for k in 0..<n where bytes[i + k] != w.utf8Start[k] { return nil }
        i += n
        return v
    }

    mutating func value(depth: Int) -> JSONValue? {
        skipSpace()
        guard i < bytes.count, depth < 256 else { return nil }
        switch bytes[i] {
        case 0x7B: // {
            i += 1
            var o: [String: JSONValue] = [:]
            if take(0x7D) { return .object(o) }
            while true {
                skipSpace()
                guard let k = string(), take(0x3A), let v = value(depth: depth + 1) else { return nil }
                o[k] = v
                if take(0x2C) { continue }
                return take(0x7D) ? .object(o) : nil
            }
        case 0x5B: // [
            i += 1
            var a: [JSONValue] = []
            if take(0x5D) { return .array(a) }
            while true {
                guard let v = value(depth: depth + 1) else { return nil }
                a.append(v)
                if take(0x2C) { continue }
                return take(0x5D) ? .array(a) : nil
            }
        case 0x22: return string().map { .string($0) }
        case 0x74: return word("true", .bool(true))
        case 0x66: return word("false", .bool(false))
        case 0x6E: return word("null", .null)
        default: return number()
        }
    }

    private mutating func number() -> JSONValue? {
        let from = i
        var whole = true, n: Int64 = 0
        while i < bytes.count {
            let c = bytes[i]
            if c >= 0x30 && c <= 0x39 { if whole && i - from < 17 { n = n * 10 + Int64(c - 0x30) } }
            else if c == 0x2D && i == from {}                                                       // a minus in front
            else if c == 0x2E || c == 0x65 || c == 0x45 || c == 0x2D || c == 0x2B { whole = false } // . e E - +
            else { break }
            i += 1
        }
        let minus = i > from && bytes[from] == 0x2D, digits = i - from - (minus ? 1 : 0)
        guard digits > 0 else { return nil }
        if whole && digits <= 15 && !(minus && n == 0) { return .number(Double(minus ? -n : n)) }
        return Double(String(decoding: bytes[from..<i], as: UTF8.self)).map { .number($0) }
    }

    private mutating func string() -> String? {
        guard i < bytes.count, bytes[i] == 0x22 else { return nil }
        i += 1
        let from = i
        while i < bytes.count, bytes[i] != 0x22, bytes[i] != 0x5C { i += 1 }
        guard i < bytes.count else { return nil }
        if bytes[i] == 0x22 { defer { i += 1 }; return String(decoding: bytes[from..<i], as: UTF8.self) }
        // it has escapes (\n, \", \u00e9): put together piece by piece
        var out = Array(bytes[from..<i])
        while i < bytes.count {
            let c = bytes[i]
            i += 1
            if c == 0x22 { return String(decoding: out, as: UTF8.self) }
            guard c == 0x5C else { out.append(c); continue }
            guard i < bytes.count else { return nil }
            let e = bytes[i]
            i += 1
            switch e {
            case 0x6E: out.append(0x0A)
            case 0x74: out.append(0x09)
            case 0x72: out.append(0x0D)
            case 0x62: out.append(0x08)
            case 0x66: out.append(0x0C)
            case 0x22, 0x5C, 0x2F: out.append(e)
            case 0x75:
                guard var u = hex4() else { return nil }
                if u >= 0xD800 && u < 0xDC00, i + 1 < bytes.count, bytes[i] == 0x5C, bytes[i + 1] == 0x75 { // half of an emoji: its other half follows
                    let back = i
                    i += 2
                    guard let low = hex4() else { return nil }
                    if low >= 0xDC00 && low < 0xE000 { u = 0x10000 + (u - 0xD800) << 10 + (low - 0xDC00) } else { i = back }
                }
                out.append(contentsOf: String(Character(Unicode.Scalar(u) ?? "\u{FFFD}")).utf8)
            default: return nil
            }
        }
        return nil
    }
    private mutating func hex4() -> UInt32? {
        guard i + 4 <= bytes.count else { return nil }
        var u: UInt32 = 0
        for _ in 0..<4 {
            let c = bytes[i]
            i += 1
            switch c {
            case 0x30...0x39: u = u << 4 | UInt32(c - 0x30)
            case 0x41...0x46: u = u << 4 | UInt32(c - 0x41 + 10)
            case 0x61...0x66: u = u << 4 | UInt32(c - 0x61 + 10)
            default: return nil
            }
        }
        return u
    }
}
