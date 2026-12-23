import XCTest
@testable import Widgety

/// يمثّل دور المزود: يرد بنفس صيغة البث الحقيقية، عشان نختبر حلقة الوكيل كاملة بدون مفتاح.
final class FakeProvider: URLProtocol {
    nonisolated(unsafe) static var replies: [(status: Int, body: String)] = []
    nonisolated(unsafe) static var delay: TimeInterval = 0
    nonisolated(unsafe) static var rewrite: (@MainActor (String) -> String)?
    nonisolated(unsafe) static var requests: [(url: String, headers: [String: String], body: JSONValue)] = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "fake.test" }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    nonisolated(unsafe) private var stopped = false
    override func stopLoading() { stopped = true }

    override func startLoading() {
        var data = Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 65536)
            while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 { data.append(buffer, count: n) }
            stream.close()
        }
        Self.requests.append((request.url?.absoluteString ?? "", request.allHTTPHeaderFields ?? [:], JSONValue.parse(data) ?? .null))
        if Self.delay > 0 { Thread.sleep(forTimeInterval: Self.delay) }
        var reply = Self.replies.isEmpty ? (status: 400, body: "{}") : Self.replies.removeFirst()
        if let rewrite = Self.rewrite { let body = reply.body; reply.body = DispatchQueue.main.sync { MainActor.assumeIsolated { rewrite(body) } } }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil,
                                       headerFields: ["Content-Type": "text/event-stream"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
final class AgentLoopTests: XCTestCase {
    private let input: JSONValue = [
        "name": "اختبار", "summary": "س", "symbol": "star", "sizes": ["small"], "hosts": [], "refreshMinutes": 60,
        "script": "function render(ctx){ return { content: { type: 'text', value: 'أهلاً', size: 30 } } }"
    ]

    private func sse(_ events: [JSONValue]) -> String { events.map { "event: x\ndata: \($0.text)\n\n" }.joined() }

    private func prepare(_ kind: APIKind, _ replies: [String]) {
        URLProtocol.registerClass(FakeProvider.self)
        FakeProvider.requests = []
        FakeProvider.replies = replies.map { (200, $0) }
        AppSettings.shared.provider = ProviderConfig(kind: kind, baseURL: "https://fake.test/v1", model: "m", effort: .auto)
        AppSettings.shared.apiKey = "k"
        ChatStore.shared.newConversation()
    }

    private func finish() async {
        for _ in 0..<200 where ChatStore.shared.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(ChatStore.shared.isRunning)
    }

    private func verifyConversation() {
        let items = ChatStore.shared.current.items
        var tools: [String] = [], texts: [String] = [], cards = 0
        for item in items {
            switch item.kind {
            case .step(let tool, _, let state): tools.append("\(tool):\(state.rawValue)")
            case .assistant(let text): texts.append(text)
            case .widget(let id): cards += 1; XCTAssertNotNil(SharedStore.shared.working(id)); SharedStore.shared.delete(id)
            case .failure(let message): XCTFail(message)
            case .user, .handoff, .reference, .connect: break
            }
        }
        XCTAssertEqual(tools, ["write_widget:done"])
        XCTAssertEqual(texts, ["تم يا صديقي"])
        XCTAssertEqual(cards, 1)
        XCTAssertEqual(FakeProvider.requests.count, 2)
    }

    func testAnthropicStream() async {
        let json = Array(input.text)
        let half = json.count / 2
        let first = sse([
            ["type": "message_start", "message": [:]],
            ["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": "", "signature": ""]],
            ["type": "content_block_delta", "index": 0, "delta": ["type": "thinking_delta", "thinking": "أفكر"]],
            ["type": "content_block_delta", "index": 0, "delta": ["type": "signature_delta", "signature": "sig"]],
            ["type": "content_block_start", "index": 1, "content_block": ["type": "tool_use", "id": "t1", "name": "write_widget", "input": [:]]],
            ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": .string(String(json[..<half]))]],
            ["type": "content_block_delta", "index": 1, "delta": ["type": "input_json_delta", "partial_json": .string(String(json[half...]))]],
            ["type": "message_delta", "delta": ["stop_reason": "tool_use"]]
        ])
        let second = sse([
            ["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]],
            ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "تم يا "]],
            ["type": "content_block_delta", "index": 0, "delta": ["type": "text_delta", "text": "صديقي"]],
            ["type": "message_delta", "delta": ["stop_reason": "end_turn"]]
        ])
        prepare(.anthropic, [first, second])
        ChatStore.shared.send("سوّ ويدجت")
        await finish()

        XCTAssertEqual(FakeProvider.requests.first?.url, "https://fake.test/v1/messages")
        let history = FakeProvider.requests.last?.body["messages"]?.arrayValue ?? []
        XCTAssertEqual(history.count, 3)
        XCTAssertEqual(history.last?.at(path: "content[0].type")?.stringValue, "tool_result")
        XCTAssertEqual(history.last?.at(path: "content[0].tool_use_id")?.stringValue, "t1")
        // التفكير وتوقيعه لازم يرجعون كما هم، والصورة لازم توصل للموديل
        XCTAssertEqual(history[1].at(path: "content[0].signature")?.stringValue, "sig")
        XCTAssertEqual(history[1].at(path: "content[1].input.symbol")?.stringValue, "star")
        let shots = history.last?.at(path: "content[0].content")?.arrayValue?.filter { $0["type"]?.stringValue == "image" }
        XCTAssertEqual(shots?.count, 2)
        verifyConversation()
    }

    func testOpenAIStream() async {
        let json = Array(input.text)
        let half = json.count / 2
        func delta(_ d: JSONValue, _ finish: JSONValue = .null) -> JSONValue { ["choices": [["index": 0, "delta": d, "finish_reason": finish]]] }
        let first = sse([
            delta(["role": "assistant", "content": .null]),
            delta(["tool_calls": [["index": 0, "id": "c1", "type": "function", "function": ["name": "write_widget", "arguments": ""]]]]),
            delta(["tool_calls": [["index": 0, "function": ["arguments": .string(String(json[..<half]))]]]]),
            delta(["tool_calls": [["index": 0, "function": ["arguments": .string(String(json[half...]))]]]]),
            delta([:], "tool_calls")
        ]) + "data: [DONE]\n\n"
        let second = sse([delta(["content": "تم يا "]), delta(["content": "صديقي"]), delta([:], "stop")]) + "data: [DONE]\n\n"
        prepare(.openAI, [first, second])
        ChatStore.shared.send("سوّ ويدجت")
        await finish()

        XCTAssertEqual(FakeProvider.requests.first?.url, "https://fake.test/v1/chat/completions")
        XCTAssertEqual(FakeProvider.requests.first?.headers["Authorization"], "Bearer k")
        let roles = FakeProvider.requests.last?.body["messages"]?.arrayValue?.compactMap { $0["role"]?.stringValue }
        XCTAssertEqual(roles, ["system", "user", "assistant", "tool", "user"])
        verifyConversation()
    }

    /// نفس صيغة باقة ChatGPT: أدوات داخل namespace، وتفكير مشفر يرجع كما هو، وصورة داخل نتيجة الأداة.
    func testChatGPTPlanStream() async {
        let call: JSONValue = ["type": "function_call", "id": "fc_1", "call_id": "c1", "name": "write_widget", "namespace": "widgety", "arguments": .string(input.text)]
        let first = sse([
            ["type": "response.created", "response": ["id": "r1"]],
            ["type": "response.output_item.done", "item": ["type": "reasoning", "id": "rs_1", "summary": [], "encrypted_content": "secret"]],
            ["type": "response.output_item.added", "item": ["type": "function_call", "name": "write_widget"]],
            ["type": "response.output_item.done", "item": call],
            ["type": "response.completed", "response": ["id": "r1"]]
        ])
        let second = sse([
            ["type": "response.output_text.delta", "delta": "تم يا "], ["type": "response.output_text.delta", "delta": "صديقي"],
            ["type": "response.output_item.done", "item": ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": "تم يا صديقي"]]]],
            ["type": "response.completed", "response": ["id": "r2"]]
        ])
        let saved = ChatGPTAuth.shared.session
        ChatGPTAuth.shared.store(.init(clientID: "c", subject: "s", email: nil, idToken: "", accessToken: "plan-token", refreshToken: "r", expiresAt: .distantFuture))
        defer { ChatGPTAuth.shared.store(saved) }
        prepare(.chatGPT, [first, second])
        ChatStore.shared.send("سوّ ويدجت")
        await finish()

        let request = FakeProvider.requests.first
        XCTAssertEqual(request?.url, "https://fake.test/v1/responses")
        XCTAssertEqual(request?.headers["Authorization"], "Bearer plan-token")
        XCTAssertEqual(request?.body["store"]?.boolValue, false)
        XCTAssertEqual(request?.body.at(path: "tools[0].type")?.stringValue, "namespace")
        for banned in ["max_output_tokens", "temperature", "previous_response_id", "metadata"] { XCTAssertNil(request?.body[banned]) }
        let list = FakeProvider.requests.last?.body["input"]?.arrayValue ?? []
        XCTAssertEqual(list.map { $0["type"]?.stringValue }, ["message", "message", "reasoning", "function_call", "function_call_output"])
        XCTAssertEqual(list[0]["role"]?.stringValue, "developer")
        XCTAssertNotNil(request?.body["prompt_cache_key"])
        XCTAssertEqual(list[2]["encrypted_content"]?.stringValue, "secret")
        XCTAssertEqual(list[3]["namespace"]?.stringValue, "widgety")
        XCTAssertEqual(list[4]["output"]?.arrayValue?.filter { $0["type"]?.stringValue == "input_image" }.count, 2)
        verifyConversation()
    }

    func testLargePlanRequestsDropOldScreenshotsFirst() {
        func image(_ tag: String) -> JSONValue { ["type": "input_image", "image_url": .string(tag + String(repeating: "x", count: 400_000))] }
        let body: JSONValue = ["input": [
            ["type": "message", "role": "user", "content": [image("photo")]],
            ["type": "function_call_output", "output": [image("old")]],
            ["type": "function_call_output", "output": [image("new")]]
        ]]
        let out = LLMClient.fitted(body, limit: 950_000)
        XCTAssertLessThanOrEqual(out.data.count, 950_000)
        XCTAssertEqual(out.at(path: "input[0].content[0].type")?.stringValue, "input_image")
        XCTAssertEqual(out.at(path: "input[1].output[0].type")?.stringValue, "input_text")
        XCTAssertEqual(out.at(path: "input[2].output[0].type")?.stringValue, "input_image")
    }

    func testSwitchingToClaudeCleansTheTranscript() {
        let message = LLMMessage(role: "assistant", content: [["type": "openai_item", "item": [:]],
                                                              ["type": "tool_use", "id": "1", "name": "n", "input": [:], "namespace": "widgety"]])
        XCTAssertEqual(LLMClient.anthropicOnly(message).content, [["type": "tool_use", "id": "1", "name": "n", "input": [:]]])
    }

    func testProviderErrorIsShown() async {
        prepare(.anthropic, [])
        FakeProvider.replies = [(401, #"{"error":{"message":"invalid x-api-key"}}"#)]
        ChatStore.shared.send("مرحبا")
        await finish()
        guard case .failure(let message)? = ChatStore.shared.current.items.last?.kind else { return XCTFail("no error row") }
        XCTAssertTrue(message.contains("invalid x-api-key"))
    }

    // MARK: 1.3

    private func call(_ id: String, _ name: String, _ input: JSONValue) -> JSONValue {
        ["type": "response.output_item.done", "item": ["type": "function_call", "id": .string("fc_" + id), "call_id": .string(id), "name": .string(name), "arguments": .string(input.text)]]
    }
    private func message(_ text: String) -> JSONValue {
        ["type": "response.output_item.done", "item": ["type": "message", "role": "assistant", "content": [["type": "output_text", "text": .string(text)]]]]
    }
    private func completed(_ input: Int = 1000, cached: Int = 600) -> JSONValue {
        ["type": "response.completed", "response": ["id": "r", "usage": ["input_tokens": .number(Double(input)), "input_tokens_details": ["cached_tokens": .number(Double(cached))], "output_tokens": 50]]]
    }
    private var steps: [String] {
        ChatStore.shared.current.items.compactMap { if case .step(let tool, _, let state) = $0.kind { return "\(tool):\(state.rawValue)" } else { return nil } }
    }
    private var failures: [String] { ChatStore.shared.current.items.compactMap { if case .failure(let text) = $0.kind { return text } else { return nil } } }
    private func removeWidgets() { Set(ChatStore.shared.current.widgetIDs).forEach { SharedStore.shared.delete($0) } }

    /// سبب حرق الباقة: كان البحث ينشال من السياق فينساه الموديل ويعيده.
    func testSearchIsRememberedAndUsageCounted() async {
        let search: JSONValue = ["type": "response.output_item.done", "item": ["type": "web_search_call", "id": "ws_1", "status": "completed", "action": ["type": "search", "query": "real madrid"]]]
        prepare(.responses, [sse([search, call("c1", "write_widget", input), completed()]), sse([message("تم"), completed(2000, cached: 1800)])])
        ChatStore.shared.send("سوّ ويدجت")
        await finish()
        let list = FakeProvider.requests.last?.body["input"]?.arrayValue ?? []
        XCTAssertEqual(list.first { $0["type"]?.stringValue == "web_search_call" }?.at(path: "action.query")?.stringValue, "real madrid")
        // نفس المفتاح ونفس البداية في كل خطوة، عشان الكاش يشتغل
        XCTAssertEqual(FakeProvider.requests[0].body["prompt_cache_key"], FakeProvider.requests[1].body["prompt_cache_key"])
        XCTAssertEqual(FakeProvider.requests[0].body.at(path: "input[0]"), FakeProvider.requests[1].body.at(path: "input[0]"))
        let stats = ChatStore.shared.current.stats?.values.first
        XCTAssertEqual(stats?.input, 3000); XCTAssertEqual(stats?.cached, 2400); XCTAssertEqual(stats?.output, 100); XCTAssertEqual(stats?.requests, 2)
        XCTAssertNotNil(stats?.ended)
        // نسي ينشر، فانتشرت المسودة السليمة لحالها
        let id = ChatStore.shared.current.widgetIDs.first ?? ""
        XCTAssertNotNil(SharedStore.shared.widget(id))
        removeWidgets()
    }

    /// موديل عنيد يكرر نفس الفحص للأبد: لازم نوقفه بعدد طلبات قليل وتطلع الويدجت منشورة.
    func testStubbornModelIsStoppedEarly() async {
        var replies = [sse([call("c0", "write_widget", input), completed()])]
        for n in 1...60 { replies.append(sse([call("c\(n)", "list_widgets", [:]), completed()])) }
        prepare(.responses, replies)
        ChatStore.shared.send("سوّ ويدجت")
        await finish()
        XCTAssertLessThanOrEqual(FakeProvider.requests.count, 16)
        XCTAssertEqual(failures, [])
        XCTAssertNotNil(SharedStore.shared.widget(ChatStore.shared.current.widgetIDs.first ?? ""))
        removeWidgets()
    }

    func testGuardLimits() {
        var g = RunGuard()
        for n in 0..<5 { XCTAssertEqual(g.check("web_search", ["query": .number(Double(n))]), .go); g.finished("web_search", ok: true, widget: nil) }
        XCTAssertFalse(g.allowsSearch)
        XCTAssertNotEqual(g.check("web_search", ["query": "x"]), .go)
        XCTAssertEqual(g.check("write_widget", ["a": 1]), .go)
        g.finished("write_widget", ok: true, widget: "w")
        XCTAssertEqual(g.ready, "w"); XCTAssertEqual(g.idle, 0)
        for n in 0..<3 { XCTAssertEqual(g.check("render_widget", ["n": .number(Double(n))]), .go) }
        XCTAssertNotEqual(g.check("render_widget", ["n": 9]), .go)
        XCTAssertEqual(g.check("publish_widget", ["id": "w"]), .go)
        // شغل طويل يتقدم فعلاً ما يوقفه شي
        var long = RunGuard()
        for n in 0..<80 { XCTAssertEqual(long.check("fetch_url", ["url": .number(Double(n))]), .go); long.finished("fetch_url", ok: true, widget: nil) }
        XCTAssertFalse(long.isStalled)
    }

    /// المستخدم يرسل تعديل والوكيل يشتغل: السياق كامل يبقى، والرسالة توصل، وما يبدأ من جديد.
    func testSteeringKeepsTheWork() async {
        prepare(.responses, [sse([call("c1", "write_widget", input), completed()]), sse([message("تم"), completed()]), sse([message("عدلته"), completed()])])
        FakeProvider.delay = 0.4
        defer { FakeProvider.delay = 0 }
        ChatStore.shared.send("سوّ ويدجت")
        for _ in 0..<200 where ChatStore.shared.current.widgetIDs.isEmpty { try? await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(ChatStore.shared.isRunning)
        ChatStore.shared.send("خله أخضر")
        XCTAssertTrue(ChatStore.shared.isRunning)
        await finish()
        let list = FakeProvider.requests.last?.body["input"]?.arrayValue ?? []
        XCTAssertTrue(list.contains { $0["type"]?.stringValue == "function_call" })
        XCTAssertTrue(list.contains { $0["role"]?.stringValue == "user" && $0.text.contains("خله أخضر") })
        XCTAssertEqual(failures, [])
        XCTAssertEqual(ChatStore.shared.current.stats?.count, 2)
        removeWidgets()
    }

    /// انقطاع أو رفض لحقل اختياري ما يوقف الشغل.
    func testOptionalFieldIsDroppedOnce() async {
        prepare(.responses, [])
        FakeProvider.replies = [(400, #"{"error":{"message":"Unknown parameter","param":"prompt_cache_key"}}"#), (200, sse([message("هلا"), completed()]))]
        ChatStore.shared.send("مرحبا")
        await finish()
        XCTAssertEqual(failures, [])
        XCTAssertNil(FakeProvider.requests.last?.body["prompt_cache_key"])
    }

    func testStepsShareOneRowAndDeleteWorks() async {
        prepare(.responses, [sse([call("c1", "write_widget", input), completed()]), sse([["type": "response.output_text.delta", "delta": "تم"], message("تم"), completed()])])
        ChatStore.shared.send("سوّ ويدجت")
        await finish()
        let rows = ChatRowModel.rows(ChatStore.shared.current)
        XCTAssertEqual(rows.count, 4)
        guard case .steps(_, let steps, let stats) = rows[1] else { return XCTFail("steps are not under the message") }
        XCTAssertEqual(steps.count, 1); XCTAssertNotNil(stats)
        removeWidgets()
        let id = ChatStore.shared.currentID
        ChatStore.shared.delete([id])
        XCTAssertFalse(ChatStore.shared.conversations.contains { $0.id == id })
        XCTAssertFalse(ChatStore.shared.conversations.isEmpty)
    }

    func testClutterIsReported() {
        func text(_ value: String) -> JSONValue { ["type": "text", "value": .string(value), "size": 14] }
        XCTAssertEqual(TreeLinter.clutter(["type": "vstack", "children": [text("ريال مدريد"), text("بعد 3 أيام")]]), [])
        XCTAssertEqual(TreeLinter.clutter(["type": "vstack", "children": [text("22 ديسمبر"), text("21:00"), text("باقي 3 أيام")]]).count, 1)
        XCTAssertEqual(TreeLinter.clutter(["type": "vstack", "children": .array((0..<7).map { text("عنصر \($0)") })]).count, 1)
    }

    // MARK: المزودين

    func testEveryProviderKeepsItsKeyAndModel() {
        let settings = AppSettings.shared, before = settings.activeID
        let id = settings.addCustom(name: "بوابتي")
        settings.saveKey("key-1")
        // تغيير الرابط بعد المفتاح ما يضيعه
        settings.provider.baseURL = "https://one.test/v1"
        settings.provider.model = "m1"
        settings.models = [ModelInfo(id: "m1", name: "M1")]
        settings.activate("OpenRouter")
        settings.saveKey("key-2")
        settings.provider.model = "m2"
        XCTAssertEqual(settings.models, [])
        settings.activate(id)
        XCTAssertEqual(settings.apiKey, "key-1"); XCTAssertEqual(settings.provider.model, "m1")
        XCTAssertEqual(settings.provider.baseURL, "https://one.test/v1"); XCTAssertEqual(settings.models.count, 1)
        settings.activate("OpenRouter")
        XCTAssertEqual(settings.apiKey, "key-2"); XCTAssertEqual(settings.provider.model, "m2")
        settings.remove(id)
        XCTAssertFalse(settings.saved.contains { $0.id == id }); XCTAssertEqual(SecretStore.apiKey(for: id), "")
        settings.saveKey("")
        settings.activate(before)
    }

    func testRemovedProviderKindDoesNotLoseTheOthers() throws {
        let good = SavedProvider(id: "a", name: "مزودي", config: ProviderConfig())
        let json = String(decoding: try JSONEncoder().encode(good), as: UTF8.self)
        let old = json.replacingOccurrences(of: "\"anthropic\"", with: "\"claudeApp\"")
        XCTAssertEqual(AppSettings.decodeProviders(Data("[\(old),\(json)]".utf8)), [good])
    }

    // MARK: قالب النادي

    func testClubTemplateKeepsTheDesign() async throws {
        let template = try XCTUnwrap(WidgetTemplate.named("club"))
        var config = try XCTUnwrap(template.configValue)
        XCTAssertEqual(ClubKits.problems(config), [])
        config["name"] = "ليفربول"; config["id"] = 364
        let other = template.filled(config)
        XCTAssertEqual(other.configValue, config)
        let mark = ";\nconst CDN"
        XCTAssertEqual(other.definition.script.components(separatedBy: mark).last, template.definition.script.components(separatedBy: mark).last)
        let tools = AgentTools(vision: false)
        let good = await tools.run("fill_template", ["template": "club", "config": config])
        XCTAssertFalse(good.isError, good.blocks[0].text)
        if let id = good.widgetID { SharedStore.shared.delete(id) }
        // نص أبيض على قميص أبيض ينرفض قبل ما ينحفظ
        var kits = config["kits"]!.arrayValue!
        kits[0]["ink"] = "#FFFFFF"
        config["kits"] = .array(kits)
        let bad = await tools.run("fill_template", ["template": "club", "config": config])
        XCTAssertTrue(bad.isError); XCTAssertTrue(bad.blocks[0].text.contains("contrast"))
    }

    func testAutoConfigIsReadableForHardShirts() {
        func shirt(_ colors: [UIColor], _ pattern: String) -> ClubKits.Kit {
            let image = UIGraphicsImageRenderer(size: CGSize(width: 38, height: 59)).image { c in
                for x in 0..<38 { colors[(x / 6) % colors.count].setFill(); c.fill(CGRect(x: x, y: 0, width: 1, height: 59)) }
            }
            return .init(file: "", palette: ClubKits.palette(image), picture: image, pattern: pattern)
        }
        let kits = [shirt([.white, .black], "stripes"), shirt([.red, .blue], "stripes"), shirt([.yellow], "")]
        let club = ClubKits(id: 1, name: "x", league: "", arabic: "س", kits: kits, opponents: [])
        XCTAssertEqual(ClubKits.problems(club.config), [])
    }

    func testWebPagesAreShortened() {
        let page = "<html><head><title>Kits</title><meta property=\"og:image\" content=\"/a.jpg\"><script>var x</script></head><body><p>Home &amp; away</p><img src=\"https://x.test/b.jpg\" alt=\"Home shirt\"></body></html>"
        let text = AgentTools.readable(page, base: URL(string: "https://x.test/p"))
        XCTAssertTrue(text.contains("Home & away")); XCTAssertFalse(text.contains("var x"))
        XCTAssertTrue(text.contains("https://x.test/a.jpg")); XCTAssertTrue(text.contains("https://x.test/b.jpg Home shirt"))
    }

    /// يشتغل في GitHub فقط، على المصادر الحقيقية. الصور تنحفظ للمراجعة.
    func testLiveClubs() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SHOTS_DIR"].map({ URL(fileURLWithPath: $0) }) else { throw XCTSkip("CI only") }
        let template = try XCTUnwrap(WidgetTemplate.named("club"))
        var log = ""
        for (n, name) in ["برشلونة", "الهلال", "النصر", "ليفربول", "Juventus", "الأهلي المصري", "Celtic", "ريال مدريد"].enumerated() {
            do {
                let club = try await ClubKits.lookup(name)
                log += "\(name): \(club.id) \(club.name) \(club.league) \(club.arabic) \(club.kits.map { "\($0.file)/\($0.pattern)" })\n  problems \(ClubKits.problems(club.config))\n"
                try club.sheet.pngData()?.write(to: folder.appendingPathComponent("k-\(n)-shirts.png"))
                let def = template.filled(club.config).definition
                for kit in 0..<club.kits.count {
                    let options = WidgetPipeline.Options(forceLoad: true, state: ["kit": .number(Double(kit))], useCache: false, single: true)
                    let loaded = await WidgetPipeline.load(def, options: options)
                    if let error = loaded.error { log += "  load \(error)\n" }
                    let key: SizeKey = kit == 0 ? .large : kit == 1 ? .medium : .small
                    let frame = try await WidgetPipeline.render(def, key: key, size: PreviewRenderer.size(key), loaded: loaded, options: options).frames[0]
                    log += "  \(key.rawValue) \(TreeLinter.check(frame, key: key))\n"
                    try PreviewRenderer.image(frame, key: key, dark: false)?.flattened().pngData()?.write(to: folder.appendingPathComponent("k-\(n)-\(kit).png"))
                }
            } catch { log += "\(name): FAILED \(error.localizedDescription)\n" }
        }
        try log.write(to: folder.appendingPathComponent("clubs.txt"), atomically: true, encoding: .utf8)
    }
}
