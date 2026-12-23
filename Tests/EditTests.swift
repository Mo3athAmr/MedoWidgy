import SwiftUI
import XCTest
@testable import Widgety

/// التعديل باللمس، حدود الطلب، الألوان، الخطوط، والمشاركة.
@MainActor
final class EditTests: XCTestCase {
    private var shots: URL? { ProcessInfo.processInfo.environment["SHOTS_DIR"].map { URL(fileURLWithPath: $0) } }

    private func widget(_ script: String, sizes: [SizeKey] = [.small]) -> WidgetDefinition {
        WidgetDefinition(id: "edit-test", name: "اختبار", summary: "", symbol: "star", sizes: sizes, hosts: [], secrets: [],
                         refreshMinutes: 60, stepMinutes: 0, script: script, updatedAt: Date())
    }

    private let plain = """
    function render(ctx) { return { background: '#102030', content: { type: 'vstack', width: 'fill', height: 'fill', children: [
      { type: 'text', id: 'title', value: 'عنوان', size: 20, weight: 'bold', color: '#FFFFFF' },
      { type: 'text', value: String(ctx.now).slice(0, 3), size: 30, color: '#FFCC00/0.8' },
      { type: 'spacer' }, { type: 'symbol', name: 'star.fill', size: 20, color: '#FFCC00' } ] } } }
    """

    func testKeysAndSummary() {
        let tree: JSONValue = ["content": ["type": "vstack", "children": [["type": "text", "id": "a", "value": "1"], ["type": "text", "id": "a", "value": "2"], ["type": "symbol", "name": "star"]]],
                               "backdrop": ["type": "canvas", "items": [["text": "x"], ["d": "M0 0"]]]]
        XCTAssertEqual(NodeKeys.all(in: NodeKeys.mark(tree)), ["c", "#a", "#a~2", "c/symbol0", "b", "b/label0", "b/shape0"])
        var edits = WidgetEdits()
        edits[.small, "#a"] = ElementEdit(dx: 4, name: "العنوان")
        XCTAssertEqual(WidgetEdits.orphans(edits, in: tree, size: .small), [])
        XCTAssertEqual(WidgetEdits.orphans(edits, in: ["content": ["type": "text"]], size: .small), ["#a"])
        XCTAssertTrue(edits.summary.contains("العنوان"))
        edits[.small, "#a"] = ElementEdit()
        XCTAssertTrue(edits.isEmpty)
    }

    func testColorsKeepAlphaAndLayout() {
        let tree: JSONValue = ["background": ["gradient": "linear", "colors": ["#abc", "#112233/0.5"]], "content": ["type": "text", "value": "#AABBCC", "color": "#AABBCC40"]]
        var edits = WidgetEdits()
        edits.colors = ["#AABBCC": "#FF0000"]
        let out = WidgetEdits.apply(edits, to: tree, size: .small)
        XCTAssertEqual(out.at(path: "background.colors[0]")?.stringValue, "#FF0000")
        XCTAssertEqual(out.at(path: "content.color")?.stringValue, "#FF000040")
        XCTAssertEqual(out.at(path: "content.value")?.stringValue, "#AABBCC")
        XCTAssertEqual(ScopeLock.colors.drift(tree, out), [])
        XCTAssertFalse(ScopeLock.fonts.drift(tree, out).isEmpty)
    }

    func testScopeDetection() {
        for text in ["غير الألوان لأزرق", "ابغى لونه اهدى", "خله أغمق شوي", "عدل الوان القالب بدون ما تغير الشكل", "طبق الوان الصورة هذي"] {
            XCTAssertEqual(ScopeLock.detect(text), .colors, text)
        }
        for text in ["غير الخط لثمانية", "ابي خط ثاني"] { XCTAssertEqual(ScopeLock.detect(text), .fonts, text) }
        for text in ["كبر الشعار وغير لونه", "فيه خطأ", "سوي ويدجت ازرق للطقس", "ضيف التاريخ", "غير اللون والخط"] {
            XCTAssertEqual(ScopeLock.detect(text), .none, text)
        }
    }

    func testAgentCannotLeaveTheRequest() async throws {
        let def = widget(plain)
        SharedStore.shared.saveDraft(def)
        defer { SharedStore.shared.delete(def.id) }
        let tools = AgentTools(vision: false, lock: .colors, target: def.id)
        let moved = await tools.run("edit_widget", ["id": .string(def.id), "edits": [["old": "size: 20, weight", "new": "size: 26, weight"]]])
        XCTAssertTrue(moved.isError)
        XCTAssertEqual(SharedStore.shared.working(def.id)?.script, plain)
        let colored = await tools.run("edit_widget", ["id": .string(def.id), "edits": [["old": "'#102030'", "new": "'#203040'"]]])
        XCTAssertFalse(colored.isError, colored.blocks[0].text)
        let mapped = await tools.run("recolor_widget", ["id": .string(def.id), "colors": [["from": "#FFCC00", "to": "#00AAFF"]]])
        XCTAssertFalse(mapped.isError, mapped.blocks[0].text)
        XCTAssertEqual(SharedStore.shared.working(def.id)?.edits?.colors, ["#FFCC00": "#00AAFF"])
        let wrong = await tools.run("recolor_widget", ["id": .string(def.id), "colors": [["from": "#010101", "to": "#00AAFF"]]])
        XCTAssertTrue(wrong.isError)
    }

    func testEditorMovesOnlyOneElement() async throws {
        let model = EditorModel(widget(plain))
        await model.load()
        let ids = model.elements.map(\.id)
        XCTAssertTrue(ids.contains("#title"))
        XCTAssertEqual(model.info("#title")?.editableText, "عنوان")
        XCTAssertNil(model.info("c/text0")?.editableText)
        model.rects = try frames(model)
        let before = model.rects
        let title = try XCTUnwrap(before["#title"])
        XCTAssertGreaterThan(title.midX, 79, "النص العربي يبدأ من اليمين")
        model.selection = "#title"
        model.beginMove()
        model.move(CGSize(width: -30, height: 12))
        model.endGesture()
        let after = try frames(model)
        let edit = model.edits[.small, "#title"]
        XCTAssertEqual(try XCTUnwrap(after["#title"]).minX - title.minX, edit.dx ?? 0, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(after["#title"]).minY - title.minY, edit.dy ?? 0, accuracy: 1)
        XCTAssertEqual(edit.dx ?? 0, -30, accuracy: 5)
        XCTAssertEqual(after["c/symbol0"], before["c/symbol0"])

        // التكبير حول الوسط وما يحرك جيرانه
        model.rects = after
        model.beginMove()
        model.resize(1.5)
        model.endGesture()
        let big = try frames(model)
        XCTAssertEqual(try XCTUnwrap(big["#title"]).midX, try XCTUnwrap(after["#title"]).midX, accuracy: 1.5)
        XCTAssertEqual(try XCTUnwrap(big["#title"]).width, try XCTUnwrap(after["#title"]).width * 1.5, accuracy: 6)
        XCTAssertEqual(big["c/symbol0"], before["c/symbol0"])

        // الحدود، ثم التراجع خطوة خطوة
        model.rects = big
        model.beginMove()
        model.move(CGSize(width: 4000, height: 4000))
        model.endGesture()
        let edge = try XCTUnwrap(try frames(model)["#title"])
        XCTAssertLessThanOrEqual(edge.maxX, model.bounds.width + 1)
        XCTAssertLessThanOrEqual(edge.maxY, model.bounds.height + 1)
        model.undo(); model.undo(); model.undo()
        XCTAssertTrue(model.edits.isEmpty)
        XCTAssertFalse(model.canUndo)
        model.redo()
        XCTAssertFalse(model.edits.isEmpty)
    }

    /// يرسم شاشة التعديل فعلاً ويقرأ مكان كل عنصر.
    private func frames(_ model: EditorModel) throws -> [String: CGRect] {
        final class Box { var rects: [String: CGRect] = [:] }
        let box = Box()
        let frame = try XCTUnwrap(model.current)
        let size = model.bounds
        let view = WidgetPreview(frame: frame, key: model.size, size: size, editing: true)
            .overlayPreferenceValue(ElementFrames.self) { anchors in
                GeometryReader { proxy in
                    Color.clear.onChange(of: anchors.mapValues { proxy[$0] }, initial: true) { _, new in box.rects = new }
                }
            }
            .environment(\.layoutDirection, .leftToRight)
        let host = UIHostingController(rootView: view.ignoresSafeArea())
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.isHidden = false
        host.view.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        window.isHidden = true
        return box.rects
    }

    func testEditsReachTheRealWidget() async throws {
        var def = widget(plain)
        var edits = WidgetEdits()
        edits[.small, "#title"] = ElementEdit(dx: 10, color: "#FF0000", text: TextSwap(from: "عنوان", to: "اسمي"))
        edits.font = "family:rounded"
        def.edits = edits
        let options = WidgetPipeline.Options(useCache: false, single: true)
        let loaded = await WidgetPipeline.load(def, options: options)
        let tree = try await WidgetPipeline.render(def, key: .small, size: CGSize(width: 158, height: 158), loaded: loaded, options: options).frames[0].tree
        XCTAssertEqual(tree.at(path: "content.children[0].value")?.stringValue, "اسمي")
        XCTAssertEqual(tree.at(path: "content.children[0].color")?.stringValue, "#FF0000")
        XCTAssertEqual(tree.at(path: "content.children[1].font")?.stringValue, "family:rounded")
    }

    func testFonts() {
        let all = FontCatalog.all
        XCTAssertTrue(all.contains { $0.id == "family:Tajawal" && $0.arabic }, all.map(\.id).joined(separator: ", "))
        XCTAssertTrue(all.contains { $0.id == "family:Futura" && !$0.arabic })
        XCTAssertNotNil(FontCatalog.font("family:Tajawal", size: 12, weight: "bold"))
        for id in FontCatalog.bestArabic.dropFirst(3) + FontCatalog.bestLatin.dropFirst(2) { XCTAssertNotNil(FontCatalog.family(id), id) }
        print("FONTS", all.map { "\($0.title) [\($0.id)] \($0.faces.count)\($0.arabic ? " ع" : "")" }.joined(separator: " | "))
    }

    func testSharing() throws {
        var def = widget(plain, sizes: [.small, .extraLarge])
        def.hosts = ["api.example.com"]
        def.edits = WidgetEdits(font: "family:serif")
        let url = try XCTUnwrap(WidgetPackage.file(def))
        let back = try WidgetPackage.read(url)
        XCTAssertNotEqual(back.widget.id, def.id)
        XCTAssertEqual(back.widget.script, def.script); XCTAssertEqual(back.widget.edits, def.edits); XCTAssertEqual(back.widget.sizes, def.sizes)
        XCTAssertThrowsError(try WidgetPackage.read(Data("{}".utf8)))
    }

    func testShirtColors() async throws {
        // قميص بقلمين وظل وخلفية بيضاء، مثل صورة متجر
        let size = CGSize(width: 240, height: 300)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill(); context.fill(CGRect(origin: .zero, size: size))
            for i in 0..<8 {
                (i % 2 == 0 ? UIColor(red: 0, green: 77 / 255, blue: 152 / 255, alpha: 1) : UIColor(red: 165 / 255, green: 0, blue: 68 / 255, alpha: 1)).setFill()
                context.fill(CGRect(x: 40 + i * 20, y: 40, width: 20, height: 220))
            }
            UIColor(white: 0, alpha: 0.25).setFill(); context.fill(CGRect(x: 40, y: 180, width: 160, height: 80))
        }
        let found = await ImageColors.analyze(image).swatches.map(\.hex)
        for want in ["#004D98", "#A50044"] {
            let near = found.contains { ClubKits.distance(ClubKits.rgb($0)!, ClubKits.rgb(want)!) < 26 }
            XCTAssertTrue(near, "\(want) in \(found)")
        }
        XCTAssertFalse(found.contains("#FFFFFF"))
    }

    private func shoot(_ name: String, _ view: some View, dark: Bool = false) async throws {
        guard let shots else { return }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = UIHostingController(rootView: view.environment(\.layoutDirection, .rightToLeft))
        window.makeKeyAndVisible()
        for _ in 0..<35 { try await Task.sleep(for: .milliseconds(100)) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let picture = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try picture.pngData()?.write(to: shots.appendingPathComponent("screen-\(name).png"))
        window.isHidden = true
    }

    func testScreens() async throws {
        guard shots != nil else { return }
        let defaults = UserDefaults.standard
        let dunes = try XCTUnwrap(WidgetTemplate.named("dunes")?.definition)
        defaults.set(false, forKey: "editor.full")
        try await shoot("editor-all", EditorView(dunes, sample: true, optionValues: [:], size: .extraLarge) { _ in })
        defaults.set("c/vstack0/hstack0/vstack0/text1", forKey: "demoSelect")
        defaults.set("c/hstack0/vstack0/text1", forKey: "demoSelect")
        try await shoot("editor-simple", EditorView(dunes, sample: true, optionValues: [:], size: .medium) { _ in })
        defaults.set(true, forKey: "editor.full")
        try await shoot("editor-full", EditorView(dunes, sample: true, optionValues: [:], size: .medium) { _ in }, dark: true)
        defaults.removeObject(forKey: "demoSelect")
        try await shoot("editor-layers", EditorView(dunes, sample: true, optionValues: [:], size: .medium) { _ in })
        defaults.set(false, forKey: "editor.full")
        let club = try XCTUnwrap(WidgetTemplate.named("club"))
        let store = ChatStore.shared
        store.newConversation()
        store.attach(club.definition, template: true)
        try await shoot("chat-template", ChatView())
        try await shoot("live-club", LivePreviewView(definition: club.definition, sample: true, values: [:]))
        try await shoot("live-prayer", LivePreviewView(definition: try XCTUnwrap(WidgetTemplate.named("prayer")?.definition), sample: true, values: [:]), dark: true)
        store.detach()
        store.draftText = "#"
        try await shoot("chat-tag", ChatView())
        store.draftText = ""
        try await shoot("template", TemplateSheet(template: club))
        try await shoot("fonts", NavigationStack { FontsView() }, dark: true)
        try await shoot("settings", SettingsView())
    }
}
