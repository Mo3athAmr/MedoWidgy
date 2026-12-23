import Foundation

/// قيمة JSON عامة: هي لغة التواصل بين السكربت والواجهة والموديل.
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
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v):
            if v.rounded() == v, abs(v) < 9e15 { try c.encode(Int64(v)) }
            else if v.isFinite { try c.encode(v) }
            else { try c.encodeNil() }
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    static func parse(_ text: String) -> JSONValue? { parse(Data(text.utf8)) }

    static func parse(_ data: Data) -> JSONValue? {
        try? JSONDecoder().decode(JSONValue.self, from: data)
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data("null".utf8) }
    var text: String { String(decoding: data, as: UTF8.self) }

    var stringValue: String? {
        switch self {
        case .string(let s): return s
        case .number(let n):
            return n.rounded() == n && abs(n) < 9e15 ? String(Int64(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    var doubleValue: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    var intValue: Int? {
        guard let d = doubleValue, d.isFinite, abs(d) < 1e15 else { return nil }
        return Int(d)
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    var isNull: Bool { self == .null }

    /// القراءة ترجع nil إذا كان المفتاح غير موجود أو null.
    subscript(key: String) -> JSONValue? {
        get {
            guard case .object(let o) = self, let v = o[key], v != .null else { return nil }
            return v
        }
        set {
            var o = objectValue ?? [:]
            o[key] = newValue
            self = .object(o)
        }
    }

    /// مسار مثل: events[0].competitions[0].date
    func at(path: String) -> JSONValue? {
        var current: JSONValue = self
        let normalized = path
            .replacingOccurrences(of: "[", with: ".")
            .replacingOccurrences(of: "]", with: "")
        for part in normalized.split(separator: ".") {
            if let index = Int(part), let list = current.arrayValue {
                guard list.indices.contains(index) else { return nil }
                current = list[index]
            } else {
                guard let next = current[String(part)] else { return nil }
                current = next
            }
        }
        return current
    }

    /// ملخص لبنية JSON كبيرة: المفاتيح وعينة من القيم، وأول عنصر من كل مصفوفة.
    func outline(depth: Int = 6, indent: String = "") -> String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number: return stringValue ?? "0"
        case .string(let s): return "\"" + s.prefix(70) + (s.count > 70 ? "…" : "") + "\""
        case .array(let a):
            guard let first = a.first else { return "[]" }
            if depth == 0 { return "[… \(a.count) items]" }
            return "[\(a.count) items, first: " + first.outline(depth: depth - 1, indent: indent) + "]"
        case .object(let o):
            if o.isEmpty { return "{}" }
            if depth == 0 { return "{… \(o.count) keys}" }
            let inner = indent + " "
            let lines = o.keys.sorted().map { key in
                inner + key + ": " + (o[key] ?? .null).outline(depth: depth - 1, indent: inner)
            }
            return "{\n" + lines.joined(separator: "\n") + "\n" + indent + "}"
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral,
                     ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
                     ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(stringLiteral value: String) { self = .string(value) }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(floatLiteral value: Double) { self = .number(value) }
    init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { $1 }))
    }
}
