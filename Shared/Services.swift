import Foundation

/// أداة وحدة من تطبيق مربوط، بصيغة كومبوسيو.
struct ServiceTool: Codable, Hashable, Sendable, Identifiable {
    var slug: String
    var name: String
    var about: String
    /// كومبوسيو يعلّم كل أداة: قراءة، إضافة، تعديل، حذف. نشغّل اللي تقرأ فقط.
    var readOnly: Bool
    /// أسماء الحقول فقط. الوصف الكامل يبقى في التطبيق، لأن ذاكرة الويدجت صغيرة.
    var fields: [String]
    /// طلب الـAPI، للخدمات المربوطة مباشرة
    var call: ServiceEndpoint?
    /// حقول MCP اللي تنرسل في الترويسة أيضاً
    var headers: [String: String]?
    var id: String { slug }

    init(slug: String, name: String, about: String, readOnly: Bool, fields: [String], call: ServiceEndpoint? = nil, headers: [String: String]? = nil) {
        self.slug = slug; self.name = name; self.about = about; self.readOnly = readOnly; self.fields = fields; self.call = call; self.headers = headers
    }

    init?(_ item: JSONValue) {
        guard let slug = item["slug"]?.stringValue else { return nil }
        self.slug = slug
        name = item["name"]?.stringValue ?? slug
        about = String((item["human_description"]?.stringValue ?? item["description"]?.stringValue ?? "").prefix(180))
        fields = item["input_parameters"]?["properties"]?.objectValue?.keys.sorted() ?? []
        readOnly = Self.reads(slug, tags: (item["tags"]?.arrayValue ?? []).compactMap(\.stringValue))
    }

    /// العلامة أولاً. أداة بدون علامة نقبلها فقط إذا اسمها قراءة صريحة وما فيه أي فعل تعديل.
    static func reads(_ slug: String, tags: [String]) -> Bool {
        if tags.contains(where: { ["createHint", "updateHint", "destructiveHint"].contains($0) }) { return false }
        if tags.contains("readOnlyHint") { return true }
        let words = Set(slug.uppercased().split(separator: "_").map(String.init))
        let changes: Set = ["CREATE", "ADD", "UPDATE", "DELETE", "REMOVE", "SEND", "POST", "PUT", "PATCH", "SET", "MODIFY", "MOVE", "ARCHIVE", "CANCEL", "REPLY", "FORWARD", "UPLOAD", "INSERT",
                            "MERGE", "CLOSE", "REOPEN", "START", "STOP", "PAUSE", "PLAY", "SKIP", "TRASH", "WATCH", "FOLLOW", "UNFOLLOW", "SAVE", "EDIT", "REFUND", "CAPTURE", "PAY", "RUN", "EXECUTE", "INVITE", "CLEAR", "WRITE", "ENABLE", "DISABLE", "RESET", "APPROVE", "SUBMIT", "TRANSFER", "ASSIGN", "PUBLISH", "DEPLOY", "TRIGGER"]
        return words.isDisjoint(with: changes) && !words.isDisjoint(with: ["GET", "LIST", "FETCH", "SEARCH", "FIND", "RETRIEVE", "QUERY", "READ", "COUNT", "LOOKUP", "DESCRIBE"])
    }
}

/// تطبيق فعّله المستخدم للويدجت: الحساب اللي نستخدمه وأدواته.
struct ServiceLink: Codable, Hashable, Sendable, Identifiable {
    var slug: String
    var name: String
    var accountID: String
    var userID: String
    /// فاضية في قائمة ‎links()، وتنقرأ من ملف التطبيق نفسه مع ‎link(_:)
    var tools: [ServiceTool]
    var count: Int?
    /// مربوطة مباشرة بدون كومبوسيو
    var direct: DirectLink?
    var id: String { slug }
}

/// سجل الخدمات في المساحة المشتركة، يقرأه التطبيق والويدجت. المفتاح نفسه في Keychain وما ينكتب هنا.
enum ServiceBook {
    static let keyName = "_composio"
    static let host = "backend.composio.dev"
    static let base = "https://backend.composio.dev/api/v3.1"

    private static var file: URL { SharedStore.shared.root.appendingPathComponent("services.json") }

    static func links() -> [ServiceLink] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([ServiceLink].self, from: $0) } ?? []
    }

    private static func toolsFile(_ slug: String) -> URL {
        SharedStore.shared.root.appendingPathComponent("service-" + slug.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" } + ".json")
    }

    /// كومبوسيو يحفظ تطبيقاته فقط، والمربوطة مباشرة تبقى.
    static func save(_ links: [ServiceLink]) { write(links + Self.links().filter { $0.direct != nil }) }

    static func save(direct link: ServiceLink) {
        var all = links()
        if let i = all.firstIndex(where: { $0.slug == link.slug }) { all[i] = link } else { all.append(link) }
        write(all)
    }

    static func remove(direct slug: String) { write(links().filter { $0.slug != slug || $0.direct == nil }) }

    private static func write(_ links: [ServiceLink]) {
        for old in Self.links() where !links.contains(where: { $0.slug == old.slug }) { try? FileManager.default.removeItem(at: toolsFile(old.slug)) }
        let light = links.map { link in
            var copy = link
            if !link.tools.isEmpty {
                try? JSONEncoder().encode(link.tools).write(to: toolsFile(link.slug), options: .atomic)
                copy.count = link.tools.filter(\.readOnly).count
            }
            copy.tools = []
            return copy
        }
        try? JSONEncoder().encode(light).write(to: file, options: .atomic)
    }

    static func link(_ slug: String) -> ServiceLink? {
        guard var link = links().first(where: { $0.slug == slug }) else { return nil }
        link.tools = (try? Data(contentsOf: toolsFile(slug))).flatMap { try? JSONDecoder().decode([ServiceTool].self, from: $0) } ?? []
        return link
    }
    static var key: String? { SecretStore.widgetSecret(keyName)?.value }

    /// مواقع معروفة للصور والبيانات العامة. الويدجت اللي يقرأ حساباتك ما يتصل بأي موقع غيرها، عشان بياناتك ما تطلع لمكان ثاني.
    static let trustedHosts = ["googleusercontent.com", "githubusercontent.com", "ytimg.com", "ggpht.com", "scdn.co", "slack-edge.com",
                               "gravatar.com", "logos.composio.dev", "open-meteo.com", "espncdn.com"]

    // MARK: التنفيذ

    /// يختار أول أداة موجودة من الأسماء المطلوبة. الأسماء تتغير بين الإصدارات، فالقالب يعطي أكثر من اسم.
    static func resolve(_ link: ServiceLink, _ wanted: [String]) throws -> ServiceTool {
        for name in wanted {
            guard let tool = link.tools.first(where: { $0.slug.caseInsensitiveCompare(name) == .orderedSame }) else { continue }
            guard tool.readOnly else { throw ScriptError(message: "\(tool.slug) changes data. Widgets can only use tools that read.") }
            return tool
        }
        throw ScriptError(message: "no such tool in \(link.slug): \(wanted.joined(separator: ", "))")
    }

    /// يوفّق أسماء الحقول مع اللي تطلبه الأداة فعلاً (siteUrl و site_url نفس الشي)، ويشيل اللي ما تعرفه.
    static func fit(_ arguments: JSONValue, to tool: ServiceTool) -> JSONValue {
        guard !tool.fields.isEmpty, let given = arguments.objectValue else { return arguments }
        func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let names = Dictionary(tool.fields.map { (plain($0), $0) }, uniquingKeysWith: { a, _ in a })
        var out: [String: JSONValue] = [:]
        for (key, value) in given where value != .null { if let real = tool.fields.contains(key) ? key : names[plain(key)] { out[real] = value } }
        return .object(out)
    }

    static func request(_ link: ServiceLink, _ tool: ServiceTool, _ arguments: JSONValue, key: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "\(base)/tools/execute/\(tool.slug)")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = JSONValue.object(["connected_account_id": .string(link.accountID), "user_id": .string(link.userID),
                                             "arguments": fit(arguments, to: tool)]).data
        return request
    }

    /// يقرأ رد كومبوسيو: ‎successful و data، أو سبب الفشل بكلام مفهوم.
    static func unwrap(_ data: Data?, status: Int) throws -> JSONValue {
        let json = data.flatMap { JSONValue.parse($0) }
        if (200..<300).contains(status), json?["successful"]?.boolValue != false, var body = json?["data"] {
            // بعض الأدوات تلف ردها داخل حقل وحيد
            while let fields = body.objectValue, fields.count == 1, let only = fields.first,
                  ["response_data", "data", "details", "response"].contains(only.key) { body = only.value }
            return body
        }
        let why = json?["error"]?["message"]?.stringValue ?? json?["error"]?.stringValue ?? json?["message"]?.stringValue ?? "HTTP \(status)"
        switch status {
        case 401: throw ScriptError(message: "Composio key was rejected")
        case 429: throw ScriptError(message: "Composio limit reached, try later")
        default: throw ScriptError(message: String(why.prefix(300)))
        }
    }

    static func run(_ link: ServiceLink, _ wanted: [String], _ arguments: JSONValue) async throws -> JSONValue {
        let tool = try resolve(link, wanted)
        if let direct = link.direct { return try await link.run(direct, tool, arguments) }
        guard let key else { throw ScriptError(message: "Composio is not connected") }
        let (data, response) = try await URLSession.shared.data(for: request(link, tool, arguments, key: key))
        return try unwrap(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

extension WidgetDefinition {
    var usesServices: Bool { !(services ?? []).isEmpty }
    /// المواقع المسموحة فعلاً لهذا الويدجت
    var isPrivate: Bool { readsPhone || (usesServices && links.contains { ServiceBook.isPrivate($0) }) }
    var readsPhone: Bool { (device ?? []).contains { DeviceSource(rawValue: $0)?.isPrivate == true } }
    private var links: [ServiceLink?] { let all = ServiceBook.links(); return (services ?? []).map { slug in all.first { $0.slug == slug } } }
    /// الخاص يوصل لمواقع الصور المعروفة وموقع خدمته نفسها فقط
    var openHosts: [String] {
        guard isPrivate else { return hosts }
        let own = links.compactMap { $0?.direct?.host }.filter { !$0.isEmpty }
        return hosts.filter { ScriptHTTP.matches($0, ServiceBook.trustedHosts) || own.contains($0.lowercased()) }
    }
}

/// جسر ‎service.run داخل السكربت. متزامن مثل http، ويشتغل داخل load فقط.
final class ScriptServices: @unchecked Sendable {
    private let allowed: [String]
    private let phone: Bool
    private let open: Bool
    private var calls = 0

    init(_ def: WidgetDefinition, open: Bool) {
        allowed = def.services ?? []
        phone = def.readsPhone
        self.open = open
    }

    func call(_ slug: String, _ tools: String, _ arguments: String) -> String {
        func fail(_ message: String) -> String { JSONValue.object(["error": .string(message)]).text }
        guard open else { return fail("service is only available inside load(ctx)") }
        guard allowed.contains(slug) else { return fail("\(slug) is not in the widget's services list") }
        calls += 1
        guard calls <= 8 else { return fail("too many service calls (max 8 per load)") }
        guard let link = ServiceBook.link(slug) else { return fail("not connected") }
        if let problem = ServiceBook.conflict(allowed, device: phone) { return fail(problem) }
        let wanted = (JSONValue.parse(tools)?.arrayValue ?? []).compactMap(\.stringValue), input = JSONValue.parse(arguments) ?? [:]
        // السكربت على خيط خاص به، فانتظاره ما يوقف شي ثاني
        let box = Box(), done = DispatchSemaphore(value: 0)
        let task = Task.detached {
            do { box.reply = JSONValue.object(["data": try await ServiceBook.run(link, wanted, input)]).text } catch { box.reply = JSONValue.object(["error": .string(error.localizedDescription)]).text }
            done.signal()
        }
        guard done.wait(timeout: .now() + 30) == .success else { task.cancel(); return fail("timed out") }
        return box.reply
    }

    private final class Box: @unchecked Sendable { var reply = "" }
}
