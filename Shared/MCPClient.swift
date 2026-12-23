import Foundation

/// عميل MCP عبر HTTP. يبدأ بالإصدار الجديد (بدون جلسات)، وإذا الخادم قديم يرجع للمصافحة والجلسة.
/// المرجع: modelcontextprotocol.io/specification/2026-07-28
struct MCPClient: Sendable {
    static let modern = "2026-07-28", legacy = "2025-11-25"

    let url: URL
    /// اسم الخدمة، لحفظ الجلسة القديمة بين الطلبات
    let key: String
    /// إصدار الخادم إذا عرفناه من قبل
    var era: String?
    let send: @Sendable (URLRequest) async throws -> WebReply

    /// الخادم يطلب دخول. يحمل رده عشان نعرف وين صفحة الدخول.
    struct NeedsAccess: Error { var reply: WebReply }

    // MARK: الأدوات

    func tools() async throws -> (tools: [JSONValue], era: String) {
        var out: [JSONValue] = [], params: [String: JSONValue] = [:], client = self
        for _ in 0..<12 {
            let (page, version) = try await client.request("tools/list", params)
            client.era = version
            out += page["tools"]?.arrayValue ?? []
            guard let next = page["nextCursor"]?.stringValue, !next.isEmpty, params["cursor"]?.stringValue != next else { break }
            params["cursor"] = .string(next)
        }
        return (out, client.era ?? Self.legacy)
    }

    func call(_ tool: ServiceTool, _ arguments: JSONValue) async throws -> JSONValue {
        var headers: [String: String] = [:]
        for (path, name) in tool.headers ?? [:] { if let value = arguments.at(path: path)?.stringValue { headers["Mcp-Param-" + name] = Self.header(value) } }
        return try Self.unwrap(try await request("tools/call", ["name": .string(tool.slug), "arguments": arguments], headers).result)
    }

    /// البيانات المنظمة أولاً، وإلا النص. وإذا النص JSON نفكه.
    static func unwrap(_ result: JSONValue) throws -> JSONValue {
        if result["resultType"]?.stringValue == "input_required" { throw ScriptError(message: "this tool asks the user for more input, which a widget cannot give") }
        let parts = (result["content"]?.arrayValue ?? []).compactMap { $0["text"]?.stringValue ?? $0["resource"]?["text"]?.stringValue }
        if result["isError"]?.boolValue == true { throw ScriptError(message: String((parts.first ?? "the tool failed").prefix(300))) }
        if let data = result["structuredContent"] { return data }
        let values = parts.map { text -> JSONValue in
            if let json = JSONValue.parse(text), json.objectValue != nil || json.arrayValue != nil { return json }
            return .string(text)
        }
        guard values.count == 1 else { return ["items": .array(values)] }
        if case .string(let text) = values[0] { return ["text": .string(text)] }
        return values[0]
    }

    // MARK: الطلبات

    func request(_ method: String, _ params: [String: JSONValue] = [:], _ headers: [String: String] = [:]) async throws -> (result: JSONValue, era: String) {
        if era.map({ $0 >= Self.modern }) ?? true {
            let reply = try await send(message(method, params, version: era ?? Self.modern, headers: headers))
            let body = Self.answer(reply.data)
            if let result = body?["result"] { return (result, era ?? Self.modern) }
            if [401, 403, 429].contains(reply.status) || era != nil { throw Self.failure(reply, body) }
            let code = body?["error"]?["code"]?.intValue ?? 0
            if (-32022 ... -32020).contains(code) {
                // خادم جديد: نكمل فقط إذا يعرف إصدار قديم
                let known = (body?["error"]?["data"]?["supported"]?.arrayValue ?? []).compactMap(\.stringValue).filter { $0 < Self.modern }
                guard code == -32022, let best = known.max() else { throw Self.failure(reply, body) }
                return try await old(method, params, best)
            }
            return try await old(method, params, Self.legacy)
        }
        return try await old(method, params, era ?? Self.legacy)
    }

    /// الإصدارات من 2025: مصافحة، ثم رقم جلسة مع كل طلب.
    private func old(_ method: String, _ params: [String: JSONValue], _ version: String) async throws -> (JSONValue, String) {
        var session = await MCPSessions.shared.get(key, url)
        let cached = session != nil
        for attempt in 0..<2 {
            let current: MCPSessions.Session
            if let session { current = session } else {
                current = try await open(version)
                await MCPSessions.shared.set(key, url, current)
            }
            let reply = try await send(message(method, params, version: current.version, session: current.id))
            let body = Self.answer(reply.data)
            if let result = body?["result"] { return (result, current.version) }
            // الجلسة انتهت عند الخادم: نفتح وحدة جديدة مرة وحدة
            if attempt == 0, cached, [400, 404].contains(reply.status) { session = nil; continue }
            throw Self.failure(reply, body)
        }
        throw ScriptError(message: "the server closed the session")
    }

    private func open(_ version: String) async throws -> MCPSessions.Session {
        let reply = try await send(message("initialize", ["protocolVersion": .string(version), "capabilities": [:], "clientInfo": Self.info], version: version))
        let body = Self.answer(reply.data)
        guard let result = body?["result"] else { throw Self.failure(reply, body) }
        let session = MCPSessions.Session(version: result["protocolVersion"]?.stringValue ?? version, id: reply.header("Mcp-Session-Id"), date: Date())
        _ = try? await send(message("notifications/initialized", [:], version: session.version, session: session.id, note: true))
        return session
    }

    private static let info: JSONValue = ["name": "MedoWidgy", "version": "1.9"]

    private func message(_ method: String, _ params: [String: JSONValue], version: String, session: String? = nil, headers: [String: String] = [:], note: Bool = false) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        var params = params
        if method != "initialize" { request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version") }
        if version >= Self.modern {
            params["_meta"] = ["io.modelcontextprotocol/protocolVersion": .string(version), "io.modelcontextprotocol/clientInfo": Self.info, "io.modelcontextprotocol/clientCapabilities": [:]]
            request.setValue(method, forHTTPHeaderField: "Mcp-Method")
            if method == "tools/call", let name = params["name"]?.stringValue { request.setValue(Self.header(name), forHTTPHeaderField: "Mcp-Name") }
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        }
        if let session { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
        var body: [String: JSONValue] = ["jsonrpc": "2.0", "method": .string(method)]
        if !note { body["id"] = .number(Double(Int.random(in: 1...1_000_000))) }
        if !params.isEmpty { body["params"] = .object(params) }
        request.httpBody = JSONValue.object(body).data
        return request
    }

    /// قيمة آمنة داخل الترويسة، وغير اللاتيني يترمز حسب المواصفة.
    static func header(_ value: String) -> String {
        let safe = !value.isEmpty && value.utf8.allSatisfy { (0x20...0x7E).contains($0) } && value.first != " " && value.last != " " && !(value.hasPrefix("=?base64?") && value.hasSuffix("?="))
        return safe ? value : "=?base64?\(Data(value.utf8).base64EncodedString())?="
    }

    /// الرد إما JSON مباشر أو بث SSE آخره الرد. يرجع nil إذا الرد ما وصل بعد.
    static func answer(_ data: Data) -> JSONValue? {
        func final(_ json: JSONValue) -> JSONValue? {
            (json.arrayValue ?? [json]).first { $0["method"] == nil && ($0["result"] != nil || $0["error"] != nil) }
        }
        if let json = JSONValue.parse(data) { return final(json) }
        var pending = ""
        for line in String(decoding: data, as: UTF8.self).components(separatedBy: .newlines) {
            guard line.hasPrefix("data:") else { if line.isEmpty { pending = "" }; continue }
            pending += (pending.isEmpty ? "" : "\n") + line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if let json = JSONValue.parse(pending) { pending = ""; if let done = final(json) { return done } }
        }
        return nil
    }

    private static func failure(_ reply: WebReply, _ body: JSONValue?) -> Error {
        if reply.status == 401 { return NeedsAccess(reply: reply) }
        let why = body?["error"]?["message"]?.stringValue ?? ServiceBook.reason(reply)
        return ScriptError(message: String(why.prefix(300)))
    }
}

/// جلسات الخوادم القديمة، في الذاكرة فقط.
actor MCPSessions {
    struct Session: Sendable { var version: String; var id: String?; var date: Date }
    static let shared = MCPSessions()
    private var all: [String: Session] = [:]

    func get(_ key: String, _ url: URL) -> Session? { all[key + url.absoluteString].flatMap { Date().timeIntervalSince($0.date) < 600 ? $0 : nil } }
    func set(_ key: String, _ url: URL, _ session: Session) { all[key + url.absoluteString] = session }
    func clear() { all = [:] }
}

extension ServiceTool {
    /// أداة من خادم MCP. ترجع nil إذا تعريفها مخالف للمواصفة.
    init?(mcp item: JSONValue) {
        guard let name = item["name"]?.stringValue else { return nil }
        let schema = item["inputSchema"] ?? [:], notes = item["annotations"]
        guard let headers = Self.headers(schema) else { return nil }
        let snake = name.replacing(/([a-z0-9])([A-Z])/) { "\($0.1)_\($0.2)" }.map { $0.isLetter || $0.isNumber ? $0 : "_" }
        let reads: Bool
        if notes?["destructiveHint"]?.boolValue == true { reads = false } else { reads = notes?["readOnlyHint"]?.boolValue ?? Self.reads(String(snake), tags: []) }
        self.init(slug: name, name: item["title"]?.stringValue ?? notes?["title"]?.stringValue ?? name, about: String((item["description"]?.stringValue ?? "").prefix(180)),
                  readOnly: reads, fields: schema["properties"]?.objectValue?.keys.sorted() ?? [], headers: headers.isEmpty ? nil : headers)
    }

    /// الحقول اللي يطلبها الخادم في الترويسة أيضاً (x-mcp-header)
    static func headers(_ schema: JSONValue) -> [String: String]? {
        var out: [String: String] = [:]
        var valid = true
        func walk(_ node: JSONValue, _ path: String) {
            for (key, value) in node["properties"]?.objectValue ?? [:] {
                let here = path.isEmpty ? key : path + "." + key
                if let mark = value["x-mcp-header"] {
                    let name = mark.stringValue ?? "", type = value["type"]?.stringValue ?? ""
                    let fine = name.wholeMatch(of: /[A-Za-z0-9!#$%&'*+\-.^_`|~]+/) != nil && ["string", "integer", "boolean"].contains(type) && !out.values.contains { $0.lowercased() == name.lowercased() }
                    if fine { out[here] = name } else { valid = false }
                }
                walk(value, here)
            }
        }
        walk(schema, "")
        // علامة في مكان ثاني من التعريف تبطل الأداة
        return valid && schema.text.components(separatedBy: "\"x-mcp-header\"").count - 1 == out.count ? out : nil
    }
}
