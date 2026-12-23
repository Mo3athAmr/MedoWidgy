import Foundation
import Observation

enum APIKind: String, Codable, CaseIterable, Identifiable {
    case anthropic, openAI, responses
    /// حساب ChatGPT نفسه بدل مفتاح API
    case chatGPT
    var id: String { rawValue }
    var title: String {
        switch self {
        case .anthropic: return "Anthropic Messages"
        case .openAI: return "OpenAI Chat Completions"
        case .responses: return "OpenAI Responses"
        case .chatGPT: return L("حساب ChatGPT")
        }
    }
    /// الصيغ اللي يختارها المستخدم بيده
    static let manual: [APIKind] = [.anthropic, .openAI, .responses]
    var hasNativeSearch: Bool { self != .openAI }
}

enum Effort: String, Codable, CaseIterable, Identifiable {
    case auto, low, medium, high, xhigh
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return L("افتراضي الموديل")
        case .low: return L("سريع")
        case .medium: return L("متوازن")
        case .high: return L("عالي")
        case .xhigh: return L("أقصى جودة")
        }
    }
}

struct ModelInfo: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var name: String
    var vision: Bool?
    var efforts: [String]?
}

struct ProviderConfig: Codable, Equatable {
    var kind: APIKind = .anthropic
    var baseURL = "https://api.anthropic.com"
    var model = "claude-opus-5-6"
    var vision = true
    var webSearch = true
    var effort: Effort = .high

    static let presets: [(name: String, config: ProviderConfig)] = [
        (L("حساب ChatGPT"), ProviderConfig(kind: .chatGPT, baseURL: ChatGPTAuth.resource, model: "", effort: .auto)),
        ("Claude API", ProviderConfig()),
        ("OpenAI", ProviderConfig(kind: .responses, baseURL: "https://api.openai.com/v1", model: "", effort: .auto)),
        ("OpenRouter", ProviderConfig(kind: .openAI, baseURL: "https://openrouter.ai/api/v1", model: "", effort: .auto)),
        ("OpenCode Zen", ProviderConfig(kind: .openAI, baseURL: "https://opencode.ai/zen/v1", model: "", effort: .auto))
    ]

    var host: String { URL(string: baseURL)?.host ?? "" }
    var isOfficialAnthropic: Bool { host == "api.anthropic.com" }

    /// يقبل الرابط بأي شكل: مع /v1 أو بدونه، أو رابط الإندبوينت كامل.
    func endpoint(_ path: String) -> URL? {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        for tail in ["/chat/completions", "/messages", "/responses", "/models"] where base.hasSuffix(tail) {
            base.removeLast(tail.count)
        }
        let versioned = base.range(of: #"/v\d+[a-z0-9]*(/openai)?$"#, options: .regularExpression) != nil
        return URL(string: base + (versioned ? "" : "/v1") + "/" + path)
    }
}

/// مزود محفوظ بكل إعداداته. مفتاحه في Keychain تحت معرّفه، فيبقى حتى لو تغيّر الرابط أو انتقل المستخدم لغيره.
struct SavedProvider: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var config: ProviderConfig
    var models: [ModelInfo] = []
    var isCustom: Bool { !ProviderConfig.presets.contains { $0.name == id } }
}

@Observable @MainActor
final class AppSettings {
    static let shared = AppSettings()

    private(set) var saved: [SavedProvider]
    private(set) var activeID: String
    /// وقت التحميل والتنقل ما نحفظ شي
    private var switching = true

    var provider: ProviderConfig {
        didSet {
            guard !switching, oldValue != provider else { return }
            if oldValue.kind != provider.kind || oldValue.baseURL != provider.baseURL {
                models = []
            }
            store { $0.config = provider }
        }
    }
    var apiKey: String
    /// قائمة الموديلات بعد آخر اختبار ناجح للمزود الحالي
    var models: [ModelInfo] = [] {
        didSet { if !switching { store { $0.models = models } } }
    }
    var active: SavedProvider? { saved.first { $0.id == activeID } }

    private init() {
        let defaults = UserDefaults.standard
        var list = defaults.data(forKey: "providers").map(Self.decodeProviders) ?? []
        for preset in ProviderConfig.presets where !list.contains(where: { $0.id == preset.name }) {
            list.append(SavedProvider(id: preset.name, name: preset.name, config: preset.config))
        }
        var current = defaults.string(forKey: "provider.active")
        if current == nil, let old = defaults.data(forKey: "provider").flatMap({ try? JSONDecoder().decode(ProviderConfig.self, from: $0) }) {
            // من الإصدارات السابقة: مزود واحد ومفتاح مربوط باسم الموقع
            let match = list.firstIndex { item in
                if old.kind == .chatGPT { return item.config.kind == .chatGPT }
                return item.config.kind != .chatGPT && item.config.host == old.host
            }
            if let i = match {
                list[i].config = old
                current = list[i].id
            } else {
                let item = SavedProvider(id: UUID().uuidString, name: old.host.isEmpty ? L("مخصص") : old.host, config: old)
                list.append(item)
                current = item.id
            }
        }
        for item in list where item.config.kind != .chatGPT && SecretStore.apiKey(for: item.id).isEmpty {
            let old = SecretStore.apiKey(for: item.config.host)
            if !old.isEmpty { SecretStore.setAPIKey(old, for: item.id) }
        }
        let chosen = list.first { $0.id == current } ?? list[0]
        saved = list
        activeID = chosen.id
        provider = chosen.config
        models = chosen.models
        apiKey = SecretStore.apiKey(for: chosen.id)
        switching = false
        persist()
    }

    /// يقرأ المزودين واحد واحد: مزود من صيغة انشالت (مثل «تطبيق Claude») ينحذف لحاله وما يضيّع الباقي.
    static func decodeProviders(_ data: Data) -> [SavedProvider] {
        struct Lossy: Decodable {
            let value: SavedProvider?
            init(from decoder: Decoder) throws { value = try? SavedProvider(from: decoder) }
        }
        return ((try? JSONDecoder().decode([Lossy].self, from: data)) ?? []).compactMap(\.value)
    }

    private func store(_ change: (inout SavedProvider) -> Void) {
        guard let i = saved.firstIndex(where: { $0.id == activeID }) else { return }
        change(&saved[i])
        persist()
    }

    private func persist() {
        UserDefaults.standard.set(try? JSONEncoder().encode(saved), forKey: "providers")
        UserDefaults.standard.set(activeID, forKey: "provider.active")
    }

    /// ينتقل لمزود محفوظ، ويرجع معه مفتاحه وموديله وقائمته كما تركها المستخدم.
    func activate(_ id: String) {
        guard let next = saved.first(where: { $0.id == id }), id != activeID else { return }
        switching = true
        activeID = id
        provider = next.config
        models = next.models
        apiKey = SecretStore.apiKey(for: id)
        switching = false
        persist()
    }

    @discardableResult
    func addCustom(name: String = L("مزود جديد")) -> String {
        let item = SavedProvider(id: UUID().uuidString, name: name, config: ProviderConfig(kind: .openAI, baseURL: "https://", model: "", effort: .auto))
        saved.append(item)
        activate(item.id)
        return item.id
    }

    func rename(_ name: String) { store { $0.name = name } }

    /// يحذف مزود مخصص ومفتاحه. المزودين الأساسيين ينحذف مفتاحهم فقط من خانته.
    func remove(_ id: String) {
        guard let item = saved.first(where: { $0.id == id }), item.isCustom else { return }
        if activeID == id { activate(ProviderConfig.presets[0].name) }
        saved.removeAll { $0.id == id }
        SecretStore.setAPIKey("", for: id)
        persist()
    }

    func hasAccount(_ item: SavedProvider) -> Bool {
        switch item.config.kind {
        case .chatGPT: return ChatGPTAuth.shared.session != nil
        default: return !(item.id == activeID ? apiKey : SecretStore.apiKey(for: item.id)).isEmpty
        }
    }

    func saveKey(_ key: String) {
        apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        SecretStore.setAPIKey(apiKey, for: activeID)
    }

    var client: LLMClient { LLMClient(config: provider, key: apiKey) }

    /// يجيب الموديلات ويختار أول واحد إذا ما فيه اختيار صالح.
    @discardableResult
    func loadModels() async throws -> Int {
        let list = try await client.models()
        models = list
        if provider.kind == .chatGPT, !list.contains(where: { $0.id == provider.model }) { choose(list.first?.id ?? "") }
        return list.count
    }

    func choose(_ id: String) {
        provider.model = id
        if let info = models.first(where: { $0.id == id }), let vision = info.vision { provider.vision = vision }
    }

    var isReady: Bool {
        switch provider.kind {
        case .chatGPT: return ChatGPTAuth.shared.session != nil && !provider.model.isEmpty
        default: return !provider.model.isEmpty && !provider.host.isEmpty && (!apiKey.isEmpty || !provider.baseURL.hasPrefix("https"))
        }
    }
}
