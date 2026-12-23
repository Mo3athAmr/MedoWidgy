import Foundation
import SwiftUI

/// لغة التطبيق: من الجهاز، أو اختيار المستخدم من الإعدادات. الويدجت يقرأ نفس الاختيار.
/// النص الأصلي في الكود عربي، والإنجليزي في en.json بنفس المفتاح. ‎scripts/strings.py يتأكد أن ما فيه نص ناقص.
enum Lang: String, CaseIterable, Identifiable, Sendable {
    case system, ar, en
    var id: String { rawValue }

    /// للاختبارات واللقطات فقط
    nonisolated(unsafe) static var override: Lang?
    nonisolated(unsafe) private static var saved: Lang?

    static var choice: Lang {
        get {
            if let saved { return saved }
            let value = SharedStore.shared.language.flatMap(Lang.init) ?? .system
            saved = value
            return value
        }
        set {
            SharedStore.shared.language = newValue.rawValue
            saved = newValue
        }
    }

    /// امتداد الويدجت يبقى شغال بين التحديثات، فيقرأ الاختيار من جديد كل مرة
    static func reload() { saved = nil }

    static var current: Lang {
        let wanted = override ?? choice
        guard wanted == .system else { return wanted }
        return Locale.preferredLanguages.first?.hasPrefix("ar") == true ? .ar : .en
    }

    static var isEnglish: Bool { current == .en }
    static var direction: LayoutDirection { isEnglish ? .leftToRight : .rightToLeft }
    static var locale: Locale { Locale(identifier: isEnglish ? "en_US" : "ar_SA@calendar=gregorian;numbers=latn") }

    static let table: [String: String] = Bundle.main.url(forResource: "en", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]

    /// ‎%@ مكان كل قيمة بالترتيب، أو {1} و {2} إذا الترتيب يختلف في الترجمة.
    static func fill(_ text: String, _ values: [String]) -> String {
        guard !values.isEmpty else { return text }
        if text.contains("{1}") { return values.indices.reversed().reduce(text) { $0.replacingOccurrences(of: "{\($1 + 1)}", with: values[$1]) } }
        var out = "", parts = text.components(separatedBy: "%@")[...], n = 0
        out += parts.removeFirst()
        for part in parts { out += (n < values.count ? values[n] : "") + part; n += 1 }
        return out
    }
}

/// نص مكتوب في الكود مع قيمه، قبل الترجمة.
struct Phrase: ExpressibleByStringInterpolation {
    var key: String
    var values: [String] = []
    init(stringLiteral value: String) { key = value }
    init(stringInterpolation parts: Parts) { key = parts.key; values = parts.values }

    struct Parts: StringInterpolationProtocol {
        var key = ""
        var values: [String] = []
        init(literalCapacity: Int, interpolationCount: Int) {}
        mutating func appendLiteral(_ text: String) { key += text }
        mutating func appendInterpolation<T>(_ value: T) { key += "%@"; values.append("\(value)") }
    }
}

func L(_ phrase: Phrase) -> String { Lang.fill(Lang.isEnglish ? Lang.table[phrase.key] ?? phrase.key : phrase.key, phrase.values) }
/// لنص محفوظ في البيانات، مثل فئة القالب
func L(raw key: String) -> String { Lang.isEnglish ? Lang.table[key] ?? key : key }

extension View {
    /// اتجاه التطبيق وأرقامه وتواريخه حسب اللغة
    func appLanguage() -> some View { environment(\.layoutDirection, Lang.direction).environment(\.locale, Lang.locale) }
}
