import PhotosUI
import SwiftUI

struct ChatView: View {
    @State private var store = ChatStore.shared
    @State private var settings = AppSettings.shared
    @State private var showHistory = UserDefaults.standard.bool(forKey: "demoHistory")

    private let ideas = [
        ("soccerball", L("ترتيب الدوري السعودي، وأبرز فريقي النصر")),
        ("cart", L("قائمة مقاضي البيت أشطب منها، على شكل ورقة ثلاجة")),
        ("dollarsign.arrow.circlepath", L("سعر الدولار مقابل الجنيه المصري مع رسم آخر شهر"))
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if store.current.items.isEmpty, store.pending == nil { welcome }
                    let rows = ChatRowModel.rows(store.current)
                    let lastSteps = rows.last { if case .steps = $0 { return true } else { return false } }?.id
                    ForEach(rows) { row in
                        switch row {
                        case .item(let item): ChatRow(item: item)
                        case .steps(_, let steps, let stats): StepsRow(steps: steps, stats: stats, running: store.isRunning && row.id == lastSteps)
                        }
                    }
                    if let base = store.pending {
                        ReferenceCard(base: base, waiting: true)
                        Text(L("اكتب وش تبي تغيّر فيه، والباقي يبقى كما هو.")).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if store.isRunning {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkle").symbolEffect(.rotate, options: .repeating).foregroundStyle(.tint)
                            Text(store.status + "…").font(.subheadline).foregroundStyle(.secondary).contentTransition(.opacity)
                        }
                        .padding(.vertical, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .defaultScrollAnchor(store.current.items.isEmpty ? .top : .bottom)
            .animation(.snappy, value: store.pending?.id)
            .scrollDismissesKeyboard(.interactively)
            .background { Backdrop() }
            .safeAreaInset(edge: .bottom) { Composer() }
            .navigationTitle(store.current.items.isEmpty ? L("ويدجتي") : store.current.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("المحادثات"), systemImage: "clock.arrow.circlepath") { showHistory = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L("محادثة جديدة"), systemImage: "square.and.pencil") { store.newConversation() }
                        .disabled(store.current.items.isEmpty)
                }
            }
            .sheet(isPresented: $showHistory) { HistoryView() }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("وش الويدجت اللي تبيه؟")).font(.largeTitle.bold())
                Text(L("اكتب فكرتك، وأصممه لك بكل المقاسات وأراجعه قبل ما تشوفه.")).foregroundStyle(.secondary)
            }
            if !settings.isReady {
                Button { Router.shared.tab = .settings } label: {
                    HStack {
                        Image(systemName: "key").foregroundStyle(.tint)
                        Text(L("اربط حساب ChatGPT أو مفتاح API عشان نبدأ")).font(.subheadline.weight(.medium))
                        Spacer()
                        Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(16).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.accentColor.opacity(0.18)).interactive(), in: .rect(cornerRadius: 22))
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("ابدأ من قالب")).font(.headline)
                    Spacer()
                    Button(L("كل القوالب")) { Router.shared.showTemplates = true; Router.shared.tab = .library }.font(.subheadline)
                }
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(WidgetTemplate.all.filter { $0.definition.sizes.contains(.small) }.prefix(9)) { template in
                            Button { Router.shared.template = template } label: { TemplateTile(template: template, key: .small, width: 112) }
                                .buttonStyle(.plain)
                                .accessibilityLabel(template.definition.name)
                        }
                    }
                    .frame(height: 116)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
            }
            VStack(spacing: 10) {
                ForEach(ideas, id: \.1) { idea in
                    Button { store.draftText = idea.1 } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: idea.0).foregroundStyle(.tint).frame(width: 24)
                            Text(idea.1).font(.subheadline).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(14).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
                }
            }
        }
        .padding(.top, 12)
    }
}

private struct ChatRow: View {
    let item: ChatItem

    var body: some View {
        switch item.kind {
        case .user(let text, let images):
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(images.enumerated()), id: \.offset) { image in
                        if let ui = UIImage(data: image.element) {
                            Image(uiImage: ui).resizable().scaledToFit().frame(maxHeight: 180).clipShape(.rect(cornerRadius: 14))
                        }
                    }
                    if !text.isEmpty { Text(text).textSelection(.enabled) }
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .glassEffect(.regular.tint(.accentColor.opacity(0.22)), in: .rect(cornerRadius: 22))
            }
        case .assistant(let text):
            Text(Self.markdown(text)).textSelection(.enabled).lineSpacing(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .step:
            EmptyView()
        case .widget(let id):
            WidgetCard(id: id)
        case .connect(let slug):
            ConnectCard(slug: slug) { ChatStore.shared.connected(slug) }.padding(14).glassEffect(.regular, in: .rect(cornerRadius: 20))
        case .handoff:
            EmptyView()
        case .reference(let base):
            ReferenceCard(base: base, waiting: false)
        case .failure(let message):
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 10) {
                    Text(message).font(.subheadline).textSelection(.enabled)
                    if PlanLimit.shared.hitAt != nil, AppSettings.shared.provider.kind == .chatGPT, message.contains("ChatGPT") { PlanUsageButton().buttonStyle(.glassProminent) }
                }
                Spacer(minLength: 0)
                if ChatStore.shared.current.items.last?.id == item.id, ChatStore.shared.runningID == nil {
                    Button(L("كمّل")) { ChatStore.shared.resume() }.font(.subheadline).buttonStyle(.glass)
                }
            }
            .padding(14)
            .glassEffect(.regular, in: .rect(cornerRadius: 20))
        }
    }

    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}

/// القالب كامل بكل مقاساته داخل المحادثة، مو اسمه بس.
struct ReferenceCard: View {
    let base: ChatReference
    let waiting: Bool
    @State private var size: SizeKey?

    var body: some View {
        let def = base.definition
        let key = size ?? (def.sizes.contains(.large) ? .large : def.sizes.first ?? .small)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: def.symbol).foregroundStyle(.tint)
                Text(def.name).font(.headline).lineLimit(1)
                Spacer()
                Text(base.isTemplate ? L("قالب") : L("من ويدجتاتك")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                if waiting {
                    Button(L("إزالة"), systemImage: "xmark.circle.fill") { ChatStore.shared.detach() }
                        .labelStyle(.iconOnly).foregroundStyle(.secondary)
                }
            }
            SizeChips(sizes: def.sizes, selected: key) { size = $0 }
            DefinitionTile(definition: def, key: key, width: 306, sample: base.isTemplate)
                .frame(maxWidth: .infinity)
                .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }
}

/// أزرار المقاسات. تنسحب بالعرض إذا كثرت.
struct SizeChips: View {
    let sizes: [SizeKey]
    let selected: SizeKey
    let choose: (SizeKey) -> Void

    var body: some View {
        if sizes.count > 1 {
            ScrollView(.horizontal) {
                HStack(spacing: 8) { ForEach(sizes) { key in Chip(title: key.title, selected: key == selected) { choose(key) } } }.padding(2)
            }
            .scrollIndicators(.hidden)
        }
    }
}

private struct Composer: View {
    private struct Picture: Identifiable { var id = UUID(); var image: UIImage; var colors: ImageColors? }

    @State private var store = ChatStore.shared
    @State private var settings = AppSettings.shared
    @State private var picked: [PhotosPickerItem] = []
    @State private var pictures: [Picture] = []
    @State private var choosingPhoto = false
    @FocusState private var focused: Bool

    private var canSend: Bool {
        settings.isReady && !store.isBusyElsewhere && (!store.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pictures.isEmpty)
    }

    /// الكلام بعد آخر # إذا المستخدم يكتبه الآن
    private var tag: String? {
        guard !store.isRunning, let range = store.draftText.range(of: "#[^#\\n]{0,24}$", options: .regularExpression) else { return nil }
        return String(store.draftText[range].dropFirst())
    }

    private var hint: String {
        if store.isRunning { return L("قاطعه بتعديل") }
        if store.isBusyElsewhere { return L("يشتغل على محادثة ثانية") }
        if let base = store.pending { return L("وش تغيّر في «\(base.definition.name)»؟") }
        return L("اكتب فكرتك، أو # لتعديل قالب")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let tag { TagSuggestions(query: tag) { def, template in choose(def, template) } }
            if !pictures.isEmpty { attachments }
            GlassEffectContainer(spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    tools
                    HStack(alignment: .bottom, spacing: 6) {
                        TextField(hint, text: $store.draftText, axis: .vertical)
                            .lineLimit(1...6).focused($focused)
                            .padding(.vertical, 12)
                        if store.isRunning {
                            circle("stop.fill", label: L("إيقاف"), filled: !canSend) { store.stop() }
                        }
                        if !store.isRunning || canSend {
                            circle("arrow.up", label: L("إرسال"), filled: canSend) { send() }.disabled(!canSend)
                        }
                    }
                    .padding(.leading, 18).padding(.trailing, 6)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .animation(.snappy, value: tag != nil)
        .photosPicker(isPresented: $choosingPhoto, selection: $picked, maxSelectionCount: 3, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task { await add(items) }
        }
    }

    private var tools: some View {
        Menu {
            Button {
                if !store.draftText.hasSuffix("#") { store.draftText += "#" }
                focused = true
            } label: {
                Text(L("# عدّل قالب أو ويدجت"))
                Text(L("تختار تصميم موجود، والمساعد يغيّر فيه اللي تطلبه بس"))
                Image(systemName: "number")
            }
            .disabled(store.isRunning)
            Button { choosingPhoto = true } label: {
                Text(L("صورة وألوانها"))
                Text(L("للإلهام، ونستخرج ألوانها بدقة على جوالك"))
                Image(systemName: "photo")
            }
            .disabled(!settings.provider.vision)
        } label: {
            Image(systemName: "plus").font(.body.weight(.semibold)).frame(width: 46, height: 46).contentShape(.circle)
        }
        .menuOrder(.fixed)
        .glassEffect(.regular.interactive(), in: .circle)
        .accessibilityLabel(L("الأدوات"))
    }

    /// الصور ومعها ألوانها، تتأكد منها قبل ما ترسل.
    private var attachments: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                ForEach(pictures) { picture in
                    HStack(spacing: 8) {
                        Image(uiImage: picture.image).resizable().scaledToFill().frame(width: 56, height: 56)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay(alignment: .topTrailing) {
                                Button(L("إزالة الصورة"), systemImage: "xmark.circle.fill") { pictures.removeAll { $0.id == picture.id } }
                                    .labelStyle(.iconOnly).foregroundStyle(.white, .black.opacity(0.6)).offset(x: 6, y: -6)
                            }
                        if let colors = picture.colors {
                            HStack(spacing: 4) {
                                ForEach(colors.swatches.prefix(5)) { swatch in
                                    Circle().fill(NodeStyle.color(.string(swatch.hex), .light) ?? .clear).frame(width: 20, height: 20)
                                        .overlay { Circle().strokeBorder(.primary.opacity(0.15)) }
                                }
                            }
                            .accessibilityLabel(L("ألوان الصورة"))
                        } else {
                            ProgressView()
                        }
                    }
                    .padding(8)
                    .background(.regularMaterial, in: .rect(cornerRadius: 18))
                }
            }
            .padding(.top, 6)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func add(_ items: [PhotosPickerItem]) async {
        picked = []
        for item in items {
            guard pictures.count < 3, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { continue }
            let picture = Picture(image: image.fitted(1200))
            pictures.append(picture)
            let colors = await ImageColors.analyze(picture.image)
            if let i = pictures.firstIndex(where: { $0.id == picture.id }) { pictures[i].colors = colors }
        }
    }

    private func choose(_ def: WidgetDefinition, _ template: Bool) {
        if let range = store.draftText.range(of: "#[^#\\n]{0,24}$", options: .regularExpression) { store.draftText.removeSubrange(range) }
        store.attach(def, template: template)
        focused = true
    }

    private func circle(_ icon: String, label: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.body.weight(.bold)).frame(width: 34, height: 34)
                .foregroundStyle(filled ? Color(.systemBackground) : .secondary)
                .background(filled ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
        }
        .buttonStyle(.plain)
        .padding(.vertical, 6)
        .accessibilityLabel(label)
    }

    private func send() {
        let text = store.draftText, attached = pictures
        store.draftText = ""
        pictures = []
        focused = false
        store.send(text, images: attached.map(\.image), colors: attached.compactMap(\.colors))
    }
}

/// تظهر فوق خانة الكتابة أول ما تكتب #
private struct TagSuggestions: View {
    let query: String
    let choose: (WidgetDefinition, Bool) -> Void

    private struct Option: Identifiable { var id: String; var definition: WidgetDefinition; var template: Bool }

    private var options: [Option] {
        let own = SharedStore.shared.widgets().map { Option(id: "w-" + $0.id, definition: $0, template: false) }
        let ready = WidgetTemplate.all.map { Option(id: "t-" + $0.id, definition: $0.definition, template: true) }
        let word = query.trimmingCharacters(in: .whitespaces)
        guard !word.isEmpty else { return ready + own }
        return (ready + own).filter { $0.definition.name.localizedStandardContains(word) || $0.definition.summary.localizedStandardContains(word) }
    }

    var body: some View {
        let list = options
        if !list.isEmpty {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(list) { option in
                        let def = option.definition
                        Button { choose(def, option.template) } label: {
                            VStack(spacing: 6) {
                                DefinitionTile(definition: def, key: def.sizes.contains(.small) ? .small : def.sizes.first ?? .medium, width: 96, sample: option.template)
                                    .frame(width: 96, height: 96)
                                Text(def.name).font(.caption).lineLimit(1).frame(width: 96)
                                Text(option.template ? L("قالب") : L("عندك")).font(.caption2).foregroundStyle(.secondary)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(12)
            }
            .scrollIndicators(.hidden)
            .frame(height: 156)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

/// خطوات الطلب في سطر واحد. تنفتح بالسهم داخل مساحة محدودة لها تمرير خاص.
struct StepsRow: View {
    let steps: [ChatItem]
    let stats: RunStats?
    let running: Bool
    @State private var open = UserDefaults.standard.bool(forKey: "openSteps")

    private struct Line: Identifiable { var id: UUID; var tool: String; var note: String?; var state: ChatItem.StepState }

    private var lines: [Line] {
        steps.compactMap { if case .step(let tool, let note, let state) = $0.kind { return Line(id: $0.id, tool: tool, note: note, state: state) } else { return nil } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { open.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: running ? AgentTools.label(lines.last?.tool ?? "").symbol : "checklist").frame(width: 20)
                        .symbolEffect(.pulse, isActive: running)
                    Text(running ? AgentTools.label(lines.last?.tool ?? "").title : L("الخطوات")).lineLimit(1)
                    Text("\(lines.count)").monospacedDigit().padding(.horizontal, 7).padding(.vertical, 2).background(.quaternary, in: .capsule)
                    Spacer(minLength: 4)
                    if let stats {
                        if running { Text(stats.started, style: .timer).monospacedDigit().frame(maxWidth: 60, alignment: .trailing) }
                        else if let ended = stats.ended { Text(Self.duration(ended.timeIntervalSince(stats.started))) }
                    }
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).rotationEffect(.degrees(open ? 180 : 0))
                }
                .contentShape(.rect)
                .padding(.horizontal, 14).padding(.vertical, 11)
            }
            .buttonStyle(.plain)
            .accessibilityHint(open ? L("يخفي الخطوات") : L("يعرض الخطوات"))

            if open {
                Divider().padding(.horizontal, 14)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(lines) { line in
                            let label = AgentTools.label(line.tool)
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: line.state == .failed ? "arrow.trianglehead.2.clockwise" : label.symbol).frame(width: 20)
                                Text(label.title)
                                if let note = line.note, !note.isEmpty { Text(note).foregroundStyle(.tertiary).lineLimit(2) }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
                .frame(height: min(CGFloat(lines.count) * 30 + 28, 240))
                .defaultScrollAnchor(.bottom)
                if let stats, stats.input > 0 {
                    Divider().padding(.horizontal, 14)
                    Text(Self.usage(stats)).font(.caption).padding(.horizontal, 14).padding(.vertical, 9)
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .glassEffect(.regular, in: .rect(cornerRadius: 20))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func usage(_ stats: RunStats) -> String {
        func short(_ n: Int) -> String { n < 1000 ? "\(n)" : n < 1_000_000 ? L("\(n / 1000) ألف") : String(format: L("%.1f مليون"), Double(n) / 1_000_000) }
        let share = stats.input > 0 ? Int(Double(stats.cached) / Double(stats.input) * 100) : 0
        return L("قرأ \(short(stats.input)) توكن (\(share)% من الكاش)، وكتب \(short(stats.output))")
    }
}

/// تأكيد عائم فوق المحتوى، بدل نافذة توقف كل شي.
struct ConfirmToast: View {
    let text: String
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(text).font(.subheadline.weight(.medium)).lineLimit(2)
            Spacer(minLength: 8)
            Button(L("إلغاء"), action: cancel).buttonStyle(.bordered).buttonBorderShape(.capsule)
            Button(L("حذف"), role: .destructive, action: confirm).buttonStyle(.borderedProminent).buttonBorderShape(.capsule).tint(.red)
        }
        .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 10)
        // خلفية صلبة: الزجاج فوق قائمة يخلي السؤال صعب القراءة
        .background(Color(.secondarySystemGroupedBackground), in: .capsule)
        .overlay { Capsule().strokeBorder(.primary.opacity(0.08)) }
        .shadow(color: .black.opacity(0.22), radius: 18, y: 8)
        .padding(.horizontal, 16).padding(.bottom, 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

private struct HistoryView: View {
    @State private var store = ChatStore.shared
    @State private var pending: Set<UUID>? = UserDefaults.standard.bool(forKey: "demoHistory") ? [UUID()] : nil
    @Environment(\.dismiss) private var dismiss

    private var chats: [Conversation] { store.conversations.filter { !$0.items.isEmpty }.sorted { $0.updatedAt > $1.updatedAt } }

    var body: some View {
        NavigationStack {
            List {
                ForEach(chats) { chat in
                    HStack {
                        Button {
                            store.open(chat.id)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(chat.title).lineLimit(1).foregroundStyle(.primary)
                                if store.runningID == chat.id {
                                    Text(L("شغال الآن")).font(.caption).foregroundStyle(.tint)
                                } else {
                                    Text(chat.updatedAt, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        Button(L("حذف المحادثة"), systemImage: "trash") { ask([chat.id]) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                    }
                }
            }
            .overlay {
                if chats.isEmpty { ContentUnavailableView(L("ما فيه محادثات سابقة"), systemImage: "bubble.left") }
            }
            .overlay(alignment: .bottom) {
                if let pending {
                    ConfirmToast(text: pending.count == 1 ? L("حذف هذي المحادثة؟") : L("حذف كل المحادثات؟")) {
                        withAnimation(.snappy) { store.delete(pending); self.pending = nil }
                    } cancel: { withAnimation(.snappy) { self.pending = nil } }
                }
            }
            .navigationTitle(L("المحادثات")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L("حذف الكل"), role: .destructive) { ask(Set(chats.map(\.id))) }.disabled(chats.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) { Button(L("تم")) { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .appLanguage()
    }

    private func ask(_ ids: Set<UUID>) { withAnimation(.snappy) { pending = ids } }
}
