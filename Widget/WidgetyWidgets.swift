import AppIntents
import SwiftUI
import WidgetKit

@main
struct WidgetyWidgets: WidgetBundle {
    var body: some Widget {
        CustomWidget()
        PinnedWidget()
        LiveWidget()
    }
}

// MARK: اختيار الويدجت من شاشة التعديل

struct WidgetChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "ويدجت"
    static let defaultQuery = WidgetChoiceQuery()

    var id: String
    var name: String
    var sizes: String

    init(_ def: WidgetDefinition) {
        id = def.id
        name = def.name
        sizes = def.sizes.map(\.title).joined(separator: L("، "))
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(sizes)")
    }
}

struct WidgetChoiceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetChoice] {
        identifiers.compactMap { SharedStore.shared.widget($0) }.map { WidgetChoice($0) }
    }

    func suggestedEntities() async throws -> [WidgetChoice] {
        SharedStore.shared.widgets().map { WidgetChoice($0) }
    }
}

struct ChooseWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "اختر الويدجت"
    static let description = IntentDescription("اختر أي ويدجت سويته داخل التطبيق.")

    @Parameter(title: "الويدجت") var widget: WidgetChoice?

    init() {}
}

// MARK: البيانات

struct WidgetEntry: TimelineEntry {
    enum Content {
        case widget(id: String, frame: RenderedWidget)
        case message(symbol: String, title: String, detail: String)
    }
    var date: Date
    var content: Content
}

enum EntryBuilder {
    static var placeholder: WidgetEntry { WidgetEntry(date: Date(), content: .message(symbol: "square.dashed", title: L("MedoWidgy"), detail: "")) }

    static func key(_ family: WidgetFamily) -> SizeKey {
        if let full = WidgetFamily.fullPage, family == full { return .extraLarge }
        switch family {
        case .systemSmall: return .small
        case .systemMedium: return .medium
        case .accessoryCircular: return .circular
        case .accessoryRectangular: return .rectangular
        default: return .large
        }
    }

    static func timeline(chosen: String?, family: WidgetFamily, size: CGSize, single: Bool) async -> Timeline<WidgetEntry> {
        Lang.reload()
        let store = SharedStore.shared
        let key = key(family)
        store.extensionHeartbeat = Date()
        store.recordSize(key, size)

        func message(_ symbol: String, _ title: String, _ detail: String, retry: TimeInterval) -> Timeline<WidgetEntry> {
            Timeline(entries: [WidgetEntry(date: Date(), content: .message(symbol: symbol, title: title, detail: detail))],
                     policy: .after(Date().addingTimeInterval(retry)))
        }

        guard store.isShared else {
            return message("link.badge.plus", L("الربط ناقص"),
                           L("أعد التثبيت مع إبقاء App Extensions. التفاصيل في التطبيق: الإعدادات، فحص الويدجت."), retry: 3600)
        }

        let all = store.widgets()
        // بدون اختيار: المثبت، ثم أحدث ويدجت يدعم هذا المقاس
        let def = chosen.flatMap { store.widget($0) }
            ?? store.pinnedID.flatMap { store.widget($0) }
            ?? all.first { $0.sizes.contains(key) }
            ?? all.first
        guard let def else {
            return message("sparkles", L("ما فيه ويدجت للحين"), L("افتح التطبيق واطلب أول ويدجت."), retry: 3600)
        }

        let options = WidgetPipeline.Options(single: single)
        let loaded = await WidgetPipeline.load(def, options: options)
        do {
            let result = try await WidgetPipeline.render(def, key: key, size: size, loaded: loaded, options: options)
            store.recordError(def.id, loaded.error)
            let entries = result.frames.map { WidgetEntry(date: $0.date, content: .widget(id: def.id, frame: $0)) }
            // إذا فشل التحميل نحاول أسرع من المعتاد
            let minutes = loaded.error == nil ? def.refreshMinutes : min(def.refreshMinutes, 15)
            return Timeline(entries: entries, policy: .after(Date().addingTimeInterval(Double(max(minutes, 5)) * 60)))
        } catch {
            store.recordError(def.id, error.localizedDescription)
            return message("exclamationmark.triangle", def.name, L("صار خطأ في الرسم. افتح التطبيق واطلب إصلاحه."), retry: 1800)
        }
    }
}

struct CustomProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry { EntryBuilder.placeholder }

    func snapshot(for configuration: ChooseWidgetIntent, in context: Context) async -> WidgetEntry {
        await EntryBuilder.timeline(chosen: configuration.widget?.id, family: context.family,
                                    size: context.displaySize, single: true).entries.first ?? EntryBuilder.placeholder
    }

    func timeline(for configuration: ChooseWidgetIntent, in context: Context) async -> Timeline<WidgetEntry> {
        await EntryBuilder.timeline(chosen: configuration.widget?.id, family: context.family,
                                    size: context.displaySize, single: false)
    }
}

/// بدون شاشة تعديل نهائياً: يعرض الويدجت المثبت من التطبيق. احتياط إذا ما ظهرت قائمة الاختيار بعد التوقيع.
struct PinnedProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry { EntryBuilder.placeholder }

    func getSnapshot(in context: Context, completion: @escaping (WidgetEntry) -> Void) {
        let family = context.family, size = context.displaySize
        Task {
            let timeline = await EntryBuilder.timeline(chosen: nil, family: family, size: size, single: true)
            completion(timeline.entries.first ?? EntryBuilder.placeholder)
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WidgetEntry>) -> Void) {
        let family = context.family, size = context.displaySize
        Task { completion(await EntryBuilder.timeline(chosen: nil, family: family, size: size, single: false)) }
    }
}

// MARK: العرض

struct EntryView: View {
    let entry: WidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch entry.content {
        case .widget(let id, let frame):
            WidgetContentView(tree: frame.tree, images: frame.images, widgetID: id,
                              key: EntryBuilder.key(family), interactive: true, live: SharedStore.shared.isLive(id))
                .widgetURL(frame.tree["url"]?.stringValue.flatMap { URL(string: $0) } ?? URL(string: "widgety://widget/\(id)"))
                .containerBackground(for: .widget) { WidgetBackdropView(tree: frame.tree, images: frame.images) }
        case .message(let symbol, let title, let detail):
            VStack(spacing: 6) {
                Image(systemName: symbol).font(.title3).foregroundStyle(.tint)
                if family != .accessoryCircular {
                    Text(title).font(.footnote.weight(.semibold))
                    if !detail.isEmpty, family != .accessoryRectangular {
                        Text(detail).font(.caption2).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).minimumScaleFactor(0.7)
                    }
                }
            }
            .padding(family == .accessoryCircular ? 0 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .appLanguage()
            .containerBackground(.background, for: .widget)
        }
    }
}

extension WidgetFamily {
    /// المقاس الكامل (4 في 6) الجديد في iOS 27.
    /// أدوات Xcode 26 ما تعرف اسمه، فنسأل النظام نفسه وقت التشغيل. ومع Xcode 27 نستخدم الاسم مباشرة.
    static let fullPage: WidgetFamily? = {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) { return .systemExtraLargePortrait }
        return nil
        #else
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 else { return nil }
        for raw in 0..<64 {
            if let family = WidgetFamily(rawValue: raw), "\(family)".lowercased().contains("extralargeportrait") { return family }
        }
        return nil
        #endif
    }()
}

private let families: [WidgetFamily] = {
    var list: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
    if let full = WidgetFamily.fullPage { list.append(full) }
    return list + [.accessoryCircular, .accessoryRectangular]
}()

struct CustomWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "WidgetyCustom", intent: ChooseWidgetIntent.self, provider: CustomProvider()) {
            EntryView(entry: $0)
        }
        .configurationDisplayName("ويدجت مخصص")
        .description("أضفه، ثم اضغط عليه مطولاً واختر تعديل لتحديد أي ويدجت يعرض.")
        .supportedFamilies(families)
        .contentMarginsDisabled()
    }
}

struct PinnedWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WidgetyPinned", provider: PinnedProvider()) {
            EntryView(entry: $0)
        }
        .configurationDisplayName("الويدجت المثبت")
        .description("يعرض الويدجت اللي ثبته من داخل التطبيق.")
        .supportedFamilies(families)
        .contentMarginsDisabled()
    }
}

// MARK: النشاط الحي

struct LiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveAttributes.self) { context in
            LiveLock(attributes: context.attributes, state: context.state, ended: context.isStale)
                .widgetURL(URL(string: "widgety://widget/\(context.attributes.widgetID)"))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let id = context.attributes.widgetID
            let island = SharedStore.shared.liveFrame(context.state.revision)?.island ?? .null
            let images = ImageStore.cached(ImageStore.urls(in: island))
            func part(_ node: JSONValue?) -> IslandPart { IslandPart(node: node, images: images, widgetID: id, interactive: true) }
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { part(island.islandPart("leading")) }
                DynamicIslandExpandedRegion(.trailing) { part(island.islandPart("trailing")) }
                DynamicIslandExpandedRegion(.center) { part(island.islandPart("center")) }
                DynamicIslandExpandedRegion(.bottom) { part(island.islandPart("bottom")) }
            } compactLeading: {
                if let node = island["compactLeading"] { part(node) } else { Image(systemName: context.attributes.symbol) }
            } compactTrailing: {
                if let node = island["compactTrailing"] { part(node) } else { Text(context.state.line).font(.caption2) }
            } minimal: {
                if let node = island["minimal"] { part(node) } else { Image(systemName: context.attributes.symbol) }
            }
            .keylineTint(NodeStyle.color(island["tint"], .dark))
            .widgetURL(URL(string: "widgety://widget/\(id)"))
        }
    }
}

private struct LiveLock: View {
    let attributes: LiveAttributes
    let state: LiveAttributes.ContentState
    let ended: Bool

    var body: some View {
        if let frame = SharedStore.shared.liveFrame(state.revision) {
            let tree = ended ? frame.after ?? frame.lock : frame.lock
            LiveCard(tree: tree, images: ImageStore.cached(ImageStore.urls(in: tree)), widgetID: attributes.widgetID, interactive: true)
        } else {
            HStack(spacing: 12) {
                Image(systemName: attributes.symbol).font(.title2)
                VStack(alignment: .leading) {
                    Text(state.title.isEmpty ? attributes.name : state.title).font(.headline)
                    Text(state.line).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .appLanguage()
        }
    }
}
