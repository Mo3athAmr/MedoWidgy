import ActivityKit
import SwiftUI
import XCTest
@testable import Widgety

/// النشاط الحي: الأحداث، الشكل في القفل والجزيرة، والتشغيل الفعلي على المحاكي.
@MainActor
final class LiveTests: XCTestCase {
    private var shots: URL? { ProcessInfo.processInfo.environment["SHOTS_DIR"].map { URL(fileURLWithPath: $0) } }
    private var templates: [WidgetTemplate] { WidgetTemplate.all.filter { $0.definition.sizes.contains(.live) } }

    private func save<V: View>(_ name: String, _ view: V) throws {
        guard let shots else { return }
        let renderer = ImageRenderer(content: view.environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "ar_SA@calendar=gregorian;numbers=latn")))
        renderer.scale = 2
        try renderer.uiImage?.pngData()?.write(to: shots.appendingPathComponent("live-\(name).png"))
    }

    private func XCTUnwrapAsync<T>(_ value: T?) async throws -> T { try XCTUnwrap(value) }

    func testEveryLiveTemplate() async throws {
        XCTAssertEqual(Set(templates.map(\.id)), ["club", "prayer", "match", "focus", "departures", "metro"])
        for template in templates {
            let def = template.definition, options = WidgetPipeline.Options(useCache: false, single: true, sample: true, optionValues: [:])
            let loaded = await WidgetPipeline.load(def, options: options)
            let plans = await WidgetPipeline.live(def, loaded: loaded, options: options, now: options.now)
            let plan = try XCTUnwrap(plans.first, def.id)
            for part in ["compactLeading", "compactTrailing", "minimal"] { XCTAssertNotNil(plan.island[part], "\(def.id) \(part)") }
            let framed = await LiveCenter.frame(def, plan, loaded, options, at: options.now)
            let frame = try XCTUnwrap(framed, def.id)
            let images = await ImageStore.load(ImageStore.urls(in: frame.island) + ImageStore.urls(in: frame.lock), hosts: def.hosts)
            let size = PreviewRenderer.size(.live)
            // المثال يمشي مع الوقت، فالشكل بعد النهاية نجيبه من حدث حقيقي
            var ended = frame.after ?? frame.lock
            if def.id == "focus" || def.id == "departures" {
                let past = Date().addingTimeInterval(-60)
                let real = WidgetPipeline.Options(state: ["start": .number(past.timeIntervalSince1970 * 1000 - 1_500_000), "end": .number(past.timeIntervalSince1970 * 1000)], useCache: false, single: true,
                                                  optionValues: ["date": .string(ISO8601DateFormatter().string(from: past))])
                let data = await WidgetPipeline.load(def, options: real)
                ended = try await XCTUnwrapAsync(try await WidgetPipeline.render(def, key: .live, size: PreviewRenderer.size(.live), loaded: data, options: real).frames.first?.tree)
                let list = await WidgetPipeline.live(def, loaded: data, options: real, now: Date())
                XCTAssertEqual(list.count, 1, def.id)
            }
            for (name, tree) in [("now", frame.lock), ("after", ended)] {
                let shown = RenderedWidget(date: options.now, tree: tree, images: images)
                let ideal = PreviewRenderer.idealSize(shown, key: .live)
                XCTAssertLessThanOrEqual(ideal.height, SizeKey.liveHeight + 1, "\(def.id) \(name) أطول من المسموح")
                let issues = TreeLinter.check(shown, key: .live).filter { !$0.contains("image did not load") }
                XCTAssertEqual(issues, [], "\(def.id) \(name)")
                try save("\(def.id)-\(name)", LiveCard(tree: tree, images: images, widgetID: "").frame(width: size.width).clipShape(.rect(cornerRadius: 24)))
            }
            try save("\(def.id)-island", IslandPreview(island: frame.island, images: images).padding(14).background(Color(white: 0.5)))
        }
    }

    /// كل مرحلة موزونة ولها جزيرة، بأول ما تنضغط المعاينة.
    func testStagesOfEveryTemplate() async throws {
        for template in templates {
            let def = template.definition
            let stages = try await WidgetPipeline.stages(def, sample: true, values: [:])
            XCTAssertGreaterThanOrEqual(stages.count, 3, def.id)
            for stage in stages {
                XCTAssertNotNil(stage.island, "\(def.id) \(stage.name)")
                XCTAssertNil(PreviewRenderer.tilt(RenderedWidget(date: Date(), tree: stage.lock, images: stage.images)), "\(def.id) \(stage.name)")
                XCTAssertEqual(TreeLinter.check(RenderedWidget(date: Date(), tree: stage.lock, images: stage.images), key: .live).filter { !$0.contains("image did not load") }, [], "\(def.id) \(stage.name)")
            }
            try save("stages-\(def.id)", LiveSheet(stages: stages))
        }
    }

    /// نفس الخطأ اللي طلع للمستخدم: اسم موسّط بعرض محدد كان ينحط على طرف مساحته.
    func testCenteredTextIsReallyCentered() throws {
        let tree: JSONValue = ["padding": 0, "align": "center", "content": ["type": "text", "value": "خيتافي", "size": 20, "align": "center", "maxWidth": 300, "color": "#FFFFFF"]]
        let size = CGSize(width: 300, height: 60)
        let renderer = ImageRenderer(content: WidgetContentView(tree: tree, images: [:], widgetID: "", key: .live).frame(width: size.width, height: size.height))
        renderer.scale = 1
        let image = try XCTUnwrap(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        pixels.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(image, in: CGRect(origin: .zero, size: size))
        }
        let columns = (0..<image.width).filter { x in (0..<image.height).contains { pixels[($0 * image.width + x) * 4 + 3] > 40 } }
        XCTAssertEqual(Double(try XCTUnwrap(columns.first) + XCTUnwrap(columns.last)) / 2, 150, accuracy: 4)
    }

    private let kit = """
    const C = { ink: '#FFFFFF', sub: '#C9D6DD', accent: '#5BE584', onAccent: '#10222B' };
    function load(ctx) { return { clicks: 1240, was: 980 }; }
    function sample(ctx) { return load(ctx); }
    function live(ctx) { const v = ctx.state.v || 0; return [{ key: 'k' + v, start: ctx.now - 60000, end: ctx.now + 600000, title: 'x', line: 'y', ...liveKit.island({ tint: C.accent, a: { icon: 'airplane', name: 'الرياض', value: 'RUH' }, b: { icon: 'mappin', name: 'جدة', value: { timer: ctx.now + 900000 } }, main: { a: 2, b: 1 }, under: { timer: ctx.now - 3700000, hours: false }, compare: [{ name: 'الاستحواذ', a: 58, b: 42, unit: '%' }] }) }]; }
    function scenes(ctx) { return [0, 1, 2, 3].map(v => ({ name: 'شكل ' + v, state: { v } })); }
    function render(ctx) {
      const v = ctx.state.v || 0, base = { background: '#10222B', padding: 0 };
      if (v === 0) return { ...base, content: liveKit.versus(ctx, { a: { icon: 'shield.fill', name: 'ريال مدريد' }, b: { icon: 'shield', name: 'خيتافي' }, top: 'الدوري الإسباني', main: '6:15 م', under: '3 يناير', foot: 'ملعب البرنابيو', button: { action: 'refresh' }, colors: C }) };
      if (v === 1) return { ...base, content: liveKit.versus(ctx, { a: { icon: 'shield.fill', name: 'ريال مدريد' }, b: { icon: 'shield', name: 'خيتافي' }, main: { a: 2, b: 1 }, under: { timer: ctx.now - 3700000, hours: false }, compare: [{ name: 'الاستحواذ', a: 58, b: 42, unit: '%' }, { name: 'التسديدات', a: 11, b: 7 }], colors: C }) };
      if (v === 2) return { ...base, content: liveKit.timer(ctx, { icon: 'shippingbox.fill', title: 'طلبك بالطريق', note: 'المندوب قريب', main: { timer: ctx.now + 840000 }, from: ctx.now - 600000, to: ctx.now + 840000, foot: 'يوصل 8:40 م', button: { action: 'close', text: 'تم' }, colors: C }) };
      return { ...base, content: liveKit.metrics(ctx, { icon: 'cursorarrow.click', title: 'نقرات اليوم', main: fmt.number(ctx.data.clicks), change: '+26%', items: [{ name: 'الظهور', value: '18.2K' }, { name: 'الترتيب', value: '7.4' }, { name: 'النسبة', value: '6.8%' }], button: { action: 'refresh' }, colors: C }) };
    }
    """

    func testReadyLayoutsAndAgentReport() async throws {
        let tools = AgentTools(vision: true)
        let made = await tools.run("write_widget", ["name": "ك", "summary": "", "symbol": "star", "sizes": ["live"], "hosts": [], "refreshMinutes": 60, "script": .string(kit)])
        let id = try XCTUnwrap(made.widgetID)
        defer { SharedStore.shared.delete(id) }
        let text = made.blocks[0]["text"]?.stringValue ?? ""
        for n in 0...3 { XCTAssertTrue(text.contains("live stage \"شكل \(n)\": ok"), text) }
        try save("stages-kit", LiveSheet(stages: try await WidgetPipeline.stages(XCTUnwrap(SharedStore.shared.working(id)))))
        // بدون مراحل، أو نازل لتحت: لازم ينقال للمساعد
        let bad = await tools.run("write_widget", ["name": "ك", "summary": "", "symbol": "star", "sizes": ["live"], "hosts": [], "refreshMinutes": 60,
                                                   "script": "function live(ctx) { return []; }\nfunction render(ctx) { return { background: '#000000', content: ui.v([ui.gap(), ui.text('نازل', 20, { color: 'white' })], { height: 'fill' }) }; }"])
        let report = bad.blocks[0]["text"]?.stringValue ?? ""
        XCTAssertTrue(report.contains("scenes(ctx) is missing"), report)
        XCTAssertTrue(report.contains("too low"), report)
        if let other = bad.widgetID { SharedStore.shared.delete(other) }
    }

    /// ويدجت نادي قديم: المساعد ما يخترع نشاط حي، والتطبيق يعرض تحديثه من القالب.
    func testClubWidgetTakesTheTemplateDesign() async throws {
        let template = try XCTUnwrap(WidgetTemplate.named("club"))
        var old = template.definition
        old.id = "club-old-" + WidgetDefinition.newID()
        old.name = "ريال مدريد"
        old.sizes = [.small, .medium, .large]
        old.script = old.script.replacingOccurrences(of: "function scenes(", with: "function oldScenes(")
        old.edits = WidgetEdits()
        old.edits?.colors = ["#FDFBF8": "#FFFFFF"]
        SharedStore.shared.publish(old)
        defer { SharedStore.shared.delete(old.id) }
        let refused = await AgentTools(vision: false).run("edit_widget", ["id": .string(old.id), "sizes": ["small", "medium", "large", "live"], "edits": [["old": "function oldScenes(", "new": "function mine("]]])
        XCTAssertTrue(refused.isError)
        XCTAssertTrue(refused.blocks[0]["text"]?.stringValue?.contains("fill_template") ?? false)
        XCTAssertNil(SharedStore.shared.draft(old.id))
        var copy = old
        copy.id = "x1y2z3"
        let latest = try XCTUnwrap(WidgetTemplate.update(for: copy))
        XCTAssertEqual(latest.id, copy.id)
        XCTAssertEqual(latest.name, "ريال مدريد")
        XCTAssertEqual(latest.edits, old.edits)
        XCTAssertTrue(latest.sizes.contains(.live) && WidgetPipeline.hasScenes(latest))
        XCTAssertNil(WidgetTemplate.update(for: latest))
    }

    func testRehearsalRunsAndDisappears() async throws {
        let center = LiveCenter.shared
        try XCTSkipUnless(center.isAllowed, "النشاط الحي مقفل في هذا المحاكي")
        let def = try XCTUnwrap(WidgetTemplate.named("focus")?.definition)
        let stages = try await WidgetPipeline.stages(def, sample: true, values: [:])
        func mine() -> Activity<LiveAttributes>? { Activity<LiveAttributes>.activities.first { $0.attributes.widgetID == LiveCenter.trial + "focus" && $0.activityState == .active } }
        let run = Task { await center.rehearse(def, stages, every: 1) }
        try await Task.sleep(for: .milliseconds(600))
        let first = try XCTUnwrap(mine()).content.state.revision
        await center.syncAll()
        XCTAssertNotNil(mine(), "المزامنة ما توقف التجربة")
        try await Task.sleep(for: .milliseconds(1300))
        XCTAssertNotEqual(mine()?.content.state.revision, first)
        let problem = await run.value
        XCTAssertNil(problem)
        try await Task.sleep(for: .seconds(1))
        XCTAssertNil(mine())
    }

    func testColorEditsReachTheIsland() async throws {
        var def = try XCTUnwrap(WidgetTemplate.named("departures")?.definition)
        def.edits = WidgetEdits()
        def.edits?.colors = ["#FFC62E": "#00C2A8"]
        let options = WidgetPipeline.Options(useCache: false, single: true, sample: true, optionValues: [:])
        let loaded = await WidgetPipeline.load(def, options: options)
        let plans = await WidgetPipeline.live(def, loaded: loaded, options: options, now: options.now)
        let text = try XCTUnwrap(plans.first).island.text
        XCTAssertTrue(text.contains("#00C2A8"))
        XCTAssertFalse(text.contains("#FFC62E"))
    }

    /// يبدأ فعلاً، ويُجدول حدث قادم، ويختفي إذا انطفى.
    func testStartsSchedulesAndStops() async throws {
        let center = LiveCenter.shared
        try XCTSkipUnless(center.isAllowed, "النشاط الحي مقفل في هذا المحاكي")
        let store = SharedStore.shared
        var def = try XCTUnwrap(WidgetTemplate.named("focus")?.definition)
        def.id = "live-test-" + WidgetDefinition.newID()
        def.script = """
        function live(ctx) { const m = 60000, base = ctx.state.base || ctx.now; const one = (key, start, end) => ({ key, start, end, title: key, line: 'x', compactLeading: ui.text('a', 12), compactTrailing: ui.text('b', 12), minimal: ui.text('c', 12), expanded: { center: ui.text('d', 14) } }); return ctx.state.off ? [] : [one('now', base - m, base + 30 * m), one('later', base + 120 * m, base + 180 * m)]; }
        function render(ctx) { return { background: '#000000', content: ui.text(ctx.state.word || 'بداية', 20, { color: 'white' }) }; }
        """
        store.publish(def)
        let base = JSONValue.number((Date().timeIntervalSince1970 * 1000).rounded())
        store.setState(def.id, ["base": base])
        store.setLive(def.id, true)
        func mine() -> [Activity<LiveAttributes>] { Activity<LiveAttributes>.activities.filter { $0.attributes.widgetID == def.id && $0.activityState != .ended && $0.activityState != .dismissed } }
        await center.sync(def.id, force: true)
        XCTAssertEqual(Set(mine().map(\.attributes.key)), ["now", "later"], center.status[def.id] ?? "")
        XCTAssertEqual(mine().first { $0.attributes.key == "later" }?.activityState, .pending)
        let first = try XCTUnwrap(mine().first { $0.attributes.key == "now" }).content.state.revision
        XCTAssertNotNil(store.liveFrame(first))
        store.setState(def.id, ["base": base, "word": "تغير"])
        await center.sync(def.id, force: true)
        try await Task.sleep(for: .seconds(1))
        XCTAssertNotEqual(mine().first { $0.attributes.key == "now" }?.content.state.revision, first)
        XCTAssertEqual(mine().count, 2, "ما يتكرر")
        // طفّاه وشغّله: يرجع عادي
        center.set(def.id, false)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(mine().count, 0)
        store.setLive(def.id, true)
        await center.sync(def.id, force: true)
        XCTAssertEqual(mine().count, 2, center.status[def.id] ?? "")
        store.setState(def.id, ["off": true])
        await center.sync(def.id, force: true)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(mine().count, 0)
        store.delete(def.id)
    }
}
