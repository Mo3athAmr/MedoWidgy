import Foundation
import Observation

/// سطر استهلاك: يوم ومزود وموديل.
struct UsageLine: Codable, Hashable, Identifiable, Sendable {
    var day: String
    var host: String
    var model: String
    /// من باقة ChatGPT، يعني ما عليه فاتورة
    var plan: Bool
    var requests = 0
    var input = 0
    var cached = 0
    var written = 0
    var output = 0
    /// مجموع اللي قاله المزود نفسه بالدولار
    var reported: Double?

    var id: String { "\(day)|\(host)|\(model)|\(plan)" }
    var total: Int { input + output }

    mutating func add(_ other: UsageLine) {
        requests += other.requests
        input += other.input
        cached += other.cached
        written += other.written
        output += other.output
        if let more = other.reported { reported = (reported ?? 0) + more }
    }
}

/// سعر مليون توكن بالدولار.
struct ModelPrice: Codable, Hashable, Sendable {
    var input: Double
    var output: Double
    var cacheRead: Double?
    var cacheWrite: Double?

    init(input: Double, output: Double, cacheRead: Double? = nil, cacheWrite: Double? = nil) {
        (self.input, self.output, self.cacheRead, self.cacheWrite) = (input, output, cacheRead, cacheWrite)
    }

    init?(_ json: JSONValue?) {
        guard let input = json?["input"]?.doubleValue, let output = json?["output"]?.doubleValue else { return nil }
        self.init(input: input, output: output, cacheRead: json?["cache_read"]?.doubleValue, cacheWrite: json?["cache_write"]?.doubleValue)
    }

    func cost(_ line: UsageLine) -> Double {
        let fresh = max(line.input - line.cached - line.written, 0)
        return (Double(fresh) * input + Double(line.cached) * (cacheRead ?? input) + Double(line.written) * (cacheWrite ?? input) + Double(line.output) * output) / 1_000_000
    }
}

/// يعد كل طلب يطلع من التطبيق. ينحفظ على الجهاز فقط.
@Observable @MainActor
final class UsageLedger {
    static let shared = UsageLedger()
    private(set) var lines: [UsageLine]
    private(set) var prices: [String: ModelPrice]
    private let folder: URL

    init(folder: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]) {
        self.folder = folder
        func saved<T: Decodable>(_ name: String) -> T? { (try? Data(contentsOf: folder.appendingPathComponent(name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
        lines = saved("usage.json") ?? []
        prices = saved("prices.json") ?? [:]
    }

    static func day(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    func add(_ usage: LLMUsage, _ config: ProviderConfig, now: Date = Date()) {
        guard usage.input + usage.output > 0 else { return }
        if config.kind == .chatGPT { PlanLimit.shared.clear() }
        let line = UsageLine(day: Self.day(now), host: config.host, model: config.model, plan: config.kind == .chatGPT, requests: 1, input: usage.input,
                             cached: usage.cached, written: usage.written, output: usage.output, reported: usage.cost)
        if let i = lines.firstIndex(where: { $0.id == line.id }) { lines[i].add(line) } else { lines.append(line) }
        save()
    }

    func clear() {
        lines = []
        save()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(lines).write(to: folder.appendingPathComponent("usage.json"), options: .atomic)
    }

    // MARK: القراءة

    /// آخر كم يوم، أو nil للكل
    func since(_ days: Int?, now: Date = Date()) -> [UsageLine] {
        guard let days, let start = Calendar(identifier: .gregorian).date(byAdding: .day, value: 1 - days, to: now) else { return lines }
        let first = Self.day(start)
        return lines.filter { $0.day >= first }
    }

    static func merged(_ lines: [UsageLine]) -> UsageLine {
        lines.reduce(into: UsageLine(day: "", host: "", model: "", plan: false)) { $0.add($1) }
    }

    /// يجمع نفس الموديل من نفس المزود في سطر واحد، الأكثر استهلاكاً أولاً
    static func byModel(_ lines: [UsageLine]) -> [UsageLine] {
        Dictionary(grouping: lines) { "\($0.host)|\($0.model)|\($0.plan)" }.values.map { group in
            var line = merged(group)
            (line.host, line.model, line.plan) = (group[0].host, group[0].model, group[0].plan)
            return line
        }.sorted { ($0.total, $0.model) > ($1.total, $1.model) }
    }

    /// تكلفة السطر: من المزود إذا رجعها، وإلا من السعر المعلن. nil إذا السعر غير معروف.
    func cost(_ line: UsageLine) -> Double? {
        line.reported ?? prices[Self.priceKey(line)]?.cost(line)
    }

    private static func priceKey(_ line: UsageLine) -> String { line.host + "|" + line.model }

    // MARK: الأسعار

    /// يجيب الأسعار من models.dev للموديلات اللي استخدمها فقط، مرة باليوم.
    func loadPrices() async {
        let wanted = Set(lines.map { Self.priceKey($0) })
        let last = UserDefaults.standard.double(forKey: "prices.date")
        guard !wanted.isEmpty, !wanted.isSubset(of: prices.keys) || Date().timeIntervalSince1970 - last > 86400 else { return }
        guard let url = URL(string: "https://models.dev/api.json"), let (data, _) = try? await URLSession.shared.data(from: url) else { return }
        let found = await Task.detached { Self.match(wanted, in: JSONValue.parse(data) ?? .null) }.value
        guard !found.isEmpty else { return }
        prices.merge(found) { $1 }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "prices.date")
        try? JSONEncoder().encode(prices).write(to: folder.appendingPathComponent("prices.json"), options: .atomic)
    }

    nonisolated static func match(_ wanted: Set<String>, in catalog: JSONValue) -> [String: ModelPrice] {
        let hosts = ["api.anthropic.com": "anthropic", "api.openai.com": "openai", "openrouter.ai": "openrouter", "opencode.ai": "opencode", "api.groq.com": "groq", "api.deepseek.com": "deepseek",
                     "api.x.ai": "xai", "api.mistral.ai": "mistral", "generativelanguage.googleapis.com": "google", "api.together.xyz": "togetherai", "api.moonshot.ai": "moonshotai", "api.z.ai": "zai"]
        var out: [String: ModelPrice] = [:]
        for key in wanted {
            guard let bar = key.firstIndex(of: "|"), let provider = hosts[String(key[..<bar])],
                  let models = catalog[provider]?["models"]?.objectValue else { continue }
            let model = String(key[key.index(after: bar)...])
            // نسخة بتاريخ مثل ‎-20260101 لها نفس سعر الاسم الأساسي
            let plain = model.replacingOccurrences(of: #"-\d{4}-?\d{2}-?\d{2}$"#, with: "", options: .regularExpression)
            if let price = ModelPrice((models[model] ?? models[plain])?["cost"]) { out[key] = price }
        }
        return out
    }
}

/// حالة حد الباقة. ‏OpenAI ما تعطي التطبيقات كم باقي، فنعرف الحد فقط لما يرفض الطلب، وينشال أول ما يرجع يشتغل.
@Observable @MainActor
final class PlanLimit {
    static let shared = PlanLimit()
    nonisolated static let code = "plan_limit"
    nonisolated static let page = URL(string: "https://chatgpt.com/settings/usage")!

    private(set) var hitAt: Date? = UserDefaults.standard.object(forKey: "plan.limit") as? Date

    func reached() {
        hitAt = Date()
        UserDefaults.standard.set(hitAt, forKey: "plan.limit")
    }

    func clear() {
        guard hitAt != nil else { return }
        hitAt = nil
        UserDefaults.standard.removeObject(forKey: "plan.limit")
    }
}
