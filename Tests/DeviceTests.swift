import HealthKit
import SwiftUI
import XCTest
@testable import Widgety

/// بيانات الآيفون: الشكل، الدمج، الأذونات، ومعرفة المساعد بالتطبيق.
@MainActor
final class DeviceTests: XCTestCase {
    private var shots: URL? { ProcessInfo.processInfo.environment["SHOTS_DIR"].map { URL(fileURLWithPath: $0) } }
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func days() -> [HealthData.Day] {
        let start = Calendar.current.startOfDay(for: now)
        return (0..<14).reversed().map { HealthData.Day(date: Calendar.current.date(byAdding: .day, value: -$0, to: start)!) }
    }

    func testCaloriesAreEstimatedOnlyWhenMissing() {
        var list = days(), settings = DeviceSettings()
        settings.weight = 80
        list[13].values = ["steps": 5000, "km": 4]
        var out = HealthData.shape(list, Array(repeating: 0, count: 24), nil, ["motion"], settings, now: now)
        XCTAssertEqual(out["today"]?["kcal"]?.doubleValue ?? 0, 182.4, accuracy: 0.01)
        XCTAssertEqual(out["estimatedKcal"]?.boolValue, true)
        XCTAssertNil(out["today"]?["sleep"])
        XCTAssertEqual(out["days"]?.arrayValue?.count, 14)
        list[13].values["kcal"] = 210
        list[11].values["heart"] = 66
        out = HealthData.shape(list, [], nil, ["health"], settings, now: now)
        XCTAssertEqual(out["today"]?["kcal"]?.doubleValue, 210)
        XCTAssertEqual(out["estimatedKcal"]?.boolValue, false)
        XCTAssertEqual(out["today"]?["heart"]?.doubleValue, 66, "آخر قراءة معروفة")
        XCTAssertEqual(out["goals"]?["steps"]?.intValue, 8000)
    }

    /// الساعة والآيفون يسجلون نفس الليلة: ما ننحسب مرتين
    func testSleepFromTwoSourcesIsNotDoubled() throws {
        var list = days()
        let start = list[13].date, h = 3600.0
        typealias V = HKCategoryValueSleepAnalysis
        let night = HealthKitReader.nights([
            (V.asleepCore.rawValue, start.addingTimeInterval(-1 * h), start.addingTimeInterval(3 * h)),
            (V.asleepDeep.rawValue, start.addingTimeInterval(3 * h), start.addingTimeInterval(4.5 * h)),
            (V.awake.rawValue, start.addingTimeInterval(4.5 * h), start.addingTimeInterval(5 * h)),
            (V.asleepUnspecified.rawValue, start.addingTimeInterval(-0.5 * h), start.addingTimeInterval(4 * h)),
            (V.inBed.rawValue, start.addingTimeInterval(-3 * h), start.addingTimeInterval(8 * h))
        ], &list)
        XCTAssertEqual(try XCTUnwrap(list[13].values["sleep"]), 5.5, accuracy: 0.01)
        XCTAssertNil(list[12].values["sleep"])
        XCTAssertEqual(night?.deep, 1.5)
        XCTAssertEqual(night?.awake, 0.5)
    }

    func testShortcutsRecord() {
        HealthData.record("kcal", 333)
        HealthData.record("nonsense", 1)
        HealthData.record("heart", .nan)
        XCTAssertEqual(HealthData.manual[HealthData.day(Date())], ["kcal": 333])
        try? FileManager.default.removeItem(at: SharedStore.shared.root.appendingPathComponent("health-manual.json"))
    }

    private func load(_ body: String, device: [String]?, hosts: [String] = []) async -> WidgetPipeline.LoadResult {
        let def = WidgetDefinition(id: "device-test", name: "اختبار", summary: "", symbol: "star", sizes: [.small], hosts: hosts, secrets: [], refreshMinutes: 60, stepMinutes: 0,
                                   script: "function load(ctx) { \(body) } function render(ctx) { return { content: ui.text('a', 12) }; }", updatedAt: Date(), device: device)
        return await WidgetPipeline.load(def, options: .init(forceLoad: true, useCache: false, single: true))
    }

    func testDeviceNeedsDeclarationAndPermission() async {
        let undeclared = await load("return device.battery()", device: nil)
        XCTAssertTrue(undeclared.error?.contains("not in the widget") == true, undeclared.error ?? "")
        let locked = await load("return device.calendar()", device: ["calendar"])
        XCTAssertTrue(locked.error?.contains("not allowed") == true, locked.error ?? "")
        let battery = await load("return device.battery()", device: ["battery"])
        XCTAssertNil(battery.error)
        XCTAssertNotNil(battery.data["totalGB"]?.doubleValue)
        let quiet = await load("return { x: device.maybe('health') }", device: ["health"])
        XCTAssertNil(quiet.error)
        // ويدجت يقرأ الصحة ما يوصل لموقع غريب، والبطارية وحدها ما تقيّده
        let leak = await load("http.getJSON('https://evil.example/')", device: ["health"], hosts: ["evil.example"])
        XCTAssertTrue(leak.error?.contains("evil.example") == true, leak.error ?? "")
        let bad = await AgentTools(vision: false).run("write_widget", ["name": "x", "summary": "x", "symbol": "star", "sizes": ["small"], "hosts": ["evil.example"], "device": ["health"], "refreshMinutes": 30, "script": "function render(ctx){return {content:ui.text('a',12)}}"])
        XCTAssertTrue(bad.isError)
    }

    func testAgentKnowsTheApp() async {
        let prompt = Prompts.agent(canSearch: false, vision: true)
        for word in ["device.health()", "layout.scene", "app_guide", "steps «مضمار الخطوات»", "صحة:", "خدمات:"] { XCTAssertTrue(prompt.contains(word), word) }
        for template in WidgetTemplate.all { XCTAssertTrue(prompt.contains("\(template.id) «"), template.id) }
        let guide = await AgentTools(vision: false).run("app_guide", [:]).blocks[0]["text"]?.stringValue ?? ""
        for word in ["بيانات الآيفون", "التطبيقات المربوطة", "الاستهلاك والتكلفة", "health (off)"] { XCTAssertTrue(guide.contains(word), word) }
    }

    func testEveryCategoryIsFilled() {
        XCTAssertEqual(WidgetTemplate.categories, ["صحة", "رياضة", "يومي", "إنتاجية", "خدمات", "مال", "طبيعة", "ثقافة", "سفر"])
        for category in WidgetTemplate.categories { XCTAssertGreaterThanOrEqual(WidgetTemplate.all.filter { $0.category == category }.count, 6, category) }
        XCTAssertEqual(Set(WidgetTemplate.all.map(\.id)).count, WidgetTemplate.all.count)
        for template in WidgetTemplate.all { XCTAssertNotNil(UIImage(systemName: template.definition.symbol), "\(template.id) \(template.definition.symbol)") }
    }

    /// يجرب مصادر الإنترنت الحقيقية ويسجل النتيجة في ملف. ما يفشل إذا النت مقطوع.
    func testLiveSources() async throws {
        guard let shots else { return }
        var lines: [String] = []
        for template in WidgetTemplate.all where !template.definition.hosts.isEmpty && !template.definition.isPrivate {
            let loaded = await WidgetPipeline.load(template.definition, options: .init(forceLoad: true, useCache: false, single: true, optionValues: [:]))
            lines.append("\(template.id): " + (loaded.error.map { "ERROR " + $0 } ?? "ok " + String(loaded.data.text.prefix(160))))
        }
        try lines.joined(separator: "\n").write(to: shots.appendingPathComponent("sources.txt"), atomically: true, encoding: .utf8)
    }

    func testScreens() async throws {
        guard let shots else { return }
        func shoot(_ name: String, _ view: some View) async throws {
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: view.environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "ar_SA@calendar=gregorian;numbers=latn")))
            window.makeKeyAndVisible()
            for _ in 0..<35 { try await Task.sleep(for: .milliseconds(100)) }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            try UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }.pngData()?.write(to: shots.appendingPathComponent("screen-\(name).png"))
            window.isHidden = true
        }
        let center = DeviceCenter.shared, before = center.settings
        defer { center.change { $0 = before } }
        center.change { $0.enabled = ["health"]; $0.healthBlocked = true }
        try await shoot("device", NavigationStack { DeviceView() })
        try await shoot("health", NavigationStack { HealthView() })
        if let steps = WidgetTemplate.named("steps") { try await shoot("template-steps", TemplateSheet(template: steps)) }
        try await shoot("gallery", NavigationStack { ScrollView { TemplateGrid(category: .constant("صحة")) { _ in } }.background { Backdrop() } })
    }
}
