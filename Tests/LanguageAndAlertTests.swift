import SwiftUI
import XCTest
@testable import Widgety

/// اللغة الإنجليزية في كل شي، وإشعارات الويدجت.
@MainActor
final class LanguageAndAlertTests: XCTestCase {
    private var shots: URL? { ProcessInfo.processInfo.environment["SHOTS_DIR"].map { URL(fileURLWithPath: $0) } }

    override func tearDown() async throws { Lang.override = .ar; SharedStore.shared.delete("alert-test") }

    // MARK: اللغة

    func testPhrases() {
        XCTAssertGreaterThan(Lang.table.count, 700)
        let n = 3
        XCTAssertEqual(L("هدف الخطوات: \(n)"), "هدف الخطوات: 3")
        Lang.override = .en
        XCTAssertEqual(L("هدف الخطوات: \(n)"), "Step goal: 3")
        XCTAssertEqual(L(raw: "صحة"), "Health")
        XCTAssertEqual(Lang.fill("{2} then {1}", ["a", "b"]), "b then a")
        XCTAssertEqual(Lang.direction, .leftToRight)
        XCTAssertEqual(SizeKey.small.title, "Small")
        XCTAssertTrue(Prompts.agent(canSearch: false, vision: true).contains("always reply in plain, natural English"))
        XCTAssertTrue(AppGuide.full.contains("Connected Apps"))
        XCTAssertEqual(Preferences.parse("## Never use\n- red\n")[.avoid], ["red"])
        XCTAssertEqual(Preferences.parse("## لا تستخدم أبداً\n- red\n")[.avoid], ["red"])
        XCTAssertNotNil(Bundle.main.path(forResource: "InfoPlist", ofType: "strings", inDirectory: nil, forLocalization: "en"))
    }

    func testEnglishTemplates() async throws {
        let arabic = WidgetTemplate.list(english: false), english = WidgetTemplate.list(english: true)
        XCTAssertEqual(arabic.map(\.id), english.map(\.id))
        XCTAssertGreaterThan(english.count, 70)
        var problems: [String] = []
        for template in english {
            let def = template.definition
            XCTAssertEqual(def.language, "en")
            let options = WidgetPipeline.Options(state: [:], useCache: false, single: true, sample: true, optionValues: [:])
            let loaded = await WidgetPipeline.load(def, options: options)
            for key in def.sizes {
                let size = PreviewRenderer.size(key)
                let result = try await WidgetPipeline.render(def, key: key, size: size, loaded: loaded, options: options)
                let frame = try XCTUnwrap(result.frames.first)
                problems += TreeLinter.check(frame, key: key).map { "\(def.id) \(key.rawValue): \($0)" }
                let ideal = PreviewRenderer.idealSize(frame, key: key)
                if ideal.height > size.height + 2 || ideal.width > size.width + 2 { problems.append("\(def.id) \(key.rawValue) too big \(Int(ideal.width))x\(Int(ideal.height))") }
                if let shots { try PreviewRenderer.image(frame, key: key, dark: false)?.flattened().pngData()?.write(to: shots.appendingPathComponent("en-\(def.id)-\(key.rawValue).png")) }
            }
        }
        if let shots { try problems.joined(separator: "\n").write(to: shots.appendingPathComponent("english.txt"), atomically: true, encoding: .utf8) }
        XCTAssertEqual(problems, [])
    }

    /// ويدجت من قالب يتبع اللغة، وتبقى اختيارات المستخدم
    func testWidgetsFollowTheLanguage() throws {
        let store = SharedStore.shared
        var def = try XCTUnwrap(WidgetTemplate.list(english: false).first { $0.id == "prayer" }).definition
        def.id = "alert-test"
        store.publish(def)
        let city = try XCTUnwrap(def.options?.first)
        store.setOptionValues(def.id, [city.key: .string(city.choices![1])])
        Lang.override = .en
        WidgetTemplate.followLanguage()
        let now = try XCTUnwrap(store.widget(def.id))
        XCTAssertEqual(now.language, "en")
        XCTAssertEqual(store.optionValues(def.id)[city.key], .string(now.options!.first!.choices![1]))
        XCTAssertNotEqual(store.optionValues(def.id)[city.key], .string(city.choices![1]))
        Lang.override = .ar
        WidgetTemplate.followLanguage()
        XCTAssertEqual(store.widget(def.id)?.script, def.script)
    }

    // MARK: الإشعارات

    private func widget() -> WidgetDefinition {
        WidgetDefinition(id: "alert-test", name: "ذهب", summary: "", symbol: "star", sizes: [.small], hosts: [], secrets: [], refreshMinutes: 60, stepMinutes: 0, script: "function render(ctx) { return { content: ui.text('a', 12) }; }", updatedAt: Date())
    }

    /// يمرر البيانات وحدة وراء الثانية ويرجع كم تنبيه طلع بكل مرة
    private func play(_ rule: AlertRule, _ steps: [JSONValue?], now: Date = Date()) async throws -> [[AlertNote]] {
        var memory = Alerts.Memory(), before = JSONValue.null, out: [[AlertNote]] = []
        for step in steps {
            let loaded = WidgetPipeline.LoadResult(data: step ?? before, error: step == nil ? "offline" : nil, logs: [], updatedAt: now)
            out.append(try await Alerts.evaluate(rule, widget(), before: before, loaded: loaded, memory: &memory, now: now))
            before = step ?? before
        }
        return out
    }

    func testSimpleRules() async throws {
        let above = try await play(AlertRule(title: "ذهب", kind: .above, path: "p", value: "400"), [["p": 410], ["p": 390], ["p": "1,401"], ["p": 402], nil, ["p": 1]])
        XCTAssertEqual(above.map(\.count), [0, 0, 1, 0, 0, 0], "أول مرة نسجل، وبعدها فقط وقت التجاوز")
        let below = try await play(AlertRule(title: "x", kind: .below, path: "p", value: "٤٠٠"), [["p": 410], ["p": 390]])
        XCTAssertEqual(below.map(\.count), [0, 1])
        let change = try await play(AlertRule(title: "x", kind: .change, path: "g[0].s"), [["g": [["s": "1-0"]]], ["g": [["s": "1-0"]]], ["g": [["s": "2-0"]]]])
        XCTAssertEqual(change.map(\.count), [0, 0, 1])
        XCTAssertTrue(change[2][0].body.contains("2-0"))
        let word = try await play(AlertRule(title: "x", kind: .contains, path: "s", value: "Final"), [["s": "live"], ["s": "FINAL score"], ["s": "final score"]])
        XCTAssertEqual(word.map(\.count), [0, 1, 0])
        let new = try await play(AlertRule(title: "x", kind: .new, path: "m"), [["m": [["id": 1, "title": "a"]]], ["m": [["id": 3, "title": "c"], ["id": 2, "title": "b"], ["id": 1]]], ["m": [["id": 1]]], ["m": [["id": 2]]]])
        XCTAssertEqual(new.map(\.count), [0, 1, 0, 0], "عنصر رجع للقائمة ما هو جديد")
        XCTAssertEqual(new[1][0].body, "c، و1 غيره")
        let failed = try await play(AlertRule(title: "x", kind: .failed), [["p": 1], nil, nil, ["p": 1], nil])
        XCTAssertEqual(failed.map(\.count), [0, 1, 0, 0, 1])
    }

    func testTimesAndScripts() async throws {
        let now = Date(timeIntervalSince1970: 1_798_000_000), ms = 1_798_000_000_000.0
        let before = try await play(AlertRule(title: "موعد", kind: .before, path: "e", minutes: 15), [["e": [["start": .number(ms + 3_600_000), "name": "اجتماع"], ["start": .number(ms + 60_000)], ["start": .number(ms - 5)]]]], now: now)
        XCTAssertEqual(before[0].map(\.at), [now.addingTimeInterval(2700)])
        XCTAssertTrue(before[0][0].body.contains("اجتماع"))
        let rule = AlertRule(title: "x", kind: .script, script: "function check(ctx, before) { return before && ctx.data.goals > before.goals ? { title: 'هدف', body: String(ctx.data.goals), key: 'g' + ctx.data.goals } : null; }")
        let goals = try await play(rule, [["goals": 0], ["goals": 0], ["goals": 1], ["goals": 1], ["goals": 2]], now: now)
        XCTAssertEqual(goals.map(\.count), [0, 0, 1, 0, 1])
        XCTAssertEqual(goals[4][0].title, "هدف")
        // شرط يرمي خطأ ما يوقف الويدجت
        let bad = AlertRule(title: "x", kind: .script, script: "function check() { throw new Error('no') }")
        do { _ = try await play(bad, [["a": 1]]); XCTFail() } catch {}
    }

    /// من التحديث الحقيقي للويدجت إلى سجل الإشعارات، ومن أداة المساعد
    func testAlertsRunWithTheWidget() async throws {
        let store = SharedStore.shared
        store.clearAlertLog()
        var def = widget()
        def.script = "function load(ctx) { return { n: (ctx.data ? ctx.data.n : 0) + 1 }; } function render(ctx) { return { content: ui.text('a', 12) }; }"
        store.publish(def)
        let agent = AgentTools(vision: false)
        let wrong = await agent.run("set_alert", ["id": "alert-test", "action": "add", "title": "وصل", "kind": "above", "path": "nope", "value": "2"])
        XCTAssertTrue(wrong.isError)
        let added = await agent.run("set_alert", ["id": "alert-test", "action": "add", "title": "وصل", "kind": "above", "path": "n", "value": "3"])
        XCTAssertFalse(added.isError, added.blocks[0].text)
        for _ in 0..<5 { _ = await WidgetPipeline.load(def, options: .init(forceLoad: true, single: true)) }
        XCTAssertEqual(store.alertLog().filter { $0.widget == "alert-test" }.count, 1)
        XCTAssertTrue(AlertCenter.shared.isNeeded)
        let list = await agent.run("set_alert", ["id": "alert-test", "action": "list"])
        XCTAssertTrue(list.blocks[0].text.contains("above n 3"))
        store.delete("alert-test")
        XCTAssertTrue(store.alerts("alert-test").isEmpty)
        store.clearAlertLog()
    }

    func testFieldsToChoose() {
        let fields = AlertField.all(["price": 3.5, "at": 1_798_000_000_000, "logo": "https://a.b/c.png", "games": [["home": "A", "goals": 2]]], ["done": 2])
        XCTAssertEqual(fields.map(\.path), ["at", "games", "games[0].goals", "games[0].home", "price", "state.done"])
        XCTAssertEqual(fields.first { $0.path == "at" }?.shape, .time)
        XCTAssertEqual(fields.first { $0.path == "games" }?.kinds.first, .new)
    }

    // MARK: لقطات

    func testScreens() async throws {
        guard shots != nil else { return }
        let store = SharedStore.shared
        var def = try XCTUnwrap(WidgetTemplate.named("gold")).definition
        def.id = "alert-test"
        store.publish(def)
        store.setAlerts("alert-test", [AlertRule(title: "الذهب ارتفع", kind: .above, path: "gram", value: "400"), AlertRule(title: "تحديث", kind: .failed, on: false)])
        try await shoot("alerts", WidgetAlertsView(id: "alert-test"))
        Lang.override = .en
        try await shoot("alerts", WidgetAlertsView(id: "alert-test"))
        try await shoot("alert-edit", AlertEditor(widget: "alert-test", rule: AlertRule(title: "Gold", kind: .above)))
        for tab in [AppTab.chat, .studio, .library, .settings] {
            Router.shared.tab = tab
            try await shoot("tab-\(tab.rawValue)", RootView())
        }
        try await shoot("gallery", NavigationStack { ScrollView { TemplateGrid(category: .constant("صحة")) { _ in } }.background { Backdrop() } })
        try await shoot("device", NavigationStack { DeviceView() })
        try await shoot("connections", NavigationStack { ConnectionsView() })
        Router.shared.tab = .chat
    }

    private func shoot(_ name: String, _ view: some View) async throws {
        guard let shots else { return }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view.appLanguage())
        window.makeKeyAndVisible()
        for _ in 0..<30 { try await Task.sleep(for: .milliseconds(100)) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let picture = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try picture.pngData()?.write(to: shots.appendingPathComponent("screen-\(Lang.current.rawValue)-\(name).png"))
        window.isHidden = true
    }
}
