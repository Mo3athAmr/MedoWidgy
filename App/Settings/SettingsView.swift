import SwiftUI
import WidgetKit

struct SettingsView: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.system.rawValue
    @State private var router = Router.shared
    @State private var settings = AppSettings.shared
    @State private var key = ""
    @State private var auth = ChatGPTAuth.shared
    @State private var testing = false
    @State private var testResult: (ok: Bool, text: String)?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(settings.saved) { item in
                        Button { settings.activate(item.id) } label: {
                            HStack(spacing: 12) {
                                Logo(slug: item.config.kind == .chatGPT ? LogoStore.aiPrefix + "openai" : LogoStore.ai(host: item.config.host), name: item.name, side: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(L(raw: item.name))
                                    Text(settings.hasAccount(item) ? (item.config.model.isEmpty ? L("متصل") : item.config.model) : L("غير متصل")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                if item.id == settings.activeID { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item.id == settings.activeID ? .isSelected : [])
                    }
                    Button { settings.addCustom() } label: { Label(L("أضف مزود ثاني"), systemImage: "plus") }
                } header: { Text(L("طريقة الاتصال")) } footer: { Text(L("كل مزود ينحفظ بمفتاحه وموديله. تنقل بينهم وترجع بدون ما تكتب المفتاح مرة ثانية.")) }

                switch settings.provider.kind {
                case .chatGPT: ChatGPTSection { await test() }
                default: keySection
                }

                Section {
                    if settings.models.isEmpty {
                        field(L("اسم الموديل"), text: $settings.provider.model)
                    } else {
                        NavigationLink { ModelPickerView() } label: {
                            LabeledContent(L("الموديل")) {
                                HStack(spacing: 8) {
                                    if let logo = LogoStore.ai(model: settings.provider.model) { Logo(slug: logo, name: "", side: 18) }
                                    Text(settings.models.first { $0.id == settings.provider.model }?.name ?? (settings.provider.model.isEmpty ? L("اختر") : settings.provider.model)).lineLimit(1)
                                }
                            }
                        }
                    }
                    Picker(L("مستوى التفكير"), selection: $settings.provider.effort) {
                        ForEach(efforts) { Text($0.title).tag($0) }
                    }
                    Toggle(L("يشوف صور المعاينة"), isOn: $settings.provider.vision)
                    Toggle(L("البحث في الويب"), isOn: $settings.provider.webSearch)
                    Button { Task { await test() } } label: {
                        HStack {
                            Text(L("اختبر الاتصال واجلب الموديلات"))
                            Spacer()
                            if testing { ProgressView() }
                        }
                    }
                    .disabled(testing || (settings.provider.kind == .chatGPT && auth.session == nil))
                    if let testResult {
                        Label(testResult.text, systemImage: testResult.ok ? "checkmark.circle" : "exclamationmark.triangle")
                            .font(.footnote).foregroundStyle(testResult.ok ? .green : .orange).textSelection(.enabled)
                    }
                } header: { Text(L("الموديل")) } footer: {
                    Text(L("خل «يشوف صور المعاينة» شغال إذا الموديل يدعم الصور. هو أكثر شي يرفع جودة التصميم، لأن الوكيل يشوف شغله ويصلحه. إذا رفض المزود مستوى التفكير، اختر «افتراضي الموديل»."))
                }

                Section {
                    NavigationLink { ConnectionsView() } label: {
                        LabeledContent { ServiceStack() } label: { Label(L("التطبيقات المربوطة"), systemImage: "app.connected.to.app.below.fill") }
                    }
                    NavigationLink { AlertsOverview() } label: { Label(L("إشعارات الويدجت"), systemImage: "bell.badge") }
                    NavigationLink { DeviceView() } label: { Label(L("بيانات الآيفون"), systemImage: "iphone") }
                    NavigationLink { UsageView() } label: { Label(L("الاستهلاك والتكلفة"), systemImage: "chart.bar") }
                }

                Section {
                    Picker(L("اللغة"), selection: $router.language) {
                        Text(L("لغة الجهاز")).tag(Lang.system)
                        Text(verbatim: L("العربية")).tag(Lang.ar)
                        Text(verbatim: "English").tag(Lang.en)
                    }
                } footer: { Text(L("تغيّر التطبيق والقوالب وردود المساعد. ويدجتاتك اللي سويتها بالمحادثة تبقى بلغتها، واطلب من المساعد يترجمها.")) }

                Section {
                    Picker(L("المظهر"), selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    NavigationLink { FontsView() } label: { Label(L("الخطوط"), systemImage: "textformat") }
                } header: { Text(L("المظهر")) } footer: { Text(L("يخص التطبيق. الويدجت على شاشتك يتبع مظهر الآيفون.")) }

                Section {
                    NavigationLink { PreferencesView() } label: { Label(L("تفضيلاتي"), systemImage: "heart.text.square") }
                } footer: { Text(L("ألوانك وأسلوبك في ملف User-Preferences.md. الوكيل يقرأه مع كل طلب، ويضيف له لما تقول شي مثل «لا تستخدم الأصفر أبداً».")) }

                Section {
                    NavigationLink { DiagnosticsView() } label: { Label(L("فحص الويدجت"), systemImage: "stethoscope") }
                } footer: { Text(L("إذا الويدجت ما يظهر أو يطلع فاضي بعد التثبيت، ابدأ من هنا.")) }
            }
            .scrollContentBackground(.hidden)
            .background { Backdrop() }
            .navigationTitle(L("الإعدادات"))
            .onAppear { key = settings.apiKey }
            .onChange(of: key) { _, value in if value != settings.apiKey { settings.saveKey(value) } }
            .onChange(of: settings.activeID) { _, _ in
                key = settings.apiKey
                testResult = nil
            }
            .onChange(of: settings.provider.baseURL) { _, _ in testResult = nil }
        }
    }

    private var keySection: some View {
        Section {
            if settings.active?.isCustom == true {
                LabeledContent(L("الاسم")) {
                    TextField(L("الاسم"), text: Binding(get: { settings.active?.name ?? "" }, set: { settings.rename($0) })).multilineTextAlignment(.leading)
                }
                Picker(L("الصيغة"), selection: $settings.provider.kind) {
                    ForEach(APIKind.manual) { Text($0.title).tag($0) }
                }
                field(L("الرابط"), text: $settings.provider.baseURL, keyboard: .URL)
            }
            HStack {
                SecureField(L("مفتاح API"), text: $key)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onSubmit { settings.saveKey(key) }
                if !settings.apiKey.isEmpty { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(L("محفوظ")) }
            }
            if settings.provider.isOfficialAnthropic {
                Link(destination: URL(string: "https://claude.ai/settings/billing")!) { Label(L("فعّل رصيد اشتراكك (Max و Ultra و Team)"), systemImage: "gift") }
                Link(destination: URL(string: "https://platform.claude.com/settings/keys")!) { Label(L("أنشئ مفتاح"), systemImage: "key") }
            }
            if let item = settings.active, item.isCustom {
                Button(L("احذف هذا المزود"), role: .destructive) { settings.remove(item.id) }
            }
        } header: { Text(L("المفتاح")) } footer: {
            Text(L("المفتاح ينحفظ في Keychain وينرسل فقط إلى \(settings.provider.host).\(settings.provider.isOfficialAnthropic ? L(" باقة Max معها 100$ رصيد API كل شهر و Ultra معها 200$: اربطها من الصفحة الأولى، ثم أنشئ مفتاح والصقه هنا. كل شي من متصفح الجوال.") : "")"))
        }
    }

    /// المستويات اللي يدعمها الموديل المختار، إذا المزود يعلنها
    private var efforts: [Effort] {
        guard let known = settings.models.first(where: { $0.id == settings.provider.model })?.efforts else { return Effort.allCases }
        return Effort.allCases.filter { $0 == .auto || $0 == settings.provider.effort || known.contains($0.rawValue) }
    }

    private func field(_ title: String, text: Binding<String>, keyboard: UIKeyboardType = .asciiCapable) -> some View {
        LabeledContent(title) {
            TextField(title, text: text)
                .keyboardType(keyboard).textInputAutocapitalization(.never).autocorrectionDisabled()
                .multilineTextAlignment(.leading)
                .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func test() async {
        testing = true
        defer { testing = false }
        do {
            let count = try await settings.loadModels()
            testResult = (true, L("الاتصال شغال، \(count) موديل متاح."))
        } catch { testResult = (false, error.localizedDescription) }
    }
}

/// تسجيل الدخول بحساب ChatGPT واستخدام باقته.
private struct ChatGPTSection: View {
    let connected: () async -> Void
    @State private var auth = ChatGPTAuth.shared
    @State private var error: String?
    @State private var welcome = false
    @AppStorage("chatgpt.welcomed") private var welcomed = false

    var body: some View {
        Section {
            if let session = auth.session {
                LabeledContent(L("الحساب"), value: session.email ?? L("متصل"))
                PlanUsageRow()
                Button(L("تسجيل الخروج"), role: .destructive) { Task { await auth.signOut() } }
            } else {
                Button { Task { await signIn(newAccount: false) } } label: {
                    HStack {
                        Text(L("المتابعة باستخدام ChatGPT")).fontWeight(.semibold)
                        Spacer()
                        if auth.isSigningIn { ProgressView() } else { Image(systemName: "arrow.up.forward") }
                    }
                }
                .disabled(auth.isSigningIn)
                Button(L("الدخول بحساب ثاني")) { Task { await signIn(newAccount: true) } }
                    .font(.footnote).disabled(auth.isSigningIn)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.orange).textSelection(.enabled) }
        } header: { Text(L("حساب ChatGPT")) } footer: {
            Text(auth.session == nil
                 ? L("تفتح صفحة OpenAI الرسمية وتسجل فيها، والتطبيق ما يشوف كلمة مرورك ولا محادثاتك. وافق على «Use your ChatGPT plan» عشان الطلبات تنحسب من باقتك.")
                 : L("الطلبات تنحسب من باقتك في ChatGPT. تتابع الاستهلاك وتحط حد لهذا التطبيق من ChatGPT: Settings ثم Usage."))
        }
        .alert(L("أنت تستخدم باقة ChatGPT"), isPresented: $welcome) {
            Button(L("تمام")) { welcomed = true }
        } message: { Text(L("طلبات الويدجت في هذا التطبيق تنحسب من باقتك. تقدر تتحكم فيها من إعدادات ChatGPT.")) }
    }

    private func signIn(newAccount: Bool) async {
        error = nil
        do {
            try await auth.signIn(newAccount: newAccount)
            await connected()
            if auth.session != nil, !welcomed { welcome = true }
        } catch is CancellationError {
        } catch { self.error = error.localizedDescription }
    }
}

/// كل الخطوط المتوفرة، واستيراد غيرها.
struct FontsView: View {
    @State private var tick = 0

    var body: some View {
        List {
            Section {
                FontPicker(selected: "", original: L("خط النظام")) { _ in }
                    .padding(.vertical, 6)
            } footer: { Text(L("علامة + تستورد ملف TTF أو OTF من جوالك، ويشتغل في الويدجت مباشرة. تختار الخط لكل ويدجت من شاشة التعديل.")) }
            let own = FontCatalog.all.filter(\.imported)
            if !own.isEmpty {
                Section(L("خطوط استوردتها")) {
                    ForEach(own) { family in
                        Text(family.title).swipeActions { Button(L("حذف"), role: .destructive) { FontCatalog.remove(family); tick += 1 } }
                    }
                }
            }
        }
        .id(tick)
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("الخطوط")).navigationBarTitleDisplayMode(.inline)
    }
}

struct PreferencesView: View {
    @State private var preferences = Preferences.shared
    @State private var drafts: [Preferences.Section: String] = [:]

    var body: some View {
        List {
            ForEach(Preferences.Section.allCases) { section in
                Section(section.title) {
                    ForEach(preferences.items[section] ?? [], id: \.self) { line in
                        Text(line).swipeActions { Button(L("حذف"), role: .destructive) { preferences.remove(line) } }
                    }
                    HStack {
                        TextField(section.example, text: Binding(get: { drafts[section] ?? "" }, set: { drafts[section] = $0 }))
                            .onSubmit { add(section) }
                        Button(L("إضافة"), systemImage: "plus.circle.fill") { add(section) }
                            .labelStyle(.iconOnly).disabled((drafts[section] ?? "").isEmpty)
                    }
                }
            }
            Section {
                ShareLink(item: preferences.file) { Label(L("شارك الملف"), systemImage: "square.and.arrow.up") }.disabled(preferences.isEmpty)
            } footer: { Text(L("اسحب السطر عشان تحذفه. وتقدر تقول للوكيل في المحادثة: «انسَ إني ما أحب الأصفر».")) }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("تفضيلاتي")).navigationBarTitleDisplayMode(.inline)
    }

    private func add(_ section: Preferences.Section) {
        if preferences.add(drafts[section] ?? "", to: section) { drafts[section] = "" }
    }
}

struct DiagnosticsView: View {
    @State private var installed: Int?
    @State private var heartbeat = SharedStore.shared.extensionHeartbeat
    @State private var tick = 0

    private var hasExtension: Bool {
        guard let folder = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return false }
        return items.contains { $0.hasSuffix(".appex") }
    }

    var body: some View {
        let shared = SharedStore.shared.isShared
        List {
            Section {
                check(L("امتداد الويدجت موجود"), hasExtension,
                      fix: L("الامتداد انحذف وقت التثبيت. أعد التثبيت مع إبقاء App Extensions."))
                check(L("التطبيق والويدجت يشوفون نفس البيانات"), shared,
                      fix: L("التوقيع ما أعطى صلاحية App Group. ثبّت ملف IPA الأصلي بدون تعديل."))
                check(L("الويدجت اشتغل على هذا الجهاز"), heartbeat != nil,
                      fix: L("أضف ويدجت من «MedoWidgy» لشاشتك، ثم ارجع هنا. إذا ما ظهر التطبيق في القائمة، أعد تشغيل الآيفون."))
            } footer: {
                if let heartbeat {
                    Text(L("آخر تشغيل للويدجت: \(heartbeat.formatted(.relative(presentation: .named))). على شاشتك الآن: \(installed ?? 0)."))
                }
            }
            if let expiry = AppGroup.signatureExpiry {
                Section {
                    LabeledContent(L("ينتهي"), value: expiry.formatted(date: .abbreviated, time: .shortened))
                } header: { Text(L("التوقيع")) } footer: {
                    Text(L("جدد التوقيع قبل هذا الموعد. إذا انتهى يوقف التطبيق والويدجت، ويرجعون مع تصاميمك بعد التجديد. لا تحذف التطبيق."))
                }
            }
            Section {
                LabeledContent(L("آخر طلب"), value: BackgroundWork.shared.lastResult ?? L("ما انجرب"))
            } header: { Text(L("الشغل بالخلفية")) } footer: {
                Text(L("«شغال» أو «انقبل» يعني الوكيل يكمل وأنت خارج التطبيق. غير كذا يوقف مؤقتاً، ويكمل لحاله أول ما ترجع."))
            }
            Section(L("تفاصيل")) {
                LabeledContent("App Group", value: AppGroup.identifier ?? L("غير متاح")).font(.footnote).textSelection(.enabled)
                Button(L("أعد تحديث كل الويدجت")) {
                    ChatStore.shared.widgetsChanged()
                    tick += 1
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("فحص الويدجت")).navigationBarTitleDisplayMode(.inline)
        .task(id: tick) {
            installed = try? await WidgetCenter.shared.currentConfigurations().count
            try? await Task.sleep(for: .seconds(2))
            heartbeat = SharedStore.shared.extensionHeartbeat
        }
    }

    private func check(_ title: String, _ ok: Bool, fix: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                if !ok { Text(fix).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}
