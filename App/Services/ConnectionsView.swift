import SwiftUI

/// كل الخدمات المربوطة في مكان واحد: المباشرة (MCP و API وروابط البيانات) وكومبوسيو.
struct ConnectionsView: View {
    @State private var center = ConnectionCenter.shared
    @State private var composio = Composio.shared
    @State private var adding = false

    var body: some View {
        List {
            Section {
                ForEach(center.links) { link in
                    NavigationLink { ConnectionDetail(slug: link.slug) } label: { ConnectionRow(link: link) }
                }
                Button { adding = true } label: { Label(L("اربط خدمة"), systemImage: "plus") }
            } header: { Text(L("مربوطة مباشرة")) } footer: {
                Text(L("خادم MCP، أو API، أو رابط بيانات مثل RSS وGoogle Sheets وتقويم ICS. أو اطلبها من المساعد في المحادثة ويربطها لك. كلها قراءة فقط، والمفاتيح في Keychain."))
            }
            Section {
                NavigationLink { ServicesView() } label: {
                    LabeledContent { Text(composio.isConnected ? L("\(composio.links.count) شغّال") : L("غير مربوط")) } label: { Label(L("كومبوسيو"), systemImage: "square.stack.3d.up") }
                }
            } footer: { Text(L("خدمة وسيطة تربط بريدك وتقويمك ومئات التطبيقات بمفتاح واحد.")) }
            if center.link(ServiceInbox.slug) == nil {
                Section {
                    Button { center.openInbox() } label: { Label(L("استقبل قيم من الاختصارات"), systemImage: "arrow.down.app") }
                } footer: { Text(L("لأي تطبيق ما له API: سوّ أتمتة في تطبيق الاختصارات آخرها إجراء «احفظ قيمة للويدجت».")) }
            }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("التطبيقات المربوطة")).navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) { AddConnectionView() }
    }
}

private struct ConnectionRow: View {
    let link: ServiceLink
    var body: some View {
        HStack(spacing: 12) {
            Logo(slug: link.slug, name: link.name, side: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(link.name)
                Text(link.isReady ? L("\(link.direct?.title ?? "") · أدوات القراءة: \(link.count ?? 0)") : L("ينتظر \(link.direct?.auth == .oauth ? L("تسجيل الدخول") : L("المفتاح"))"))
                    .font(.caption).foregroundStyle(link.isReady ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}

extension DirectLink {
    var title: String {
        switch kind {
        case .mcp: return "MCP"
        case .api: return auth == .none ? L("رابط بيانات") : "API"
        case .inbox: return L("الاختصارات")
        }
    }
}

/// المفتاح أو الدخول. نفس البطاقة في المحادثة والإعدادات والقوالب.
struct ConnectCard: View {
    let slug: String
    var done: () -> Void = {}
    @State private var center = ConnectionCenter.shared
    @State private var key = ""
    @State private var problem: String?
    @State private var byKey = false

    var body: some View {
        if let link = center.link(slug), let direct = link.direct {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Logo(slug: slug, name: link.name, side: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(link.name).font(.headline)
                        // المستخدم يشوف وين بيروح مفتاحه قبل ما يكتبه
                        Text(direct.host).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).environment(\.layoutDirection, .leftToRight)
                    }
                    Spacer()
                    if center.busy.contains(slug) { ProgressView() } else if link.isReady { Label(L("مربوط"), systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green) }
                }
                if !link.isReady {
                    if direct.auth == .oauth, !byKey {
                        HStack {
                            Button(L("سجل دخولك")) { act { try await center.signIn(slug) } }.buttonStyle(.glassProminent)
                            Button(L("عندي مفتاح")) { byKey = true }.buttonStyle(.glass)
                        }
                        .disabled(center.busy.contains(slug))
                    } else {
                        if let help = direct.help { Text(help).font(.footnote).foregroundStyle(.secondary) }
                        if let page = ServiceEntry.all.first(where: { !$0.needsAddress && URL(string: $0.url)?.host == direct.host })?.keyPage.flatMap({ URL(string: $0) }) { Link(destination: page) { Label(L("افتح صفحة المفاتيح"), systemImage: "key") }.font(.footnote) }
                        HStack {
                            SecureField(direct.auth == .basic ? L("المفتاح، أو الاسم:كلمة السر") : L("المفتاح"), text: $key).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit(save)
                            Button(L("اربط"), action: save).buttonStyle(.glassProminent).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty || center.busy.contains(slug))
                        }
                    }
                }
                if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange).textSelection(.enabled) }
            }
        } else {
            Text(L("هذي الخدمة انحذفت من التطبيق.")).font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func save() {
        let value = key
        act { try await center.setKey(slug, value); key = "" }
    }

    private func act(_ work: @escaping () async throws -> Void) {
        problem = nil
        Task {
            do { try await work(); if center.link(slug)?.isReady == true { done() } } catch is CancellationError {} catch { problem = error.localizedDescription }
        }
    }
}

struct AddConnectionView: View {
    @State private var center = ConnectionCenter.shared
    @State private var query = ""
    @State private var found: [ConnectionCenter.Found] = []
    @State private var chosen: ServiceEntry?
    @State private var waiting: String?
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private var isLink: Bool { query.contains("://") || query.hasPrefix("docs.google.com") }

    var body: some View {
        NavigationStack {
            List {
                if let waiting { Section { ConnectCard(slug: waiting) { dismiss() } } }
                if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange).textSelection(.enabled) }
                if isLink {
                    Section {
                        LinkForm(entry: nil, address: query) { finished($0) }
                    } header: { Text(L("رابطك")) } footer: { Text(L("التطبيق يعرف نوعه لحاله: خادم MCP، أو RSS، أو جدول، أو تقويم، أو JSON.")) }
                } else {
                    let ready = ServiceEntry.find(query)
                    if !ready.isEmpty {
                        Section(L("جاهزة")) {
                            ForEach(ready) { entry in
                                Button { pick(entry) } label: { EntryRow(entry: entry, busy: center.busy.contains(ConnectionCenter.slug(entry.name, entry.kind, ""))) }.buttonStyle(.plain).disabled(!center.busy.isEmpty)
                            }
                        }
                    }
                    if !found.isEmpty {
                        Section {
                            ForEach(found) { item in
                                Button { add(.init(name: item.name, url: item.url, kind: .mcp)) } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.name)
                                        Text(URL(string: item.url)?.host ?? "").font(.caption.monospaced()).foregroundStyle(.tint)
                                        Text(item.about).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                                }
                                .buttonStyle(.plain).disabled(!center.busy.isEmpty)
                            }
                        } header: { Text(L("من سجل MCP الرسمي")) } footer: { Text(L("السجل مفتوح لأي ناشر. تأكد أن العنوان الأزرق هو موقع الخدمة نفسها قبل ما تربط.")) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { Backdrop() }
            .navigationTitle(L("اربط خدمة")).navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("اسم الخدمة، أو الصق رابط"))
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { dismiss() } } }
            .task(id: query) {
                let words = query.trimmingCharacters(in: .whitespaces)
                guard words.count > 2, !isLink else { found = []; return }
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                let list = await ConnectionCenter.registry(words)
                if !Task.isCancelled { found = list }
            }
            .sheet(item: $chosen) { entry in
                NavigationStack {
                    List { Section { LinkForm(entry: entry, address: "") { link in chosen = nil; finished(link) } } footer: { Text(entry.help ?? "") } }
                        .navigationTitle(entry.name).navigationBarTitleDisplayMode(.inline)
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { chosen = nil } } }
                }
                .presentationDetents([.medium]).appLanguage()
            }
        }
        .appLanguage()
    }

    private func pick(_ entry: ServiceEntry) {
        if entry.needsAddress || entry.url.hasPrefix("http://") { chosen = entry; return }
        add(.init(name: entry.name, url: entry.url, kind: entry.kind, auth: entry.auth, authName: entry.authName, headers: entry.headers, help: entry.help, logo: entry.logo, tools: entry.tools))
    }

    private func add(_ draft: ConnectionCenter.Draft) {
        problem = nil
        Task { do { finished(try await center.add(draft)) } catch { problem = error.localizedDescription } }
    }

    private func finished(_ link: ServiceLink) { if link.isReady { dismiss() } else { waiting = link.slug; query = "" } }
}

private struct EntryRow: View {
    let entry: ServiceEntry
    let busy: Bool
    var body: some View {
        HStack(spacing: 12) {
            Logo(slug: entry.logo, name: entry.name, side: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) { Text(entry.name); Text(entry.kind == .mcp ? "MCP" : entry.auth == nil ? L("رابط") : "API").font(.caption2).foregroundStyle(.secondary) }
                Text(entry.about).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if busy { ProgressView() } else { Image(systemName: "plus.circle").foregroundStyle(.tint) }
        }
        .contentShape(.rect)
    }
}

/// رابط من المستخدم، واسم، ومفتاح إذا فيه.
private struct LinkForm: View {
    let entry: ServiceEntry?
    let address: String
    let done: (ServiceLink) -> Void
    @State private var name = ""
    @State private var url = ""
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        TextField(L("الاسم"), text: $name)
        if address.isEmpty { TextField(L("الرابط"), text: $url).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).environment(\.layoutDirection, .leftToRight) }
        Button { save() } label: { HStack { Text(L("اربط")); Spacer(); if busy { ProgressView() } } }.disabled(busy || name.isEmpty || (address.isEmpty && url.isEmpty))
        if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange).textSelection(.enabled) }
        Color.clear.frame(height: 0).listRowBackground(Color.clear).listRowSeparator(.hidden)
            .onAppear { if name.isEmpty { name = entry?.name ?? "" }; if url.isEmpty { url = entry?.url ?? "" } }
    }

    private func save() {
        busy = true
        problem = nil
        // روابط البيانات نعرف نوعها من ردها
        let known = entry.map { $0.kind == .mcp || !$0.tools.isEmpty } == true
        let draft = ConnectionCenter.Draft(name: name, url: address.isEmpty ? url : address, kind: known ? entry?.kind : nil, auth: entry?.auth, headers: entry?.headers, help: entry?.help, logo: entry?.logo, tools: entry?.tools ?? [])
        Task {
            do { done(try await ConnectionCenter.shared.add(draft)) } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}

struct ConnectionDetail: View {
    let slug: String
    @State private var center = ConnectionCenter.shared
    @State private var tools: [ServiceTool] = []
    @State private var problem: String?
    @State private var risky: ServiceTool?
    @State private var leaving = false
    @State private var sample: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let link = center.link(slug), let direct = link.direct {
                if direct.kind != .inbox { Section { ConnectCard(slug: slug) } }
                if let problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
                if direct.kind == .inbox { inbox } else if link.isReady {
                    Section {
                        ForEach(tools) { tool in
                            Toggle(isOn: Binding(get: { tool.readOnly }, set: { on in if on { risky = tool } else { set(tool, false) } })) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tool.name).font(.subheadline)
                                    if !tool.about.isEmpty { Text(tool.about).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                }
                            }
                            .disabled(tool.call?.reads == false)
                        }
                    } header: { Text(L("الأدوات")) } footer: { Text(L("الشغّالة هي اللي الويدجت يقدر يستخدمها. نشغّل لحالنا الأدوات اللي تقرأ فقط.")) }
                    Section {
                        if direct.mixes == nil || direct.mixes == false || !ServiceEntry.known(direct.host) {
                            Toggle(L("يستخدم مع بياناتك الخاصة"), isOn: Binding(get: { center.link(slug)?.direct?.mixes == true }, set: { center.mix(slug, $0) }))
                        }
                        if let first = tools.first(where: { $0.readOnly && ($0.fields.isEmpty || $0.call.map { ServiceEndpoint.slots($0.path).isEmpty } == true) }), direct.kind == .api {
                            Button(L("جرّب القراءة")) { test(link, first) }
                        }
                        if direct.kind == .mcp { Button(L("حدّث الأدوات")) { Task { problem = nil; do { try await center.reload(slug); load() } catch { problem = error.localizedDescription } } } }
                    } footer: { Text(L("إذا شغّلت «يستخدم مع بياناتك الخاصة» يقدر ويدجت واحد يجمعها مع بريدك أو صحتك. شغّله فقط إذا تثق بصاحب الخدمة.")) }
                    if let sample { Section(L("عينة")) { Text(sample).font(.caption.monospaced()).textSelection(.enabled).environment(\.layoutDirection, .leftToRight) } }
                }
                Section { Button(L("احذف الخدمة"), role: .destructive) { leaving = true } }
            }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(center.link(slug)?.name ?? "").navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
        .onChange(of: center.link(slug)) { load() }
        .confirmationDialog(L("«\(risky?.name ?? "")» ما هي معروفة كأداة قراءة. الويدجت يشغّلها لحاله كل ربع ساعة، فلا تسمح بأداة ترسل أو تعدل أو تحذف."), isPresented: Binding(get: { risky != nil }, set: { if !$0 { risky = nil } }), titleVisibility: .visible) {
            Button(L("أعرفها، اسمح لها")) { if let risky { set(risky, true) } }
        }
        .confirmationDialog(L("ينحذف مفتاحها من جوالك، والويدجت اللي تقرأ منها توقف."), isPresented: $leaving, titleVisibility: .visible) {
            Button(L("احذف الخدمة"), role: .destructive) { center.remove(slug); dismiss() }
        }
    }

    @ViewBuilder private var inbox: some View {
        let values = ServiceInbox.all.sorted { $0.key < $1.key }
        Section {
            if values.isEmpty { Text(L("ما وصلت أي قيمة بعد.")).foregroundStyle(.secondary) }
            ForEach(values, id: \.key) { item in LabeledContent(item.key, value: String((item.value["value"]?.stringValue ?? item.value["value"]?.text ?? "").prefix(40))) }
        } footer: { Text(L("في تطبيق الاختصارات سوّ أتمتة، وأضف في آخرها إجراء «احفظ قيمة للويدجت» من MedoWidgy، واكتب اسم للقيمة. بعدها اطلب ويدجت يعرضها.")) }
    }

    private func load() { tools = (ServiceBook.link(slug)?.tools ?? []).sorted { ($0.readOnly ? 0 : 1, $0.name) < ($1.readOnly ? 0 : 1, $1.name) } }
    private func set(_ tool: ServiceTool, _ on: Bool) { center.allow(slug, tool: tool.slug, on); load() }
    private func test(_ link: ServiceLink, _ tool: ServiceTool) {
        problem = nil
        Task { do { sample = String(try await link.run(link.direct!, tool, [:]).outline(depth: 4).prefix(1500)) } catch { problem = error.localizedDescription } }
    }
}
