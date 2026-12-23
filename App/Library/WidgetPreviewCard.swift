import SwiftUI

/// يجهز لقطات الويدجت للعرض داخل التطبيق.
@Observable @MainActor
final class PreviewModel {
    private(set) var frames: [SizeKey: RenderedWidget] = [:]
    private(set) var error: String?
    private(set) var isLoading = false

    func load(_ def: WidgetDefinition, sizes: [SizeKey], isDraft: Bool, force: Bool = false) async {
        isLoading = true
        defer { isLoading = false }
        let options = WidgetPipeline.Options(forceLoad: force, useCache: !isDraft, single: true)
        let loaded = await WidgetPipeline.load(def, options: options)
        var next: [SizeKey: RenderedWidget] = [:]
        var problem = loaded.error
        for key in sizes {
            do {
                let result = try await WidgetPipeline.render(def, key: key, size: PreviewRenderer.size(key), loaded: loaded, options: options)
                next[key] = result.frames.first
            } catch { problem = error.localizedDescription }
        }
        if Task.isCancelled { return }
        frames = next
        error = problem
    }
}

struct PreviewTile: View {
    let frame: RenderedWidget?
    let key: SizeKey
    var maxWidth: CGFloat

    var body: some View {
        let size = PreviewRenderer.size(key)
        let scale = min(1, maxWidth / size.width)
        Group {
            if let frame {
                WidgetPreview(frame: frame, key: key, size: size)
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.primary.opacity(0.06))
                    .frame(width: size.width, height: size.height)
            }
        }
        .scaleEffect(scale)
        .frame(width: size.width * scale, height: size.height * scale)
        .accessibilityLabel(L("معاينة المقاس \(key.title)"))
    }
}

/// بطاقة الويدجت داخل المحادثة.
struct WidgetCard: View {
    let id: String
    @State private var store = ChatStore.shared
    @State private var model = PreviewModel()
    @State private var selected: SizeKey?
    @State private var showGuide = false
    @State private var editing = false
    @State private var showingLive = false
    @State private var showSecrets = false
    @State private var secretTick = 0

    private var def: WidgetDefinition? {
        _ = store.widgetRevision
        return SharedStore.shared.working(id)
    }
    private var isDraft: Bool {
        _ = store.widgetRevision
        return SharedStore.shared.draft(id) != nil
    }

    var body: some View {
        if let def {
            let key = selected.flatMap { def.sizes.contains($0) ? $0 : nil } ?? def.sizes.first ?? .small
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Image(systemName: def.symbol).foregroundStyle(.tint)
                    Text(def.name).font(.headline).lineLimit(1)
                    Spacer()
                    Text(isDraft ? L("مسودة") : L("جاهز")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                SizeChips(sizes: def.sizes, selected: key) { selected = $0 }
                PreviewTile(frame: model.frames[key], key: key, maxWidth: 300)
                    .frame(maxWidth: .infinity)
                    .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
                    .overlay { if model.isLoading && model.frames.isEmpty { ProgressView() } }
                if let error = model.error, missing(def).isEmpty {
                    Text(error).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                }
                if isDraft, store.runningID == nil {
                    // الوكيل توقف قبل النشر: شغله ما يضيع
                    HStack(spacing: 10) {
                        Button { store.publishDraft(id) } label: { Label(L("اعتمد هذي النسخة"), systemImage: "checkmark").frame(maxWidth: .infinity) }
                            .buttonStyle(.glassProminent)
                        liveButton(def)
                        editButton
                    }
                    .controlSize(.large)
                }
                if !isDraft {
                    HStack(spacing: 10) {
                        if missing(def).isEmpty {
                            Button { showGuide = true } label: {
                                Label(L("أضفه للشاشة"), systemImage: "plus.app").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                        } else {
                            Button { showSecrets = true } label: {
                                Label(L("أدخل مفتاح الخدمة"), systemImage: "key").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                        }
                        liveButton(def)
                        editButton
                        Button { Router.shared.openWidget = id; Router.shared.tab = .library } label: { Label(L("التفاصيل"), systemImage: "ellipsis").labelStyle(.iconOnly).frame(height: 22) }
                            .buttonStyle(.glass).buttonBorderShape(.circle)
                    }
                    .controlSize(.large)
                }
            }
            .padding(16)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))
            .task(id: "\(def.updatedAt.timeIntervalSince1970)-\(secretTick)-\(isDraft)") {
                await model.load(def, sizes: def.sizes, isDraft: isDraft, force: secretTick > 0)
            }
            .sheet(isPresented: $showGuide) { AddGuide(def: def) }
            .fullScreenCover(isPresented: $showingLive) { LivePreviewView(definition: def) }
            .fullScreenCover(isPresented: $editing) {
                EditorView(def, size: key) { SharedStore.shared.saveEdits(id, $0); store.widgetsChanged() }
            }
            .sheet(isPresented: $showSecrets) { SecretsForm(def: def) { secretTick += 1; store.widgetsChanged() } }
        } else {
            Label(L("هذا الويدجت محذوف"), systemImage: "trash").font(.subheadline).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func liveButton(_ def: WidgetDefinition) -> some View {
        if def.sizes.contains(.live) {
            Button { showingLive = true } label: { Label(L("معاينة النشاط الحي"), systemImage: "platter.filled.top.iphone").labelStyle(.iconOnly).frame(height: 22) }
                .buttonStyle(.glass).buttonBorderShape(.circle)
        }
    }

    private var editButton: some View {
        Button { editing = true } label: { Label(L("عدّل بيدك"), systemImage: "hand.draw").labelStyle(.iconOnly).frame(height: 22) }
            .buttonStyle(.glass).buttonBorderShape(.circle)
            .disabled(store.runningID != nil)
    }

    private func missing(_ def: WidgetDefinition) -> [SecretSpec] {
        _ = secretTick
        return def.secrets.filter { SecretStore.widgetSecret($0.name) == nil }
    }
}

struct AddGuide: View {
    let def: WidgetDefinition
    @Environment(\.dismiss) private var dismiss

    private var steps: [(String, String)] {
        [("hand.tap", L("اضغط مطولاً على مكان فاضي في الشاشة الرئيسية، ثم «تعديل» و«إضافة ويدجت».")),
         ("magnifyingglass", L("ابحث عن «MedoWidgy»، اختر «ويدجت مخصص» والمقاس اللي تبيه.")),
         ("slider.horizontal.3", L("اضغط مطولاً على الويدجت، ثم «تعديل الويدجت»، واختر «\(def.name)»."))]
    }

    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 22) {
            Text(L("إضافة «\(def.name)»")).font(.title2.bold())
            ForEach(Array(steps.enumerated()), id: \.offset) { step in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: step.element.0).font(.title3).foregroundStyle(.tint).frame(width: 30)
                    Text(step.element.1).fixedSize(horizontal: false, vertical: true)
                }
            }
            if def.sizes.contains(.live) { LiveSection(definition: def, showsIsland: false) }
            Text(L("المقاسات الجاهزة لهذا التصميم: \(def.sizes.filter { !$0.isLive }.map(\.title).joined(separator: L("، "))).\(def.sizes.contains(.extraLarge) ? L(" المقاس الكامل يحتاج iOS 27.") : "")"))
                .font(.footnote).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) {
                Text(L("ما ظهرت لك قائمة الاختيار؟ ثبّته هنا، ثم أضف «الويدجت المثبت» بدلها.")).font(.footnote).foregroundStyle(.secondary)
                Button(L("ثبّت هذا الويدجت")) {
                    SharedStore.shared.pinnedID = def.id
                    ChatStore.shared.widgetsChanged()
                    dismiss()
                }
                .buttonStyle(.glass)
            }
            Button { dismiss() } label: { Text(L("تم")).frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).controlSize(.large)
        }
        .padding(24)
        .padding(.top, 8) }
        .presentationDetents([.fraction(0.75), .large])
        .appLanguage()
    }
}

struct SecretsForm: View {
    let def: WidgetDefinition
    var onSave: () -> Void
    @State private var values: [String: String] = [:]
    @State private var notShared = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                ForEach(def.secrets) { spec in
                    Section {
                        SecureField(spec.label, text: Binding(get: { values[spec.name] ?? "" }, set: { values[spec.name] = $0 }))
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .environment(\.layoutDirection, .leftToRight)
                    } header: { Text(spec.label) } footer: {
                        Text(L("\(spec.help ?? "") ينحفظ في Keychain، وينرسل فقط إلى \(spec.host). الموديل ما يشوفه."))
                    }
                }
            }
            .navigationTitle(L("مفاتيح «\(def.name)»")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("إلغاء")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("حفظ"), action: save).disabled(values.values.allSatisfy(\.isEmpty)) }
            }
            .alert(L("انحفظ، لكن الويدجت ما يقدر يقرأه"), isPresented: $notShared) {
                Button(L("حسناً")) { dismiss() }
            } message: { Text(L("المشاركة بين التطبيق والويدجت مو شغالة في هذا التوقيع. افتح الإعدادات، ثم فحص الويدجت.")) }
        }
        .appLanguage()
    }

    private func save() {
        var shared = true
        for spec in def.secrets {
            guard let value = values[spec.name]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { continue }
            shared = SecretStore.setWidgetSecret(spec.name, host: spec.host, value: value) && shared
        }
        SharedStore.shared.expireCache(def.id)
        onSave()
        if shared { dismiss() } else { notShared = true }
    }
}
