import UIKit

/// يلقط الأخطاء اللي ما تبين في الصورة: أنواع غير معروفة، رموز وهمية، ألوان غلط، نص صغير.
enum TreeLinter {
    static let types: Set<String> = ["vstack", "hstack", "zstack", "grid", "text", "date", "symbol", "image", "spacer",
                                     "divider", "progress", "ring", "chart", "shape", "button", "link", "canvas"]

    /// المقاس الصغير ينقرأ بنظرة: عناصر قليلة، والوقت ما ينقال بثلاث طرق.
    static func clutter(_ content: JSONValue) -> [String] {
        var pieces = 0, clock = false, day = false, countdown = false
        func matches(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }
        func walk(_ node: JSONValue) {
            switch node["type"]?.stringValue {
            case "text":
                let text = node["value"]?.stringValue ?? (node["spans"]?.arrayValue ?? []).compactMap { $0["value"]?.stringValue }.joined()
                guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { break }
                pieces += 1
                if matches(text, #"\d{1,2}:\d{2}"#) { clock = true }
                if matches(text, "يناير|فبراير|مارس|أبريل|مايو|يونيو|يوليو|أغسطس|سبتمبر|أكتوبر|نوفمبر|ديسمبر|\\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)") { day = true }
                if matches(text, "باقي|متبقي|تبقى|\\bleft\\b") { countdown = true }
            case "date": pieces += 1; countdown = true
            case "image", "symbol": pieces += 1
            default: break
            }
            node["children"]?.arrayValue?.forEach(walk)
            if let child = node["child"] { walk(child) }
        }
        walk(content)
        var out: [String] = []
        if pieces > 6 { out.append("CLUTTERED: small shows \(pieces) separate pieces, 4 is a good number and 6 the limit. Remove, do not shrink.") }
        if clock && day && countdown { out.append("REPEATED FACT: date, clock time and countdown all say when. Keep one, or two at most, and delete the rest.") }
        return out
    }

    static func check(_ frame: RenderedWidget, key: SizeKey) -> [String] {
        var issues: [String] = []
        func add(_ text: String) { if !issues.contains(text), issues.count < 14 { issues.append(text) } }

        func colors(_ value: JSONValue?, _ field: String) {
            guard let value else { return }
            if let list = value["colors"]?.arrayValue { list.forEach { colors($0, field) }; return }
            if NodeStyle.color(value, .dark) == nil { add("invalid color in \(field): \(value.text)") }
        }

        func fonts(_ node: JSONValue) {
            if let name = node["font"]?.stringValue, UIFont(name: name, size: 12) == nil { add("font does not exist on iOS: '\(name)'") }
        }

        func walk(_ node: JSONValue, inText: Bool = false) {
            guard let o = node.objectValue else { add("child is not an object: \(node.text.prefix(60))"); return }
            let type = o["type"]?.stringValue ?? ""
            if !types.contains(type) { add("unknown node type '\(type)'") }
            for field in ["color", "background", "border", "track", "fill"] { colors(node[field], field) }
            switch type {
            case "symbol":
                let name = node["name"]?.stringValue ?? ""
                if UIImage(systemName: name) == nil { add("SF Symbol does not exist: '\(name)'") }
            case "image":
                let url = node["url"]?.stringValue ?? ""
                if frame.images[url] == nil { add("image did not load (bad URL, or its host is not in hosts, or SVG): \(url)") }
            case "text":
                fonts(node)
                if node["value"] == nil && node["spans"] == nil { add("text node without value") }
                let value = node["value"]?.stringValue ?? ""
                for bad in ["undefined", "NaN", "[object Object]", "Invalid Date"] where value.contains(bad) {
                    add("text shows '\(bad)': \(value.prefix(50))")
                }
                if !key.isAccessory, let size = node["size"]?.doubleValue, size < 11 {
                    add("text size \(size) is too small, use 11 or more: \(value.prefix(30))")
                }
            case "canvas":
                let items = node["items"]?.arrayValue ?? []
                if items.isEmpty { add("canvas has no items") }
                for item in items {
                    for field in ["fill", "stroke", "color"] { colors(item[field], "canvas " + field) }
                    fonts(item)
                    if let d = item["d"]?.stringValue {
                        if d.contains("NaN") || d.contains("undefined") { add("canvas path contains NaN or undefined: \(d.prefix(60))") }
                        else if !d.isEmpty, SVGPath.parse(d).isEmpty { add("canvas path could not be read: \(d.prefix(60))") }
                        if item["fill"] == nil && item["stroke"] == nil { add("canvas path has neither fill nor stroke") }
                    } else if item["text"] == nil { add("canvas item needs d or text") }
                }
            case "date":
                if node["value"]?.doubleValue == nil { add("date node needs value in epoch milliseconds") }
            case "chart":
                if (node["values"]?.arrayValue?.compactMap(\.doubleValue).count ?? 0) < 1 { add("chart has no numeric values") }
            default: break
            }
            node["children"]?.arrayValue?.forEach { walk($0) }
            if let child = node["child"] { walk(child) }
        }

        guard let content = frame.tree["content"] else { return ["render() must return an object with 'content'"] }
        walk(content)
        if let backdrop = frame.tree["backdrop"] { walk(backdrop) }
        colors(frame.tree["background"], "root background")
        if key == .small { issues += clutter(content) }
        return issues
    }
}
