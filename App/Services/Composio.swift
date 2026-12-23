import AuthenticationServices
import Foundation
import Observation
import UIKit
import WidgetKit

/// تطبيق من قائمة كومبوسيو.
struct Toolkit: Codable, Hashable, Identifiable, Sendable {
    var slug: String
    var name: String
    var about: String
    var logo: String?
    var tools: Int
    var categories: [String]
    /// كيف ينربط: مجاناً بتطبيق كومبوسيو، أو بمفتاح من الخدمة نفسها، أو يحتاج إعداد في موقعهم
    var link: Link
    var id: String { slug }

    enum Link: Codable, Hashable, Sendable { case managed, key(String), none, manual }

    init?(_ item: JSONValue) {
        guard let slug = item["slug"]?.stringValue?.lowercased() else { return nil }
        let meta = item["meta"]
        self.slug = slug
        name = item["name"]?.stringValue ?? slug
        about = meta?["description"]?.stringValue ?? ""
        logo = meta?["logo"]?.stringValue ?? item["logo"]?.stringValue
        tools = meta?["tools_count"]?.intValue ?? 0
        categories = (meta?["categories"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue }
        func list(_ key: String) -> [String] { (item[key]?.arrayValue ?? []).compactMap(\.stringValue) }
        if item["no_auth"]?.boolValue == true { link = .none }
        else if !list("composio_managed_auth_schemes").isEmpty { link = .managed }
        else if let scheme = list("auth_schemes").first(where: { ["API_KEY", "BEARER_TOKEN", "BASIC"].contains($0.uppercased()) }) { link = .key(scheme.uppercased()) }
        else { link = .manual }
    }
}

/// حساب مربوط عند كومبوسيو.
struct ServiceAccount: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var toolkit: String
    var userID: String
    var status: String
    var label: String?
    var date: String?
    var isActive: Bool { status == "ACTIVE" }

    init?(_ item: JSONValue) {
        guard let id = item["id"]?.stringValue, let slug = item["toolkit"]?["slug"]?.stringValue else { return nil }
        self.id = id
        toolkit = slug.lowercased()
        userID = item["user_id"]?.stringValue ?? "default"
        status = item["is_disabled"]?.boolValue == true ? "DISABLED" : (item["status"]?.stringValue ?? "").uppercased()
        label = item["alias"]?.stringValue ?? item["word_id"]?.stringValue
        date = item["created_at"]?.stringValue
    }
}

@Observable @MainActor
final class Composio: NSObject {
    static let shared = Composio()
    nonisolated static let dashboard = URL(string: "https://dashboard.composio.dev")!

    private(set) var key: String
    private(set) var accounts: [ServiceAccount]
    private(set) var toolkits: [Toolkit]
    /// اللي شغّلها المستخدم للويدجت
    private(set) var links: [ServiceLink]
    private(set) var busy: Set<String> = []
    private(set) var isLoading = false
    var problem: String?

    /// للاختبارات فقط: يرد بدل الشبكة
    var transport: (@Sendable (URLRequest) async throws -> (Data, Int))?
    private var webSession: ASWebAuthenticationSession?

    var isConnected: Bool { !key.isEmpty }
    var active: [ServiceAccount] { accounts.filter(\.isActive) }

    private override init() {
        key = ServiceBook.key ?? ""
        accounts = Self.saved("composio.accounts") ?? []
        toolkits = Self.saved("composio.toolkits") ?? []
        links = ServiceBook.links().filter { $0.direct == nil }
        super.init()
    }

    // MARK: المحفوظ

    static func folder() -> URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }
    static func saved<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: folder().appendingPathComponent(name + ".json"))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    static func keep<T: Encodable>(_ value: T, _ name: String) {
        try? FileManager.default.createDirectory(at: folder(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(value).write(to: folder().appendingPathComponent(name + ".json"), options: .atomic)
    }

    private func persist() {
        ServiceBook.save(links)
        Self.keep(accounts, "composio.accounts")
    }

    // MARK: الطلبات

    private func send(_ method: String, _ path: String, query: [String: String] = [:], body: JSONValue? = nil, key custom: String? = nil) async throws -> JSONValue {
        var parts = URLComponents(string: "\(ServiceBook.base)/\(path)")!
        if !query.isEmpty { parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: parts.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = method
        request.setValue(custom ?? key, forHTTPHeaderField: "x-api-key")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body.data
        }
        let data: Data, status: Int
        if let transport { (data, status) = try await transport(request) } else {
            let (d, response) = try await URLSession.shared.data(for: request)
            (data, status) = (d, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
        let json = JSONValue.parse(data)
        guard (200..<300).contains(status) else {
            let why = json?["error"]?["message"]?.stringValue ?? json?["message"]?.stringValue ?? json?["error"]?.stringValue ?? ""
            switch status {
            case 401: throw LLMError(message: L("كومبوسيو ما قبل المفتاح. انسخه من جديد من صفحة المفاتيح."), param: "401")
            case 403: throw LLMError(message: L("المفتاح ما له هذي الصلاحية. إذا كان محدود، سوّ واحد جديد بالصلاحيات المكتوبة تحت.\n\(why)"), param: "403")
            case 429: throw LLMError(message: L("وصلت حد كومبوسيو. جرب بعد شوي."), retryable: true)
            default: throw LLMError(message: L("كومبوسيو رد بخطأ (\(status)). \(why)"), param: "\(status)")
            }
        }
        return json ?? .null
    }

    /// كل الصفحات، بحد معقول
    private func all(_ path: String, query: [String: String], pages: Int = 6, key: String? = nil) async throws -> [JSONValue] {
        var out: [JSONValue] = [], query = query
        for _ in 0..<pages {
            let page = try await send("GET", path, query: query, key: key)
            out += page["items"]?.arrayValue ?? []
            guard let next = page["next_cursor"]?.stringValue, !next.isEmpty, next != query["cursor"] else { break }
            query["cursor"] = next
        }
        return out
    }

    // MARK: المفتاح

    /// يتأكد من المفتاح قبل ما يحفظه، ويجيب كل التطبيقات المتصلة.
    func connect(_ raw: String) async {
        let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let list = try await all("connected_accounts", query: ["limit": "100"], key: candidate)
            key = candidate
            SecretStore.setWidgetSecret(ServiceBook.keyName, host: ServiceBook.host, value: candidate)
            accounts = list.compactMap(ServiceAccount.init)
            problem = nil
            persist()
            await loadToolkits()
        } catch { problem = error.localizedDescription }
    }

    func disconnect() {
        key = ""
        SecretStore.setWidgetSecret(ServiceBook.keyName, host: ServiceBook.host, value: "")
        accounts = []
        links = []
        problem = nil
        persist()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func refresh() async {
        guard isConnected, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            accounts = try await all("connected_accounts", query: ["limit": "100"]).compactMap(ServiceAccount.init)
            // حساب انحذف أو انفصل من موقعهم: نوقفه هنا
            links.removeAll { link in !accounts.contains { $0.id == link.accountID && $0.isActive } }
            problem = nil
            persist()
        } catch { problem = error.localizedDescription }
        if toolkits.isEmpty { await loadToolkits() }
    }

    /// قائمة كل التطبيقات، الأكثر استخداماً أولاً. تنحفظ على الجهاز وتتجدد كل يوم.
    func loadToolkits(force: Bool = false) async {
        let last = UserDefaults.standard.double(forKey: "composio.toolkits.date")
        guard isConnected, force || toolkits.isEmpty || Date().timeIntervalSince1970 - last > 86400 else { return }
        do {
            let list = try await all("toolkits", query: ["limit": "500", "sort_by": "usage"]).compactMap(Toolkit.init)
            guard !list.isEmpty else { return }
            toolkits = list
            Self.keep(list, "composio.toolkits")
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "composio.toolkits.date")
        } catch { if toolkits.isEmpty { problem = error.localizedDescription } }
    }

    // MARK: التشغيل

    func toolkit(_ slug: String) -> Toolkit? { toolkits.first { $0.slug == slug } }
    func title(_ slug: String) -> String { toolkit(slug)?.name ?? links.first { $0.slug == slug }?.name ?? slug.replacingOccurrences(of: "_", with: " ").capitalized }
    func isAlone(_ account: ServiceAccount) -> Bool { accounts.filter { $0.toolkit == account.toolkit }.count == 1 }
    func isOn(_ account: ServiceAccount) -> Bool { links.contains { $0.accountID == account.id } }

    /// يشغّل التطبيق للويدجت: ينزّل أدواته ويحفظ القراءة منها. حساب واحد لكل تطبيق.
    func enable(_ account: ServiceAccount) async {
        guard !busy.contains(account.toolkit) else { return }
        busy.insert(account.toolkit)
        defer { busy.remove(account.toolkit) }
        do {
            let list = try await all("tools", query: ["toolkit_slug": account.toolkit, "limit": "500", "include_deprecated": "false", "toolkit_versions": "latest"])
            let tools = list.compactMap { ServiceTool($0) }
            guard !tools.isEmpty else { throw LLMError(message: L("هذا التطبيق ما له أدوات متاحة الآن.")) }
            let link = ServiceLink(slug: account.toolkit, name: title(account.toolkit), accountID: account.id, userID: account.userID, tools: tools.filter(\.readOnly))
            links.removeAll { $0.slug == account.toolkit }
            links.append(link)
            links.sort { $0.name < $1.name }
            problem = nil
            persist()
            links = ServiceBook.links().filter { $0.direct == nil }
            // الوصف الكامل للمساعد فقط
            let full = Dictionary(list.compactMap { item in item["slug"]?.stringValue.map { ($0, JSONValue.object(["about": item["description"] ?? .null, "input": item["input_parameters"] ?? .null])) } }, uniquingKeysWith: { a, _ in a })
            Self.keep(full, "tools." + account.toolkit)
            _ = await LogoStore.shared.image(account.toolkit)
            WidgetCenter.shared.reloadAllTimelines()
        } catch { problem = error.localizedDescription }
    }

    /// وصف أداة كامل بحقولها، للمساعد
    func manual(_ slug: String, _ tool: String) -> JSONValue? {
        let all: [String: JSONValue]? = Self.saved("tools." + slug)
        return all?[tool]
    }

    func disable(_ slug: String) {
        links.removeAll { $0.slug == slug }
        persist()
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: ربط تطبيق جديد

    /// يفتح صفحة الدخول عند كومبوسيو، وينتظر لين يصير الحساب متصل، ثم يشغّله.
    func link(_ slug: String, _ kind: Toolkit.Link) async {
        guard !busy.contains(slug) else { return }
        busy.insert(slug)
        problem = nil
        var linked: ServiceAccount?
        do {
            let config = try await authConfig(slug, kind)
            // نفس المستخدم اللي عنده باقي الحسابات، عشان كلها تطلع مع بعض
            let user = Dictionary(grouping: accounts, by: \.userID).max { $0.value.count < $1.value.count }?.key ?? "widgety"
            var body: JSONValue = ["auth_config_id": .string(config), "user_id": .string(user), "callback_url": "widgety://linked"]
            let session: JSONValue
            do { session = try await send("POST", "connected_accounts/link", body: body) } catch let error as LLMError where ["400", "422"].contains(error.param) {
                // إذا ما قبلوا رابط الرجوع نفتح الصفحة بدونه، والتطبيق يعرف الحالة بنفسه
                body["callback_url"] = nil
                session = try await send("POST", "connected_accounts/link", body: body)
            }
            guard let page = session["redirect_url"]?.stringValue.flatMap({ URL(string: $0) }), page.scheme == "https",
                  let id = session["connected_account_id"]?.stringValue else { throw LLMError(message: L("كومبوسيو ما رجع صفحة الدخول.")) }
            linked = try await wait(page, id)
        } catch is CancellationError {} catch { problem = error.localizedDescription }
        busy.remove(slug)
        await refresh()
        if let linked { await enable(linked) }
    }

    private func authConfig(_ slug: String, _ kind: Toolkit.Link) async throws -> String {
        let known = try await send("GET", "auth_configs", query: ["toolkit_slug": slug, "limit": "20"])["items"]?.arrayValue ?? []
        if let ready = known.first(where: { $0["status"]?.stringValue != "DISABLED" && $0["is_disabled"]?.boolValue != true && ($0["toolkit"]?["slug"]?.stringValue ?? slug).lowercased() == slug }), let id = ready["id"]?.stringValue { return id }
        var config: JSONValue = ["type": "use_composio_managed_auth", "credentials": [:]]
        if case .key(let scheme) = kind { config = ["type": "use_custom_auth", "authScheme": .string(scheme), "credentials": [:]] }
        let made = try await send("POST", "auth_configs", body: ["toolkit": ["slug": .string(slug)], "auth_config": config])
        guard let id = made["auth_config"]?["id"]?.stringValue ?? made["id"]?.stringValue else { throw LLMError(message: L("ما قدرنا نجهز الربط لهذا التطبيق.")) }
        return id
    }

    private func wait(_ page: URL, _ id: String) async throws -> ServiceAccount {
        var closed = false
        let session = ASWebAuthenticationSession(url: page, callback: .customScheme("widgety")) { _, _ in Task { @MainActor in closed = true } }
        session.presentationContextProvider = ChatGPTAuth.shared
        webSession = session
        defer { session.cancel(); webSession = nil }
        guard session.start() else { throw LLMError(message: L("ما قدرنا نفتح صفحة الدخول.")) }
        var after = 0
        let limit = Date().addingTimeInterval(600)
        while Date() < limit {
            try await Task.sleep(for: .seconds(2))
            if let account = try? await send("GET", "connected_accounts/\(id)"), let ready = ServiceAccount(account) {
                if ready.isActive { return ready }
                if ["FAILED", "EXPIRED"].contains(ready.status) { throw LLMError(message: L("الربط ما اكتمل: \(account["status_reason"]?.stringValue ?? L("انرفض الدخول")).")) }
            }
            // المستخدم قفل الصفحة: نعطيه لحظات احتياط ثم نوقف
            if closed { after += 1 }
            if after > 3 { throw CancellationError() }
        }
        throw LLMError(message: L("انتهى وقت الربط. جرب مرة ثانية."))
    }
}
