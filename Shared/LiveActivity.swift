import ActivityKit
import AppIntents
import SwiftUI

/// النشاط الحي: شاشة القفل والجزيرة الديناميكية. التصميم نفسه محفوظ في المساحة المشتركة، لأن أبل تحدد 4 كيلوبايت فقط للبيانات.
struct LiveAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// اسم ملف التصميم. يتغير فقط إذا تغير شي يشوفه المستخدم
        var revision: String
        /// احتياط بسيط إذا ما انقرأ الملف
        var title: String
        var line: String
        /// إذا تغير (النتيجة مثلاً) ينبه المستخدم
        var mark: String?
    }
    var widgetID: String
    /// أي حدث: هذي المباراة، أو صلاة المغرب اليوم
    var key: String
    var name: String
    var symbol: String
    var start: Date
}

/// كل اللي يحتاجه العرض: بطاقة القفل، وأجزاء الجزيرة، والشكل بعد انتهاء الحدث.
struct LiveFrame: Codable, Hashable, Sendable {
    var lock: JSONValue
    var island: JSONValue
    var after: JSONValue?
}

/// حدث واحد رجعته ‎live(ctx) من السكربت.
struct LivePlan: Sendable {
    var key: String
    var start: Date
    var end: Date
    var finished: Bool
    /// كم ثانية بين التحديثات وقت المتابعة
    var poll: Double
    /// يتبدل الشكل لحاله أول ما ينتهي الوقت
    var hasAfter: Bool
    var title: String
    var line: String
    var mark: String?
    var island: JSONValue

    init?(_ value: JSONValue) {
        guard let key = value["key"]?.stringValue, let start = value["start"]?.doubleValue, let end = value["end"]?.doubleValue, end > start else { return nil }
        self.key = key
        self.start = Date(timeIntervalSince1970: start / 1000)
        self.end = Date(timeIntervalSince1970: end / 1000)
        finished = value["finished"]?.boolValue ?? false
        poll = min(max(value["poll"]?.doubleValue ?? 60, 15), 900)
        hasAfter = value["after"]?.boolValue ?? false
        title = value["title"]?.stringValue ?? ""
        line = value["line"]?.stringValue ?? ""
        mark = value["mark"]?.stringValue
        island = value
    }
}

/// أزرار النشاط الحي تشتغل داخل التطبيق نفسه بالخلفية، فيقدر يبدأ النشاط أو يحدثه.
struct LiveActionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "إجراء في النشاط الحي"
    static let isDiscoverable: Bool = false

    @Parameter(title: "الويدجت") var widgetID: String
    @Parameter(title: "الإجراء") var action: String
    @Parameter(title: "البيانات") var payload: String

    init() {}

    init(widgetID: String, action: String, payload: String) {
        self.widgetID = widgetID
        self.action = action
        self.payload = payload
    }

    func perform() async throws -> some IntentResult {
        if action == "close" { await LiveBridge.close?(widgetID); return .result() }
        await WidgetPipeline.perform(widgetID: widgetID, action: action, payload: payload)
        await LiveBridge.changed?(widgetID)
        return .result()
    }
}

/// التطبيق يحط هنا دالته وقت التشغيل. في امتداد الويدجت تبقى فاضية.
@MainActor
enum LiveBridge {
    static var changed: ((String) async -> Void)?
    static var close: ((String) async -> Void)?
}

// MARK: العرض

/// بطاقة شاشة القفل. نفس رسّام الويدجت.
struct LiveCard: View {
    let tree: JSONValue
    let images: ImageMap
    let widgetID: String
    var interactive = false

    var body: some View {
        WidgetContentView(tree: tree, images: images, widgetID: widgetID, key: .live, interactive: interactive, live: true)
            .frame(maxWidth: .infinity)
            .frame(height: SizeKey.liveHeight)
            .background { WidgetBackdropView(tree: tree, images: images) }
    }
}

/// جزء واحد من الجزيرة: ‎compactLeading، minimal، bottom …
struct IslandPart: View {
    let node: JSONValue?
    let images: ImageMap
    let widgetID: String
    var interactive = false

    var body: some View {
        if let node {
            NodeView(node: node)
                .environment(\.nodeContext, NodeContext(images: images, widgetID: widgetID, interactive: interactive, live: true))
                .environment(\.colorScheme, .dark)
                .environment(\.layoutDirection, node["dir"] == "ltr" ? .leftToRight : .rightToLeft)
                .environment(\.locale, Locale(identifier: node["dir"] == "ltr" ? "en_US" : "ar_SA@calendar=gregorian;numbers=latn"))
                .dynamicTypeSize(.large)
        }
    }
}

extension JSONValue {
    /// أجزاء الجزيرة الموسعة داخل ‎expanded
    func islandPart(_ name: String) -> JSONValue? { self["expanded"]?[name] }
}
