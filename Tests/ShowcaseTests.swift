import SwiftUI
import XCTest
@testable import Widgety

/// صور صفحة المشروع. ما يشتغل إلا إذا SHOWCASE_DIR موجود: PNG عالي الجودة وPDF متجهات (يتحول SVG)، وشاشات التطبيق.
/// شعارات الأندية والدوريات ما تدخل الصور المنشورة، ومكانها درع بسيط باسم الفريق المختصر.
@MainActor
final class ShowcaseTests: XCTestCase {
    private var folder: URL? { ProcessInfo.processInfo.environment["SHOWCASE_DIR"].map { URL(fileURLWithPath: $0) } }

    override func tearDown() { Lang.override = .ar }

    private func save(_ name: String, _ view: some View, size: CGSize? = nil, scale: CGFloat = 4, vector: Bool = false) throws {
        guard let folder else { return }
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        renderer.isOpaque = false
        try renderer.uiImage?.pngData()?.write(to: folder.appendingPathComponent(name + ".png"))
        guard vector else { return }
        renderer.render { size, draw in
            var box = CGRect(origin: .zero, size: size)
            guard let pdf = CGContext(folder.appendingPathComponent(name + ".pdf") as CFURL, mediaBox: &box, nil) else { return }
            pdf.beginPDFPage(nil); draw(pdf); pdf.endPDFPage(); pdf.closePDF()
        }
    }

    // MARK: دروع بديلة

    private static let teams: [String: (String, String, String)] = [
        "86": ("RMA", "#FFFFFF", "#B9923A"), "83": ("BAR", "#A50044", "#004D98"), "2922": ("GET", "#1F5FBF", "#0F3F8C"), "1538": ("LEV", "#9B1B3A", "#17468F"),
        "94": ("VAL", "#F28C1E", "#22252B"), "132": ("BAY", "#D3122E", "#A00E22"), "89": ("RSO", "#1D6FC4", "#FFFFFF"), "244": ("BET", "#12894B", "#FFFFFF"), "93": ("ATH", "#D3122E", "#FFFFFF"), "929": ("HIL", "#1D4FA3", "#FFFFFF"), "817": ("NAS", "#F2C500", "#1D4FA3"), "2276": ("ITT", "#F2B705", "#1B1B1F"), "8346": ("AHL", "#0B7A4B", "#FFFFFF"), "1068": ("ATM", "#C8202F", "#25407F")]

    private func neutral(_ images: ImageMap) -> ImageMap {
        var out = images
        for url in images.keys where url.contains("espncdn.com") {
            let id = (url as NSString).lastPathComponent.replacingOccurrences(of: ".png", with: "")
            let view: AnyView = url.contains("leaguelogos") ? AnyView(Image(systemName: "trophy.fill").font(.system(size: 250)).foregroundStyle(Color(red: 0.85, green: 0.62, blue: 0.2)).frame(width: 400, height: 400))
                : AnyView(Badge(team: Self.teams[id] ?? Self.fallback(id)).frame(width: 400, height: 400))
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            out[url] = renderer.uiImage
        }
        return out
    }

    private static func fallback(_ id: String) -> (String, String, String) {
        let colors = ["#1F5FBF", "#B3202C", "#12894B", "#5B2A86", "#C9701A", "#22252B", "#0E7C86"]
        let n = id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return (String(id.prefix(3)).uppercased(), colors[n % colors.count], colors[(n + 3) % colors.count])
    }

    private struct Badge: View {
        let team: (String, String, String)
        var body: some View {
            let left = Color(uiColor: .init(hexText: team.1)), right = Color(uiColor: .init(hexText: team.2))
            ZStack {
                Shield().fill(LinearGradient(stops: [.init(color: left, location: 0.5), .init(color: right, location: 0.5)], startPoint: .leading, endPoint: .trailing))
                Shield().stroke(Color(white: 0.12), lineWidth: 14)
                Text(verbatim: team.0).font(.system(size: 104, weight: .heavy)).fontWidth(.condensed).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 4).background(Color(white: 0.12), in: .rect(cornerRadius: 18))
            }
            .padding(24)
        }
    }

    private struct Shield: Shape {
        func path(in r: CGRect) -> Path {
            Path { p in
                p.move(to: CGPoint(x: r.minX + r.width * 0.08, y: r.minY + r.height * 0.05))
                p.addLine(to: CGPoint(x: r.maxX - r.width * 0.08, y: r.minY + r.height * 0.05))
                p.addLine(to: CGPoint(x: r.maxX - r.width * 0.08, y: r.minY + r.height * 0.52))
                p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.maxX - r.width * 0.1, y: r.minY + r.height * 0.86))
                p.addQuadCurve(to: CGPoint(x: r.minX + r.width * 0.08, y: r.minY + r.height * 0.52), control: CGPoint(x: r.minX + r.width * 0.1, y: r.minY + r.height * 0.86))
                p.closeSubpath()
            }
        }
    }

    // MARK: القوالب

    private func shoot(_ template: WidgetTemplate, _ prefix: String, state: JSONValue = [:], swap: [(String, String)] = [], vector: Bool = false, only: [SizeKey]? = nil) async throws {
        let def = template.definition
        let options = WidgetPipeline.Options(state: state, useCache: false, single: true, sample: true, optionValues: [:])
        var loaded = await WidgetPipeline.load(def, options: options)
        if !swap.isEmpty, let data = JSONValue.parse(swap.reduce(loaded.data.text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }) { loaded.data = data }
        for key in only ?? def.sizes where key != .live {
            let size = PreviewRenderer.size(key)
            var frame = try await WidgetPipeline.render(def, key: key, size: size, loaded: loaded, options: options).frames[0]
            frame.images = neutral(frame.images)
            try save("\(prefix)-\(key.rawValue)", WidgetPreview(frame: frame, key: key, size: size).environment(\.colorScheme, .light), vector: vector)
        }
    }

    func testTemplates() async throws {
        guard folder != nil else { throw XCTSkip("showcase only") }
        let picks: Set = ["moon", "dunes", "prayer", "coin", "plant", "word", "salary", "gazette", "github", "lanes", "beads", "station", "clocks", "boarding", "postcard", "suitcase", "focus", "sadu", "channel", "shelf", "pad", "steps", "stamp", "gmail", "banknote"]
        for english in [true, false] {
            Lang.override = english ? .en : .ar
            for template in WidgetTemplate.list(english: english) where english || picks.contains(template.id) {
                try await shoot(template, "\(english ? "en" : "ar")-\(template.id)", vector: picks.contains(template.id))
            }
        }
    }

    /// ‎clubs.json بجانب المجلد: [{ "file": "rma", "config": {…}, "swap": [["من","إلى"]] }]
    func testClubs() async throws {
        guard let folder else { throw XCTSkip("showcase only") }
        guard let text = try? String(contentsOf: folder.deletingLastPathComponent().appendingPathComponent("clubs.json"), encoding: .utf8), let clubs = JSONValue.parse(text)?.arrayValue else { throw XCTSkip("no clubs.json") }
        for english in [true, false] {
            Lang.override = english ? .en : .ar
            let code = english ? "en" : "ar", base = try XCTUnwrap(WidgetTemplate.list(english: english).first { $0.id == "club" })
            for club in clubs {
                guard let file = club["file"]?.stringValue, let config = club["config"]?[code] else { continue }
                XCTAssertEqual(ClubKits.problems(config), [], file)
                let template = base.filled(config), swap = (club["swap"]?[code]?.arrayValue ?? []).compactMap { pair in pair.arrayValue.map { ($0[0].stringValue ?? "", $0[1].stringValue ?? "") } }
                for kit in 0..<(config["kits"]?.arrayValue?.count ?? 0) {
                    try await shoot(template, "\(code)-\(file)-\(kit + 1)", state: ["kit": .number(Double(kit))], swap: swap, vector: true)
                }
                let kits = config["kits"]?.arrayValue ?? []
                for kit in kits.indices {
                    var turned = config
                    turned["kits"] = .array(Array(kits[kit...] + kits[..<kit]))
                    var staged = base.filled(turned).definition
                    for pair in club["script"]?[code]?.arrayValue ?? [] { staged.script = staged.script.replacingOccurrences(of: pair.arrayValue?[0].stringValue ?? "", with: pair.arrayValue?[1].stringValue ?? "") }
                    try await live(staged, "\(code)-\(file)-\(kit + 1)", vector: true)
                }
            }
        }
    }

    // MARK: النشاط الحي

    private func live(_ def: WidgetDefinition, _ prefix: String, vector: Bool = false) async throws {
        for stage in try await WidgetPipeline.stages(def, sample: true, values: [:]) {
            let images = neutral(stage.images), n = stage.id + 1
            try save("\(prefix)-live-\(n)", LiveCard(tree: stage.lock, images: images, widgetID: "").frame(width: PreviewRenderer.size(.live).width).clipShape(.rect(cornerRadius: 24, style: .continuous)).appLanguage(), vector: vector)
            guard let island = stage.island else { continue }
            try save("\(prefix)-island-\(n)", IslandPreview.Expanded(island: island, images: images).appLanguage(), vector: vector)
            try save("\(prefix)-pill-\(n)", IslandPreview.Compact(island: island, images: images).appLanguage(), vector: vector)
        }
    }

    func testLive() async throws {
        guard folder != nil else { throw XCTSkip("showcase only") }
        for english in [true, false] {
            Lang.override = english ? .en : .ar
            for template in WidgetTemplate.list(english: english) where ["prayer", "focus", "departures", "metro"].contains(template.id) {
                try await live(template.definition, "\(english ? "en" : "ar")-\(template.id)", vector: true)
            }
        }
    }

    // MARK: شاشات التطبيق

    private func screen(_ name: String, _ view: some View, dark: Bool = false, scroll: CGFloat = 0) async throws {
        guard let folder else { return }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = UIHostingController(rootView: view.appLanguage())
        window.makeKeyAndVisible()
        for _ in 0..<35 { try await Task.sleep(for: .milliseconds(100)) }
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        for _ in 0..<8 { try await Task.sleep(for: .milliseconds(100)) }
        if scroll > 0 {
            func find(_ view: UIView) -> UIScrollView? { if let list = view as? UIScrollView, list.contentSize.height > list.bounds.height + 100 { return list }; return view.subviews.lazy.compactMap(find).first }
            find(window)?.setContentOffset(CGPoint(x: 0, y: scroll), animated: false)
            for _ in 0..<8 { try await Task.sleep(for: .milliseconds(100)) }
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        try UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }.pngData()?.write(to: folder.appendingPathComponent("screen-\(name).png"))
        window.isHidden = true
    }

    func testScreens() async throws {
        guard folder != nil else { throw XCTSkip("showcase only") }
        let store = SharedStore.shared, chat = ChatStore.shared, center = ConnectionCenter.shared, defaults = UserDefaults.standard
        let device = DeviceCenter.shared, model = AppSettings.shared.activeID
        defer { device.change { $0 = DeviceSettings() }; AppSettings.shared.activate(model) }
        for english in [true, false] {
            Lang.override = english ? .en : .ar
            store.widgets().forEach { store.delete($0.id) }
            let code = english ? "en" : "ar", templates = WidgetTemplate.list(english: english)
            func template(_ id: String) throws -> WidgetDefinition { try XCTUnwrap(templates.first { $0.id == id }?.definition) }
            var made: [String] = []
            for id in ["dunes", "plant", "gold", "clocks", "moon", "gazette"] {
                var def = try template(id); def.id = "show-" + id
                store.publish(def); made.append(def.id)
            }
            defer { made.forEach { store.delete($0) } }
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US_POSIX"); day.dateFormat = "yyyy-MM-dd"
            store.setState("show-plant", ["last": .string(day.string(from: Date())), "at": .number(Date().timeIntervalSince1970 * 1000), "days": 9])
            AppSettings.shared.activate(ProviderConfig.presets[0].name)
            AppSettings.shared.provider = ProviderConfig.presets[0].config
            AppSettings.shared.activate("Claude API")
            device.change { $0.enabled = ["health", "calendar", "location"]; $0.healthBlocked = false }
            Router.shared.tab = .chat
            chat.newConversation()
            try await screen("\(code)-home", RootView())
            try await screen("\(code)-home-dark", RootView(), dark: true)
            let user = ChatItem(kind: .user(text: english ? "A plant that grows every time I water it, with a check button" : "نبتة تكبر كل ما سقيتها، وفيها زر صح", images: []))
            let steps = [("write_widget", ""), ("render_widget", english ? "Every size" : "كل المقاسات"), ("edit_widget", ""), ("publish_widget", "")].map { ChatItem(kind: .step(tool: $0.0, note: $0.1, state: .done)) }
            var talk = Conversation(title: english ? "Plant" : "نبتتي")
            talk.items = [user] + steps + [ChatItem(kind: .widget("show-plant")), ChatItem(kind: .assistant(english ? "Done. Tap the check after you water it. It flowers after nine days in a row." : "جاهزة. اضغط الصح بعد ما تسقيها، وتزهر بعد تسعة أيام متواصلة."))]
            talk.stats = [user.id.uuidString: RunStats(started: Date(timeIntervalSinceNow: -96), ended: Date(), input: 86_000, cached: 71_000, output: 5_400, requests: 5)]
            chat.show(talk)
            try await screen("\(code)-chat", RootView())
            chat.newConversation()
            Router.shared.tab = .library
            try await screen("\(code)-library", RootView())
            try await screen("\(code)-library-dark", RootView(), dark: true)
            Router.shared.tab = .studio
            try await screen("\(code)-studio", RootView())
            Router.shared.tab = .settings
            try await screen("\(code)-settings", RootView())
            try await screen("\(code)-language", RootView(), scroll: 820)
            Router.shared.tab = .chat
            try await screen("\(code)-gallery", NavigationStack { ScrollView { TemplateGrid(category: .constant("طبيعة")) { _ in } }.background { Backdrop() } })
            store.setAlerts("show-gold", english ? [AlertRule(title: "Gold passed 400", kind: .above, path: "gram", value: "400"), AlertRule(title: "Price changed", kind: .change, path: "gram"), AlertRule(title: "Update failed", kind: .failed, on: false)]
                : [AlertRule(title: "الذهب تعدى 400", kind: .above, path: "gram", value: "400"), AlertRule(title: "تغير السعر", kind: .change, path: "gram"), AlertRule(title: "تعطل التحديث", kind: .failed, on: false)])
            try await screen("\(code)-alerts", WidgetAlertsView(id: "show-gold"))
            defaults.set(true, forKey: "editor.full")
            defaults.set("c/hstack0/vstack0/text1", forKey: "demoSelect")
            try await screen("\(code)-editor", EditorView(try template("dunes"), sample: true, optionValues: [:], size: .medium) { _ in })
            defaults.removeObject(forKey: "demoSelect")
            defaults.set(false, forKey: "editor.full")
            try await screen("\(code)-live", LivePreviewView(definition: try template("prayer"), sample: true, values: [:]))
            _ = try? await center.add(.init(name: "DeepWiki", url: "https://mcp.deepwiki.com/mcp"))
            _ = try? await center.add(.init(name: "BBC", url: "https://feeds.bbci.co.uk/news/rss.xml"))
            try await screen("\(code)-connections", NavigationStack { ConnectionsView() })
            try await screen("\(code)-connect", AddConnectionView())
            try await screen("\(code)-device", NavigationStack { DeviceView() })
        }
    }
}

private extension UIColor {
    convenience init(hexText: String) {
        let n = Int(hexText.dropFirst(), radix: 16) ?? 0
        self.init(red: CGFloat(n >> 16 & 255) / 255, green: CGFloat(n >> 8 & 255) / 255, blue: CGFloat(n & 255) / 255, alpha: 1)
    }
}
