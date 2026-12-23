import Foundation

/// مفاتيح داخلية نضيفها على عقد الشجرة وقت تطبيق تعديلات المستخدم.
enum EditKey {
    static let key = "_key"
    static let touched = "_touched"
    static let dx = "_dx"
    static let dy = "_dy"
    static let scale = "_scale"
    static let hidden = "_hidden"
    static let z = "_z"
}

struct TextSwap: Codable, Hashable, Sendable {
    /// النص كما كتبه السكربت. إذا تغيّر (بيانات حية مثلاً) ما نلمسه.
    var from: String
    var to: String
}

/// تعديل عنصر واحد في مقاس واحد. الإزاحة بنقاط الشاشة من مكانه الأصلي.
struct ElementEdit: Codable, Hashable, Sendable {
    var dx: Double?
    var dy: Double?
    var scale: Double?
    var opacity: Double?
    var hidden: Bool?
    var color: String?
    var font: String?
    var text: TextSwap?
    var z: Double?
    /// وصف قصير للعنصر، يفهم منه الوكيل وش عدّل المستخدم
    var name: String?

    var isEmpty: Bool {
        let still = abs(dx ?? 0) < 0.05 && abs(dy ?? 0) < 0.05 && abs((scale ?? 1) - 1) < 0.001 && (z ?? 0) == 0
        return still && (opacity ?? 1) == 1 && hidden != true && color == nil && font == nil && text == nil
    }
}

/// تعديلات المستخدم بيده فوق التصميم. السكربت ما يتغير، فيقدر يرجع للأصل أي وقت.
struct WidgetEdits: Codable, Hashable, Sendable {
    /// خط الويدجت كامل، بكل المقاسات
    var font: String?
    /// لون قديم إلى لون جديد، في كل مكان وبكل المقاسات
    var colors: [String: String]?
    /// المقاس، ثم العنصر
    var sizes: [String: [String: ElementEdit]]?

    var isEmpty: Bool { cleaned == nil }

    /// بدون التعديلات الفاضية. ‏nil إذا ما بقى شي.
    var cleaned: WidgetEdits? {
        var copy = self
        var kept: [String: [String: ElementEdit]] = [:]
        for (size, list) in sizes ?? [:] {
            let real = list.filter { !$0.value.isEmpty }
            if !real.isEmpty { kept[size] = real }
        }
        let changed = (colors ?? [:]).filter { $0.key != $0.value }
        copy.sizes = kept.isEmpty ? nil : kept
        copy.colors = changed.isEmpty ? nil : changed
        return copy.sizes == nil && copy.colors == nil && copy.font == nil ? nil : copy
    }

    subscript(size: SizeKey, element: String) -> ElementEdit {
        get { sizes?[size.rawValue]?[element] ?? ElementEdit() }
        set {
            var all = sizes ?? [:]
            var list = all[size.rawValue] ?? [:]
            list[element] = newValue.isEmpty ? nil : newValue
            all[size.rawValue] = list.isEmpty ? nil : list
            sizes = all.isEmpty ? nil : all
        }
    }

    // MARK: التطبيق على الشجرة

    /// نفس الدالة للتطبيق والويدجت الحقيقي ولقطات الوكيل، فالكل يشوف نفس النتيجة.
    static func apply(_ edits: WidgetEdits?, to tree: JSONValue, size: SizeKey, marking: Bool = false) -> JSONValue {
        let elements = edits?.sizes?[size.rawValue] ?? [:]
        let font = edits?.font
        let colors = edits?.colors ?? [:]
        guard marking || !elements.isEmpty || font != nil || !colors.isEmpty, tree.objectValue != nil else { return tree }
        var out = tree
        if !colors.isEmpty {
            out = TreeColors.replace(in: out, colors)
            if let ground = colors[TreeColors.ground], tree["background"] == nil { out["background"] = .string(ground) }
        }
        if let font { out = TreeFonts.replace(in: out, font) }
        guard marking || !elements.isEmpty else { return out }
        out = NodeKeys.mark(out)
        guard !elements.isEmpty else { return out }
        for part in ["content", "backdrop"] {
            if let node = out[part] { out[part] = place(node, elements) }
        }
        return out
    }

    private static func place(_ node: JSONValue, _ elements: [String: ElementEdit]) -> JSONValue {
        guard node.objectValue != nil else { return node }
        var out = node
        if let list = node["children"]?.arrayValue { out["children"] = .array(list.map { place($0, elements) }) }
        if let child = node["child"] { out["child"] = place(child, elements) }
        if let items = node["items"]?.arrayValue { out["items"] = .array(items.map { place($0, elements) }) }
        guard let key = node[EditKey.key]?.stringValue, let edit = elements[key] else { return out }

        let isItem = node["type"] == nil
        out[EditKey.touched] = true
        if let value = edit.dx { out[EditKey.dx] = .number(value) }
        if let value = edit.dy { out[EditKey.dy] = .number(value) }
        if let value = edit.scale { out[EditKey.scale] = .number(value) }
        if let value = edit.z { out[EditKey.z] = .number(value) }
        if edit.hidden == true { out[EditKey.hidden] = true }
        if let value = edit.opacity { out["opacity"] = .number((node["opacity"]?.doubleValue ?? 1) * value) }
        if let value = edit.color { out = TreeColors.paint(out, value, item: isItem) }
        if let value = edit.font { out = TreeFonts.replace(in: out, value) }
        if let swap = edit.text {
            let field = isItem ? "text" : "value"
            if out[field]?.stringValue == swap.from { out[field] = .string(swap.to) }
        }
        return out
    }

    // MARK: وصف للوكيل

    /// أي تعديل ما عاد له عنصر في الشجرة الجديدة.
    static func orphans(_ edits: WidgetEdits?, in tree: JSONValue, size: SizeKey) -> [String] {
        guard let list = edits?.sizes?[size.rawValue], !list.isEmpty else { return [] }
        let keys = NodeKeys.all(in: NodeKeys.mark(tree))
        return list.keys.filter { !keys.contains($0) }.sorted()
    }

    var summary: String {
        var lines: [String] = []
        if let font { lines.append("- whole widget: font \(font)") }
        for (old, new) in (colors ?? [:]).sorted(by: { $0.key < $1.key }) { lines.append("- everywhere: color \(old) shown as \(new)") }
        for (size, list) in (sizes ?? [:]).sorted(by: { $0.key < $1.key }) {
            for (key, edit) in list.sorted(by: { $0.key < $1.key }) {
                var parts: [String] = []
                if edit.dx != nil || edit.dy != nil {
                    parts.append("moved \(Int((edit.dx ?? 0).rounded())) right, \(Int((edit.dy ?? 0).rounded())) down")
                }
                if let scale = edit.scale { parts.append("size \(Int((scale * 100).rounded()))%") }
                if edit.hidden == true { parts.append("hidden") }
                if let color = edit.color { parts.append("color \(color)") }
                if let font = edit.font { parts.append("font \(font)") }
                if let opacity = edit.opacity { parts.append("opacity \(opacity)") }
                if let text = edit.text { parts.append("text changed from '\(text.from)' to '\(text.to)'") }
                if edit.z != nil { parts.append("layer order") }
                lines.append("- \(size), \(edit.name ?? "element") [\(key)]: \(parts.joined(separator: ", "))")
            }
        }
        return lines.joined(separator: "\n")
    }
}

/// اسم ثابت لكل عنصر: ‏id من السكربت إذا موجود، وإلا مكانه بين إخوانه من نفس النوع.
enum NodeKeys {
    static func mark(_ tree: JSONValue) -> JSONValue {
        var out = tree
        var used: Set<String> = []
        if let node = tree["content"] { out["content"] = mark(node, "c", &used) }
        if let node = tree["backdrop"] { out["backdrop"] = mark(node, "b", &used) }
        return out
    }

    static func all(in tree: JSONValue) -> Set<String> {
        var out: Set<String> = []
        func walk(_ node: JSONValue) {
            if let key = node[EditKey.key]?.stringValue { out.insert(key) }
            node["children"]?.arrayValue?.forEach(walk)
            node["items"]?.arrayValue?.forEach(walk)
            if let child = node["child"] { walk(child) }
        }
        if let node = tree["content"] { walk(node) }
        if let node = tree["backdrop"] { walk(node) }
        return out
    }

    private static func mark(_ node: JSONValue, _ path: String, _ used: inout Set<String>) -> JSONValue {
        guard node.objectValue != nil else { return node }
        var out = node
        var key = node["id"]?.stringValue.map { "#" + $0 } ?? path
        var copy = 2
        let first = key
        while used.contains(key) { key = first + "~\(copy)"; copy += 1 }
        used.insert(key)
        out[EditKey.key] = .string(key)
        if let list = node["children"]?.arrayValue { out["children"] = .array(number(list, key, &used)) }
        if let child = node["child"] { out["child"] = number([child], key, &used).first ?? child }
        if let items = node["items"]?.arrayValue { out["items"] = .array(number(items, key, &used)) }
        return out
    }

    private static func number(_ list: [JSONValue], _ parent: String, _ used: inout Set<String>) -> [JSONValue] {
        var seen: [String: Int] = [:]
        var out: [JSONValue] = []
        for node in list {
            let kind = node["type"]?.stringValue ?? (node["text"] != nil ? "label" : "shape")
            let n = seen[kind] ?? 0
            seen[kind] = n + 1
            out.append(mark(node, parent + "/" + kind + "\(n)", &used))
        }
        return out
    }
}

/// ألوان الشجرة: جمعها، تبديلها، وتلوين عنصر واحد.
enum TreeColors {
    /// خلفية الويدجت إذا السكربت ما حدد لها لون
    static let ground = "background"
    private static let fields: Set<String> = ["color", "background", "border", "track", "fill", "stroke", "colors", "tint"]
    private static let inner: Set<String> = ["colors", "light", "dark"]

    /// اللون بدون شفافيته: ‎#ab3 تصير ‎#AABB33، و ‎white/0.6 تصير white
    static func base(_ text: String) -> (name: String, rest: String) {
        let parts = text.split(separator: "/", maxSplits: 1).map(String.init)
        var name = parts.first ?? text
        var rest = parts.count == 2 ? "/" + parts[1] : ""
        guard name.hasPrefix("#") else { return (name.lowercased(), rest) }
        if name.count == 4 { name = "#" + name.dropFirst().map { "\($0)\($0)" }.joined() }
        if name.count == 9 {
            rest = String(name.suffix(2)) + rest
            name = String(name.prefix(7))
        }
        return (name.uppercased(), rest)
    }

    private static func each(_ value: JSONValue, _ change: (String) -> String) -> JSONValue {
        switch value {
        case .string(let text): return .string(change(text))
        case .array(let list): return .array(list.map { each($0, change) })
        case .object(let object):
            var out = object
            for key in object.keys where inner.contains(key) { out[key] = each(object[key] ?? .null, change) }
            return .object(out)
        default: return value
        }
    }

    private static func walk(_ node: JSONValue, _ change: (String) -> String) -> JSONValue {
        switch node {
        case .array(let list): return .array(list.map { walk($0, change) })
        case .object(let object):
            var out = object
            for (key, value) in object {
                if fields.contains(key) { out[key] = each(value, change) }
                else if key != "payload" { out[key] = walk(value, change) }
            }
            return .object(out)
        default: return node
        }
    }

    static func replace(in tree: JSONValue, _ map: [String: String]) -> JSONValue {
        walk(tree) { text in
            let (name, rest) = base(text)
            guard let new = map[name] else { return text }
            return new + rest
        }
    }

    /// كل لون في الشجرة وكم مرة ظهر، والخلفية أولاً.
    static func list(in tree: JSONValue) -> [String] {
        var order: [String] = []
        let note: (String) -> String = { text in
            let name = base(text).name
            if !order.contains(name), name != "clear", name != "transparent" { order.append(name) }
            return text
        }
        if let value = tree["background"] { _ = each(value, note) } else { order.append(ground) }
        if let node = tree["backdrop"] { _ = walk(node, note) }
        if let node = tree["content"] { _ = walk(node, note) }
        return order
    }

    /// الحقل اللي يحمل لون العنصر، أو nil إذا ما له لون واحد.
    static func field(_ node: JSONValue) -> String? {
        guard let type = node["type"]?.stringValue else {
            if node["text"] != nil { return "color" }
            return node["fill"] != nil ? "fill" : node["stroke"] != nil ? "stroke" : nil
        }
        switch type {
        case "text", "date", "symbol", "divider", "chart": return "color"
        case "progress", "ring", "shape": return "fill"
        case "vstack", "hstack", "zstack", "grid", "button": return node["background"] == nil ? nil : "background"
        default: return nil
        }
    }

    static func paint(_ node: JSONValue, _ color: String, item: Bool) -> JSONValue {
        guard let field = field(node) else { return node }
        var out = node
        out[field] = .string(color)
        if item { return out }
        out["colors"] = nil
        if let spans = node["spans"]?.arrayValue {
            out["spans"] = .array(spans.map { span in
                var copy = span
                copy["color"] = nil
                return copy
            })
        }
        return out
    }
}

/// يبدل خط كل النصوص، ويبقى وزن كل نص وحجمه.
enum TreeFonts {
    static func replace(in node: JSONValue, _ font: String) -> JSONValue {
        switch node {
        case .array(let list): return .array(list.map { replace(in: $0, font) })
        case .object(let object):
            var out = object
            for (key, value) in object where key != "payload" { out[key] = replace(in: value, font) }
            let type = object["type"]?.stringValue
            let isText = type == "text" || type == "date" || (type == nil && object["text"]?.stringValue != nil)
            if isText {
                // خط ثقيل باسمه يبقى ثقيل بعد التبديل
                if out["weight"] == nil, let old = object["font"]?.stringValue, let weight = FontCatalog.impliedWeight(old) { out["weight"] = .string(weight) }
                out["font"] = .string(font)
                if let spans = out["spans"]?.arrayValue {
                    out["spans"] = .array(spans.map { span in
                        var copy = span
                        copy["font"] = nil
                        return copy
                    })
                }
            }
            return .object(out)
        default: return node
        }
    }
}

/// تكبير عنصر بكل ما فيه: الأحجام والمسافات والحواف. النص يبقى حاد لأنه يترسم من جديد بحجمه.
enum NodeScale {
    private static let sized: Set<String> = ["size", "width", "height", "maxWidth", "maxHeight", "spacing", "rowSpacing", "radius",
                                             "borderWidth", "shadow", "x", "y", "blur", "thickness", "lineWidth", "lineSpacing",
                                             "tracking", EditKey.dx, EditKey.dy]

    static func stripped(_ node: JSONValue) -> JSONValue {
        var out = node
        for key in [EditKey.scale, EditKey.dx, EditKey.dy, EditKey.touched, EditKey.hidden, EditKey.z, EditKey.key] { out[key] = nil }
        return out
    }

    static func apply(_ node: JSONValue, _ s: Double) -> JSONValue {
        guard var out = node.objectValue else { return node }
        for key in sized { if case .number(let value)? = out[key] { out[key] = .number(value * s) } }
        switch out["padding"] {
        case .number(let value)?: out["padding"] = .number(value * s)
        case .object(let sides)?: out["padding"] = .object(sides.mapValues { side in side.doubleValue.map { .number($0 * s) } ?? side })
        default: break
        }
        func fallback(_ key: String, _ value: Double) { if out[key] == nil { out[key] = .number(value * s) } }
        switch out["type"]?.stringValue {
        case "text": fallback("size", 15); scaleSpans(&out, s)
        case "date": fallback("size", 15)
        case "symbol": fallback("size", 17)
        case "vstack", "hstack": fallback("spacing", 6)
        case "grid": fallback("spacing", 8)
        case "progress", "ring": fallback(out["type"]?.stringValue == "ring" ? "lineWidth" : "thickness", 8)
        case "spacer": if let value = out["min"]?.doubleValue { out["min"] = .number(value * s) }
        default: break
        }
        if let list = out["children"]?.arrayValue { out["children"] = .array(list.map { apply($0, s) }) }
        if let child = out["child"] { out["child"] = apply(child, s) }
        return .object(out)
    }

    private static func scaleSpans(_ out: inout [String: JSONValue], _ s: Double) {
        guard let spans = out["spans"]?.arrayValue else { return }
        out["spans"] = .array(spans.map { span in
            var copy = span
            if let size = span["size"]?.doubleValue { copy["size"] = .number(size * s) }
            return copy
        })
    }
}
