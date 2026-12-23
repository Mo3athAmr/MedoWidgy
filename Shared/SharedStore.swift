import CoreGraphics
import Foundation

/// أدوات التوقيع الجانبي تغيّر اسم الـ App Group (تضيف رقم الفريق في آخره).
/// هنا نكتشف الاسم الفعلي وقت التشغيل، وإلا الويدجت ما يشوف بيانات التطبيق.
enum AppGroup {
    static let base = Bundle.main.object(forInfoDictionaryKey: "AppGroupBase") as? String ?? "group.app.widgety"

    static let identifier: String? = {
        candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }()

    static var candidates: [String] {
        var list: [String] = []
        // 1) أداة التوقيع تكتب الأسماء الجديدة هنا
        list += Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        // 2) أي أداة توقيع ثانية: نقرأها من ملف التوقيع نفسه
        list += provisioned
        list = Array(Set(list)).sorted()
        let ours = list.filter { $0.hasPrefix(base) }
        let others = list.filter { !$0.hasPrefix(base) }
        return ours + [base] + others
    }

    private static var provisioned: [String] {
        guard let plist = provisioningProfile,
              let entitlements = plist["Entitlements"] as? [String: Any] else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    static var provisioningProfile: [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let xml = data.subdata(in: start.lowerBound..<end.upperBound)
        return (try? PropertyListSerialization.propertyList(from: xml, format: nil)) as? [String: Any]
    }

    static var signatureExpiry: Date? { provisioningProfile?["ExpirationDate"] as? Date }
}

/// تخزين بسيط على ملفات داخل المساحة المشتركة بين التطبيق والويدجت.
final class SharedStore: @unchecked Sendable {
    static let shared = SharedStore()

    let root: URL
    let isShared: Bool

    private init() {
        let fm = FileManager.default
        if let id = AppGroup.identifier,
           let url = fm.containerURL(forSecurityApplicationGroupIdentifier: id) {
            root = url.appendingPathComponent("Widgety", isDirectory: true)
            isShared = true
        } else {
            root = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Widgety", isDirectory: true)
            isShared = false
        }
        for folder in ["widgets", "drafts", "state", "cache", "images", "meta", "options", "fonts", "live", "alerts"] {
            try? fm.createDirectory(at: root.appendingPathComponent(folder),
                                    withIntermediateDirectories: true)
        }
    }

    private func url(_ folder: String, _ name: String) -> URL {
        let safe = name.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return root.appendingPathComponent(folder).appendingPathComponent(safe + ".json")
    }

    private func read<T: Decodable>(_ type: T.Type, _ folder: String, _ name: String) -> T? {
        guard let data = try? Data(contentsOf: url(folder, name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ folder: String, _ name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url(folder, name),
                        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    private func remove(_ folder: String, _ name: String) {
        try? FileManager.default.removeItem(at: url(folder, name))
    }

    // MARK: الويدجت

    func widgets() -> [WidgetDefinition] {
        let folder = root.appendingPathComponent("widgets")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files
            .compactMap { try? Data(contentsOf: $0) }
            .compactMap { try? JSONDecoder().decode(WidgetDefinition.self, from: $0) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    func widget(_ id: String) -> WidgetDefinition? { read(WidgetDefinition.self, "widgets", id) }
    func draft(_ id: String) -> WidgetDefinition? { read(WidgetDefinition.self, "drafts", id) }
    /// المسودة إذا موجودة، وإلا المنشور.
    func working(_ id: String) -> WidgetDefinition? { draft(id) ?? widget(id) }

    func saveDraft(_ def: WidgetDefinition) { write(def, "drafts", def.id) }
    func discardDraft(_ id: String) { remove("drafts", id) }

    func publish(_ def: WidgetDefinition) {
        write(def, "widgets", def.id)
        remove("drafts", def.id)
        remove("cache", def.id)
    }

    /// يحفظ تعديلات المستخدم على النسخة اللي يشوفها، وتبقى بياناته المحفوظة كما هي.
    func saveEdits(_ id: String, _ edits: WidgetEdits?) {
        guard var def = working(id) else { return }
        def.edits = edits?.cleaned
        def.updatedAt = Date()
        write(def, draft(id) == nil ? "widgets" : "drafts", id)
        setMeta("hand-" + id, true)
    }

    /// هل عدّل المستخدم بيده بعد آخر مرة شافه الوكيل
    func takeHandEdited(_ id: String) -> Bool {
        guard meta("hand-" + id)?.boolValue == true else { return false }
        setMeta("hand-" + id, false)
        return true
    }

    func delete(_ id: String) {
        for folder in ["widgets", "drafts", "state", "cache", "options", "alerts"] { remove(folder, id) }
        remove("alerts", id + "-memory")
        Alerts.cancel(id)
        if pinnedID == id { pinnedID = nil }
        setLive(id, false)
        setLiveKeys(id, [])
    }

    /// قيم المستخدم فقط. الافتراضي يجي من التعريف.
    func optionValues(_ id: String) -> [String: JSONValue] { read(JSONValue.self, "options", id)?.objectValue ?? [:] }
    func setOptionValues(_ id: String, _ values: [String: JSONValue]) {
        write(JSONValue.object(values), "options", id)
        remove("cache", id)
    }

    // MARK: الحالة والكاش

    func state(_ id: String) -> JSONValue { read(JSONValue.self, "state", id) ?? .object([:]) }
    func setState(_ id: String, _ value: JSONValue) { write(value, "state", id) }

    func cache(_ id: String) -> CachedData? { read(CachedData.self, "cache", id) }
    func setCache(_ id: String, _ value: JSONValue) {
        write(CachedData(date: Date(), data: value), "cache", id)
    }
    /// نخلي البيانات القديمة كاحتياط لكن نعتبرها منتهية.
    func expireCache(_ id: String) {
        guard var cached = cache(id) else { return }
        cached.date = .distantPast
        write(cached, "cache", id)
    }

    // MARK: النشاط الحي

    func isLive(_ id: String) -> Bool { meta("live-" + id)?.boolValue ?? false }
    func setLive(_ id: String, _ on: Bool) { setMeta("live-" + id, .bool(on)) }
    /// آخر حدث بدأناه. إذا المستخدم شاله بيده ما نرجعه
    func liveKeys(_ id: String) -> [String] { meta("livekeys-" + id)?.arrayValue?.compactMap(\.stringValue) ?? [] }
    func setLiveKeys(_ id: String, _ keys: [String]) { setMeta("livekeys-" + id, .array(keys.suffix(12).map { .string($0) })) }

    func liveFrame(_ revision: String) -> LiveFrame? { read(LiveFrame.self, "live", revision) }
    func saveLiveFrame(_ revision: String, _ frame: LiveFrame) { write(frame, "live", revision) }
    func pruneLiveFrames(keeping: Set<String>) {
        let folder = root.appendingPathComponent("live")
        // الجديد نتركه ساعة، لأن النظام ممكن يتأخر قبل ما يسجل آخر تحديث
        let old = Date().addingTimeInterval(-3600)
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if date < old, !keeping.contains(file.deletingPathExtension().lastPathComponent) { try? FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: التنبيهات

    func alerts(_ id: String) -> [AlertRule] { read([AlertRule].self, "alerts", id) ?? [] }
    func setAlerts(_ id: String, _ rules: [AlertRule]) { if rules.isEmpty { remove("alerts", id) } else { write(rules, "alerts", id) } }
    func alertMemory(_ id: String) -> [String: Alerts.Memory] { read([String: Alerts.Memory].self, "alerts", id + "-memory") ?? [:] }
    func setAlertMemory(_ id: String, _ memory: [String: Alerts.Memory]) { write(memory, "alerts", id + "-memory") }
    func alertLog() -> [AlertRecord] { read([AlertRecord].self, "meta", "alert-log") ?? [] }
    func addAlertRecord(_ record: AlertRecord) { write(Array(([record] + alertLog()).prefix(60)), "meta", "alert-log") }
    func clearAlertLog() { remove("meta", "alert-log") }

    // MARK: معلومات عامة

    var language: String? {
        get { meta("language")?.stringValue }
        set { setMeta("language", newValue.map { .string($0) } ?? .null) }
    }

    private func meta(_ name: String) -> JSONValue? { read(JSONValue.self, "meta", name) }
    private func setMeta(_ name: String, _ value: JSONValue) { write(value, "meta", name) }

    var pinnedID: String? {
        get { meta("pinned")?.stringValue }
        set { setMeta("pinned", newValue.map { .string($0) } ?? .null) }
    }

    /// المقاس الحقيقي كما أعطاه النظام للويدجت.
    func recordedSize(_ key: SizeKey) -> CGSize? {
        guard let v = meta("size-" + key.rawValue),
              let w = v["w"]?.doubleValue, let h = v["h"]?.doubleValue, w > 20, h > 20 else { return nil }
        return CGSize(width: w, height: h)
    }

    func recordSize(_ key: SizeKey, _ size: CGSize) {
        guard size.width > 20, size.height > 20, recordedSize(key) != size else { return }
        setMeta("size-" + key.rawValue, ["w": .number(size.width), "h": .number(size.height)])
    }

    /// آخر مرة اشتغل فيها امتداد الويدجت فعلاً (يستخدمه فحص الويدجت).
    var extensionHeartbeat: Date? {
        get { meta("heartbeat")?.doubleValue.map { Date(timeIntervalSince1970: $0) } }
        set { setMeta("heartbeat", newValue.map { .number($0.timeIntervalSince1970) } ?? .null) }
    }

    func recordError(_ id: String, _ message: String?) {
        setMeta("error-" + id, message.map { .string($0) } ?? .null)
    }
    func lastError(_ id: String) -> String? { meta("error-" + id)?.stringValue }
}
