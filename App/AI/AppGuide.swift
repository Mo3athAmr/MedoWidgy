import Foundation

/// كل شي في التطبيق وحالته الآن، يقرأه المساعد قبل ما يجاوب عن التطبيق أو يقترح.
/// أي ميزة جديدة تنضاف هنا مرة وحدة.
@MainActor
enum AppGuide {
    static var device: String {
        let settings = DeviceSettings.load()
        return DeviceSource.allCases.map { "\($0.rawValue) (\(settings.isOn($0) ? "on" : "off"))" }.joined(separator: ", ")
    }

    static var templates: String {
        WidgetTemplate.categories.map { category in
            "\(L(raw: category)): " + WidgetTemplate.all.filter { $0.category == category }.map { t in
                let needs = (t.definition.services ?? []) + (t.definition.device ?? [])
                return "\(t.id) «\(t.definition.name)» \(t.definition.summary)" + (needs.isEmpty ? "" : " [needs \(needs.joined(separator: ", "))]") + (t.definition.sizes.contains(.live) ? " [live]" : "")
            }.joined(separator: "; ")
        }.joined(separator: "\n        ")
    }

    static var full: String {
        let app = AppSettings.shared, center = DeviceCenter.shared, services = ServiceBook.links(), widgets = SharedStore.shared.widgets()
        let health = center.health["sources"]?.arrayValue?.compactMap(\.stringValue).joined(separator: "+") ?? ""
        return """
        Interface language: \(Lang.isEnglish ? "English" : "Arabic") (Settings, \(L("اللغة"))).
        \(L("MedoWidgy")), version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "").
        Tabs: \(L("المحادثة")) (this chat; # tags a widget or template, pictures can be attached, the user can write while you work), \(L("المحسّن")) (turns a rough idea into a full request), \(L("المكتبة")) (their widgets and \(L("القوالب")), the template gallery by category), \(L("الإعدادات")).
        Library, for each widget: add to screen guide, \(L("عدّل بيدك")) (touch editor: move, resize, hide, recolor, rename, font per size), edit in chat, its options, share as a .widgety file, \(L("النشاط الحي")) (turn on, preview stages, rehearse on the Lock Screen), pin, folders of code and keys.
        Settings: model providers (active: \(L(raw: app.active?.name ?? ""))), model search, \(L("التطبيقات المربوطة")) (every way to connect a source: MCP servers with sign-in or key, any API, data links such as RSS, Google Sheets, CSV and ICS calendars, values from the Shortcuts app through the action \(L("«احفظ قيمة للويدجت»")), and Composio; reading only), \(L("إشعارات الويدجت")) (alerts on any widget: a number passes a limit, a text changes or appears, a new item arrives, minutes before a time, a failed update, or any condition you write with set_alert), \(L("بيانات الآيفون")) (health, calendar, reminders, location), \(L("الاستهلاك والتكلفة")) (tokens and cost), language (Arabic or English, device language by default), appearance (follows the device by default), fonts and font import, \(L("تفضيلاتي")) (User-Preferences.md), \(L("فحص الويدجت")) (diagnostics).
        Phone data: \(device). Health source: \(health.isEmpty ? "none yet" : health)\(center.settings.healthBlocked ? "; Apple Health itself is blocked by the free signing, so steps, distance and floors come from the motion sensor and calories are an estimate; sleep, heart rate and the rest arrive only through a Shortcuts automation explained in Settings, \(L("بيانات الآيفون")), \(L("تفاصيل الصحة"))" : "").
        Connected services: \(services.isEmpty ? "none" : services.map { "\($0.slug) (\($0.count ?? 0) reading tools\($0.isReady ? "" : ", waiting for its key"))" }.joined(separator: ", ")).
        Alerts now: \(widgets.flatMap { w in SharedStore.shared.alerts(w.id).map { "\(w.name): \($0.title)\($0.on ? "" : " (off)")" } }.joined(separator: "; ")).
        Their widgets: \(widgets.isEmpty ? "none" : widgets.map { "\($0.id) \($0.name)" }.joined(separator: ", ")).
        Limits: iOS refreshes a widget about every 15 minutes at best; a refresh button updates at once; opening the app updates phone data every minute. No video, scrolling, typing or free animation in a widget. Nothing can be sent, changed or deleted in the user's accounts.
        """
    }
}
