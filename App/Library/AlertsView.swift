import Observation
import SwiftUI
import UserNotifications
import WidgetKit

/// حفظ قواعد التنبيه والإذن. نفس الكود للشاشة وللمساعد.
@Observable @MainActor
final class AlertCenter {
    static let shared = AlertCenter()
    private(set) var revision = 0
    private(set) var denied = false

    func rules(_ id: String) -> [AlertRule] { _ = revision; return SharedStore.shared.alerts(id) }

    func refresh() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        denied = status == .denied
        revision += 1
    }

    @discardableResult
    func allow() async -> Bool {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return true }
        let ok = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        denied = !ok
        return ok
    }

    /// يحفظ القاعدة ويسجل الوضع الحالي كبداية، عشان أول تنبيه يكون عن شي جديد.
    func save(_ rule: AlertRule, for id: String) async {
        let store = SharedStore.shared
        var all = store.alerts(id)
        if let i = all.firstIndex(where: { $0.id == rule.id }) { all[i] = rule } else { all.append(rule) }
        store.setAlerts(id, all)
        var memory = store.alertMemory(id)
        memory[rule.id] = nil
        store.setAlertMemory(id, memory)
        Alerts.cancel(id, rule.id)
        if rule.on, let def = store.widget(id) {
            let loaded = await WidgetPipeline.load(def, options: .init(single: true))
            await Alerts.check(def, before: loaded.data, loaded: loaded)
        }
        revision += 1
        LiveCenter.shared.planWake()
    }

    func remove(_ rule: String, for id: String) {
        SharedStore.shared.setAlerts(id, SharedStore.shared.alerts(id).filter { $0.id != rule })
        Alerts.cancel(id, rule)
        revision += 1
    }

    /// كل الويدجتات اللي لها تنبيهات، حتى لو مو على الشاشة. تحديثها يفحص قواعدها.
    func checkAll() async {
        let store = SharedStore.shared
        for def in store.widgets() where store.alerts(def.id).contains(where: \.on) && !Task.isCancelled {
            _ = await WidgetPipeline.load(def, options: .init(forceLoad: true, single: true))
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    var isNeeded: Bool { let store = SharedStore.shared; return store.widgets().contains { store.alerts($0.id).contains(where: \.on) } }
}

extension AlertRule.Kind {
    var title: String {
        switch self {
        case .change: return L("تتغير القيمة")
        case .above: return L("تتجاوز رقم")
        case .below: return L("تنزل عن رقم")
        case .equals: return L("تصير بالضبط")
        case .contains: return L("تحتوي كلمة")
        case .new: return L("يوصل عنصر جديد")
        case .before: return L("قبل موعد")
        case .failed: return L("يفشل التحديث")
        case .script: return L("شرط كتبه المساعد")
        }
    }
    var symbol: String {
        switch self {
        case .change: return "arrow.left.arrow.right"
        case .above: return "arrow.up.right"
        case .below: return "arrow.down.right"
        case .equals: return "equal"
        case .contains: return "text.magnifyingglass"
        case .new: return "plus.square.on.square"
        case .before: return "alarm"
        case .failed: return "wifi.exclamationmark"
        case .script: return "sparkles"
        }
    }
}

/// قيمة موجودة في بيانات الويدجت، يختارها المستخدم للتنبيه.
struct AlertField: Identifiable, Hashable {
    enum Shape { case number, text, list, time }
    var path: String
    var sample: String
    var shape: Shape
    var id: String { path }

    /// يمشي على البيانات ويطلع كل قيمة مفهومة. القوائم نفسها قيمة، ونأخذ من داخلها أول عنصر.
    static func all(_ data: JSONValue, _ state: JSONValue) -> [AlertField] {
        var out: [AlertField] = []
        func walk(_ value: JSONValue, _ path: String, _ depth: Int) {
            guard depth < 5, out.count < 60 else { return }
            switch value {
            case .number(let n): out.append(.init(path: path, sample: n > 1e11 && n < 1e14 ? Date(timeIntervalSince1970: n / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Lang.locale)) : value.stringValue ?? "", shape: n > 1e11 && n < 1e14 ? .time : .number))
            case .string(let text): if !text.isEmpty, !text.hasPrefix("http") { out.append(.init(path: path, sample: String(text.prefix(40)), shape: DataReader.date(text) == nil ? .text : .time)) }
            case .bool(let on): out.append(.init(path: path, sample: on ? "true" : "false", shape: .text))
            case .array(let list):
                guard let first = list.first else { return }
                if first.objectValue != nil || first.arrayValue == nil && first.doubleValue == nil {
                    out.append(.init(path: path, sample: "\(list.count)", shape: .list))
                    walk(first, path + "[0]", depth + 1)
                }
            case .object(let fields): for key in fields.keys.sorted() where !key.contains(".") { walk(fields[key]!, path.isEmpty ? key : path + "." + key, depth + 1) }
            case .null: break
            }
        }
        walk(data, "", 0)
        walk(state, "state", 1)
        return out
    }

    var kinds: [AlertRule.Kind] {
        switch shape {
        case .number: return [.above, .below, .change, .equals]
        case .text: return [.change, .equals, .contains]
        case .list: return [.new, .before, .change]
        case .time: return [.before, .change]
        }
    }
    var symbol: String { switch shape { case .number: return "number"; case .text: return "textformat"; case .list: return "list.bullet"; case .time: return "clock" } }
}

/// تنبيهات ويدجت واحد
struct WidgetAlertsView: View {
    let id: String
    @State private var center = AlertCenter.shared
    @State private var editing: AlertRule?
    @State private var request = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let rules = center.rules(id), def = SharedStore.shared.widget(id)
        NavigationStack {
            List {
                if center.denied { DeniedRow() }
                Section {
                    ForEach(rules) { rule in
                        HStack(spacing: 12) {
                            Button { if rule.kind != .script { editing = rule } } label: { RuleLabel(rule: rule).contentShape(.rect) }.buttonStyle(.plain)
                            Spacer()
                            Toggle(rule.title, isOn: Binding(get: { rule.on }, set: { on in var next = rule; next.on = on; Task { await center.save(next, for: id) } })).labelsHidden()
                        }
                        .swipeActions { Button(L("احذف"), systemImage: "trash", role: .destructive) { center.remove(rule.id, for: id) } }
                    }
                    Button { editing = AlertRule(title: def?.name ?? "", kind: .above) } label: { Label(L("أضف تنبيه"), systemImage: "plus") }
                } footer: { Text(L("ينفحص مع كل تحديث للويدجت، حتى لو ما كان على شاشتك. iOS يحدّث كل ربع ساعة تقريباً، والمواعيد المعروفة مسبقاً توصل في وقتها بالضبط.")) }
                Section {
                    TextField(L("مثال: إذا سجل فريقي هدف"), text: $request, axis: .vertical).lineLimit(1...4)
                    Button(L("خل المساعد يسويه")) {
                        guard let def else { return }
                        Router.shared.edit(def)
                        ChatStore.shared.send(L("أضف تنبيه لهذا الويدجت بدون ما تغير تصميمه: \(request)"))
                        dismiss()
                    }
                    .disabled(request.trimmingCharacters(in: .whitespaces).isEmpty || ChatStore.shared.runningID != nil)
                } header: { Text(L("بكلامك")) } footer: { Text(L("لأي شرط ما تلقاه في القائمة، حتى لو يجمع أكثر من شي.")) }
            }
            .navigationTitle(L("تنبيهات الويدجت")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { dismiss() } } }
            .task { await center.refresh() }
            .sheet(item: $editing) { AlertEditor(widget: id, rule: $0) }
        }
        .appLanguage()
    }
}

private struct DeniedRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(L("الإشعارات مقفلة لهذا التطبيق"), systemImage: "bell.slash").foregroundStyle(.orange)
            Button(L("افتح إعدادات الآيفون")) { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) } }
        }
        .font(.subheadline)
    }
}

private struct RuleLabel: View {
    let rule: AlertRule
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: rule.kind.symbol).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.title)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
    private var detail: String {
        switch rule.kind {
        case .before: return (rule.minutes ?? 10) == 0 ? L("وقت الموعد نفسه") : L("قبل الموعد بـ \(rule.minutes ?? 10) دقيقة")
        case .script, .failed, .new, .change: return rule.kind.title
        default: return rule.kind.title + ": " + (rule.value ?? "")
        }
    }
}

struct AlertEditor: View {
    let widget: String
    @State var rule: AlertRule
    @State private var fields: [AlertField] = []
    @State private var loading = true
    @State private var saving = false
    @Environment(\.dismiss) private var dismiss

    private var field: AlertField? { fields.first { $0.path == rule.path } }
    private var ready: Bool {
        guard !rule.title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        switch rule.kind {
        case .failed: return true
        case .above, .below: return rule.path != nil && Alerts.number(rule.value) != nil
        case .equals, .contains: return rule.path != nil && !(rule.value ?? "").isEmpty
        default: return rule.path != nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L("نص الإشعار")) { TextField(L("العنوان"), text: $rule.title) }
                Section {
                    Toggle(L("إذا فشل تحديث البيانات"), isOn: Binding(get: { rule.kind == .failed }, set: { rule.kind = $0 ? .failed : field?.kinds.first ?? .change }))
                }
                if rule.kind != .failed {
                    Section {
                        if loading { HStack { ProgressView(); Text(L("يقرأ بيانات الويدجت")) } } else if fields.isEmpty { Text(L("ما فيه بيانات تنقرأ الآن. اكتب طلبك للمساعد بدل هذا.")).foregroundStyle(.secondary) }
                        ForEach(fields) { item in
                            Button { choose(item) } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: item.symbol).foregroundStyle(.secondary).frame(width: 22)
                                    Text(item.path).font(.subheadline.monospaced()).lineLimit(1).truncationMode(.head)
                                    Spacer()
                                    Text(item.sample).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                    if rule.path == item.path { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    } header: { Text(L("القيمة")) } footer: { Text(L("هذي بيانات الويدجت نفسها وقيمها الآن.")) }
                    if let field {
                        Section(L("نبّهني لما")) {
                            Picker(L("الشرط"), selection: $rule.kind) { ForEach(field.kinds, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
                            if [.above, .below].contains(rule.kind) { TextField(L("الرقم"), text: text).keyboardType(.numbersAndPunctuation) }
                            if [.equals, .contains].contains(rule.kind) { TextField(L("النص"), text: text) }
                            if rule.kind == .before {
                                Stepper((rule.minutes ?? 10) == 0 ? L("وقت الموعد نفسه") : L("قبل الموعد بـ \(rule.minutes ?? 10) دقيقة"), value: Binding(get: { rule.minutes ?? 10 }, set: { rule.minutes = $0 }), in: 0...180, step: 5)
                            }
                        }
                    }
                }
            }
            .navigationTitle(L("تنبيه")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if saving { ProgressView() } else { Button(L("احفظ"), action: save).disabled(!ready) }
                }
            }
            .task {
                guard let def = SharedStore.shared.widget(widget) else { return }
                let loaded = await WidgetPipeline.load(def, options: .init(single: true))
                fields = AlertField.all(loaded.data, SharedStore.shared.state(widget))
                loading = false
            }
        }
        .appLanguage()
    }

    private var text: Binding<String> { Binding(get: { rule.value ?? "" }, set: { rule.value = $0 }) }

    private func choose(_ item: AlertField) {
        rule.path = item.path
        if !item.kinds.contains(rule.kind) { rule.kind = item.kinds[0] }
    }

    private func save() {
        saving = true
        Task {
            await AlertCenter.shared.allow()
            await AlertCenter.shared.save(rule, for: widget)
            dismiss()
        }
    }
}

/// كل التنبيهات وآخر ما وصل، من الإعدادات.
struct AlertsOverview: View {
    @State private var center = AlertCenter.shared
    @State private var open: Target?
    private struct Target: Identifiable { var id: String }

    var body: some View {
        _ = center.revision
        let store = SharedStore.shared, widgets = store.widgets(), log = store.alertLog()
        return List {
            if center.denied { DeniedRow() }
            Section {
                if widgets.isEmpty { Text(L("ما عندك ويدجت للحين.")).foregroundStyle(.secondary) }
                ForEach(widgets) { def in
                    let count = center.rules(def.id).filter(\.on).count
                    Button { open = Target(id: def.id) } label: {
                        LabeledContent { Text(count == 0 ? L("بدون") : "\(count)") } label: { Label(def.name, systemImage: def.symbol) }.contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            } header: { Text(L("ويدجتاتك")) } footer: { Text(L("اختر أي ويدجت وحدد متى يجيك إشعار.")) }
            if !log.isEmpty {
                Section {
                    ForEach(log.prefix(30)) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(item.title).font(.subheadline.weight(.medium)); Spacer(); Text(item.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.tertiary) }
                            if !item.body.isEmpty { Text(item.body).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                    Button(L("امسح السجل"), role: .destructive) { store.clearAlertLog(); Task { await center.refresh() } }
                } header: { Text(L("آخر الإشعارات")) }
            }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("إشعارات الويدجت")).navigationBarTitleDisplayMode(.inline)
        .task { await center.refresh() }
        .sheet(item: $open) { WidgetAlertsView(id: $0.id) }
    }
}
