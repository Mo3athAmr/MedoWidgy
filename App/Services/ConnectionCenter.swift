import AppIntents
import CryptoKit
import Foundation
import Observation
import WidgetKit

/// الخدمات المربوطة مباشرة: إضافة، ومفتاح، ودخول، وأدوات. نفس الكود للمساعد وللشاشة.
@Observable @MainActor
final class ConnectionCenter {
    static let shared = ConnectionCenter()
    private(set) var links: [ServiceLink]
    private(set) var busy: Set<String> = []

    private init() { links = ServiceBook.links().filter { $0.direct != nil } }

    func link(_ slug: String) -> ServiceLink? { links.first { $0.slug == slug } }

    // MARK: الإضافة

    struct Draft {
        var name: String
        var url: String
        /// فاضي: نعرفه من الرابط
        var kind: DirectLink.Kind?
        var auth: DirectLink.Auth?
        var authName: String?
        var authPrefix: String?
        var headers: [String: String]?
        var help: String?
        var logo: String?
        var tools: [ServiceTool] = []
    }

    /// رابط المشاركة العادي من Google Sheets ما يعطي بيانات. نحوله لرابط الجدول نفسه.
    nonisolated static func tidy(_ raw: String) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "webcal://", with: "https://").replacingOccurrences(of: "feed://", with: "https://")
        if let sheet = text.firstMatch(of: /docs\.google\.com\/spreadsheets\/d\/([A-Za-z0-9_-]{20,})/), !text.contains("/d/e/"), !text.contains("format=csv") {
            let page = text.firstMatch(of: /[#&?]gid=(\d+)/).map { String($0.1) } ?? "0"
            return "https://docs.google.com/spreadsheets/d/\(sheet.1)/export?format=csv&gid=\(page)"
        }
        return text.contains("://") || text.isEmpty ? text : "https://" + text
    }

    nonisolated static func slug(_ name: String, _ kind: DirectLink.Kind, _ host: String) -> String {
        var base = name.lowercased().unicodeScalars.map { ("a"..."z").contains($0) || ("0"..."9").contains($0) ? String($0) : " " }.joined().split(separator: " ").joined(separator: "_")
        if base.isEmpty { base = host.replacingOccurrences(of: "www.", with: "").split(separator: ".").dropLast().joined(separator: "_").filter { $0.isLetter || $0.isNumber || $0 == "_" } }
        // الشرطة تفرقه عن أسماء كومبوسيو، فما يتلخبطون أبداً
        return String((base.isEmpty ? "service" : base).prefix(40)) + "-" + kind.rawValue
    }

    /// يضيف خدمة ويتأكد أنها ترد. إذا تحتاج مفتاح تنحفظ وتنتظره.
    @discardableResult
    func add(_ draft: Draft) async throws -> ServiceLink {
        let address = Self.tidy(draft.url), url = try DirectLink.check(address), host = url.host?.lowercased() ?? ""
        for (name, _) in draft.headers ?? [:] where ["authorization", "cookie", "x-api-key"].contains(name.lowercased()) { throw ScriptError(message: "keys never go in headers. Set auth instead and the app asks the user for the key") }
        var direct = DirectLink(kind: draft.kind ?? .api, url: address, auth: draft.auth ?? .none, authName: draft.authName, authPrefix: draft.authPrefix, headers: draft.headers, logo: draft.logo, help: draft.help)
        direct.mixes = ServiceEntry.known(host) ? true : nil
        var tools = draft.tools
        if draft.kind == nil {
            // ما نعرف وش الرابط: نجرب MCP أولاً إذا شكله كذا، ثم كبيانات
            var found: (DirectLink.Kind, [ServiceTool])?
            if url.path.lowercased().contains("mcp") || url.path.lowercased().hasSuffix("/sse") || host.hasPrefix("mcp.") { found = (.mcp, []) }
            else { found = try await Self.look(direct) }
            direct.kind = found?.0 ?? .api
            tools = found?.1 ?? []
        }
        if let bad = tools.first(where: { $0.call?.reads == false }) { throw ScriptError(message: "\(bad.slug) is not a reading request. Use GET, or POST only on a path that ends with query, search, list, report or graphql") }
        var link = ServiceLink(slug: Self.slug(draft.name, direct.kind, host), name: String(draft.name.prefix(40)), accountID: "", userID: "", tools: tools, direct: direct)
        // نفس الاسم بعنوان ثاني: المفتاح القديم ما ينرسل له
        if let old = self.link(link.slug)?.direct {
            if old.host != host { ServiceCredential.remove(link.slug) } else { link.direct?.mixes = old.mixes ?? direct.mixes; link.direct?.picks = old.picks; if draft.auth == nil { link.direct?.auth = old.auth } }
        }
        busy.insert(link.slug)
        defer { busy.remove(link.slug) }
        if direct.kind == .mcp {
            await MCPSessions.shared.clear()
            if link.isReady {
                do { link = try await Self.load(link) } catch let need as MCPClient.NeedsAccess {
                    let door = await ServiceSignIn.isAvailable(url, need.reply)
                    link.direct?.auth = draft.auth ?? (door ? .oauth : .bearer)
                    ServiceCredential.remove(link.slug)
                }
            }
        }
        store(link)
        Task { _ = await LogoStore.shared.image(link.slug) }
        return self.link(link.slug) ?? link
    }

    /// يفتح الرابط مرة ويعرف نوع بياناته.
    private static func look(_ direct: DirectLink) async throws -> (DirectLink.Kind, [ServiceTool]) {
        let reply = try await DirectHTTP.send(direct.signed(URLRequest(url: try DirectLink.check(direct.url), timeoutInterval: 20), nil), follow: true)
        let type = reply.header("Content-Type") ?? "", format = DataReader.detect(reply.data, type: type)
        if (200..<300).contains(reply.status), format != .text || type.contains("text/plain") {
            return (.api, [ServiceTool(slug: "read", name: "read", about: "Reads the whole \(format.rawValue)", readOnly: true, fields: [], call: ServiceEndpoint(format: format.rawValue))])
        }
        if [400, 404, 405, 406].contains(reply.status) { return (.mcp, []) }
        throw ScriptError(message: (200..<300).contains(reply.status) ? L("الرابط صفحة عادية وما فيه بيانات. إذا كان جدول، خله مفتوح لأي شخص معه الرابط.") : L("الرابط ما رد ببيانات: \(ServiceBook.reason(reply))"))
    }

    private static func load(_ link: ServiceLink) async throws -> ServiceLink {
        guard let direct = link.direct, direct.kind == .mcp else { return link }
        var link = link
        let (list, era) = try await link.client(DirectLinkReset.fresh(direct)).tools()
        link.direct?.era = era
        link.tools = list.compactMap(ServiceTool.init(mcp:)).map { tool in
            var tool = tool
            // اختيار المستخدم يبقى بعد التحديث
            if let pick = direct.picks?[tool.slug] { tool.readOnly = pick }
            return tool
        }
        guard !link.tools.isEmpty else { throw ScriptError(message: L("الخادم رد لكن ما فيه أدوات.")) }
        let full = Dictionary(list.compactMap { item in item["name"]?.stringValue.map { ($0, JSONValue.object(["about": item["description"] ?? .null, "input": item["inputSchema"] ?? .null])) } }, uniquingKeysWith: { a, _ in a })
        Composio.keep(full, "tools." + link.slug)
        return link
    }

    private func store(_ link: ServiceLink) {
        ServiceBook.save(direct: link)
        refresh()
    }

    private func refresh() {
        links = ServiceBook.links().filter { $0.direct != nil }
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: المفتاح والدخول

    /// يحفظ المفتاح ويجربه. إذا رفضته الخدمة ما ينحفظ.
    func setKey(_ slug: String, _ raw: String) async throws {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var link = ServiceBook.link(slug), let direct = link.direct, !key.isEmpty else { return }
        // مفتاح فيه سطر جديد أو رمز غير لاتيني يخرب الترويسة
        guard key.utf8.allSatisfy({ (0x21...0x7E).contains($0) || $0 == 0x20 }) else { throw ScriptError(message: L("المفتاح فيه رموز غير صحيحة. انسخه من جديد.")) }
        busy.insert(slug)
        defer { busy.remove(slug) }
        let before = ServiceCredential.load(slug, direct.host)
        if direct.auth == .none { link.direct?.auth = .bearer }
        if direct.auth == .oauth { link.direct?.auth = .bearer }
        ServiceCredential(value: key).save(slug, direct.host)
        do {
            link = try await Self.check(link)
        } catch {
            if let before { before.save(slug, direct.host) } else { ServiceCredential.remove(slug) }
            if error is MCPClient.NeedsAccess { throw ScriptError(message: L("\(link.name) رفض المفتاح. تأكد منه ومن صلاحياته.")) }
            throw error
        }
        store(link)
    }

    private static func check(_ link: ServiceLink) async throws -> ServiceLink {
        guard let direct = link.direct else { return link }
        if direct.kind == .mcp { return try await load(link) }
        // نجرب أول طلب ما يحتاج حقول
        if let easy = link.tools.first(where: { $0.call.map { ServiceEndpoint.slots($0.path).isEmpty && $0.method == "GET" } == true }), let call = easy.call {
            let reply = try await link.send(try call.request(direct, [:]), direct)
            if [401, 403].contains(reply.status) { throw ScriptError(message: L("\(link.name) رفض المفتاح (\(reply.status)). تأكد منه ومن صلاحياته.")) }
        }
        return link
    }

    func signIn(_ slug: String) async throws {
        guard let link = ServiceBook.link(slug), let direct = link.direct, !busy.contains(slug) else { return }
        busy.insert(slug)
        defer { busy.remove(slug) }
        let credential = try await ServiceSignIn.run(try DirectLink.check(direct.url))
        var next = link
        next.direct?.auth = .oauth
        credential.save(slug, direct.host)
        do { next = try await Self.load(next) } catch {
            ServiceCredential.remove(slug)
            if error is MCPClient.NeedsAccess { throw ScriptError(message: L("تم الدخول، لكن الخدمة ما قبلته. جرب مرة ثانية.")) }
            throw error
        }
        store(next)
    }

    func reload(_ slug: String) async throws {
        guard let link = ServiceBook.link(slug), link.isReady else { return }
        busy.insert(slug)
        defer { busy.remove(slug) }
        do { store(try await Self.load(link)) } catch is MCPClient.NeedsAccess { throw ScriptError(message: L("انتهى الدخول. اربط الخدمة من جديد.")) }
    }

    func remove(_ slug: String) {
        ServiceCredential.remove(slug)
        ServiceBook.remove(direct: slug)
        if slug == ServiceInbox.slug { ServiceInbox.all = [:] }
        refresh()
    }

    func allow(_ slug: String, tool: String, _ on: Bool) {
        guard var link = ServiceBook.link(slug), let i = link.tools.firstIndex(where: { $0.slug == tool }) else { return }
        link.tools[i].readOnly = on
        var picks = link.direct?.picks ?? [:]
        picks[tool] = on
        link.direct?.picks = picks
        store(link)
    }

    func mix(_ slug: String, _ on: Bool) {
        guard var link = ServiceBook.link(slug) else { return }
        link.direct?.mixes = on
        store(link)
    }

    /// ينفتح لحاله أول ما توصل قيمة من الاختصارات
    func openInbox() {
        guard link(ServiceInbox.slug) == nil else { return }
        store(ServiceLink(slug: ServiceInbox.slug, name: L("الاختصارات"), accountID: "", userID: "",
                          tools: [ServiceTool(slug: "read", name: "read", about: "Values saved by the user's Shortcuts: { name: { value, at (ms), history: [{ value, at }] } }. Pass name for one.", readOnly: true, fields: ["name"])],
                          direct: DirectLink(kind: .inbox, url: "", mixes: true)))
    }

    // MARK: سجل MCP الرسمي

    struct Found: Identifiable, Hashable { var name: String; var about: String; var url: String; var id: String { url } }

    static func registry(_ query: String) async -> [Found] {
        guard let base = URL(string: "https://registry.modelcontextprotocol.io/v0.1/servers"), let url = ServiceEndpoint.adding([("search", query), ("version", "latest"), ("limit", "30")], to: base),
              let reply = try? await DirectHTTP.send(URLRequest(url: url, timeoutInterval: 12)), reply.status == 200 else { return [] }
        return parse(registry: JSONValue.parse(reply.data) ?? .null)
    }

    nonisolated static func parse(registry json: JSONValue) -> [Found] {
        var seen = Set<String>()
        return (json["servers"]?.arrayValue ?? []).compactMap { item in
            let server = item["server"] ?? item
            // فقط اللي يشتغل برابط. الباقي برامج تحتاج كمبيوتر
            guard let remote = server["remotes"]?.arrayValue?.first(where: { $0["type"]?.stringValue == "streamable-http" })?["url"]?.stringValue, remote.hasPrefix("https://"), !remote.contains("{"), seen.insert(remote).inserted else { return nil }
            return Found(name: server["title"]?.stringValue ?? server["name"]?.stringValue ?? "", about: String((server["description"]?.stringValue ?? "").prefix(140)), url: remote)
        }
    }
}

private enum DirectLinkReset {
    /// تحديث الأدوات يعيد التعرف على إصدار الخادم، لأنه يمكن تطور
    static func fresh(_ direct: DirectLink) -> DirectLink { var direct = direct; direct.era = nil; return direct }
}

// MARK: الدخول بالحساب (OAuth 2.1)

/// يكتشف صفحة الدخول من الخادم نفسه، ويسجل التطبيق، ويدخل بـ PKCE.
@MainActor
enum ServiceSignIn {
    struct Server: Equatable {
        var issuer: String
        var authorize: URL
        var token: URL
        var register: URL?
        var scopes: [String]
        var resource: String
    }

    private struct Client: Codable { var id: String; var secret: String?; var redirect: String }
    nonisolated static let port: UInt16 = 14557

    static func isAvailable(_ url: URL, _ reply: WebReply) async -> Bool { (try? await discover(url, reply))?.register != nil }

    private static func json(_ address: String) async -> JSONValue? {
        guard let url = URL(string: address), url.scheme == "https", let reply = try? await DirectHTTP.send(URLRequest(url: url, timeoutInterval: 12)), reply.status == 200 else { return nil }
        return JSONValue.parse(reply.data)
    }

    nonisolated private static func origin(_ url: URL) -> String { "\(url.scheme ?? "https")://\(url.host ?? "")" + (url.port.map { ":\($0)" } ?? "") }

    nonisolated static func field(_ name: String, in header: String?) -> String? {
        guard let header, let range = header.range(of: name + "=\"", options: .caseInsensitive), let end = header[range.upperBound...].firstIndex(of: "\"") else { return nil }
        return String(header[range.upperBound..<end])
    }

    static func discover(_ url: URL, _ reply: WebReply) async throws -> Server {
        let header = reply.header("WWW-Authenticate"), root = origin(url), path = url.path == "/" ? "" : url.path
        var about: JSONValue?
        for address in [field("resource_metadata", in: header), root + "/.well-known/oauth-protected-resource" + path, root + "/.well-known/oauth-protected-resource"].compactMap({ $0 }) where about == nil { about = await json(address) }
        let issuer = about?["authorization_servers"]?.arrayValue?.first?.stringValue ?? root
        guard let home = URL(string: issuer), home.scheme == "https" else { throw ScriptError(message: L("الخدمة ما وضحت صفحة الدخول.")) }
        let base = origin(home), tail = home.path == "/" ? "" : home.path
        for address in [base + "/.well-known/oauth-authorization-server" + tail, base + "/.well-known/openid-configuration" + tail, base + tail + "/.well-known/openid-configuration"] {
            guard let meta = await json(address), let authorize = meta["authorization_endpoint"]?.stringValue.flatMap({ URL(string: $0) }), let token = meta["token_endpoint"]?.stringValue.flatMap({ URL(string: $0) }),
                  authorize.scheme == "https", token.scheme == "https" else { continue }
            func plain(_ text: String) -> String { text.hasSuffix("/") ? String(text.dropLast()) : text }
            // صاحب الصفحة لازم يكون نفسه اللي أشار له الخادم
            guard plain(meta["issuer"]?.stringValue ?? issuer) == plain(issuer) || about == nil else { continue }
            guard meta["code_challenge_methods_supported"]?.arrayValue?.contains("S256") == true else { throw ScriptError(message: L("دخول هذي الخدمة ما يدعم الحماية المطلوبة. استخدم مفتاح.")) }
            var scopes = field("scope", in: header)?.split(separator: " ").map(String.init) ?? Self.reading(about?["scopes_supported"]?.arrayValue?.compactMap(\.stringValue) ?? [])
            if meta["scopes_supported"]?.arrayValue?.contains("offline_access") == true, !scopes.contains("offline_access") { scopes.append("offline_access") }
            return Server(issuer: meta["issuer"]?.stringValue ?? issuer, authorize: authorize, token: token, register: meta["registration_endpoint"]?.stringValue.flatMap { URL(string: $0) }.flatMap { $0.scheme == "https" ? $0 : nil },
                          scopes: scopes, resource: about?["resource"]?.stringValue ?? url.absoluteString)
        }
        throw ScriptError(message: L("ما لقينا صفحة دخول لهذي الخدمة. استخدم مفتاح إذا كانت توفره."))
    }

    /// نطلب القراءة بدل الكتابة وين ما الخدمة تفرق بينهم
    nonisolated static func reading(_ scopes: [String]) -> [String] { scopes.filter { !$0.hasSuffix("write") || !scopes.contains(String($0.dropLast(5)) + "read") } }

    static func run(_ url: URL) async throws -> ServiceCredential {
        var probe = MCPClient(url: url, key: "probe", send: { try await DirectHTTP.send($0) })
        probe.era = nil
        var reply = WebReply(status: 0)
        do { _ = try await probe.tools() } catch let need as MCPClient.NeedsAccess { reply = need.reply } catch {}
        let server = try await discover(url, reply)
        let client = try await register(server)
        let verifier = ChatGPTAuth.random(), state = ChatGPTAuth.random()
        let listener = LoopbackListener(state: state)
        _ = try await listener.start(port: port)
        defer { listener.stop() }
        var items = [("response_type", "code"), ("client_id", client.id), ("redirect_uri", client.redirect), ("state", state), ("code_challenge_method", "S256"),
                     ("code_challenge", ChatGPTAuth.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))), ("resource", server.resource)]
        if !server.scopes.isEmpty { items.append(("scope", server.scopes.joined(separator: " "))) }
        guard let page = ServiceEndpoint.adding(items, to: server.authorize) else { throw ScriptError(message: L("صفحة الدخول غير صحيحة.")) }
        let back: LoopbackListener.Callback
        do { back = try await ChatGPTAuth.shared.openBrowser(page, listener: listener) } catch let error as LLMError {
            // يمكن الخدمة نست تسجيلنا القديم. المرة الجاية نسجل من جديد
            SecretStore.setAppData(nil, for: "oauth." + server.issuer)
            throw error
        }
        if let issuer = back.issuer, issuer != server.issuer { throw ScriptError(message: L("رد الدخول من جهة ثانية، فوقفناه.")) }
        let answer = try await DirectHTTP.send(ServiceCredential.tokenRequest(server.token, ["grant_type": "authorization_code", "code": back.code, "redirect_uri": client.redirect, "code_verifier": verifier, "resource": server.resource], client.id, client.secret))
        let start = ServiceCredential(value: "", clientID: client.id, clientSecret: client.secret, tokenURL: server.token.absoluteString, resource: server.resource)
        guard answer.status == 200, let done = JSONValue.parse(answer.data).flatMap({ start.updated($0) }) else {
            SecretStore.setAppData(nil, for: "oauth." + server.issuer)
            throw ScriptError(message: L("ما اكتمل الدخول: \(ServiceBook.reason(answer))"))
        }
        return done
    }

    /// تسجيل التطبيق عند الخدمة مرة وحدة، والتسجيل مربوط بصاحبه.
    private static func register(_ server: Server) async throws -> Client {
        if let saved = SecretStore.appData("oauth." + server.issuer).flatMap({ try? JSONDecoder().decode(Client.self, from: $0) }) { return saved }
        guard let address = server.register else { throw ScriptError(message: L("هذي الخدمة ما تسمح بتسجيل تطبيقات جديدة تلقائياً. استخدم مفتاح منها، أو اربطها من كومبوسيو.")) }
        var last = WebReply(status: 0)
        for host in ["127.0.0.1", "localhost"] {
            let redirect = "http://\(host):\(port)/auth/callback"
            var request = URLRequest(url: address, timeoutInterval: 20)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = JSONValue.object(["client_name": "MedoWidgy", "redirect_uris": [.string(redirect)], "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"],
                                                 "token_endpoint_auth_method": "none", "application_type": "native"]).data
            last = try await DirectHTTP.send(request)
            if (200..<300).contains(last.status), let json = JSONValue.parse(last.data), let id = json["client_id"]?.stringValue {
                let client = Client(id: id, secret: json["client_secret"]?.stringValue, redirect: redirect)
                SecretStore.setAppData(try? JSONEncoder().encode(client), for: "oauth." + server.issuer)
                return client
            }
        }
        throw ScriptError(message: L("الخدمة رفضت تسجيل التطبيق: \(ServiceBook.reason(last))"))
    }
}

// MARK: الاختصارات

/// أي تطبيق يدعم الاختصارات يقدر يرسل قيمة لMedoWidgy، حتى لو ما له API.
struct SaveValueIntent: AppIntent {
    static let title: LocalizedStringResource = "احفظ قيمة للويدجت"
    static let description = IntentDescription("يحفظ أي قيمة من اختصاراتك عشان تظهر في الويدجت.")
    @Parameter(title: "الاسم") var name: String
    @Parameter(title: "القيمة") var value: String
    static var parameterSummary: some ParameterSummary { Summary("احفظ \(\.$value) باسم \(\.$name)") }

    @MainActor func perform() async throws -> some IntentResult {
        ServiceInbox.save(name, value)
        ConnectionCenter.shared.openInbox()
        let store = SharedStore.shared
        for def in store.widgets() where def.services?.contains(ServiceInbox.slug) == true { store.expireCache(def.id) }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
