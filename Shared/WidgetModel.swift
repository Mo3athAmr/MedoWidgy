import CoreGraphics
import Foundation

/// المقاسات المدعومة.
enum SizeKey: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case small, medium, large, extraLarge, circular, rectangular, live

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return L("صغير")
        case .medium: return L("وسط")
        case .large: return L("كبير")
        case .extraLarge: return L("كامل")
        case .circular: return L("دائري (القفل)")
        case .rectangular: return L("مستطيل (القفل)")
        case .live: return L("النشاط الحي")
        }
    }

    /// أبل تقص النشاط الحي إذا زاد عن 160 نقطة
    static let liveHeight: CGFloat = 160
    var isLive: Bool { self == .live }

    /// المقاسات اللي نصممها إذا المستخدم ما حدد
    static let standard: [SizeKey] = [.small, .medium, .large, .extraLarge]

    var isAccessory: Bool { self == .circular || self == .rectangular }

    /// مقاسات تقريبية حسب عرض الشاشة. أول ما يشتغل الويدجت على الجهاز نسجل المقاس الحقيقي ونستخدمه بدلها.
    static func estimate(_ key: SizeKey, screenWidth: CGFloat) -> CGSize {
        switch key {
        case .circular: return CGSize(width: 76, height: 76)
        case .rectangular: return CGSize(width: 172, height: 76)
        case .live: return CGSize(width: screenWidth - 22, height: liveHeight)
        default: break
        }
        let table: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            // عرض الشاشة، ضلع الصغير، عرض الوسط، ارتفاع الكبير
            (430, 170, 364, 382),
            (414, 169, 360, 379),
            (390, 158, 338, 354),
            (360, 155, 329, 345),
            (0, 141, 292, 311)
        ]
        let row = table.first { screenWidth >= $0.0 } ?? table[2]
        switch key {
        case .small: return CGSize(width: row.1, height: row.1)
        case .medium: return CGSize(width: row.2, height: row.1)
        // ستة صفوف: ارتفاع ثلاثة ويدجت وسط مع الفراغين بينها
        case .extraLarge: return CGSize(width: row.2, height: row.1 * 3 + (row.3 - row.1 * 2) * 2)
        default: return CGSize(width: row.2, height: row.3)
        }
    }
}

/// مفتاح خدمة يحتاجه الويدجت. القيمة نفسها في Keychain ولا تصل للموديل.
struct SecretSpec: Codable, Hashable, Sendable, Identifiable {
    var name: String
    var label: String
    var host: String
    var help: String?
    var id: String { name }
}

/// إعداد يغيّره المستخدم من التطبيق بدون الوكيل: المدينة، الفريق، التاريخ…
struct OptionSpec: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable { case text, number, date, choice, list }
    var key: String
    var label: String
    var type: Kind
    var `default`: JSONValue
    var choices: [String]?
    var id: String { key }
}

struct WidgetDefinition: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var summary: String
    var symbol: String
    var sizes: [SizeKey]
    var hosts: [String]
    var secrets: [SecretSpec]
    var refreshMinutes: Int
    /// كم دقيقة بين لقطات الخط الزمني. صفر يعني لقطة وحدة.
    var stepMinutes: Int
    var script: String
    var updatedAt: Date
    var options: [OptionSpec]?
    /// تطبيقات كومبوسيو اللي يقرأ منها، مثل gmail
    var services: [String]?
    /// بيانات من الآيفون نفسه: health, calendar, reminders, location, battery
    var device: [String]?
    /// تعديلات المستخدم بيده، فوق السكربت
    var edits: WidgetEdits?
    /// لغة نصوصه: ar أو en. فاضي يعني عربي (كل اللي قبل 1.9)
    var language: String?
    var isEnglish: Bool { language == "en" }

    static func newID() -> String { String(UUID().uuidString.prefix(8)).lowercased() }
}

struct CachedData: Codable, Sendable {
    var date: Date
    var data: JSONValue
}

struct RenderedWidget: @unchecked Sendable {
    var date: Date
    var tree: JSONValue
    var images: ImageMap
}
