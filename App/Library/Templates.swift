import SwiftUI

/// قوالب جاهزة من مجلد Templates. كل ملف JS في أوله تعريف JSON.
struct WidgetTemplate: Identifiable, Hashable {
    struct Header: Decodable {
        var name: String
        var sizes: [SizeKey]
        var id, summary, symbol, category: String?
        var hosts, services, device: [String]?
        var refresh, step: Int?
        var options: [OptionSpec]?
        /// نوع بيانات CONFIG داخل السكربت، إذا القالب ينفع لأكثر من موضوع
        var config: String?
    }

    var id: String { definition.id }
    var category: String
    var definition: WidgetDefinition
    var config: String?

    /// قوالب لغة التطبيق. الإنجليزي ينولد من العربي بـ scripts/english.mjs
    static var all: [WidgetTemplate] { list(english: Lang.isEnglish) }
    static func list(english: Bool) -> [WidgetTemplate] { english ? inEnglish : inArabic }
    private static let inArabic = read("Templates"), inEnglish = read("Templates/en")

    private static func read(_ path: String) -> [WidgetTemplate] {
        let folder = Bundle.main.resourceURL?.appendingPathComponent(path)
        let files = folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        return files.filter { $0.pathExtension == "js" }.sorted { $0.lastPathComponent < $1.lastPathComponent }.compactMap(load).map { template in
            var template = template
            template.definition.language = path.hasSuffix("en") ? "en" : "ar"
            return template
        }
    }

    static var categories: [String] {
        // ترتيب ثابت، وأي فئة جديدة تطلع في الآخر لحالها
        let order = ["صحة", "رياضة", "يومي", "إنتاجية", "خدمات", "مال", "طبيعة", "ثقافة", "سفر"], found = Set(all.map(\.category))
        return order.filter(found.contains) + found.subtracting(order).sorted()
    }

    static func named(_ id: String) -> WidgetTemplate? { all.first { $0.id == id } }

    private static func load(_ url: URL) -> WidgetTemplate? {
        (try? String(contentsOf: url, encoding: .utf8)).flatMap(parse)
    }

    /// نفس صيغة ملفات القوالب، ونفسها اللي يرجع بها Claude من تطبيقه.
    static func parse(_ source: String) -> WidgetTemplate? {
        guard source.hasPrefix("/*"), let end = source.range(of: "*/"),
              let header = try? JSONDecoder().decode(Header.self, from: Data(source[source.index(source.startIndex, offsetBy: 2)..<end.lowerBound].utf8))
        else { return nil }
        let script = source[end.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return WidgetTemplate(category: header.category ?? "", definition: WidgetDefinition(
            id: header.id ?? WidgetDefinition.newID(), name: header.name, summary: header.summary ?? "", symbol: header.symbol ?? "square.grid.2x2",
            sizes: header.sizes, hosts: header.hosts ?? [], secrets: [], refreshMinutes: max(header.refresh ?? 60, 15), stepMinutes: max(header.step ?? 0, 0),
            script: script, updatedAt: Date(timeIntervalSince1970: 0), options: header.options ?? [], services: header.services, device: header.device), config: header.config)
    }

    /// العكس: التعريف كملف واحد فيه العنوان والسكربت.
    static func file(_ def: WidgetDefinition) -> String {
        let header: JSONValue = ["name": .string(def.name), "summary": .string(def.summary), "symbol": .string(def.symbol),
                                 "sizes": .array(def.sizes.map { .string($0.rawValue) }), "hosts": .array(def.hosts.map { .string($0) }),
                                 "refresh": .number(Double(def.refreshMinutes)), "step": .number(Double(def.stepMinutes)),
                                 "services": .array((def.services ?? []).map { .string($0) }), "device": .array((def.device ?? []).map { .string($0) }), "options": (try? JSONEncoder().encode(def.options ?? [])).flatMap { JSONValue.parse($0) } ?? []]
        return "/*\(header.text)*/\n\(def.script)"
    }

    // MARK: CONFIG

    static func configRange(_ script: String) -> Range<String.Index>? {
        guard let a = script.range(of: "const CONFIG = "),
              let b = script.range(of: ";\n", range: a.upperBound..<script.endIndex) else { return nil }
        return a.upperBound..<b.lowerBound
    }

    private var configRange: Range<String.Index>? { config == nil ? nil : Self.configRange(definition.script) }

    var configValue: JSONValue? { configRange.flatMap { JSONValue.parse(String(definition.script[$0])) } }

    /// نفس القالب ببيانات ثانية. التصميم ما يتغير منه حرف.
    func filled(_ value: JSONValue) -> WidgetTemplate {
        guard let range = configRange else { return self }
        var copy = self
        copy.definition.script.replaceSubrange(range, with: value.text)
        if let name = value["name"]?.stringValue { copy.definition.name = L("مباريات \(name)") }
        return copy
    }

    /// القالب الأصلي لويدجت مضاف من نسخة أقدم، إذا كان فيه جديد مثل مقاس زيادة.
    static func update(for def: WidgetDefinition) -> WidgetDefinition? {
        // نسخة عبّاها المساعد لها معرّف جديد، فنعرفها من CONFIG
        let club = configRange(def.script).flatMap { JSONValue.parse(String(def.script[$0])) }?["kits"] != nil
        let all = list(english: def.isEnglish)
        guard let source = all.first(where: { def.id == $0.id || def.id.hasPrefix($0.id + "-") }) ?? (club ? all.first { $0.id == "club" } : nil),
              source.definition.script != def.script else { return nil }
        let newer = source.definition.script.contains("function scenes(") && !def.script.contains("function scenes(")
        guard newer || Set(source.definition.sizes) != Set(def.sizes) else { return nil }
        var latest = source
        if source.config != nil, let range = configRange(def.script), let config = JSONValue.parse(String(def.script[range])) { latest = source.filled(config) }
        var out = latest.definition
        out.id = def.id
        out.name = def.name
        out.edits = def.edits
        out.updatedAt = Date()
        return out
    }

    /// لما تتغير اللغة: ويدجت من قالب ما تغير سكربته يتحول للغة الجديدة، وتبقى تعديلات المستخدم وحالته واختياراته.
    @MainActor static func followLanguage() {
        let english = Lang.isEnglish, store = SharedStore.shared
        for def in store.widgets() where def.isEnglish != english {
            guard let old = list(english: !english).first(where: { $0.definition.script == def.script }), let new = list(english: english).first(where: { $0.id == old.id }) else { continue }
            var next = def
            next.script = new.definition.script
            next.language = new.definition.language
            next.options = new.definition.options
            next.summary = new.definition.summary
            next.name = def.name.replacingOccurrences(of: old.definition.name, with: new.definition.name)
            var values = store.optionValues(def.id)
            for (a, b) in zip(old.definition.options ?? [], new.definition.options ?? []) where a.key == b.key {
                guard let value = values[a.key] else { continue }
                if let i = a.choices?.firstIndex(where: { .string($0) == value }), let choices = b.choices, choices.indices.contains(i) { values[a.key] = .string(choices[i]) } else if value == a.default { values[a.key] = b.default }
            }
            store.publish(next)
            store.setOptionValues(def.id, values)
        }
    }

    /// نسخة خاصة بالمستخدم، فيقدر يضيف نفس القالب بأكثر من إعداد (مدينتين مثلاً).
    @MainActor @discardableResult
    func install(_ values: [String: JSONValue] = [:]) -> String {
        var copy = definition
        let title = definition.options?.first { $0.type == .choice || $0.type == .text }.flatMap { values[$0.key]?.stringValue }
        copy.id = SharedStore.shared.widget(id) == nil ? id : id + "-" + WidgetDefinition.newID().prefix(4)
        if let title { copy.name = L("\(definition.name)، \(title)") }
        copy.updatedAt = Date()
        SharedStore.shared.publish(copy)
        SharedStore.shared.setOptionValues(copy.id, values)
        ChatStore.shared.widgetsChanged()
        return copy.id
    }
}

struct TemplateTile: View {
    let template: WidgetTemplate
    let key: SizeKey
    let width: CGFloat
    var values: [String: JSONValue] = [:]
    var state: JSONValue?

    var body: some View {
        DefinitionTile(definition: template.definition, key: key, width: width, sample: true, values: values, state: state)
    }
}

/// معاينة أي تعريف بمقاس واحد. القوالب ببيانات مثال، وويدجتات المستخدم ببياناتها.
struct DefinitionTile: View {
    let definition: WidgetDefinition
    let key: SizeKey
    let width: CGFloat
    var sample = false
    var values: [String: JSONValue]?
    var state: JSONValue?
    @State private var frame: RenderedWidget?

    private struct Token: Hashable { var script: String; var key: SizeKey; var values: [String: JSONValue]?; var edits: WidgetEdits? }

    var body: some View {
        PreviewTile(frame: frame, key: key, maxWidth: width)
            .task(id: Token(script: definition.script, key: key, values: values, edits: definition.edits)) {
                let options = WidgetPipeline.Options(state: state, useCache: !sample, single: true, sample: sample, optionValues: sample ? values ?? [:] : values)
                var loaded = await WidgetPipeline.load(definition, options: options)
                if sample { loaded.error = nil }
                let next = try? await WidgetPipeline.render(definition, key: key, size: PreviewRenderer.size(key), loaded: loaded, options: options).frames.first
                if !Task.isCancelled { frame = next }
            }
    }
}

struct TemplateGrid: View {
    @Binding var category: String?
    let open: (WidgetTemplate) -> Void

    var body: some View {
        VStack(spacing: 18) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Chip(title: L("الكل"), selected: category == nil) { category = nil }
                    ForEach(WidgetTemplate.categories, id: \.self) { item in
                        Chip(title: L(raw: item), selected: category == item) { category = item }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 22) {
                ForEach(WidgetTemplate.all.filter { category == nil || $0.category == category }) { template in
                    Button { open(template) } label: {
                        VStack(spacing: 9) {
                            // قوالب بلا مقاس صغير تظهر بأول مقاس عندها
                            TemplateTile(template: template, key: template.definition.sizes.contains(.small) ? .small : .medium, width: 168)
                                .frame(minHeight: 158)
                                .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                            Text(template.definition.name).font(.subheadline.weight(.medium)).lineLimit(1)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct TemplateSheet: View {
    @State var template: WidgetTemplate
    @State private var club = ""
    @State private var searching = false
    @State private var problem: String?
    @FocusState private var typing: Bool
    @State private var values: [String: JSONValue] = [:]
    @State private var installed: String?
    @State private var editing = false
    @State private var choosingFont = false
    @State private var showingLive = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    Text(template.definition.summary).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if template.config == "club" { clubPicker }
                    ForEach(template.definition.sizes) { key in
                        TemplateTile(template: template, key: key, width: 338, values: values)
                            .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
                    }
                    if template.definition.sizes.contains(.live) {
                        VStack(spacing: 12) {
                            Text(L("الجزيرة الديناميكية")).font(.subheadline.weight(.semibold))
                            IslandTile(definition: template.definition, sample: true, values: values)
                            Button { showingLive = true } label: { Label(L("شوف مراحله"), systemImage: "platter.filled.top.iphone").frame(maxWidth: .infinity) }
                                .buttonStyle(.glass).controlSize(.large)
                            Text(L("هذا القالب له نشاط حي. فعّله بعد الإضافة ويظهر لحاله وقت الحدث.")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                    }
                    if let device = template.definition.device, template.definition.isPrivate {
                        VStack(alignment: .leading, spacing: 10) {
                            DeviceRows(sources: device)
                            Text(L("الأرقام هنا مثال. بعد التفعيل يعرض بياناتك من الآيفون.")).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    }
                    if let services = template.definition.services, !services.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            ServiceRows(slugs: services)
                            Text(L("الأرقام هنا مثال. بعد الربط يعرض بياناتك أنت، قراءة فقط.")).font(.footnote).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    } else if !template.definition.hosts.isEmpty {
                        Text(L("الأرقام هنا مثال. بعد الإضافة يجيب البيانات الحقيقية من \(template.definition.hosts[0])."))
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    DisclosureGroup(isExpanded: $choosingFont) {
                        FontPicker(selected: template.definition.edits?.font) { id in
                            var edits = template.definition.edits ?? WidgetEdits()
                            edits.font = id
                            template.definition.edits = edits.cleaned
                        }
                        .padding(.top, 12)
                    } label: {
                        LabeledContent(L("الخط"), value: template.definition.edits?.font.map(FontCatalog.title) ?? L("خط التصميم"))
                    }
                    .font(.subheadline)
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    if let options = template.definition.options, !options.isEmpty {
                        OptionsFields(options: options, values: $values)
                            .padding(16)
                            .glassEffect(.regular, in: .rect(cornerRadius: 24))
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { Backdrop() }
            .safeAreaInset(edge: .bottom) {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button { installed = template.install(values) } label: {
                            Label(L("استخدمه"), systemImage: "plus").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        Button { editing = true } label: { Label(L("عدّل بيدك"), systemImage: "hand.draw").labelStyle(.iconOnly) }
                            .buttonStyle(.glass).buttonBorderShape(.circle)
                        Button {
                            var chosen = template.definition
                            // إعدادات القالب (المدينة مثلاً) تنتقل معه
                            chosen.options = chosen.options?.map { spec in
                                var copy = spec
                                copy.default = values[spec.key] ?? spec.default
                                return copy
                            }
                            ChatStore.shared.attach(chosen, template: true)
                            Router.shared.tab = .chat
                            dismiss()
                        } label: { Label(L("عدّله بالمحادثة"), systemImage: "bubble.left").labelStyle(.iconOnly) }
                            .buttonStyle(.glass).buttonBorderShape(.circle)
                    }
                    .controlSize(.large)
                }
                .padding(.horizontal, 16).padding(.bottom, 8)
            }
            .navigationTitle(template.definition.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { dismiss() } } }
            .fullScreenCover(isPresented: $showingLive) { LivePreviewView(definition: template.definition, sample: true, values: values) }
            .fullScreenCover(isPresented: $editing) {
                EditorView(template.definition, sample: true, optionValues: values) { template.definition.edits = $0 }
            }
            .sheet(isPresented: Binding(get: { installed != nil }, set: { if !$0 { installed = nil; dismiss() } })) {
                if let installed, let def = SharedStore.shared.widget(installed) { AddGuide(def: def) }
            }
        }
        .appLanguage()
    }

    /// يجهز القالب لأي نادي مباشرة، والوكيل يدقق بعدها إذا حب المستخدم.
    private var clubPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField(L("نادي ثاني، مثل الهلال أو ليفربول"), text: $club)
                    .focused($typing).submitLabel(.search).onSubmit { findClub() }
                if searching { ProgressView() } else {
                    Button(L("جهّزه"), action: findClub).buttonStyle(.glassProminent).disabled(club.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            if let problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
            let kits = template.configValue?["kits"]?.arrayValue?.count ?? 0
            if kits > 1 {
                HStack(spacing: 10) {
                    ForEach(0..<kits, id: \.self) { n in
                        TemplateTile(template: template, key: .small, width: 98, state: ["kit": .number(Double(n))])
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private func findClub() {
        typing = false
        searching = true
        problem = nil
        Task {
            defer { searching = false }
            do { template = template.filled(try await ClubKits.lookup(club).config) } catch { problem = error.localizedDescription }
        }
    }
}

/// حقول إعدادات القالب، تستخدم قبل الإضافة وبعدها.
struct OptionsFields: View {
    let options: [OptionSpec]
    @Binding var values: [String: JSONValue]

    private func text(_ spec: OptionSpec) -> Binding<String> {
        Binding(get: { (values[spec.key] ?? spec.default).stringValue ?? "" }, set: { values[spec.key] = .string($0) })
    }

    private func date(_ spec: OptionSpec) -> Binding<Date> {
        Binding(get: {
            ISO8601DateFormatter().date(from: (values[spec.key] ?? spec.default).stringValue ?? "") ?? Date()
        }, set: { values[spec.key] = .string(ISO8601DateFormatter().string(from: $0)) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(options) { spec in
                switch spec.type {
                case .choice:
                    LabeledContent(spec.label) {
                        Picker(spec.label, selection: text(spec)) {
                            ForEach(spec.choices ?? [], id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                    }
                case .date:
                    DatePicker(spec.label, selection: date(spec))
                case .number:
                    let number = Binding(get: { (values[spec.key] ?? spec.default).intValue ?? 0 }, set: { values[spec.key] = .number(Double($0)) })
                    Stepper(value: number, in: 1...100) {
                        HStack { Text(spec.label); Spacer(); Text("\(number.wrappedValue)").monospacedDigit().foregroundStyle(.secondary) }
                    }
                case .list:
                    VStack(alignment: .leading, spacing: 8) {
                        Text(spec.label)
                        TextField(spec.label, text: text(spec), axis: .vertical).lineLimit(3...10)
                            .padding(12).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
                    }
                case .text:
                    LabeledContent(spec.label) {
                        TextField(spec.label, text: text(spec)).multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        .font(.subheadline)
    }
}
