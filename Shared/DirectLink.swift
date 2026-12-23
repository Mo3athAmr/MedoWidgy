import Foundation

/// خدمة مربوطة مباشرة بدون وسيط: خادم MCP، أو أي API أو رابط بيانات، أو قيم من تطبيق الاختصارات.
struct DirectLink: Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case mcp, api, inbox }
    enum Auth: String, Codable, Sendable, CaseIterable { case none, bearer, header, query, basic, oauth }

    var kind: Kind
    var url: String
    var auth: Auth = .none
    /// اسم الترويسة أو المتغير، لنوعي header و query
    var authName: String?
    /// كلام قبل المفتاح، مثل Token
    var authPrefix: String?
    /// ترويسات ثابتة ما فيها أسرار، مثل رقم الإصدار
    var headers: [String: String]?
    /// إصدار MCP اللي يفهمه الخادم
    var era: String?
    var logo: String?
    /// من وين يجيب المستخدم المفتاح
    var help: String?
    /// يقدر ينجمع مع تطبيقات خاصة في نفس الويدجت. مقفول للعناوين غير المعروفة.
    var mixes: Bool?
    /// أدوات سمح بها المستخدم أو منعها بنفسه
    var picks: [String: Bool]?

    var host: String { URL(string: url)?.host?.lowercased() ?? "" }
    var isLocal: Bool { Self.isLocal(host) }

    static func isLocal(_ host: String) -> Bool {
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".lan") || host.hasSuffix(".home.arpa") { return true }
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, host.split(separator: ".").count == 4 else { return false }
        return parts[0] == 10 || parts[0] == 127 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1])) || (parts[0] == 100 && (64...127).contains(parts[1]))
    }

    /// https دائماً، و http فقط لجهاز في شبكة البيت.
    static func check(_ raw: String) throws -> URL {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)), let host = url.host?.lowercased(), url.user == nil, url.password == nil,
              url.scheme == "https" || (url.scheme == "http" && isLocal(host)) else { throw ScriptError(message: "invalid URL. Only https is allowed, or http for a device on the home network") }
        return url
    }

    /// يحط المفتاح في مكانه.
    func signed(_ request: URLRequest, _ secret: String?) -> URLRequest {
        var request = request
        request.setValue("MedoWidgy/1.9 (iPhone)", forHTTPHeaderField: "User-Agent")
        for (name, value) in headers ?? [:] { request.setValue(value, forHTTPHeaderField: name) }
        guard let secret else { return request }
        switch auth {
        case .none: break
        case .bearer, .oauth: request.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization")
        case .header: request.setValue((authPrefix.map { $0.isEmpty ? "" : $0.trimmingCharacters(in: .whitespaces) + " " } ?? "") + secret, forHTTPHeaderField: authName ?? "Authorization")
        case .basic: request.setValue("Basic " + Data((secret.contains(":") ? secret : secret + ":").utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        case .query: request.url = request.url.flatMap { ServiceEndpoint.adding([(authName ?? "key", secret)], to: $0) }
        }
        return request
    }
}

/// مفتاح الخدمة أو جلسة الدخول. في Keychain المشترك، ومربوط بعنوان الخدمة: إذا تغير العنوان ما ينرسل.
struct ServiceCredential: Codable, Sendable, Equatable {
    var value: String
    var refresh: String?
    var expires: Date?
    var clientID: String?
    var clientSecret: String?
    var tokenURL: String?
    var resource: String?

    private static func name(_ slug: String) -> String { "_svc." + slug }

    static func load(_ slug: String, _ host: String) -> ServiceCredential? {
        guard let entry = SecretStore.widgetSecret(name(slug)), entry.host == host else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(entry.value.utf8))
    }

    func save(_ slug: String, _ host: String) {
        SecretStore.setWidgetSecret(Self.name(slug), host: host, value: String(decoding: (try? JSONEncoder().encode(self)) ?? Data(), as: UTF8.self))
    }

    static func remove(_ slug: String) { SecretStore.setWidgetSecret(name(slug), host: "", value: "") }

    static let expired = ScriptError(message: "sign-in expired. The user must sign in again in the app")

    /// توكن صالح. التجديد يصير من مكان واحد فقط، لأن بعض الخدمات تلغي القديم أول ما ينستخدم.
    static func fresh(_ slug: String, _ host: String, replacing old: String? = nil) async throws -> ServiceCredential {
        guard let now = load(slug, host) else { throw ScriptError(message: "not connected yet. The user must add the key in the app") }
        let good = old == nil ? (now.expires?.timeIntervalSinceNow ?? 3600) > 60 : now.value != old
        if good { return now }
        guard let refresh = now.refresh, let address = now.tokenURL.flatMap({ URL(string: $0) }), address.scheme == "https" else { throw expired }
        let lock = SharedStore.shared.root.appendingPathComponent("refresh-\(slug).lock").path
        guard await take(lock) else {
            // التطبيق أو ويدجت ثاني يجدد الآن
            for _ in 0..<24 {
                try await Task.sleep(for: .milliseconds(500))
                if let next = load(slug, host), next.value != now.value { return next }
            }
            throw ScriptError(message: "sign-in is being renewed, try again")
        }
        defer { try? FileManager.default.removeItem(atPath: lock) }
        // يمكن تجدد قبل ما ناخذ القفل
        if let next = load(slug, host), next.value != now.value { return next }
        var fields = ["grant_type": "refresh_token", "refresh_token": refresh]
        fields["resource"] = now.resource
        let reply = try await DirectHTTP.send(tokenRequest(address, fields, now.clientID ?? "", now.clientSecret))
        let json = JSONValue.parse(reply.data)
        guard reply.status == 200, let next = json.flatMap({ now.updated($0) }) else {
            if (400..<500).contains(reply.status), reply.status != 429 { throw expired }
            throw ScriptError(message: "could not renew the sign-in (\(reply.status))")
        }
        next.save(slug, host)
        return next
    }

    func updated(_ json: JSONValue) -> ServiceCredential? {
        guard let access = json["access_token"]?.stringValue else { return nil }
        var next = self
        next.value = access
        next.refresh = json["refresh_token"]?.stringValue ?? refresh
        next.expires = json["expires_in"]?.doubleValue.map { Date().addingTimeInterval($0) }
        return next
    }

    static func tokenRequest(_ url: URL, _ fields: [String: String], _ client: String, _ secret: String?) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        var fields = fields
        fields["client_id"] = client
        fields["client_secret"] = secret
        request.httpBody = Data(fields.sorted { $0.key < $1.key }.map { ServiceEndpoint.encode($0.key) + "=" + ServiceEndpoint.encode($0.value) }.joined(separator: "&").utf8)
        return request
    }

    private static func take(_ path: String) async -> Bool {
        for _ in 0..<2 {
            let file = open(path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
            if file >= 0 { close(file); return true }
            // قفل قديم من تشغيل انقطع
            guard let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date, Date().timeIntervalSince(date) > 40 else { return false }
            try? FileManager.default.removeItem(atPath: path)
        }
        return false
    }
}

// MARK: الشبكة

struct WebReply: Sendable {
    var status: Int
    var headers: [String: String] = [:]
    var data = Data()
    func header(_ name: String) -> String? { headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value }
}

enum DirectHTTP {
    /// للاختبارات فقط
    nonisolated(unsafe) static var stub: (@Sendable (URLRequest) async throws -> WebReply)?

    /// ‎follow: نتبع التحويل لموقع ثاني. فقط لما ما فيه مفتاح في الطلب.
    static func send(_ request: URLRequest, follow: Bool = false) async throws -> WebReply {
        if let stub { return try await stub(request) }
        return try await Fetch(request.url?.host, follow).run(request)
    }

    private final class Fetch: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let lock = NSLock(), host: String?, follow: Bool
        private var waiter: CheckedContinuation<WebReply, Error>?
        private var reply = WebReply(status: 0)
        private var stream = false

        init(_ host: String?, _ follow: Bool) { self.host = host; self.follow = follow }

        func run(_ request: URLRequest) async throws -> WebReply {
            let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            defer { session.invalidateAndCancel() }
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { waiter in
                    lock.lock(); self.waiter = waiter; lock.unlock()
                    session.dataTask(with: request).resume()
                }
            } onCancel: { finish(.failure(CancellationError())) }
        }

        private func finish(_ result: Result<WebReply, Error>) {
            lock.lock()
            let done = waiter
            waiter = nil
            lock.unlock()
            done?.resume(with: result)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            let http = response as? HTTPURLResponse
            reply.status = http?.statusCode ?? 0
            for (name, value) in http?.allHeaderFields ?? [:] { reply.headers["\(name)"] = "\(value)" }
            stream = reply.header("Content-Type")?.lowercased().contains("event-stream") == true
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            reply.data.append(data)
            if reply.data.count > 4_000_000 { return finish(.failure(ScriptError(message: "response too large (max 4 MB)"))) }
            // بعض الخوادم تترك البث مفتوح بعد الرد
            if stream, MCPClient.answer(reply.data) != nil { finish(.success(reply)) }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            finish(error.map { .failure(ScriptError(message: $0.localizedDescription)) } ?? .success(reply))
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            let same = request.url?.host == host && (request.url?.scheme == "https" || request.url?.scheme == task.originalRequest?.url?.scheme)
            completionHandler(same || (follow && request.url?.scheme == "https") ? request : nil)
        }
    }
}

// MARK: الـAPI

/// طلب واحد من API: المسار والحقول. ‎{name} في أي مكان ينعبّى من اللي يرسله السكربت.
struct ServiceEndpoint: Codable, Hashable, Sendable {
    var method = "GET"
    var path = ""
    var query: [String: String]?
    var body: JSONValue?
    /// json, feed, xml, csv, ics, text. فاضي: نعرفه من الرد
    var format: String?
    /// الجزء المفيد من الرد
    var pick: String?

    static func encode(_ text: String) -> String {
        var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    static func adding(_ items: [(String, String)], to url: URL) -> URL? {
        guard !items.isEmpty, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.percentEncodedQuery = ([parts.percentEncodedQuery].compactMap { $0 }.filter { !$0.isEmpty } + items.map { encode($0.0) + "=" + encode($0.1) }).joined(separator: "&")
        return parts.url
    }

    private static let slot = try! NSRegularExpression(pattern: "\\{([A-Za-z0-9_.-]+)\\}")

    static func slots(_ text: String) -> [String] {
        slot.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
    }

    /// كل الحقول اللي ينتظرها الطلب
    var slots: [String] {
        var seen = Set<String>()
        return (Self.slots(path) + (query ?? [:]).sorted { $0.key < $1.key }.flatMap { Self.slots($0.value) } + (body.map { Self.slots($0.text) } ?? [])).filter { seen.insert($0).inserted }
    }

    /// GET دائماً قراءة. و POST فقط إذا المسار نفسه استعلام أو بحث، مثل GraphQL.
    var reads: Bool {
        if method == "GET" { return true }
        guard method == "POST" else { return false }
        let end = path.split(separator: "/").last.map(String.init) ?? ""
        let words = Set(end.replacing(/([a-z0-9])([A-Z])/) { "\($0.1) \($0.2)" }.lowercased().split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with: ["query", "search", "list", "report", "reports", "graphql", "filter", "lookup", "find", "aggregate", "fetch", "read", "count", "stats"])
    }

    func request(_ link: DirectLink, _ arguments: JSONValue) throws -> URLRequest {
        guard reads else { throw ScriptError(message: "this request changes data. Widgets can only read") }
        let given = arguments.objectValue ?? [:]
        var used = Set<String>()
        func fill(_ text: String, encoded: Bool = false, required: Bool = false) throws -> String? {
            var out = text
            for name in Self.slots(text) {
                used.insert(name)
                guard let value = given[name]?.stringValue else {
                    if required { throw ScriptError(message: "missing argument \(name)") }
                    if text == "{\(name)}" { return nil }
                    out = out.replacingOccurrences(of: "{\(name)}", with: "")
                    continue
                }
                out = out.replacingOccurrences(of: "{\(name)}", with: encoded ? Self.encode(value) : value)
            }
            return out
        }
        func fill(_ json: JSONValue) throws -> JSONValue? {
            switch json {
            case .string(let text):
                if let name = Self.slots(text).first, text == "{\(name)}" { used.insert(name); return given[name] }
                return try fill(text).map { .string($0) }
            case .array(let list): return .array(try list.compactMap(fill))
            case .object(let fields): return .object(try fields.compactMapValues(fill))
            default: return json
            }
        }
        let base = try DirectLink.check(link.url)
        var url = base
        let end = try fill(path, encoded: true, required: true) ?? ""
        if !end.isEmpty {
            guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: false), end.hasPrefix("/"), !end.hasPrefix("//"), !end.contains("\\"),
                  !end.split(whereSeparator: { "/?".contains($0) }).contains(where: { ["..", "."].contains(String($0).removingPercentEncoding ?? "..") }) else { throw ScriptError(message: "bad path") }
            let pieces = end.split(separator: "?", maxSplits: 1).map(String.init)
            var root = parts.percentEncodedPath
            while root.hasSuffix("/") { root.removeLast() }
            // عنوان غير سليم يوقف التطبيق لو انحط مباشرة، فنتأكد منه أولاً
            guard let safe = URL(string: "https://x.invalid" + root + (pieces.first ?? "/")), safe.host == "x.invalid", let clean = URLComponents(url: safe, resolvingAgainstBaseURL: false) else { throw ScriptError(message: "bad path") }
            parts.percentEncodedPath = clean.percentEncodedPath
            url = parts.url ?? base
            if pieces.count > 1 {
                url = Self.adding(pieces[1].split(separator: "&").map { let pair = $0.split(separator: "=", maxSplits: 1).map { String($0).removingPercentEncoding ?? String($0) }; return (pair[0], pair.count > 1 ? pair[1] : "") }, to: url) ?? url
            }
        }
        var items: [(String, String)] = []
        for (key, value) in (query ?? [:]).sorted(by: { $0.key < $1.key }) { if let text = try fill(value) { items.append((key, text)) } }
        var payload = try body.flatMap(fill)
        for (key, value) in given.sorted(by: { $0.key < $1.key }) where !used.contains(key) && value != .null {
            if method == "GET" { items.append((key, value.stringValue ?? value.text)) } else if payload == nil || payload?.objectValue != nil { payload = payload ?? [:]; payload?[key] = value }
        }
        if let text = payload?["query"]?.stringValue, text.range(of: "\\b(mutation|subscription)\\b", options: [.regularExpression, .caseInsensitive]) != nil { throw ScriptError(message: "this request changes data. Widgets can only read") }
        guard let final = Self.adding(items, to: url), final.host?.lowercased() == link.host, final.scheme == base.scheme, final.port == base.port else { throw ScriptError(message: "bad address") }
        var request = URLRequest(url: final, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = method
        if let payload, method == "POST" {
            request.httpBody = payload.data
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }
}

// MARK: قيم من الاختصارات

/// أي قيمة يرسلها تطبيق الاختصارات، مع آخر قراءاتها.
enum ServiceInbox {
    static let slug = "shortcuts"
    private static var file: URL { SharedStore.shared.root.appendingPathComponent("inbox.json") }

    static var all: [String: JSONValue] {
        get { (try? Data(contentsOf: file)).flatMap { JSONValue.parse($0) }?.objectValue ?? [:] }
        set { try? JSONValue.object(newValue).data.write(to: file, options: .atomic) }
    }

    static func save(_ name: String, _ text: String, now: Date = Date()) {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)), at = JSONValue.number((now.timeIntervalSince1970 * 1000).rounded())
        guard !name.isEmpty else { return }
        let clean = String(text.prefix(20000)), value: JSONValue
        if let json = JSONValue.parse(clean), json != .null { value = json } else { value = .string(clean) }
        var all = Self.all
        var history = all[name]?["history"]?.arrayValue ?? []
        if value.doubleValue != nil { history = Array((history + [["value": value, "at": at]]).suffix(60)) }
        all[name] = ["value": value, "at": at, "history": .array(history)]
        Self.all = all
    }
}

// MARK: التشغيل

extension ServiceLink {
    /// جاهز للقراءة: ما يحتاج مفتاح، أو مفتاحه محفوظ
    var isReady: Bool {
        guard let direct else { return true }
        return direct.auth == .none || ServiceCredential.load(slug, direct.host) != nil
    }

    func client(_ direct: DirectLink) throws -> MCPClient {
        let link = self
        return MCPClient(url: try DirectLink.check(direct.url), key: slug, era: direct.era) { try await link.send($0, direct) }
    }

    /// يوقّع الطلب ويرسله، ويجدد الدخول مرة وحدة إذا انتهى.
    func send(_ request: URLRequest, _ direct: DirectLink) async throws -> WebReply {
        guard direct.auth != .none else { return try await DirectHTTP.send(direct.signed(request, nil), follow: direct.kind == .api && !direct.isLocal) }
        let secret = try await ServiceCredential.fresh(slug, direct.host)
        let reply = try await DirectHTTP.send(direct.signed(request, secret.value))
        guard reply.status == 401, direct.auth == .oauth else { return reply }
        let next = try await ServiceCredential.fresh(slug, direct.host, replacing: secret.value)
        return try await DirectHTTP.send(direct.signed(request, next.value))
    }

    func run(_ direct: DirectLink, _ tool: ServiceTool, _ arguments: JSONValue) async throws -> JSONValue {
        switch direct.kind {
        case .inbox:
            let all = ServiceInbox.all
            guard let name = arguments["name"]?.stringValue else { return .object(all) }
            guard let value = all[name] else { throw ScriptError(message: "no value named \(name) yet") }
            return value
        case .mcp:
            do { return try await client(direct).call(tool, ServiceBook.fit(arguments, to: tool)) } catch is MCPClient.NeedsAccess { throw ScriptError(message: "the service rejected the sign-in. The user must connect it again in the app") }
        case .api:
            guard let call = tool.call else { throw ScriptError(message: "this tool has no request") }
            let reply = try await send(try call.request(direct, arguments), direct)
            guard (200..<300).contains(reply.status) else {
                throw ScriptError(message: [401, 403].contains(reply.status) ? "the service rejected the key (\(reply.status)): \(ServiceBook.reason(reply))" : ServiceBook.reason(reply))
            }
            let data = try DataReader.read(reply.data, type: reply.header("Content-Type") ?? "", format: call.format)
            guard let path = call.pick, !path.isEmpty else { return data }
            return data.at(path: path) ?? data
        }
    }
}

extension ServiceBook {
    /// سبب الفشل من رد أي خدمة
    static func reason(_ reply: WebReply) -> String {
        if (300..<400).contains(reply.status) { return "the address moved to \(reply.header("Location").flatMap { URL(string: $0)?.host } ?? "another site")" }
        let json = JSONValue.parse(reply.data)
        let why = [json?["error"]?["message"], json?["error_description"], json?["error"], json?["message"], json?["detail"], json?["errors"]?.arrayValue?.first?["message"]].compactMap { $0?.stringValue }.first ?? ""
        return String("HTTP \(reply.status) \(why)".prefix(260)).trimmingCharacters(in: .whitespaces)
    }

    /// بيانات عامة بدون حساب ولا مفتاح؟ غيرها كله خاص، حتى لو الخدمة انحذفت.
    static func isPrivate(_ link: ServiceLink?) -> Bool {
        guard let direct = link?.direct else { return true }
        return direct.kind == .inbox || direct.auth != .none || direct.isLocal
    }

    /// عنوان غير معروف ما ينجمع مع بيانات خاصة من مكان ثاني، عشان ما تطلع له عن طريق حقول الطلب.
    static func conflict(_ services: [String], device: Bool) -> String? {
        let all = links(), mine = services.map { slug in (slug, all.first { $0.slug == slug }) }
        for (slug, link) in mine {
            guard let direct = link?.direct, direct.kind != .inbox, direct.mixes != true else { continue }
            if device || mine.contains(where: { $0.0 != slug && isPrivate($0.1) }) {
                return "\(slug) is not a known service, so it cannot be used together with the user's other private data. The user can allow it in Settings, \(L("التطبيقات المربوطة")), by opening \(link?.name ?? slug)."
            }
        }
        return nil
    }
}
