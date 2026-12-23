import SwiftUI

struct LibraryView: View {
    @State private var store = ChatStore.shared
    @State private var router = Router.shared
    @State private var path: [String] = []
    @State private var category: String?
    @State private var importing = false

    private var widgets: [WidgetDefinition] {
        _ = store.widgetRevision
        return SharedStore.shared.widgets()
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 16) {
                    Picker(L("العرض"), selection: $router.showTemplates) {
                        Text(L("ويدجتاتي")).tag(false)
                        Text(L("القوالب")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    if router.showTemplates {
                        TemplateGrid(category: $category) { router.template = $0 }
                    } else {
                        LazyVStack(spacing: 16) {
                            ForEach(widgets) { def in
                                Button { path = [def.id] } label: { LibraryRow(def: def) }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }
                .padding(.vertical, 12)
            }
            .background { Backdrop() }
            .overlay {
                if widgets.isEmpty && !router.showTemplates {
                    ContentUnavailableView {
                        Label(L("ما عندك ويدجت للحين"), systemImage: "square.grid.2x2")
                    } description: { Text(L("ابدأ من قالب جاهز، أو اطلب واحد من المحادثة.")) } actions: {
                        Button(L("تصفح القوالب")) { router.showTemplates = true }.buttonStyle(.glassProminent)
                    }
                }
            }
            .navigationTitle(L("المكتبة"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(L("افتح ملف ويدجت"), systemImage: "square.and.arrow.down") { importing = true } }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.widgetPackage, .json]) { result in
                if let url = try? result.get() { router.receive(url) }
            }
            .navigationDestination(for: String.self) { WidgetDetail(id: $0) }
            .onChange(of: router.openWidget, initial: true) { _, id in
                guard let id else { return }
                if SharedStore.shared.widget(id) != nil { path = [id] }
                router.openWidget = nil
            }
        }
    }
}

private struct LibraryRow: View {
    let def: WidgetDefinition
    @State private var model = PreviewModel()

    var body: some View {
        let key = def.sizes.first ?? .small
        HStack(spacing: 16) {
            PreviewTile(frame: model.frames[key], key: key, maxWidth: 112)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(def.name).font(.headline).lineLimit(2)
                    if SharedStore.shared.pinnedID == def.id {
                        Image(systemName: "pin.fill").font(.caption).foregroundStyle(.tint).accessibilityLabel(L("مثبت"))
                    }
                }
                Text(def.summary).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                Text(def.sizes.map(\.title).joined(separator: L("، "))).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .contentShape(.rect)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
        .task(id: def.updatedAt) { await model.load(def, sizes: [key], isDraft: false) }
    }
}

struct WidgetDetail: View {
    let id: String
    @State private var store = ChatStore.shared
    @State private var model = PreviewModel()
    @State private var dark = false
    @State private var showGuide = false
    @State private var showSecrets = false
    @State private var showCode = false
    @State private var editing: EditorTarget?
    @State private var values: [String: JSONValue] = [:]
    @State private var confirmDelete = false
    @State private var showAlerts = false
    @State private var tick = 0
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        _ = store.widgetRevision
        return Group {
            if let def = SharedStore.shared.widget(id) { content(def) } else { Color.clear }
        }
        .background { Backdrop() }
    }

    private func content(_ def: WidgetDefinition) -> some View {
        ScrollView {
            VStack(spacing: 24) {
                Picker(L("المظهر"), selection: $dark) {
                    Text(L("فاتح")).tag(false)
                    Text(L("داكن")).tag(true)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)

                ForEach(def.sizes) { key in
                    VStack(spacing: 8) {
                        Button { editing = EditorTarget(definition: def, size: key) } label: {
                            PreviewTile(frame: model.frames[key], key: key, maxWidth: 340)
                                .environment(\.colorScheme, dark ? .dark : .light)
                                .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(L("يفتح التعديل بيدك"))
                        Text(key.title).font(.caption).foregroundStyle(.secondary)
                    }
                }

                if def.sizes.contains(.live) { LiveSection(definition: def) }

                if let error = model.error ?? SharedStore.shared.lastError(id) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(L("آخر تحديث ما نجح"), systemImage: "exclamationmark.triangle").font(.subheadline.weight(.semibold))
                        Text(error).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                        Button(L("اطلب من الوكيل يصلحه")) {
                            store.draftText = L("ويدجت «\(def.name)» فيه خطأ، افحصه وصلحه: \(error.prefix(300))")
                            Router.shared.tab = .chat
                        }
                        .buttonStyle(.glass)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }

                if let latest = WidgetTemplate.update(for: def) {
                    HStack(spacing: 12) {
                        Text(L("فيه نسخة أحدث من هذا القالب. ألوانك وتعديلاتك بيدك تبقى.")).font(.subheadline)
                        Spacer(minLength: 0)
                        Button(L("حدّثه")) {
                            SharedStore.shared.publish(latest)
                            store.widgetsChanged()
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }

                if let options = def.options, !options.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        OptionsFields(options: options, values: $values)
                        if values != SharedStore.shared.optionValues(id) {
                            Button(L("احفظ التغييرات")) {
                                SharedStore.shared.setOptionValues(id, values)
                                tick += 1
                                store.widgetsChanged()
                            }
                            .buttonStyle(.glassProminent)
                        }
                    }
                    .padding(16)
                    .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }

                VStack(spacing: 0) {
                    row(L("يتحدث كل"), minutes(def.refreshMinutes))
                    Divider()
                    if let device = def.device, device != ["battery"], !device.isEmpty { DeviceRows(sources: device).padding(.vertical, 12); Divider() }
                    if let services = def.services, !services.isEmpty { ServiceRows(slugs: services).padding(.vertical, 12) }
                    else { row(L("مصادر البيانات"), def.hosts.isEmpty ? L("بدون إنترنت") : def.hosts.joined(separator: "\n")) }
                    if !def.secrets.isEmpty {
                        Divider()
                        Button { showSecrets = true } label: { row(L("مفاتيح الخدمات"), L("تعديل")) }
                    }
                    Divider()
                    let alerts = AlertCenter.shared.rules(id).filter(\.on).count
                    Button { showAlerts = true } label: { row(L("الإشعارات"), alerts == 0 ? L("أضف") : "\(alerts)") }
                    Divider()
                    Button { showCode = true } label: { row(L("كود التصميم"), L("عرض")) }
                }
                .padding(.horizontal, 16)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))

                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        Button { showGuide = true } label: { Label(L("أضفه للشاشة"), systemImage: "plus.app").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent)
                        Button { editing = EditorTarget(definition: def) } label: { Label(L("عدّل بيدك"), systemImage: "hand.draw").labelStyle(.iconOnly) }
                            .buttonStyle(.glass).buttonBorderShape(.circle)
                        Button { Router.shared.edit(def) } label: { Label(L("عدّله بالمحادثة"), systemImage: "bubble.left").labelStyle(.iconOnly) }
                            .buttonStyle(.glass).buttonBorderShape(.circle)
                    }
                    .controlSize(.large)
                }
            }
            .padding(16)
        }
        .navigationTitle(def.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let file = WidgetPackage.file(def) {
                        ShareLink(item: file, preview: SharePreview(def.name)) { Label(L("شارك الويدجت"), systemImage: "square.and.arrow.up") }
                    }
                    Button(L("نبّهني لما"), systemImage: "bell") { showAlerts = true }
                    Button(L("حدّث البيانات الآن"), systemImage: "arrow.clockwise") { tick += 1; store.widgetsChanged() }
                    let pinned = SharedStore.shared.pinnedID == id
                    Button(pinned ? L("إلغاء التثبيت") : L("ثبّته كويدجت أساسي"), systemImage: pinned ? "pin.slash" : "pin") {
                        SharedStore.shared.pinnedID = pinned ? nil : id
                        store.widgetsChanged()
                    }
                    Button(L("حذف"), systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Label(L("خيارات"), systemImage: "ellipsis") }
            }
        }
        .task(id: "\(def.updatedAt.timeIntervalSince1970)-\(tick)") {
            await model.load(def, sizes: def.sizes, isDraft: false, force: tick > 0)
        }
        .onAppear { values = SharedStore.shared.optionValues(id) }
        .sheet(isPresented: $showAlerts) { WidgetAlertsView(id: id) }
        .sheet(isPresented: $showGuide) { AddGuide(def: def) }
        .fullScreenCover(item: $editing) { target in
            EditorView(target.definition, size: target.size) { SharedStore.shared.saveEdits(id, $0); store.widgetsChanged() }
        }
        .sheet(isPresented: $showSecrets) { SecretsForm(def: def) { tick += 1; store.widgetsChanged() } }
        .sheet(isPresented: $showCode) {
            NavigationStack {
                ScrollView { Text(def.script).font(.caption.monospaced()).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding() }
                    .environment(\.layoutDirection, .leftToRight)
                    .navigationTitle(L("كود التصميم")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ShareLink(item: def.script) }
            }
        }
        .confirmationDialog(L("حذف «\(def.name)»؟"), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button(L("حذف"), role: .destructive) {
                SharedStore.shared.delete(id)
                store.widgetsChanged()
                dismiss()
            }
        } message: { Text(L("إذا كان على شاشتك بيعرض ويدجت غيره.")) }
    }

    private func minutes(_ value: Int) -> String {
        value % 60 == 0 ? (value == 60 ? L("ساعة") : L("\(value / 60) ساعات")) : L("\(value) دقيقة")
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(.primary)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .padding(.vertical, 13)
        .contentShape(.rect)
    }
}
