import Foundation

/// يمسك الوكيل على حدود الطلب. إذا المستخدم طلب ألوان بس، أي تغيير ثاني في الشجرة يرفضه التطبيق نفسه.
enum ScopeLock: String {
    case colors, fonts, none

    /// من كلام المستخدم. ما نقفل إلا إذا الطلب واضح، وأي ذكر لشي ثاني يفتح القفل.
    static func detect(_ text: String) -> ScopeLock {
        var clean = text.replacingOccurrences(of: "[أإآ]", with: "ا", options: .regularExpression)
            .replacingOccurrences(of: "[\u{064B}-\u{0652}]", with: "", options: .regularExpression).lowercased()
        // «بدون ما تغير الشكل» و«لا تلمس الخط» تأكيد على الحدود، مو طلب تغيير
        clean = clean.replacingOccurrences(of: "(بدون|لا|من غير)\\s+(ما\\s+|اي\\s+)?(ت?غيي?ر|تلمس|لمس|تحرك|تحريك|تعدل|تعديل)[^،,.\\n]*", with: " ", options: .regularExpression)
        func has(_ pattern: String) -> Bool { clean.range(of: pattern, options: .regularExpression) != nil }
        clean = clean.replacingOccurrences(of: "(without|don'?t|do not|no)\\s+(chang|touch|mov|edit|alter)[^,.\\n]*", with: " ", options: [.regularExpression, .caseInsensitive])
        let color = has("لون|الوان|تلوين|لونه|colou?r|غامق|اغمق|فاتح|افتح|اهدى|اهدا|باهت|هادي|هاديه|هادئ")
        let font = has("(?<!\\p{L})(ال|بال|وال|ب|و|ل)?خط(وط|ه|ها)?(?!\\p{L})|font")
        let other = has("مكان|موقع|حجم|كبر|صغر|اكبر|اصغر|ضيف|اضف|زيد|شيل|احذف|امسح|حرك|انقل|النص|كلمه|كلمة|شعار|ايقون|تصميم جديد|بيانات|مدين|نادي|لنادي|فريق|(?<!\\p{L})(ال|لل)?زر(?!\\p{L})|عنصر|عناصر|مقاس|تاريخ|سعر|جدول|سو |سوي|ابني|ابن |اعمل|رسمه|رسمة|ترتيب|layout|size|add|remove|delete|move|bigger|smaller|larger|text|title|logo|icon|button|team|city|date|price|data|new design|redesign|create|build|make (me )?an?")
        if other { return .none }
        if color, !font { return .colors }
        if font, !color { return .fonts }
        return .none
    }

    var rule: String {
        switch self {
        case .none: return ""
        case .colors: return "The user asked to change colors only. The app enforces it: any change to elements, text, sizes, positions, fonts or data is refused. Use recolor_widget (or fill_template for the club template)."
        case .fonts: return "The user asked to change fonts only. The app enforces it: any change to elements, text, positions, colors or data is refused. Use set_font."
        }
    }

    private var ignored: Set<String> {
        switch self {
        case .colors: return ["color", "background", "border", "track", "fill", "stroke", "colors", "opacity", "stops", "from", "to", "gradient", "shadow"]
        case .fonts: return ["font", "weight", "design", "fontWidth", "size", "minScale", "tracking", "lineSpacing"]
        case .none: return []
        }
    }

    /// الفروق بين الشجرتين بعد استثناء المسموح. فارغة يعني ملتزم.
    func drift(_ old: JSONValue, _ new: JSONValue) -> [String] {
        guard self != .none else { return [] }
        var out: [String] = []
        compare(old, new, "", &out)
        return Array(out.prefix(6))
    }

    private func compare(_ a: JSONValue, _ b: JSONValue, _ path: String, _ out: inout [String]) {
        guard out.count < 6, a != b else { return }
        switch (a, b) {
        case (.object(let x), .object(let y)):
            for key in Set(x.keys).union(y.keys).sorted() where !ignored.contains(key) {
                compare(x[key] ?? .null, y[key] ?? .null, path + "." + key, &out)
            }
        case (.array(let x), .array(let y)):
            if x.count != y.count { out.append("\(path): \(x.count) elements became \(y.count)") }
            else { for i in x.indices { compare(x[i], y[i], path + "[\(i)]", &out) } }
        default:
            out.append("\(path): \(a.text.prefix(40)) became \(b.text.prefix(40))")
        }
    }
}
