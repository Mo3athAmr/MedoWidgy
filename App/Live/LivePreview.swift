import SwiftUI

/// كل المراحل بصورة وحدة: للمساعد، وللاختبارات.
struct LiveSheet: View {
    let stages: [LiveStage]

    var body: some View {
        VStack(spacing: 18) {
            ForEach(stages) { stage in
                HStack(alignment: .top, spacing: 18) {
                    LiveCard(tree: stage.lock, images: stage.images, widgetID: "")
                        .frame(width: PreviewRenderer.size(.live).width).clipShape(.rect(cornerRadius: 24, style: .continuous))
                    if let island = stage.island { IslandPreview(island: island, images: stage.images) } else { Color.clear.frame(width: 371, height: 60) }
                }
            }
        }
        .padding(18)
        .background(Color(white: 0.42))
        .appLanguage()
    }
}

/// جوال صغير يعرض النشاط الحي بكل مراحله ببيانات تجريبية، وزر يشغله فعلاً على شاشة القفل.
struct LivePreviewView: View {
    let definition: WidgetDefinition
    var sample = false
    var values: [String: JSONValue]?
    @State private var stages: [LiveStage] = []
    @State private var index = 0
    @State private var playing = false
    @State private var expanded = false
    @State private var problem: String?
    @State private var center = LiveCenter.shared
    @State private var current: WidgetDefinition?
    @Environment(\.dismiss) private var dismiss

    private var def: WidgetDefinition { current ?? definition }
    private var stage: LiveStage? { stages.indices.contains(index) ? stages[index] : nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    phone
                    if stages.count > 1 { picker }
                    if !WidgetPipeline.hasScenes(def), !stages.isEmpty { missing }
                    trial
                    if let problem { Text(problem).font(.footnote).foregroundStyle(.orange).multilineTextAlignment(.center) }
                }
                .padding(16)
            }
            .background { Backdrop() }
            .navigationTitle(L("النشاط الحي")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("إغلاق"), systemImage: "xmark") { dismiss() } } }
            .task(id: def.updatedAt) { await load() }
            .task(id: playing) {
                while playing, stages.count > 1, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.6))
                    if Task.isCancelled { return }
                    withAnimation(.snappy) { index = (index + 1) % stages.count }
                }
            }
        }
        .appLanguage()
    }

    private func load() async {
        do {
            let list = try await WidgetPipeline.stages(def, sample: sample, values: values)
            stages = list
            index = min(index, max(list.count - 1, 0))
            problem = nil
        } catch { problem = L("ما قدرنا نرسم المراحل: \(error.localizedDescription)") }
    }

    // MARK: الجوال

    private var phone: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.10, green: 0.20, blue: 0.27), Color(red: 0.05, green: 0.09, blue: 0.14), Color(red: 0.17, green: 0.13, blue: 0.10)], startPoint: .topTrailing, endPoint: .bottomLeading)
            VStack(spacing: 0) {
                Color.clear.frame(height: 62)
                Text(Date(), format: .dateTime.weekday(.wide).day().month(.wide)).font(.subheadline.weight(.semibold))
                Text(Date(), format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute()).font(.system(size: 76, weight: .semibold, design: .rounded)).monospacedDigit()
                Spacer(minLength: 20)
                if let stage {
                    GeometryReader { geo in
                        let size = PreviewRenderer.size(.live), scale = geo.size.width / size.width
                        LiveCard(tree: stage.lock, images: stage.images, widgetID: "")
                            .frame(width: size.width, height: size.height)
                            .clipShape(.rect(cornerRadius: 24, style: .continuous))
                            .scaleEffect(scale, anchor: .topLeading)
                            .frame(width: geo.size.width, height: size.height * scale, alignment: .topLeading)
                            .environment(\.colorScheme, .dark)
                    }
                    .aspectRatio(PreviewRenderer.size(.live).width / PreviewRenderer.size(.live).height, contentMode: .fit)
                    .padding(.horizontal, 12)
                    .id(stage.id)
                    .transition(.opacity)
                } else { ProgressView().frame(height: 150) }
                Color.clear.frame(height: 30)
            }
            .foregroundStyle(.white)
            if let stage { island(stage).padding(.top, 12) }
        }
        .frame(height: 500)
        .clipShape(.rect(cornerRadius: 46, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 46, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1.5) }
        .environment(\.locale, Lang.locale)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("معاينة \(stage?.name ?? "")"))
    }

    @ViewBuilder private func island(_ stage: LiveStage) -> some View {
        if let island = stage.island {
            Button { withAnimation(.snappy) { expanded.toggle() } } label: {
                Group {
                    if expanded { IslandPreview.Expanded(island: island, images: stage.images).scaleEffect(0.9, anchor: .top) }
                    else { IslandPreview.Compact(island: island, images: stage.images) }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("يكبّر الجزيرة أو يصغرها"))
        }
    }

    private var picker: some View {
        HStack(spacing: 10) {
            Button { playing.toggle() } label: { Label(playing ? L("وقّف") : L("شغّل المراحل"), systemImage: playing ? "pause.fill" : "play.fill").labelStyle(.iconOnly).frame(width: 22, height: 22) }
                .buttonStyle(.glassProminent).buttonBorderShape(.circle)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(stages.enumerated()), id: \.offset) { n, stage in
                        Chip(title: stage.name, selected: n == index) { playing = false; withAnimation(.snappy) { index = n } }
                    }
                }
                .padding(2)
            }
            .scrollIndicators(.hidden)
        }
    }

    // MARK: تصميم قديم بدون مراحل

    private var missing: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let latest = WidgetTemplate.update(for: def) {
                Text(L("هذا التصميم من قالب، ونسخته الجديدة فيها كل المراحل جاهزة. ألوانك وتعديلاتك بيدك تبقى.")).font(.subheadline)
                Button {
                    SharedStore.shared.publish(latest)
                    ChatStore.shared.widgetsChanged()
                    current = latest
                } label: { Text(L("حدّث التصميم")).frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
            } else {
                Text(L("هذا التصميم ما فيه بيانات تجريبية لباقي المراحل.")).font(.subheadline)
                Button {
                    ChatStore.shared.attach(def, template: false)
                    ChatStore.shared.draftText = L("جهّز مراحل تجريبية للنشاط الحي من قبل البداية إلى النهاية، وتأكد إنه موزون بكل مرحلة. لا تغيّر باقي المقاسات.")
                    Router.shared.tab = .chat
                    dismiss()
                } label: { Text(L("خل المساعد يجهزها")).frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }

    private var trial: some View {
        VStack(spacing: 8) {
            Button {
                Task { problem = await center.rehearse(def, stages) }
            } label: {
                Label(center.rehearsing ? L("شغّال الآن، اقفل الجوال") : L("جربه على شاشة القفل"), systemImage: "lock.iphone").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass).controlSize(.large)
            .disabled(center.rehearsing || stages.isEmpty)
            Text(L("يشتغل فعلاً ببيانات تجريبية ويختفي لحاله. اضغطه واقفل الجوال مباشرة.")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }
}
