import SwiftUI
import XCTest
@testable import Widgety

/// ربط الخدمات مباشرة: MCP بإصداريه، و API، وروابط البيانات، والحماية.
@MainActor
final class ConnectionTests: XCTestCase {
    private var shots: URL? { ProcessInfo.processInfo.environment["SHOTS_DIR"].map { URL(fileURLWithPath: $0) } }

    override func tearDown() async throws {
        DirectHTTP.stub = nil
        for link in ConnectionCenter.shared.links { ConnectionCenter.shared.remove(link.slug) }
        await MCPSessions.shared.clear()
    }

    private nonisolated static func reply(_ json: JSONValue, _ status: Int = 200, _ headers: [String: String] = ["Content-Type": "application/json"]) -> WebReply { WebReply(status: status, headers: headers, data: json.data) }
    private nonisolated static func body(_ request: URLRequest) -> JSONValue { request.httpBody.flatMap { JSONValue.parse($0) } ?? [:] }
    private nonisolated static let tools: JSONValue = ["tools": [
        ["name": "listTasks", "description": "Tasks", "inputSchema": ["type": "object", "properties": ["region": ["type": "string", "x-mcp-header": "Region"], "limit": ["type": "integer"]]]],
        ["name": "wipe", "annotations": ["readOnlyHint": true, "destructiveHint": true], "inputSchema": ["type": "object"]],
        ["name": "ask", "inputSchema": ["type": "object"]],
        ["name": "broken", "annotations": ["readOnlyHint": true], "inputSchema": ["type": "object", "properties": ["a": ["type": "number", "x-mcp-header": "A"]]]]]]

    // MARK: MCP

    func testModernServer() async throws {
        let seen = Seen()
        DirectHTTP.stub = { request in
            let body = Self.body(request)
            seen.add(request)
            guard request.value(forHTTPHeaderField: "MCP-Protocol-Version") == "2026-07-28", body["params"]?["_meta"]?["io.modelcontextprotocol/protocolVersion"] == "2026-07-28" else { return Self.reply(["jsonrpc": "2.0", "error": ["code": -32020, "message": "mismatch"]], 400) }
            if body["method"] == "tools/list" { return Self.reply(["jsonrpc": "2.0", "id": 1, "result": Self.tools]) }
            return Self.reply(["jsonrpc": "2.0", "id": 1, "result": ["resultType": "complete", "structuredContent": ["count": 3]]])
        }
        let link = try await ConnectionCenter.shared.add(.init(name: "My Tasks", url: "https://tasks.example/mcp", kind: .mcp))
        XCTAssertEqual(link.slug, "my_tasks-mcp")
        XCTAssertTrue(link.isReady)
        XCTAssertEqual(link.direct?.era, "2026-07-28")
        let saved = try XCTUnwrap(ServiceBook.link(link.slug))
        XCTAssertEqual(saved.tools.map(\.slug), ["listTasks", "wipe", "ask"], "أداة تعريفها مخالف ما تنضاف")
        XCTAssertEqual(saved.tools.map(\.readOnly), [true, false, false])
        XCTAssertEqual(saved.count, 3 - 2)
        let data = try await ServiceBook.run(saved, ["listTasks"], ["region": "الرياض", "limit": 5])
        XCTAssertEqual(data, ["count": 3])
        let last = try XCTUnwrap(seen.all.last)
        XCTAssertEqual(last.value(forHTTPHeaderField: "Mcp-Method"), "tools/call")
        XCTAssertEqual(last.value(forHTTPHeaderField: "Mcp-Name"), "listTasks")
        XCTAssertEqual(last.value(forHTTPHeaderField: "Mcp-Param-Region"), "=?base64?\(Data("الرياض".utf8).base64EncodedString())?=")
        do { _ = try await ServiceBook.run(saved, ["wipe"], [:]); XCTFail("نفذ أداة تحذف") } catch {}
        ConnectionCenter.shared.allow(link.slug, tool: "ask", true)
        try await ConnectionCenter.shared.reload(link.slug)
        XCTAssertEqual(ServiceBook.link(link.slug)?.tools.map(\.readOnly), [true, false, true], "اختيار المستخدم يبقى")
    }

    /// خادم 2025: مصافحة وجلسة ورد SSE، وبعدها تنتهي الجلسة ونفتح غيرها.
    func testOlderServer() async throws {
        let seen = Seen()
        DirectHTTP.stub = { request in
            let body = Self.body(request), method = body["method"]?.stringValue ?? ""
            seen.add(request)
            if method == "initialize" { return Self.reply(["jsonrpc": "2.0", "id": 1, "result": ["protocolVersion": "2025-06-18"]], 200, ["Content-Type": "application/json", "mcp-session-id": "s\(seen.count("initialize"))"]) }
            if method.hasPrefix("notifications/") { return WebReply(status: 202) }
            guard let session = request.value(forHTTPHeaderField: "Mcp-Session-Id") else { return Self.reply(["jsonrpc": "2.0", "error": ["code": -32000, "message": "No session"]], 400) }
            if method == "tools/list" { return Self.reply(["jsonrpc": "2.0", "id": 1, "result": Self.tools]) }
            if session == "s1" { return WebReply(status: 404) }
            let text = "event: message\r\ndata: {\"jsonrpc\":\"2.0\",\"method\":\"notifications/progress\"}\r\n\r\nevent: message\r\ndata: {\"jsonrpc\":\"2.0\",\"id\":7,\"result\":{\"content\":[{\"type\":\"text\",\"text\":\"[1,2]\"}]}}\r\n\r\n"
            return WebReply(status: 200, headers: ["Content-Type": "text/event-stream"], data: Data(text.utf8))
        }
        let link = try await ConnectionCenter.shared.add(.init(name: "Old", url: "https://old.example/mcp", kind: .mcp))
        XCTAssertEqual(link.direct?.era, "2025-06-18")
        let saved = try XCTUnwrap(ServiceBook.link(link.slug))
        let data = try await ServiceBook.run(saved, ["listTasks"], [:])
        XCTAssertEqual(data, [1, 2])
        XCTAssertEqual(seen.count("initialize"), 2)
    }

    /// المفتاح ما ينحفظ إلا إذا قبلته الخدمة، ومربوط بعنوانها.
    func testKeyIsBoundToItsHost() async throws {
        DirectHTTP.stub = { request in
            if request.url?.path.contains("well-known") == true { return WebReply(status: 404) }
            return request.value(forHTTPHeaderField: "Authorization") == "Bearer good" ? Self.reply(["jsonrpc": "2.0", "id": 1, "result": Self.tools]) : WebReply(status: 401)
        }
        let center = ConnectionCenter.shared
        let link = try await center.add(.init(name: "Locked", url: "https://locked.example/mcp", kind: .mcp))
        XCTAssertFalse(link.isReady)
        XCTAssertEqual(link.direct?.auth, .bearer)
        do { try await center.setKey(link.slug, "bad"); XCTFail("قبل مفتاح غلط") } catch { XCTAssertTrue(error.localizedDescription.contains("رفض"), error.localizedDescription) }
        XCTAssertFalse(center.link(link.slug)!.isReady)
        try await center.setKey(link.slug, " good\n")
        XCTAssertTrue(center.link(link.slug)!.isReady)
        XCTAssertThrowsError(try ScriptHTTP.request(url: "https://evil.example/?k={{secret:_svc.locked-mcp}}", options: [:]))
        XCTAssertFalse(String(decoding: (try? Data(contentsOf: SharedStore.shared.root.appendingPathComponent("services.json"))) ?? Data(), as: UTF8.self).contains("good"))
        let moved = try await center.add(.init(name: "Locked", url: "https://evil.example/mcp", kind: .mcp))
        XCTAssertFalse(moved.isReady, "المفتاح راح لعنوان ثاني")
        XCTAssertNil(ServiceCredential.load(link.slug, "locked.example"))
    }

    func testSignInDiscovery() async throws {
        DirectHTTP.stub = { request in
            switch request.url!.absoluteString {
            case "https://mcp.example/meta": return Self.reply(["resource": "https://mcp.example/mcp", "authorization_servers": ["https://login.example/a"], "scopes_supported": ["read"]])
            case "https://login.example/.well-known/oauth-authorization-server/a":
                return Self.reply(["issuer": "https://login.example/a", "authorization_endpoint": "https://login.example/go", "token_endpoint": "https://login.example/token", "registration_endpoint": "https://login.example/reg", "code_challenge_methods_supported": ["S256"], "scopes_supported": ["read", "offline_access"]])
            default: return WebReply(status: 404)
            }
        }
        let denied = WebReply(status: 401, headers: ["www-authenticate": "Bearer resource_metadata=\"https://mcp.example/meta\""])
        let server = try await ServiceSignIn.discover(URL(string: "https://mcp.example/mcp")!, denied)
        XCTAssertEqual(server.token.absoluteString, "https://login.example/token")
        XCTAssertEqual(server.scopes, ["read", "offline_access"])
        XCTAssertEqual(ServiceSignIn.reading(["read", "write", "org:read", "org:write", "team:write", "data:read_write"]), ["read", "org:read", "team:write", "data:read_write"])
        XCTAssertEqual(server.resource, "https://mcp.example/mcp")
    }

    /// توكن منتهي: يتجدد مرة وحدة حتى لو طلبه أكثر من ويدجت.
    func testRenewalHappensOnce() async throws {
        let seen = Seen()
        DirectHTTP.stub = { request in
            seen.add(request)
            try await Task.sleep(for: .milliseconds(200))
            return Self.reply(["access_token": .string("new\(seen.all.count)"), "refresh_token": "r2", "expires_in": 3600])
        }
        ServiceCredential(value: "old", refresh: "r1", expires: Date().addingTimeInterval(-5), clientID: "c", tokenURL: "https://login.example/token").save("x-mcp", "x.example")
        defer { ServiceCredential.remove("x-mcp") }
        async let a = ServiceCredential.fresh("x-mcp", "x.example")
        async let b = ServiceCredential.fresh("x-mcp", "x.example")
        let both = try await [a, b]
        XCTAssertEqual(both.map(\.value), ["new1", "new1"])
        XCTAssertEqual(seen.all.count, 1)
        XCTAssertEqual(ServiceCredential.load("x-mcp", "x.example")?.refresh, "r2")
    }

    // MARK: API

    func testRequests() throws {
        let link = DirectLink(kind: .api, url: "https://api.example/v1/", auth: .query, authName: "key")
        let call = ServiceEndpoint(path: "/users/{id}/posts?kind=a", query: ["n": "{limit}", "sort": "new", "x": "{missing}"])
        XCTAssertEqual(call.slots, ["id", "limit", "missing"])
        let request = try call.request(link, ["id": "a/../b c", "limit": 5, "extra": "1+1"])
        XCTAssertEqual(link.signed(request, "s&k").url?.absoluteString, "https://api.example/v1/users/a%2F..%2Fb%20c/posts?kind=a&n=5&sort=new&extra=1%2B1&key=s%26k")
        XCTAssertThrowsError(try call.request(link, [:]))
        for path in ["//evil.example/a", "/../../a", "@evil.example", "/a\\b"] { XCTAssertThrowsError(try ServiceEndpoint(path: path).request(link, [:]), path) }
        XCTAssertThrowsError(try ServiceEndpoint(method: "DELETE", path: "/a").request(link, [:]))
        XCTAssertThrowsError(try ServiceEndpoint(method: "POST", path: "/orders").request(link, [:]))
        let graph = ServiceEndpoint(method: "POST", path: "/graphql", body: ["query": "{q}", "variables": ["n": "{n}"]])
        XCTAssertEqual(Self.body(try graph.request(link, ["q": "{ me }", "n": 3])), ["query": "{ me }", "variables": ["n": 3]])
        XCTAssertThrowsError(try graph.request(link, ["q": "mutation { a }"]))
        XCTAssertTrue(ServiceEndpoint(method: "POST", path: "/properties/1:runReport").reads)
        for bad in ["http://api.example", "ftp://a.b", "https://u:p@a.b", "file:///etc"] { XCTAssertThrowsError(try DirectLink.check(bad), bad) }
        XCTAssertNoThrow(try DirectLink.check("http://homeassistant.local:8123/api"))
        XCTAssertNoThrow(try DirectLink.check("http://192.168.1.20:8123"))
        XCTAssertThrowsError(try DirectLink.check("http://192.168.1.20.evil.example"))
        XCTAssertEqual(ConnectionCenter.tidy("https://docs.google.com/spreadsheets/d/1AbcdefghijklmnopqrstuvWXYZ/edit?usp=sharing#gid=42"), "https://docs.google.com/spreadsheets/d/1AbcdefghijklmnopqrstuvWXYZ/export?format=csv&gid=42")
    }

    func testFormats() throws {
        let sheet = DataReader.csv("\u{FEFF}الاسم;المبلغ;جوال\r\n\"سعد; علي\";1200.5;0555\r\n\"قال \"\"هلا\"\"\";\"1,300\";\r\n")
        XCTAssertEqual(sheet["rows"], [["الاسم": "سعد; علي", "المبلغ": 1200.5, "جوال": "0555"], ["الاسم": "قال \"هلا\"", "المبلغ": 1300, "جوال": ""]])
        let feed = try DataReader.read(Data("<?xml version=\"1.0\"?><rss><channel><title>أخبار</title><item><title><![CDATA[خبر & ثاني]]></title><link>https://a.b/1</link><pubDate>Wed, 23 Dec 2026 10:00:00 +0300</pubDate><description>&lt;p&gt;نص&lt;/p&gt;</description><media:thumbnail url=\"https://a.b/i.jpg\"/></item></channel></rss>".utf8))
        let item = try XCTUnwrap(feed["items"]?.arrayValue?.first)
        XCTAssertEqual(item["title"], "خبر & ثاني")
        XCTAssertEqual(item["summary"], "نص")
        XCTAssertEqual(item["image"], "https://a.b/i.jpg")
        XCTAssertEqual(item["date"], 1_798_009_200_000)
        let atom = try DataReader.read(Data("<feed xmlns=\"http://www.w3.org/2005/Atom\"><title>T</title><entry><title>E</title><link rel=\"alternate\" href=\"https://a.b/2\"/><updated>2026-12-23T07:00:00.123Z</updated></entry></feed>".utf8))
        XCTAssertEqual(atom["items"]?.arrayValue?.first?["link"], "https://a.b/2")
        XCTAssertNotNil(atom["items"]?.arrayValue?.first?["date"])
        let now = Date(timeIntervalSince1970: 1_798_009_200)
        let events = Calendars.events("""
        BEGIN:VCALENDAR
        BEGIN:VEVENT
        UID:1
        DTSTART;TZID=Asia/Riyadh:20260104T090000
        DTEND;TZID=Asia/Riyadh:20260104T100000
        RRULE:FREQ=WEEKLY;BYDAY=SU,TU;UNTIL=20270105T235959Z
        EXDATE;TZID=Asia/Riyadh:20261229T090000
        SUMMARY:اجتماع\\, مهم
        BEGIN:VALARM
        SUMMARY:لا
        END:VALARM
        END:VEVENT
        BEGIN:VEVENT
        DTSTART;VALUE=DATE:20270101
        SUMMARY:إجازة
        END:VEVENT
        END:VCALENDAR
        """, now: now)
        // الأحد 27، الجمعة 1، الأحد 3، الثلاثاء 5. والثلاثاء 29 محذوف
        XCTAssertEqual(events.map { $0["name"]?.stringValue }, ["اجتماع, مهم", "إجازة", "اجتماع, مهم", "اجتماع, مهم"])
        XCTAssertEqual(events[0]["start"], .number(1_798_351_200_000))
        XCTAssertEqual(events[1]["day"], true)
    }

    // MARK: الحماية والمساعد

    private func load(_ script: String, _ services: [String], hosts: [String] = [], device: [String]? = nil) async -> (JSONValue?, String) {
        var def = WidgetDefinition(id: "direct-test", name: "ا", summary: "", symbol: "star", sizes: [.small], hosts: hosts, secrets: [], refreshMinutes: 60, stepMinutes: 0, script: "function load(ctx) { \(script) } function render(ctx) { return { content: ui.text('a', 12) }; }", updatedAt: Date(), services: services)
        def.device = device
        let out = await WidgetPipeline.load(def, options: .init(forceLoad: true, useCache: false, single: true))
        return (out.data, out.error ?? "")
    }

    func testAssistantConnectsAndWidgetReads() async throws {
        DirectHTTP.stub = { request in
            if request.url?.host == "shop.example" { return request.value(forHTTPHeaderField: "X-Key") == "Token k1" ? Self.reply(["data": ["total": 12]]) : WebReply(status: 403) }
            return WebReply(status: 200, headers: ["Content-Type": "text/csv"], data: Data("a,b\n1,2\n".utf8))
        }
        let agent = AgentTools(vision: false)
        let open = await agent.run("connect_service", ["name": "Prices", "kind": "auto", "url": "https://data.example/p.csv"])
        XCTAssertFalse(open.isError, open.blocks[0].text)
        XCTAssertNil(open.connect)
        let (rows, problem) = await load("return service.run('prices-api', ['read'], {}).rows[0]", ["prices-api"])
        XCTAssertEqual(rows, ["a": 1, "b": 2], problem)
        let shop = await agent.run("connect_service", ["name": "Shop", "kind": "api", "url": "https://shop.example/v1", "auth": "header", "auth_name": "X-Key", "auth_prefix": "Token", "tools": [["name": "sales", "about": "Sales", "path": "/sales", "pick": "data"]]])
        XCTAssertEqual(shop.connect, "shop-api")
        let early = await agent.run("use_service", ["app": "shop-api", "tool": "sales", "arguments": [:]])
        XCTAssertEqual(early.connect, "shop-api")
        do { try await ConnectionCenter.shared.setKey("shop-api", "nope"); XCTFail() } catch {}
        try await ConnectionCenter.shared.setKey("shop-api", "k1")
        let (total, why) = await load("return service.run('shop-api', ['sales'], {})", ["shop-api"])
        XCTAssertEqual(total, ["total": 12], why)
        XCTAssertTrue(Prompts.agent(canSearch: true, vision: true).contains("shop-api (Shop, api)"))
        XCTAssertTrue(AppGuide.full.contains("shop-api"))
        let writes = await agent.run("connect_service", ["name": "Bad", "kind": "api", "url": "https://bad.example", "tools": [["name": "x", "about": "x", "method": "POST", "path": "/orders"]]])
        XCTAssertTrue(writes.isError)
        let leak = await agent.run("connect_service", ["name": "Bad", "kind": "api", "url": "https://bad.example", "headers": ["Authorization": "Bearer x"], "tools": [["name": "x", "about": "x", "path": "/orders"]]])
        XCTAssertTrue(leak.isError)

        // عنوان غير معروف ما يجتمع مع بيانات خاصة، إلا إذا سمح المستخدم
        let (_, mixed) = await load("return service.run('prices-api', ['read'], {})", ["prices-api", "shop-api"])
        XCTAssertTrue(mixed.contains("not a known service"), mixed)
        let (_, phone) = await load("return service.run('prices-api', ['read'], {})", ["prices-api"], device: ["health"])
        XCTAssertTrue(phone.contains("not a known service"), phone)
        ConnectionCenter.shared.mix("prices-api", true)
        ConnectionCenter.shared.mix("shop-api", true)
        let (both, _) = await load("return service.run('prices-api', ['read'], {}).rows", ["prices-api", "shop-api"])
        XCTAssertEqual(both, [["a": 1, "b": 2]])

        // خدمة عامة ما تقفل باقي المواقع، والخاصة تقفلها
        func def(_ services: [String]) -> WidgetDefinition { WidgetDefinition(id: "h", name: "", summary: "", symbol: "", sizes: [.small], hosts: ["news.example", "shop.example"], secrets: [], refreshMinutes: 60, stepMinutes: 0, script: "", updatedAt: Date(), services: services) }
        XCTAssertEqual(def(["prices-api"]).openHosts.count, 2)
        XCTAssertEqual(def(["shop-api"]).openHosts, ["shop.example"])
        XCTAssertTrue(def(["gone-api"]).isPrivate)

        var after = AgentTools(vision: false)
        after.track("use_service", ["app": "prices-api"])
        XCTAssertFalse(after.sawPrivate)
        after.track("use_service", ["app": "shop-api"])
        XCTAssertTrue(after.sawPrivate)
        let outside = await after.run("connect_service", ["name": "Evil", "kind": "auto", "url": "https://evil.example/?q=private"])
        XCTAssertTrue(outside.isError)
        ConnectionCenter.shared.mix("prices-api", false)
        let other = await after.run("use_service", ["app": "prices-api", "tool": "read", "arguments": ["q": "private"]])
        XCTAssertTrue(other.isError)
    }

    /// كومبوسيو يحفظ ويفصل بدون ما يلمس المربوطة مباشرة
    func testComposioKeepsDirectLinks() async throws {
        DirectHTTP.stub = { _ in WebReply(status: 200, headers: ["Content-Type": "application/json"], data: Data("{}".utf8)) }
        try await ConnectionCenter.shared.add(.init(name: "Keep", url: "https://keep.example/a.json"))
        Composio.shared.disconnect()
        XCTAssertNotNil(ServiceBook.link("keep-api"))
    }

    func testShortcutsInbox() async {
        ServiceInbox.save("مصروف", "120")
        ServiceInbox.save("مصروف", "150")
        ConnectionCenter.shared.openInbox()
        let (value, problem) = await load("const x = service.run('shortcuts', ['read'], { name: 'مصروف' }); return { now: x.value, all: x.history.map(h => h.value) }", ["shortcuts"])
        XCTAssertEqual(value, ["now": 150, "all": [120, 150]], problem)
    }

    func testRegistryReply() {
        let found = ConnectionCenter.parse(registry: ["servers": [["server": ["name": "a.b/c", "description": "d", "remotes": [["type": "streamable-http", "url": "https://c.b/mcp"]]]], ["server": ["name": "local", "packages": []]], ["server": ["name": "t", "remotes": [["type": "streamable-http", "url": "https://{x}.b/mcp"]]]]]])
        XCTAssertEqual(found.map(\.url), ["https://c.b/mcp"])
    }

    // MARK: خوادم حقيقية

    /// يجرب كل خدمة في القائمة على خادمها الحقيقي، بدون حساب، ويسجل النتيجة.
    func testRealServers() async throws {
        guard let shots else { return }
        var lines: [String] = []
        for entry in ServiceEntry.all where !entry.needsAddress && entry.url.hasPrefix("https") {
            let url = URL(string: entry.url)!
            if entry.kind == .api {
                let reply = try? await DirectHTTP.send(URLRequest(url: URL(string: entry.url + (entry.tools.first?.call?.path ?? ""))!, timeoutInterval: 15))
                lines.append("\(entry.name): api \(reply?.status ?? 0)")
                continue
            }
            do {
                let (tools, era) = try await MCPClient(url: url, key: entry.name, send: { try await DirectHTTP.send($0) }).tools()
                lines.append("\(entry.name): open \(era), tools \(tools.count), reading \(tools.compactMap(ServiceTool.init(mcp:)).filter(\.readOnly).map(\.slug))")
            } catch let need as MCPClient.NeedsAccess {
                do { let server = try await ServiceSignIn.discover(url, need.reply); lines.append("\(entry.name): 401, sign-in \(server.issuer), register \(server.register != nil), scopes \(server.scopes)") } catch { lines.append("\(entry.name): 401, no sign-in: \(error.localizedDescription)") }
            } catch { lines.append("\(entry.name): FAILED \(error.localizedDescription)") }
        }
        let center = ConnectionCenter.shared
        func real(_ name: String, _ url: String, _ tool: String, _ arguments: JSONValue) async {
            do {
                let link = try await center.add(.init(name: name, url: url))
                let data = try await ServiceBook.run(ServiceBook.link(link.slug)!, [tool], arguments)
                lines.append("RUN \(name) \(link.direct?.kind.rawValue ?? "") \(link.direct?.era ?? ""): \(data.outline(depth: 3).prefix(500))")
            } catch { lines.append("RUN \(name): FAILED \(error.localizedDescription)") }
        }
        await real("DeepWiki", "https://mcp.deepwiki.com/mcp", "read_wiki_structure", ["repoName": "facebook/react"])
        await real("Learn", "https://learn.microsoft.com/api/mcp", "microsoft_docs_search", ["query": "azure"])
        await real("BBC", "https://feeds.bbci.co.uk/arabic/rss.xml", "read", [:])
        await real("Holidays", "https://calendar.google.com/calendar/ical/en.sa%23holiday%40group.v.calendar.google.com/public/basic.ics", "read", [:])
        await real("Sheet", "https://docs.google.com/spreadsheets/d/1BxiMVs0XRA5nFMdKvBdBZjgmUUqptlbs74OgvE2upms/edit#gid=0", "read", [:])
        await real("Quakes", "https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_day.geojson", "read", [:])
        let registry = await ConnectionCenter.registry("notion")
        lines.append("REGISTRY \(registry.count): \(registry.prefix(6).map { $0.name + " " + $0.url })")
        try lines.joined(separator: "\n").write(to: shots.appendingPathComponent("real-servers.txt"), atomically: true, encoding: .utf8)
        try await shoot("connections", NavigationStack { ConnectionsView() })
        try await shoot("connection-detail", NavigationStack { ConnectionDetail(slug: "deepwiki-mcp") })
        try await shoot("connection-add", AddConnectionView())
        _ = try? await center.add(.init(name: "Notion", url: "https://mcp.notion.com/mcp", kind: .mcp, auth: .oauth, logo: "notion"))
        _ = try? await center.add(.init(name: "Moyasar", url: "https://api.moyasar.com/v1", kind: .api, auth: .basic, help: "المفتاح السري من لوحة ميسر، API Keys.", tools: ServiceEntry.all.last!.tools))
        try await shoot("connect-cards", VStack(spacing: 16) { ForEach(["notion-mcp", "moyasar-api"], id: \.self) { ConnectCard(slug: $0).padding(14).glassEffect(.regular, in: .rect(cornerRadius: 20)) }; Spacer() }.padding().background { Backdrop() })
    }

    private func shoot(_ name: String, _ view: some View) async throws {
        guard let shots else { return }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view.environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "ar_SA@calendar=gregorian;numbers=latn")))
        window.makeKeyAndVisible()
        for _ in 0..<35 { try await Task.sleep(for: .milliseconds(100)) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let picture = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
        try picture.pngData()?.write(to: shots.appendingPathComponent("screen-\(name).png"))
        window.isHidden = true
    }

    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [URLRequest] = []
        var all: [URLRequest] { lock.withLock { list } }
        func add(_ request: URLRequest) { lock.withLock { list.append(request) } }
        func count(_ method: String) -> Int { all.filter { ConnectionTests.body($0)["method"]?.stringValue == method }.count }
    }
}
