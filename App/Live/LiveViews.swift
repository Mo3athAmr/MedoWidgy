import SwiftUI

/// الجزيرة كما تظهر فوق الشاشة: المضغوطة، ثم الموسعة بعد الضغط المطوّل.
struct IslandPreview: View {
    let island: JSONValue
    let images: ImageMap

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Compact(island: island, images: images)
                IslandPart(node: island["minimal"], images: images, widgetID: "").frame(width: 37, height: 37).background(.black, in: .circle)
            }
            Expanded(island: island, images: images)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    struct Compact: View {
        let island: JSONValue
        let images: ImageMap

        var body: some View {
            HStack(spacing: 0) {
                IslandPart(node: island["compactLeading"], images: images, widgetID: "").frame(width: 58, height: 37)
                Spacer(minLength: 118)
                IslandPart(node: island["compactTrailing"], images: images, widgetID: "").frame(width: 58, height: 37)
            }
            .padding(.horizontal, 8)
            .frame(width: 250, height: 37)
            .background(.black, in: .capsule)
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
        }
    }

    struct Expanded: View {
        let island: JSONValue
        let images: ImageMap

        private func part(_ name: String) -> IslandPart { IslandPart(node: island.islandPart(name), images: images, widgetID: "") }

        var body: some View {
            VStack(spacing: 6) {
                HStack(alignment: .top) {
                    part("leading")
                    Spacer(minLength: 6)
                    part("center").padding(.top, 22)
                    Spacer(minLength: 6)
                    part("trailing")
                }
                part("bottom")
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            .frame(width: 371)
            .background(.black, in: .rect(cornerRadius: 44, style: .continuous))
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
        }
    }
}

/// يجهز معاينة الجزيرة لأي ويدجت أو قالب.
struct IslandTile: View {
    let definition: WidgetDefinition
    var sample = false
    var values: [String: JSONValue]?
    var width: CGFloat = 338
    @State private var island: JSONValue?
    @State private var images: ImageMap = [:]
    @State private var checked = false

    private struct Token: Hashable { var script: String; var values: [String: JSONValue]?; var edits: WidgetEdits? }

    var body: some View {
        Group {
            if let island {
                IslandPreview(island: island, images: images)
                    .scaleEffect(width / 371)
                    .frame(width: width)
            } else if checked {
                Text(L("الجزيرة تظهر هنا وقت الحدث.")).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .task(id: Token(script: definition.script, values: values, edits: definition.edits)) {
            let options = WidgetPipeline.Options(useCache: !sample, single: true, sample: sample, optionValues: sample ? values ?? [:] : values)
            let loaded = await WidgetPipeline.load(definition, options: options)
            let plan = await WidgetPipeline.live(definition, loaded: loaded, options: options, now: options.now).first
            if let plan { images = await ImageStore.load(ImageStore.urls(in: plan.island), hosts: definition.hosts) }
            island = plan?.island
            checked = true
        }
    }
}

/// تفعيل النشاط الحي لويدجت مضاف.
struct LiveSection: View {
    let definition: WidgetDefinition
    var showsIsland = true
    @State private var center = LiveCenter.shared
    @State private var previewing = false

    var body: some View {
        let id = definition.id
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: Binding(get: { center.isOn(id) }, set: { center.set(id, $0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("النشاط الحي")).font(.headline)
                    Text(center.isOn(id) ? center.status[id] ?? L("مفعّل") : L("يظهر لحاله في شاشة القفل والجزيرة وقت الحدث"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if showsIsland { IslandTile(definition: definition, width: 306).frame(maxWidth: .infinity) }
            Button { previewing = true } label: { Label(L("شوف مراحله ببيانات تجريبية"), systemImage: "platter.filled.top.iphone").frame(maxWidth: .infinity) }
                .buttonStyle(.glass)
            if center.isOn(id), center.canFollow(id) {
                if center.following == id {
                    Button { center.stopFollowing() } label: { Label(L("أوقف المتابعة المستمرة"), systemImage: "stop.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                } else {
                    Button { center.follow(id) } label: { Label(L("تابعه لحظة بلحظة"), systemImage: "dot.radiowaves.left.and.right").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent).disabled(center.following != nil)
                    Text(L("يستمر بالتحديث والجوال مقفول ما دام النظام يسمح. وزر التحديث في البطاقة يجيب آخر نتيجة فوراً."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .fullScreenCover(isPresented: $previewing) { LivePreviewView(definition: definition) }
        .task { if center.isOn(id) { await center.sync(id) } }
    }
}
