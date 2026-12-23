import AppIntents

struct WidgetActionIntent: AppIntent {
    static let title: LocalizedStringResource = "إجراء داخل الويدجت"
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
        await WidgetPipeline.perform(widgetID: widgetID, action: action, payload: payload)
        return .result()
    }
}
