import Foundation
import UserNotifications

/// قاعدة تنبيه على ويدجت: شرط على بياناته أو حالته، أو وقت قبل موعد فيه، أو كود يكتبه المساعد.
struct AlertRule: Codable, Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable, CaseIterable { case change, above, below, equals, contains, new, before, failed, script }

    var id = String(UUID().uuidString.prefix(8)).lowercased()
    var title: String
    var kind: Kind
    /// مكان القيمة، مثل price أو events[0].score. ‎state. في أوله يعني حالة الويدجت
    var path: String?
    var value: String?
    /// دقائق قبل الموعد
    var minutes: Int?
    /// ‎function check(ctx, before)
    var script: String?
    var on = true
}

struct AlertNote: Codable, Hashable, Sendable {
    var title: String
    var body: String
    /// نفس المفتاح يعني نفس الحدث، فما ينرسل مرتين
    var key: String
    /// موعد مجدول. فاضي يعني الآن
    var at: Date?
}

struct AlertRecord: Codable, Hashable, Sendable, Identifiable {
    var widget: String
    var title: String
    var body: String
    var date: Date
    var id: String { widget + title + body + "\(date.timeIntervalSince1970)" }
}

/// ينفحص مع كل تحديث للويدجت: في الامتداد نفسه، وفي التطبيق، وفي الخلفية.
enum Alerts {
    /// آخر ما عرفناه عن كل قاعدة
    struct Memory: Codable, Equatable, Sendable {
        var known = false
        var firing = false
        var key: String?
        var seen: [String]?
    }

    private static var store: SharedStore { .shared }

    static func check(_ def: WidgetDefinition, before: JSONValue, loaded: WidgetPipeline.LoadResult, now: Date = Date()) async {
        let rules = store.alerts(def.id).filter(\.on)
        guard !rules.isEmpty else { return }
        var memory = store.alertMemory(def.id)
        var plans: [(AlertRule, [AlertNote])] = []
        for rule in rules {
            var mine = memory[rule.id] ?? Memory()
            let notes = (try? await evaluate(rule, def, before: before, loaded: loaded, memory: &mine, now: now)) ?? []
            memory[rule.id] = mine
            plans.append((rule, notes))
        }
        // الحفظ قبل الإرسال: لو انقطعنا ما يتكرر التنبيه
        store.setAlertMemory(def.id, memory)
        for (rule, notes) in plans { await send(notes, rule, def, now: now) }
    }

    /// يقارن القيمة الآن بآخر مرة. أول مرة نسجل فقط، عشان ما يجي تنبيه عن شي قديم.
    static func evaluate(_ rule: AlertRule, _ def: WidgetDefinition, before: JSONValue, loaded: WidgetPipeline.LoadResult, memory: inout Memory, now: Date) async throws -> [AlertNote] {
        if rule.kind == .failed {
            let bad = loaded.error != nil, first = !memory.firing && memory.known
            memory = Memory(known: true, firing: bad)
            return bad && first ? [AlertNote(title: rule.title, body: L("«\(def.name)» ما قدر يحدّث بياناته."), key: "failed")] : []
        }
        guard loaded.error == nil else { return [] }
        let state = store.state(def.id)
        if rule.kind == .script {
            let answer = try await run(rule, def, data: loaded.data, before: before, state: state, now: now)
            let notes = Self.notes(answer, rule)
            let later = notes.filter { $0.at != nil }, now = notes.filter { $0.at == nil }
            let key = now.map(\.key).joined(separator: "|")
            let fresh = memory.known ? now.filter { !(memory.seen ?? []).contains($0.key) } : []
            memory = Memory(known: true, firing: !now.isEmpty, key: key, seen: now.map(\.key))
            return fresh + later
        }
        guard let value = Self.value(rule.path, loaded.data, state) else {
            if rule.kind != .new, rule.kind != .before { memory.firing = false }
            return []
        }
        let text = value.stringValue ?? value.text
        func edge(_ hit: Bool, _ body: String) -> [AlertNote] {
            let fire = hit && !memory.firing && memory.known
            memory = Memory(known: true, firing: hit, key: String(text.prefix(300)))
            return fire ? [AlertNote(title: rule.title, body: body, key: "on")] : []
        }
        switch rule.kind {
        case .above:
            guard let limit = number(rule.value), let current = number(text) else { return [] }
            return edge(current > limit, L("وصلت القيمة \(short(text)) وتجاوزت \(short(rule.value ?? ""))."))
        case .below:
            guard let limit = number(rule.value), let current = number(text) else { return [] }
            return edge(current < limit, L("نزلت القيمة إلى \(short(text))، أقل من \(short(rule.value ?? ""))."))
        case .equals: return edge(text.compare(rule.value ?? "", options: [.caseInsensitive, .widthInsensitive]) == .orderedSame, L("صارت: \(short(text))"))
        case .contains: return edge(!(rule.value ?? "").isEmpty && text.localizedCaseInsensitiveContains(rule.value ?? ""), short(text))
        case .change:
            let key = String(text.prefix(300)), old = memory.key
            let fire = memory.known && old != key
            memory = Memory(known: true, key: key)
            let shows = value.arrayValue == nil && value.objectValue == nil
            return fire ? [AlertNote(title: rule.title, body: shows ? L("من \(short(old ?? "")) إلى \(short(text))") : L("تغيرت بيانات «\(def.name)»."), key: key)] : []
        case .new:
            let items = value.arrayValue ?? [], ids = items.map(identity)
            let fresh = memory.known ? zip(items, ids).filter { !(memory.seen ?? []).contains($0.1) } : []
            // نتذكر القديم أيضاً: عنصر نزل من القائمة ورجع ما هو جديد
            memory = Memory(known: true, seen: Array((ids + (memory.seen ?? []).filter { !ids.contains($0) }).prefix(300)))
            guard let first = fresh.first else { return [] }
            let body = name(first.0) ?? L("وصل عنصر جديد في «\(def.name)».")
            return [AlertNote(title: rule.title, body: fresh.count > 1 ? L("\(body)، و\(fresh.count - 1) غيره") : body, key: first.1)]
        case .before:
            let ahead = Double(rule.minutes ?? 10) * 60
            let entries: [JSONValue] = value.arrayValue ?? [value]
            return entries.compactMap { entry -> AlertNote? in
                guard let date = time(entry), date.addingTimeInterval(-ahead) > now, date.timeIntervalSince(now) < 14 * 86400 else { return nil }
                let what = name(entry).map { $0 + ". " } ?? ""
                return AlertNote(title: rule.title, body: what + ((rule.minutes ?? 10) == 0 ? L("بدأ الآن") : L("بعد \(rule.minutes ?? 10) دقيقة")), key: "\(Int(date.timeIntervalSince1970))", at: date.addingTimeInterval(-ahead))
            }.sorted { $0.at! < $1.at! }.prefix(12).map { $0 }
        case .failed, .script: return []
        }
    }

    // MARK: القيم

    static func value(_ path: String?, _ data: JSONValue, _ state: JSONValue) -> JSONValue? {
        guard let path, !path.isEmpty else { return data.isNull ? nil : data }
        if path == "state" { return state }
        return path.hasPrefix("state.") ? state.at(path: String(path.dropFirst(6))) : data.at(path: path)
    }

    static func number(_ text: String?) -> Double? {
        guard let text else { return nil }
        let latin = text.applyingTransform(.toLatin, reverse: false) ?? text
        return Double(latin.replacingOccurrences(of: ",", with: "").filter { $0.isNumber || $0 == "." || $0 == "-" })
    }

    private static func short(_ text: String) -> String { String(text.prefix(140)) }
    private static let names = ["title", "name", "subject", "text", "label", "summary"]
    static func name(_ item: JSONValue) -> String? {
        if case .string(let text) = item { return short(text) }
        return names.lazy.compactMap { item[$0]?.stringValue }.first { !$0.isEmpty }.map(short)
    }

    private static func identity(_ item: JSONValue) -> String {
        for key in ["id", "key", "link", "url"] { if let id = item[key]?.stringValue, !id.isEmpty { return id } }
        return name(item) ?? String(item.text.prefix(200))
    }

    /// وقت بالمللي ثانية، أو داخل عنصر باسم معروف
    private static func time(_ item: JSONValue) -> Date? {
        let raw = item.objectValue == nil ? item : ["start", "date", "at", "time", "due", "when"].lazy.compactMap { item[$0] }.first
        if case .number(let n)? = raw, n > 1e11 { return Date(timeIntervalSince1970: n / 1000) }
        return DataReader.date(raw?.stringValue).map { Date(timeIntervalSince1970: $0 / 1000) }
    }

    // MARK: كود المساعد

    /// ‎check(ctx, before) ترجع null، أو نص، أو { title, body, key, at }، أو قائمة منها.
    static func run(_ rule: AlertRule, _ def: WidgetDefinition, data: JSONValue, before: JSONValue, state: JSONValue, now: Date) async throws -> JSONValue {
        var copy = def
        copy.script += "\n;" + (rule.script ?? "") + "\n;globalThis.__alert = (ctx) => (typeof check === 'function' ? check(ctx, ctx.before) : null);"
        var ctx = WidgetPipeline.context(def, key: nil, size: .zero, now: now, state: state, data: data, error: nil, updatedAt: now)
        ctx["before"] = before
        return try await ScriptEngine.run(copy, call: .alert, contexts: [ctx], timeout: 6).results.first ?? .null
    }

    static func notes(_ answer: JSONValue, _ rule: AlertRule) -> [AlertNote] {
        (answer.arrayValue ?? [answer]).prefix(12).compactMap { item in
            if case .bool(let yes) = item { return yes ? AlertNote(title: rule.title, body: "", key: "on") : nil }
            if let text = item.stringValue, !text.isEmpty { return AlertNote(title: rule.title, body: short(text), key: short(text)) }
            guard item.objectValue != nil else { return nil }
            let body = short(item["body"]?.stringValue ?? ""), title = item["title"]?.stringValue ?? rule.title
            let at = item["at"]?.doubleValue.map { Date(timeIntervalSince1970: $0 / 1000) }
            return AlertNote(title: short(title), body: body, key: item["key"]?.stringValue ?? title + body, at: at)
        }
    }

    // MARK: الإرسال

    static func prefix(_ widget: String, _ rule: String) -> String { "alert-\(widget)-\(rule)-" }

    private static func send(_ notes: [AlertNote], _ rule: AlertRule, _ def: WidgetDefinition, now: Date) async {
        let center = UNUserNotificationCenter.current(), start = prefix(def.id, rule.id)
        let planned = notes.filter { $0.at != nil }
        if rule.kind == .before || rule.kind == .script {
            // موعد تغير أو انلغى: نشيل القديم
            let keep = Set(planned.map { start + code($0.key) })
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(start) && !keep.contains($0) }
            if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: old) }
        }
        for note in notes {
            let content = UNMutableNotificationContent()
            content.title = note.title
            content.body = note.body
            content.subtitle = note.title == def.name ? "" : def.name
            content.sound = .default
            content.threadIdentifier = def.id
            content.userInfo = ["widget": def.id]
            var trigger: UNNotificationTrigger?
            if let at = note.at {
                guard at > now else { continue }
                trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(at.timeIntervalSince(now), 1), repeats: false)
            }
            // نفس الحدث نفس المعرّف: لو فحصه مقاسين مع بعض يوصل تنبيه واحد
            try? await center.add(UNNotificationRequest(identifier: start + code(note.key), content: content, trigger: trigger))
            if note.at == nil { store.addAlertRecord(AlertRecord(widget: def.id, title: note.title, body: note.body, date: now)) }
        }
    }

    private static func code(_ text: String) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(hash, radix: 16)
    }

    static func cancel(_ widget: String, _ rule: String? = nil) {
        let start = rule.map { prefix(widget, $0) } ?? "alert-\(widget)-"
        let center = UNUserNotificationCenter.current()
        Task {
            let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(start) }
            center.removePendingNotificationRequests(withIdentifiers: old)
        }
    }
}
