import Foundation

/// يمنع الدوران بلا فائدة. ما فيه حد زمني ولا حد خطوات ما دام الشغل يتقدم، لكن التكرار له سقف.
struct RunGuard {
    enum Verdict: Equatable {
        case go
        /// ما ننفذ الأداة، ونرد على الموديل بهذا النص
        case refuse(String)
    }

    static let maxSearches = 5
    static let makers: Set<String> = ["write_widget", "edit_widget", "fill_template", "recolor_widget", "set_font"]
    static let checksAfterReady = 3
    static let editsAfterReady = 5
    static let stallNudge = 6
    static let stallStop = 12

    private var seen: [String: Int] = [:]
    private(set) var searches = 0
    private(set) var checks = 0
    private(set) var edits = 0
    /// خطوات متتالية بدون أي تغيير حقيقي (تعديل ناجح، نشر، مصدر بيانات جديد)
    private(set) var idle = 0
    private(set) var ready: String?

    var allowsSearch: Bool { searches < Self.maxSearches }
    var isStalled: Bool { idle >= Self.stallStop }

    mutating func searched(_ count: Int) { searches += count; if count > 0 { idle += 1 } }

    mutating func check(_ tool: String, _ input: JSONValue) -> Verdict {
        let publish = "Call publish_widget now, then finish with one short sentence."
        // مفاتيح مرتبة عشان نفس الطلب يعطي نفس البصمة
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let key = tool + String(decoding: (try? encoder.encode(input)) ?? Data(), as: UTF8.self)
        if tool != "publish_widget" {
            seen[key, default: 0] += 1
            if seen[key]! > 1 {
                idle += 1
                return .refuse("You already made this exact call and nothing changed since. Use the earlier result. " + (ready == nil ? "Move on." : publish))
            }
        }
        if tool == "web_search", !allowsSearch {
            idle += 1
            return .refuse("No searches left for this request. Use what you found, or fetch_url a source you know.")
        }
        if ready != nil {
            if tool == "render_widget" {
                checks += 1
                if checks > Self.checksAfterReady { idle += 1; return .refuse("Enough checks: the draft renders cleanly. " + publish) }
            }
            if Self.makers.contains(tool) {
                edits += 1
                if edits > Self.editsAfterReady { idle += 1; return .refuse("Enough rounds of polish on a clean draft. " + publish) }
            }
        }
        if idle >= Self.stallNudge, tool != "publish_widget", !Self.makers.contains(tool) {
            idle += 1
            return .refuse("You are repeating yourself without changing the widget. " + (ready == nil ? "Write the widget now with what you know." : publish))
        }
        return .go
    }

    mutating func finished(_ tool: String, ok: Bool, widget: String?) {
        switch tool {
        case let name where Self.makers.contains(name):
            if ok { idle = 0; ready = widget; seen = seen.filter { !$0.key.hasPrefix("render_widget") && !$0.key.hasPrefix("read_widget") } } else {
                idle += 1
                // انحفظت مسودة فيها خطأ: ما تنتشر لحالها
                if widget != nil { ready = nil }
            }
        case "web_search": searched(1)
        case "publish_widget":
            if ok { idle = 0; ready = nil; checks = 0; edits = 0 } else { idle += 1 }
        case "fetch_url", "read_widget", "read_template", "club_info": idle = ok ? max(0, idle - 1) : idle + 1
        case "update_preferences": break
        default: idle += 1
        }
    }

    /// المستخدم غيّر الطلب: نبدأ حساب جديد.
    mutating func steer() {
        let id = ready
        self = RunGuard()
        ready = id
    }
}
