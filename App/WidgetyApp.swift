import SwiftUI

@main
struct WidgetyApp: App {
    init() {
        // الاختبارات تكتب توقعاتها بالعربي، وتجرب الإنجليزي بنفسها
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { Lang.override = .ar }
        FirstRun.seed()
        BackgroundWork.shared.setUp()
        LiveCenter.shared.setUp()
        LogoStore.shared.setUp()
    }

    var body: some Scene {
        WindowGroup {
            LanguageRoot()
        }
    }
}

/// كل الشاشات تنبني من جديد لما تتغير اللغة، فما يبقى نص قديم ولا اتجاه غلط.
struct LanguageRoot: View {
    @State private var router = Router.shared
    var body: some View { RootView().id(router.language).appLanguage() }
}

enum FirstRun {
    /// أمثلة جاهزة أول مرة فقط. إذا حذفها المستخدم ما ترجع.
    static func seed() {
        guard !UserDefaults.standard.bool(forKey: "seeded-templates") else { return }
        // أمثلة الإصدار الأول، حلت محلها القوالب
        ["sample-weather", "sample-water", "sample-countdown"].forEach { SharedStore.shared.delete($0) }
        for id in ["prayer", "water", "year"] where SharedStore.shared.widget(id) == nil {
            guard var def = WidgetTemplate.named(id)?.definition else { continue }
            def.updatedAt = Date()
            SharedStore.shared.publish(def)
        }
        UserDefaults.standard.set(true, forKey: "seeded-templates")
    }
}

enum AppTab: String, Hashable { case chat, studio, library, settings }

@Observable @MainActor
final class Router {
    static let shared = Router()
    /// ‎-startTab library عند التشغيل يفتح تبويب محدد (للقطات الشاشة).
    var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "startTab") ?? "") ?? .chat
    var openWidget: String?
    /// تغييرها يعيد رسم التطبيق كله باللغة الجديدة
    var language = Lang.choice {
        didSet {
            Lang.choice = language
            WidgetTemplate.followLanguage()
            ChatStore.shared.widgetsChanged()
        }
    }
    var showTemplates = UserDefaults.standard.bool(forKey: "startTemplates")
    var template: WidgetTemplate? = UserDefaults.standard.string(forKey: "demoTemplate").flatMap(WidgetTemplate.named)

    /// ملف ويدجت وصل من شخص ثاني، ينتظر المستخدم يشوفه ويوافق
    var incoming: WidgetPackage?
    var importProblem: String?

    func edit(_ def: WidgetDefinition) {
        ChatStore.shared.attach(def, template: false)
        tab = .chat
    }

    func receive(_ url: URL) {
        do { incoming = try WidgetPackage.read(url) } catch { importProblem = error.localizedDescription }
    }
}

struct RootView: View {
    @State private var router = Router.shared
    @AppStorage(Appearance.key) private var appearance = Appearance.system.rawValue
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TabView(selection: $router.tab) {
            Tab(L("المحادثة"), systemImage: "bubble.left.and.text.bubble.right", value: AppTab.chat) { ChatView() }
            Tab(L("المحسّن"), systemImage: "wand.and.sparkles", value: AppTab.studio) { StudioView() }
            Tab(L("المكتبة"), systemImage: "square.grid.2x2", value: AppTab.library) { LibraryView() }
            Tab(L("الإعدادات"), systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
        }
        .sheet(item: $router.template) { TemplateSheet(template: $0) }
        .sheet(item: $router.incoming) { ImportSheet(package: $0) }
        .alert(L("ما قدرنا نفتح الملف"), isPresented: Binding(get: { router.importProblem != nil }, set: { if !$0 { router.importProblem = nil } })) {
            Button(L("حسناً")) {}
        } message: { Text(router.importProblem ?? "") }
        .onChange(of: phase, initial: true) { _, now in
            if now == .active { LiveCenter.shared.appeared(); DeviceCenter.shared.appeared() } else if now == .background { LiveCenter.shared.left(); DeviceCenter.shared.left() }
        }
        .task(id: appearance) { Appearance(rawValue: appearance)?.apply() }
        .onOpenURL { url in
            if url.isFileURL {
                router.receive(url)
            } else if url.scheme == "widgety", url.host() == "linked" {
                // رجوع من صفحة ربط كومبوسيو، والشاشة المفتوحة تتابع الحالة بنفسها
            } else if url.scheme == "widgety" {
                router.openWidget = url.lastPathComponent.replacingOccurrences(of: LiveCenter.trial, with: "")
                router.showTemplates = false
                router.tab = .library
            } else {
                openURL(url)
            }
        }
    }
}

/// مظهر التطبيق نفسه. الويدجت على الشاشة الرئيسية يتبع مظهر الآيفون.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark
    static let key = "appearance"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("تلقائي")
        case .light: return L("نهاري")
        case .dark: return L("ليلي")
        }
    }

    @MainActor func apply() {
        let style: UIUserInterfaceStyle = self == .light ? .light : self == .dark ? .dark : .unspecified
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
    }
}

/// خلفية هادئة فيها تدرج خفيف، عشان الزجاج يكون له شي يعكسه.
struct Backdrop: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let dark = scheme == .dark
        MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5, 0], [1, 0], [0, 0.45], [0.6, 0.5], [1, 0.4], [0, 1], [0.5, 1], [1, 1]
        ], colors: dark
            ? [.init(white: 0.05), Color(red: 0.03, green: 0.16, blue: 0.19), .init(white: 0.05),
               Color(red: 0.04, green: 0.12, blue: 0.16), .init(white: 0.05), Color(red: 0.15, green: 0.11, blue: 0.05),
               .init(white: 0.04), .init(white: 0.05), Color(red: 0.03, green: 0.14, blue: 0.16)]
            : [.init(white: 0.98), Color(red: 0.82, green: 0.93, blue: 0.94), .init(white: 0.98),
               Color(red: 0.88, green: 0.95, blue: 0.96), .init(white: 0.985), Color(red: 1, green: 0.94, blue: 0.83),
               .init(white: 0.98), .init(white: 0.98), Color(red: 0.84, green: 0.94, blue: 0.94)])
        .ignoresSafeArea()
    }
}

/// قائمة أفقية تبدأ من أولها حتى لو لغة التطبيق عكس لغة الجهاز. النظام يحسب بداية التمرير من لغة الجهاز،
/// فنعطيه اتجاهها، ويبقى المحتوى على اتجاه لغة التطبيق.
struct SideScroll<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var width: CGFloat = 0

    var body: some View {
        let device: LayoutDirection = UIApplication.shared.userInterfaceLayoutDirection == .rightToLeft ? .rightToLeft : .leftToRight
        if device == Lang.direction {
            ScrollView(.horizontal) { content }
        } else {
            // إذا المحتوى أقصر من الشاشة، يبقى ملاصق لجهة البداية
            ScrollView(.horizontal) { content.frame(minWidth: width, alignment: .leading).environment(\.layoutDirection, Lang.direction) }
                .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.width - $0.contentInsets.leading - $0.contentInsets.trailing } action: { _, new in width = max(0, new) }
                .defaultScrollAnchor(.trailing, for: .initialOffset)
                .environment(\.layoutDirection, device)
        }
    }
}
