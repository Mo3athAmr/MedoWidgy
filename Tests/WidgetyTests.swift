import SwiftUI
import XCTest
@testable import Widgety

/// تشغّل نفس مسار الوكيل: سكربت، رسم، فحص، صورة. الصور تنكتب في SHOTS_DIR إذا كان موجود.
@MainActor
final class WidgetyTests: XCTestCase {
    private var shots: URL? { ProcessInfo.processInfo.environment["SHOTS_DIR"].map { URL(fileURLWithPath: $0) } }

    func testTemplatesRenderCleanly() async throws {
        XCTAssertEqual(WidgetTemplate.all.count, 71)
        for def in WidgetTemplate.all.map(\.definition) {
            let options = WidgetPipeline.Options(state: [:], useCache: false, single: true, sample: true, optionValues: [:])
            var loaded = await WidgetPipeline.load(def, options: options)
            XCTAssertNil(loaded.error, def.id)
            for empty in [false, true] {
                if empty { loaded.data = .null }
                for key in def.sizes {
                    let size = PreviewRenderer.size(key)
                    let result = try await WidgetPipeline.render(def, key: key, size: size, loaded: loaded, options: options)
                    let frame = try XCTUnwrap(result.frames.first)
                    XCTAssertEqual(TreeLinter.check(frame, key: key), [], "\(def.id) \(key.rawValue)")
                    let ideal = PreviewRenderer.idealSize(frame, key: key)
                    XCTAssertLessThanOrEqual(ideal.height, size.height + 2, "\(def.id) \(key.rawValue) too tall")
                    XCTAssertLessThanOrEqual(ideal.width, size.width + 2, "\(def.id) \(key.rawValue) too wide")
                    let image = try XCTUnwrap(PreviewRenderer.image(frame, key: key, dark: false))
                    if let shots, !empty { try image.flattened().pngData()?.write(to: shots.appendingPathComponent("t-\(def.id)-\(key.rawValue).png")) }
                }
            }
        }
    }

    func testOptionsChangeTheWidget() async throws {
        let def = try XCTUnwrap(WidgetTemplate.named("departures")?.definition)
        let options = WidgetPipeline.Options(useCache: false, single: true, optionValues: ["to": "طوكيو"])
        let loaded = await WidgetPipeline.load(def, options: options)
        let result = try await WidgetPipeline.render(def, key: .small, size: CGSize(width: 158, height: 158), loaded: loaded, options: options)
        XCTAssertTrue(result.frames[0].tree.text.contains("طوكيو"))
    }

    func testSVGPaths() {
        XCTAssertEqual(SVGPath.parse("M0 0h10v10H0z").boundingRect, CGRect(x: 0, y: 0, width: 10, height: 10))
        let circle = SVGPath.parse("M-5 0A5 5 0 1 1 5 0A5 5 0 1 1 -5 0Z").boundingRect
        XCTAssertEqual(circle.minX, -5, accuracy: 0.05); XCTAssertEqual(circle.maxY, 5, accuracy: 0.05)
        XCTAssertEqual(SVGPath.parse("M1,1 2,2-3-3").boundingRect, CGRect(x: -3, y: -3, width: 5, height: 5))
        XCTAssertEqual(SVGPath.parse("m1 1c0 0 1.5.5 2 2").currentPoint, CGPoint(x: 3, y: 3))
    }

    func testAgentToolsRoundTrip() async throws {
        let tools = AgentTools(vision: true)
        let bad = await tools.run("write_widget", ["name": "t", "summary": "", "symbol": "star", "sizes": ["small"], "hosts": [], "refreshMinutes": 60, "script": "function render(ctx){ return { content: { type:'vstack', children: Array.from({length:30},(_, i)=>({type:'text',value:'سطر '+i,size:16})) } } }"])
        XCTAssertFalse(bad.isError)
        XCTAssertTrue(bad.blocks[0]["text"]?.stringValue?.contains("OVERFLOW") ?? false, bad.blocks[0].text)
        XCTAssertEqual(bad.blocks.filter { $0["type"]?.stringValue == "image" }.count, 2)
        let id = try XCTUnwrap(bad.widgetID)
        let fixed = await tools.run("edit_widget", ["id": .string(id), "edits": [["old": "length:30", "new": "length:3"]]])
        XCTAssertTrue(fixed.blocks[0]["text"]?.stringValue?.contains("fits") ?? false, fixed.blocks[0].text)
        let broken = await tools.run("edit_widget", ["id": .string(id), "edits": [["old": "return {", "new": "return missing.x + {"]]])
        XCTAssertTrue(broken.isError)
        let published = await tools.run("publish_widget", ["id": .string(id)])
        XCTAssertFalse(published.isError)
        XCTAssertNotNil(SharedStore.shared.widget(id))
        SharedStore.shared.delete(id)
    }

    func testActionsAndState() async {
        guard let water = WidgetTemplate.named("water")?.definition else { return XCTFail("template") }
        SharedStore.shared.publish(water)
        SharedStore.shared.setState("water", [:])
        await WidgetPipeline.perform(widgetID: "water", action: "add", payload: "null")
        await WidgetPipeline.perform(widgetID: "water", action: "add", payload: "null")
        XCTAssertEqual(SharedStore.shared.state("water")["cups"]?.intValue, 2)
        SharedStore.shared.setState("water", [:])
    }

    func testNetworkIsLimitedToDeclaredHosts() async {
        guard var def = WidgetTemplate.named("dunes")?.definition else { return XCTFail("template") }
        def.hosts = ["example.org"]
        let loaded = await WidgetPipeline.load(def, options: .init(useCache: false))
        XCTAssertTrue(loaded.error?.contains("hosts list") ?? false, loaded.error ?? "nil")
    }

    func testEndpoints() {
        func url(_ base: String) -> String { ProviderConfig(kind: .openAI, baseURL: base, model: "m").endpoint("models")?.absoluteString ?? "" }
        XCTAssertEqual(url("https://api.anthropic.com"), "https://api.anthropic.com/v1/models")
        XCTAssertEqual(url("https://api.openai.com/v1/"), "https://api.openai.com/v1/models")
        XCTAssertEqual(url("https://x.ai/v1/chat/completions"), "https://x.ai/v1/models")
        XCTAssertEqual(url("https://generativelanguage.googleapis.com/v1beta/openai"), "https://generativelanguage.googleapis.com/v1beta/openai/models")
    }
}
