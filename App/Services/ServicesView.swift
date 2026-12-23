import SwiftUI

/// ربط كومبوسيو: المفتاح، التطبيقات المتصلة، وإضافة غيرها.
struct ServicesView: View {
    @State private var hub = Composio.shared
    @State private var key = ""
    @State private var adding = false
    @State private var leaving = false

    var body: some View {
        List {
            if hub.isConnected { connected } else { start }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("كومبوسيو")).navigationBarTitleDisplayMode(.inline)
        .task { await hub.refresh() }
        .refreshable { await hub.refresh() }
        .sheet(isPresented: $adding) { AddServiceView() }
        .confirmationDialog(L("ينحذف المفتاح من جوالك، والويدجت اللي تقرأ من تطبيقاتك توقف. حساباتك في كومبوسيو تبقى."), isPresented: $leaving, titleVisibility: .visible) {
            Button(L("افصل كومبوسيو"), role: .destructive) { hub.disconnect() }
        }
    }

    @ViewBuilder private var problem: some View {
        if let text = hub.problem {
            Label(text, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange).textSelection(.enabled)
        }
    }

    // MARK: قبل الربط

    @ViewBuilder private var start: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: -6) { ForEach(["gmail", "github", "notion", "googlecalendar", "slack", "spotify"], id: \.self) { Logo(slug: $0, name: $0, side: 34).padding(5).background(.background, in: .circle) } }
                Text(L("ويدجت من بريدك وتقويمك وGitHub وغيرها")).font(.title3.weight(.bold))
                Text(L("كومبوسيو خدمة تربط حساباتك في مكان واحد. الصق مفتاحك وتطلع كل التطبيقات المتصلة عندك.")).font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.vertical, 6)
        }
        Section {
            HStack {
                SecureField(L("مفتاح كومبوسيو"), text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(connect)
                if hub.isLoading { ProgressView() } else { Button(L("اربط"), action: connect).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
            problem
            Link(destination: Composio.dashboard) { Label(L("أنشئ مفتاح من موقعهم"), systemImage: "key") }
        } footer: {
            Text(L("من لوحة كومبوسيو افتح مشروعك ثم API Keys. إذا حددت صلاحياته اختر: Toolkits و Tools قراءة، Connected accounts و Auth configs قراءة وكتابة، و Tool execution. المفتاح ينحفظ في Keychain وينرسل إلى كومبوسيو فقط."))
        }
    }

    private func connect() {
        let value = key
        Task { await hub.connect(value); if hub.isConnected { key = "" } }
    }

    // MARK: بعد الربط

    @ViewBuilder private var connected: some View {
        let accounts = hub.accounts.sorted { ($0.isActive ? 0 : 1, hub.title($0.toolkit), $0.id) < ($1.isActive ? 0 : 1, hub.title($1.toolkit), $1.id) }
        Section {
            if hub.problem != nil { problem }
            ForEach(accounts) { AccountRow(account: $0, alone: hub.isAlone($0)) }
            Button { adding = true } label: { Label(L("أضف تطبيق"), systemImage: "plus") }
        } header: {
            HStack { Text(L("تطبيقاتك")); Spacer(); if hub.isLoading { ProgressView().controlSize(.small) } }
        } footer: {
            Text(accounts.isEmpty ? L("ما فيه تطبيقات متصلة بهذا المفتاح. إذا ربطتها من داخل ChatGPT أو Claude فهي في حساب منفصل عند كومبوسيو، واربطها هنا مرة ثانية.") : L("شغّل اللي تبي الويدجت تقرأ منه. قراءة فقط: ما يرسل ولا يعدل ولا يحذف شي."))
        }
        Section {
            Button(L("افصل كومبوسيو"), role: .destructive) { leaving = true }
        } footer: {
            Text(L("بياناتك تمر من كومبوسيو إلى جوالك. ولما تطلب من المساعد يصمم ويدجت من تطبيق، يشوف الموديل عينة منها عشان يعرف شكلها. القوالب الجاهزة ما ترسل للموديل شي."))
        }
    }
}

private struct AccountRow: View {
    let account: ServiceAccount
    let alone: Bool
    @State private var hub = Composio.shared

    var body: some View {
        HStack(spacing: 12) {
            Logo(slug: account.toolkit, name: hub.title(account.toolkit), side: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(hub.title(account.toolkit))
                if let line = subtitle { Text(line).font(.caption).foregroundStyle(account.isActive ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).lineLimit(1) }
            }
            Spacer()
            if hub.busy.contains(account.toolkit) { ProgressView() }
            else if account.isActive {
                Toggle(hub.title(account.toolkit), isOn: Binding(get: { hub.isOn(account) }, set: { on in
                    if on { Task { await hub.enable(account) } } else { hub.disable(account.toolkit) }
                })).labelsHidden()
            } else {
                Button(L("اربطه من جديد")) { Task { await hub.link(account.toolkit, hub.toolkit(account.toolkit)?.link ?? .managed) } }.font(.footnote).buttonStyle(.glass)
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String? {
        guard account.isActive else { return ["EXPIRED": L("انتهى الدخول"), "INITIATED": L("ما اكتمل الربط"), "FAILED": L("فشل الربط")][account.status] ?? L("موقوف") }
        // حسابين لنفس التطبيق: نفرق بينهم بالاسم أو آخر المعرّف
        if !alone { return account.label ?? L("حساب ") + account.id.suffix(5) }
        return hub.links.first { $0.accountID == account.id }?.count.map { L("أدوات القراءة: \($0)") }
    }
}

struct AddServiceView: View {
    @State private var hub = Composio.shared
    @State private var query = ""
    @State private var chosen: Toolkit?
    @Environment(\.dismiss) private var dismiss

    static func filter(_ list: [Toolkit], _ query: String) -> [Toolkit] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return list }
        func match(_ text: String) -> Bool { words.allSatisfy { text.lowercased().contains($0) } }
        // الاسم أولاً ثم الوصف
        let named = list.filter { match($0.name + " " + $0.slug) }
        return named + list.filter { !named.contains($0) && match($0.about + " " + $0.categories.joined(separator: " ")) }
    }

    var body: some View {
        NavigationStack {
            List {
                if hub.toolkits.isEmpty {
                    HStack { Spacer(); ProgressView(L("يجيب القائمة")); Spacer() }.listRowBackground(Color.clear)
                }
                ForEach(Self.filter(hub.toolkits.filter { $0.link != .none }, query).prefix(300)) { kit in
                    let on = hub.active.contains { $0.toolkit == kit.slug }
                    Button { if kit.link == .manual { chosen = kit } else { Task { await hub.link(kit.slug, kit.link); if hub.links.contains(where: { $0.slug == kit.slug }) { dismiss() } } } } label: {
                        HStack(spacing: 12) {
                            Logo(slug: kit.slug, name: kit.name, side: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kit.name)
                                Text(kit.link == .manual ? L("يحتاج إعداد من موقع كومبوسيو") : kit.about).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            if hub.busy.contains(kit.slug) { ProgressView() }
                            else if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(L("متصل")) }
                            else { Image(systemName: "plus.circle").foregroundStyle(.tint) }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(!hub.busy.isEmpty)
                }
            }
            .scrollContentBackground(.hidden)
            .background { Backdrop() }
            .navigationTitle(L("أضف تطبيق")).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("بريد، تقويم، GitHub"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { dismiss() } } }
            .task { await hub.loadToolkits() }
            .alert(chosen?.name ?? "", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } })) {
                Link(L("افتح كومبوسيو"), destination: Composio.dashboard)
                Button(L("إغلاق"), role: .cancel) {}
            } message: { Text(L("كومبوسيو ما يوفر دخول جاهز لهذا التطبيق. جهّزه مرة وحدة من موقعهم (Auth Configs)، وبعدها يطلع هنا مع تطبيقاتك.")) }
            .alert(L("ما تم الربط"), isPresented: Binding(get: { hub.problem != nil }, set: { if !$0 { hub.problem = nil } })) { Button(L("حسناً")) {} } message: { Text(hub.problem ?? "") }
        }
        .appLanguage()
    }
}

/// التطبيقات اللي يقرأ منها ويدجت أو قالب، وحالتها، وزر الربط.
struct ServiceRows: View {
    let slugs: [String]
    @State private var hub = Composio.shared
    @State private var center = ConnectionCenter.shared
    @State private var open = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // الأسماء اللي فيها شرطة مربوطة مباشرة، مو من كومبوسيو
            ForEach(slugs.filter { $0.contains("-") || $0 == ServiceInbox.slug }, id: \.self) { slug in
                if center.link(slug) != nil { ConnectCard(slug: slug) } else {
                    Label(L("يحتاج خدمة «\(slug.split(separator: "-").first.map { $0.replacingOccurrences(of: "_", with: " ") } ?? slug)». اربطها من الإعدادات أو من المساعد."), systemImage: "cable.connector").font(.footnote).foregroundStyle(.secondary)
                }
            }
            ForEach(slugs.filter { !$0.contains("-") && $0 != ServiceInbox.slug }, id: \.self) { slug in
                let on = hub.links.contains { $0.slug == slug }
                HStack(spacing: 12) {
                    Logo(slug: slug, name: hub.title(slug), side: 28)
                    Text(hub.title(slug)).font(.subheadline.weight(.medium))
                    Spacer()
                    if hub.busy.contains(slug) { ProgressView() }
                    else if on { Label(L("متصل"), systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green) }
                    else { Button(L("اربطه")) { link(slug) }.buttonStyle(.glass).font(.footnote) }
                }
            }
        }
        .sheet(isPresented: $open) {
            NavigationStack { ServicesView().toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { open = false } } } }
                .appLanguage()
        }
    }

    /// متصل عند كومبوسيو: نشغّله. مو متصل: نفتح الدخول. ما فيه مفتاح: نفتح شاشة الربط.
    private func link(_ slug: String) {
        guard hub.isConnected else { open = true; return }
        Task {
            if let account = hub.active.first(where: { $0.toolkit == slug }) { await hub.enable(account) } else { await hub.link(slug, hub.toolkit(slug)?.link ?? .managed) }
            if hub.problem != nil { open = true }
        }
    }
}

/// شعارات صغيرة لأول التطبيقات الشغّالة
struct ServiceStack: View {
    @State private var hub = Composio.shared
    @State private var center = ConnectionCenter.shared
    var body: some View {
        let links = center.links + hub.links
        HStack(spacing: 6) {
            ForEach(links.prefix(4)) { Logo(slug: $0.slug, name: $0.name, side: 20) }
            if links.count > 4 { Text("+\(links.count - 4)").font(.footnote).foregroundStyle(.secondary) }
        }
    }
}
