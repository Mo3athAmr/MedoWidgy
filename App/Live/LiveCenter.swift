import ActivityKit
import BackgroundTasks
import SwiftUI
import WidgetKit

/// يشغّل النشاط الحي لكل ويدجت فعّله المستخدم: يجدوله مسبقاً فيظهر لحاله، يحدثه، وينهيه.
@Observable @MainActor
final class LiveCenter {
    static let shared = LiveCenter()
    static let refreshID = Bundle.main.object(forInfoDictionaryKey: "AppRefreshID") as? String ?? "app.widgety.live"
    /// تجربة ببيانات وهمية، ما لها علاقة بالنشاط الحقيقي
    static let trial = "trial-"

    /// وش وضع كل ويدجت الآن، بكلام يفهمه المستخدم
    private(set) var status: [String: String] = [:]
    private(set) var following: String?

    private var loop: Task<Void, Never>?
    private var job: BGContinuedProcessingTask?
    private var followTask: Task<Void, Never>?
    private var busy: Set<String> = []
    private var polls: [String: Double] = [:]

    private var store: SharedStore { .shared }
    var isAllowed: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    func setUp() {
        LiveBridge.changed = { id in
            await LiveCenter.shared.sync(id, force: true)
            WidgetCenter.shared.reloadAllTimelines()
        }
        LiveBridge.close = { id in
            for item in LiveCenter.shared.running(id) where item.activityState != .pending { await item.end(nil, dismissalPolicy: .immediate) }
        }
        // لازم التسجيل قبل ما يكتمل تشغيل التطبيق
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshID, using: .main) { task in
            MainActor.assumeIsolated { LiveCenter.shared.wake(task) }
        }
    }

    // MARK: التفعيل

    func isOn(_ id: String) -> Bool {
        _ = status
        return store.isLive(id)
    }

    func set(_ id: String, _ on: Bool) {
        store.setLive(id, on)
        store.setLiveKeys(id, [])
        status[id] = on ? L("يجهز") : nil
        WidgetCenter.shared.reloadAllTimelines()
        Task {
            if on { await sync(id, force: true) } else { await end(id) }
        }
    }

    private var active: [WidgetDefinition] { store.widgets().filter { $0.sizes.contains(.live) && store.isLive($0.id) } }

    private func running(_ id: String) -> [Activity<LiveAttributes>] {
        Activity<LiveAttributes>.activities.filter { $0.attributes.widgetID == id && ($0.activityState == .active || $0.activityState == .stale || $0.activityState == .pending) }
    }

    private func end(_ id: String) async {
        if following == id { stopFollowing() }
        for item in Activity<LiveAttributes>.activities where item.attributes.widgetID == id { await item.end(nil, dismissalPolicy: .immediate) }
    }

    // MARK: المزامنة

    func syncAll(force: Bool = false) async {
        for def in active { await sync(def.id, force: force) }
        // ويدجت انحذف أو انطفى
        let ids = Set(active.map(\.id))
        for item in Activity<LiveAttributes>.activities where !ids.contains(item.attributes.widgetID) && !item.attributes.widgetID.hasPrefix(Self.trial) { await item.end(nil, dismissalPolicy: .immediate) }
        store.pruneLiveFrames(keeping: Set(Activity<LiveAttributes>.activities.map(\.content.state.revision)))
        planWake()
    }

    func sync(_ id: String, force: Bool = false) async {
        guard store.isLive(id), let def = store.widget(id), def.sizes.contains(.live), !busy.contains(id) else { return }
        guard isAllowed else { status[id] = L("مقفل من إعدادات الآيفون: MedoWidgy، ثم Live Activities"); return }
        busy.insert(id)
        defer { busy.remove(id) }

        let now = Date()
        var options = WidgetPipeline.Options(now: now, forceLoad: force, single: true)
        options.live = running(id).contains { $0.activityState != .pending }
        let loaded = await WidgetPipeline.load(def, options: options)
        let plans = await WidgetPipeline.live(def, loaded: loaded, options: options, now: now)

        // حدث انتهى أو انلغى. إذا رجع بعدين يبدأ من جديد
        var known = store.liveKeys(id)
        for item in running(id) where !plans.contains(where: { $0.key == item.attributes.key }) {
            await item.end(nil, dismissalPolicy: .immediate)
            known.removeAll { $0 == item.attributes.key }
        }
        store.setLiveKeys(id, known)
        guard !plans.isEmpty else { status[id] = L("ما فيه حدث قريب. يظهر لحاله أول ما يصير."); polls[id] = nil; return }

        var text = ""
        polls[id] = nil
        for plan in plans.prefix(5) {
            let existing = running(id).first { $0.attributes.key == plan.key }
            let started = plan.start <= now
            if started, existing != nil, !known.contains(plan.key) { known.append(plan.key) }
            guard let content = await content(def, plan, loaded, options, at: started ? now : plan.start) else { continue }
            do {
                if let existing {
                    if plan.finished {
                        await existing.end(content, dismissalPolicy: .after(now.addingTimeInterval(45 * 60)))
                        text = text.isEmpty ? L("انتهى") : text
                    } else if existing.activityState == .pending, abs(existing.attributes.start.timeIntervalSince(plan.start)) > 60 {
                        await existing.end(nil, dismissalPolicy: .immediate)
                        try request(def, plan, content, started: started)
                    } else if existing.content.state != content.state || existing.content.staleDate != content.staleDate {
                        if let old = existing.content.state.mark, let new = plan.mark, old != new, existing.activityState != .pending {
                            await existing.update(content, alertConfiguration: AlertConfiguration(title: "\(plan.title)", body: "\(plan.line)", sound: .default))
                        } else {
                            await existing.update(content)
                        }
                    }
                } else if !plan.finished, !known.contains(plan.key) || !started {
                    try request(def, plan, content, started: started)
                    if started { known.append(plan.key) }
                } else if !plan.finished {
                    text = text.isEmpty ? L("أخفيته من الشاشة. طفّه وشغّله ويرجع.") : text
                }
                if text.isEmpty { text = started ? L("شغال الآن") : L("مجدول، يظهر \(plan.start.formatted(.relative(presentation: .named)))") }
                if started, !plan.finished { polls[id] = plan.poll }
            } catch {
                if text.isEmpty { text = L("ما اشتغل: \(error.localizedDescription)") }
            }
        }
        store.setLiveKeys(id, known)
        status[id] = text
    }

    private func request(_ def: WidgetDefinition, _ plan: LivePlan, _ content: ActivityContent<LiveAttributes.ContentState>, started: Bool) throws {
        let attributes = LiveAttributes(widgetID: def.id, key: plan.key, name: def.name, symbol: def.symbol, start: plan.start)
        if started {
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil)
        } else {
            let alert = AlertConfiguration(title: "\(plan.title.isEmpty ? def.name : plan.title)", body: "\(plan.line)", sound: .default)
            _ = try Activity.request(attributes: attributes, content: content, pushType: nil, style: .standard, alertConfiguration: alert, startDate: plan.start)
        }
    }

    /// يرسم البطاقة والجزيرة ويحفظهم. نفس الشكل يعطي نفس الاسم، فما نحدث بدون داعي.
    private func content(_ def: WidgetDefinition, _ plan: LivePlan, _ loaded: WidgetPipeline.LoadResult, _ options: WidgetPipeline.Options,
                         at date: Date) async -> ActivityContent<LiveAttributes.ContentState>? {
        guard let frame = await Self.frame(def, plan, loaded, options, at: date) else { return nil }
        let data = (try? Self.encoder.encode(frame)) ?? Data()
        let revision = def.id + "-" + Self.fingerprint(data)
        if store.liveFrame(revision) == nil { store.saveLiveFrame(revision, frame) }
        let state = LiveAttributes.ContentState(revision: revision, title: String(plan.title.prefix(80)), line: String(plan.line.prefix(120)), mark: plan.mark)
        return ActivityContent(state: state, staleDate: plan.end)
    }

    static func frame(_ def: WidgetDefinition, _ plan: LivePlan, _ loaded: WidgetPipeline.LoadResult, _ options: WidgetPipeline.Options, at date: Date) async -> LiveFrame? {
        let size = PreviewRenderer.size(.live)
        var now = options
        now.now = date
        guard let lock = try? await WidgetPipeline.render(def, key: .live, size: size, loaded: loaded, options: now).frames.first?.tree else { return nil }
        // الجزيرة كما بتكون وقت بداية الحدث
        let later = await WidgetPipeline.live(def, loaded: loaded, options: now, now: date)
        let island = later.first { $0.key == plan.key }?.island ?? plan.island
        _ = await ImageStore.load(ImageStore.urls(in: island), hosts: def.openHosts)
        var after: JSONValue?
        if plan.hasAfter {
            var end = options
            end.now = plan.end.addingTimeInterval(1)
            after = try? await WidgetPipeline.render(def, key: .live, size: size, loaded: loaded, options: end).frames.first?.tree
        }
        return LiveFrame(lock: lock, island: island, after: after)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    private static func fingerprint(_ data: Data) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in data { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return String(hash, radix: 16)
    }

    // MARK: التجربة على شاشة القفل

    private(set) var rehearsing = false

    /// يشغّل نشاط حي فعلي ببيانات المراحل، كل كم ثانية مرحلة، ثم يختفي.
    func rehearse(_ def: WidgetDefinition, _ stages: [LiveStage], every seconds: Double = 6) async -> String? {
        guard isAllowed else { return L("النشاط الحي مقفل. افتح إعدادات الآيفون، ثم MedoWidgy، وشغّل Live Activities.") }
        guard !rehearsing, let first = stages.first else { return nil }
        func content(_ stage: LiveStage) -> ActivityContent<LiveAttributes.ContentState> {
            let frame = LiveFrame(lock: stage.lock, island: stage.island ?? .null, after: nil)
            let revision = Self.trial + Self.fingerprint((try? Self.encoder.encode(frame)) ?? Data())
            store.saveLiveFrame(revision, frame)
            return ActivityContent(state: .init(revision: revision, title: String(stage.title.prefix(80)), line: String(stage.line.prefix(120))), staleDate: nil, relevanceScore: 100)
        }
        let attributes = LiveAttributes(widgetID: Self.trial + def.id, key: "trial", name: def.name, symbol: def.symbol, start: Date())
        let activity: Activity<LiveAttributes>
        do { activity = try Activity.request(attributes: attributes, content: content(first), pushType: nil) } catch { return L("ما اشتغل: \(error.localizedDescription)") }
        rehearsing = true
        // عشان يكمل والجوال مقفول. النظام يعطينا قرابة نص دقيقة
        var token = UIBackgroundTaskIdentifier.invalid
        token = UIApplication.shared.beginBackgroundTask(withName: "trial") {
            Task { @MainActor in
                await activity.end(nil, dismissalPolicy: .immediate)
                UIApplication.shared.endBackgroundTask(token)
                token = .invalid
            }
        }
        for stage in stages.dropFirst() {
            try? await Task.sleep(for: .seconds(seconds))
            guard activity.activityState == .active else { break }
            await activity.update(content(stage))
        }
        try? await Task.sleep(for: .seconds(seconds))
        await activity.end(nil, dismissalPolicy: .immediate)
        rehearsing = false
        if token != .invalid { UIApplication.shared.endBackgroundTask(token) }
        return nil
    }

    // MARK: التحديث والتطبيق مفتوح

    func appeared() {
        loop?.cancel()
        loop = Task {
            while !Task.isCancelled {
                await syncAll(force: !polls.isEmpty)
                try? await Task.sleep(for: .seconds(polls.values.min() ?? 300))
            }
        }
    }

    func left() {
        loop?.cancel()
        loop = nil
        planWake()
    }

    // MARK: الخلفية

    /// النظام يقرر متى يصحينا. نطلبه قريب إذا فيه حدث شغال.
    func planWake() {
        guard !active.isEmpty || AlertCenter.shared.isNeeded else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date().addingTimeInterval(polls.isEmpty ? 30 * 60 : 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private func wake(_ task: BGTask) {
        let work = Task {
            await syncAll(force: true)
            await AlertCenter.shared.checkAll()
            planWake()
            task.setTaskCompleted(success: !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }

    /// متابعة مستمرة والجوال مقفول: تبدأ بضغطة من المستخدم، وتقدمها هو وقت الحدث نفسه.
    func follow(_ id: String) {
        guard following == nil, let def = store.widget(id) else { return }
        following = id
        let task = (Bundle.main.bundleIdentifier ?? "") + ".agent.live-" + UUID().uuidString
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: task, using: .main) { item in
            guard let item = item as? BGContinuedProcessingTask else { return item.setTaskCompleted(success: false) }
            MainActor.assumeIsolated { LiveCenter.shared.attach(item) }
        }
        if registered {
            let request = BGContinuedProcessingTaskRequest(identifier: task, title: def.name, subtitle: L("متابعة مباشرة"))
            request.strategy = .fail
            try? BGTaskScheduler.shared.submit(request)
        }
        followTask = Task {
            while !Task.isCancelled {
                await sync(id, force: true)
                guard let current = running(id).first(where: { $0.activityState != .pending }) else { break }
                if let job {
                    let total = 8400.0
                    job.progress.totalUnitCount = Int64(total)
                    job.progress.completedUnitCount = Int64(min(max(Date().timeIntervalSince(current.attributes.start), 1), total - 1))
                    job.updateTitle(current.content.state.title, subtitle: current.content.state.line)
                }
                try? await Task.sleep(for: .seconds(polls[id] ?? 60))
            }
            finishFollowing(success: !Task.isCancelled)
        }
    }

    private func attach(_ item: BGContinuedProcessingTask) {
        guard following != nil else { return item.setTaskCompleted(success: true) }
        job = item
        item.expirationHandler = { Task { @MainActor in LiveCenter.shared.stopFollowing() } }
    }

    func stopFollowing() {
        followTask?.cancel()
        finishFollowing(success: false)
    }

    private func finishFollowing(success: Bool) {
        job?.setTaskCompleted(success: success)
        job = nil
        followTask = nil
        following = nil
    }

    func canFollow(_ id: String) -> Bool { running(id).contains { $0.activityState == .active } }
}
