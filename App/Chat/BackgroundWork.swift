import BackgroundTasks
import Foundation
import UIKit
import UserNotifications

/// يخلي الوكيل يكمل بعد ما تطلع من التطبيق، ويرسل إشعار لما يخلص.
@MainActor
final class BackgroundWork: NSObject, UNUserNotificationCenterDelegate {
    static let shared = BackgroundWork()

    /// آخر نتيجة لطلب الشغل بالخلفية، تظهر في صفحة الفحص
    private(set) var lastResult: String? {
        get { UserDefaults.standard.string(forKey: "background.result") }
        set { UserDefaults.standard.set(newValue, forKey: "background.result") }
    }

    private var task: BGContinuedProcessingTask?
    private var ticker: Task<Void, Never>?
    private var short: UIBackgroundTaskIdentifier = .invalid
    private var subtitle = ""
    private var active = false

    func setUp() { UNUserNotificationCenter.current().delegate = self }

    // MARK: التشغيل

    /// لازم ينطلب والتطبيق مفتوح، لأن النظام يقبله فقط كشغل بدأه المستخدم.
    func begin(title: String) {
        active = true
        subtitle = L("يفكر")
        short = UIApplication.shared.beginBackgroundTask(withName: "agent") { [weak self] in
            Task { @MainActor in self?.endShort() }
        }
        // المعرّف لازم يبدأ بمعرّف التطبيق الفعلي بعد التوقيع
        let id = (Bundle.main.bundleIdentifier ?? "") + ".agent." + UUID().uuidString
        let allowed = (Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]) ?? []
        guard allowed.contains(where: { $0.hasSuffix("*") ? id.hasPrefix($0.dropLast()) : id == $0 }) else {
            lastResult = L("ما انقبل: المعرّف \(id.prefix(60)) مو من ضمن المسموح")
            return
        }
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            guard let task = task as? BGContinuedProcessingTask else { return task.setTaskCompleted(success: false) }
            MainActor.assumeIsolated { self?.attach(task) }
        }
        guard registered else { lastResult = L("ما انقبل: المعرّف غير مسموح في هذا التوقيع"); return }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: title, subtitle: subtitle)
        request.strategy = .fail
        do {
            try BGTaskScheduler.shared.submit(request)
            lastResult = L("انقبل")
        } catch {
            lastResult = L("ما انقبل: ") + error.localizedDescription
        }
    }

    private func attach(_ task: BGContinuedProcessingTask) {
        guard active else { return task.setTaskCompleted(success: true) }
        self.task = task
        lastResult = L("شغال")
        task.progress.totalUnitCount = 1000
        task.expirationHandler = { [weak self] in
            // النظام أوقف وقت الخلفية. الطلب يكمل لحاله أول ما ترجع للتطبيق
            Task { @MainActor in
                guard let self, self.task === task else { return }
                self.lastResult = L("النظام أوقفه قبل ما يخلص")
                task.setTaskCompleted(success: false)
                self.task = nil
                self.ticker?.cancel()
            }
        }
        // النظام يوقف الشغل اللي ما يتحرك، والموديل ممكن يفكر دقائق بدون رد، فالتقدم يزحف ببطء بدون ما يوصل للنهاية
        ticker = Task { [weak self] in
            var done = 0.0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, let task = self.task else { return }
                done += (950 - done) * 0.012
                task.progress.completedUnitCount = Int64(done)
                task.updateTitle(task.title, subtitle: self.subtitle)
            }
        }
    }

    func update(_ text: String) { subtitle = text }

    func end(success: Bool) {
        active = false
        ticker?.cancel()
        if let task {
            task.progress.completedUnitCount = task.progress.totalUnitCount
            task.setTaskCompleted(success: success)
        }
        task = nil
        endShort()
    }

    private func endShort() {
        guard short != .invalid else { return }
        UIApplication.shared.endBackgroundTask(short)
        short = .invalid
    }

    // MARK: الإشعارات

    func askPermission() {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func notify(title: String, body: String, conversation: UUID) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.userInfo = ["conversation": conversation.uuidString]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: conversation.uuidString, content: content, trigger: nil))
    }

    /// تنبيه الويدجت يظهر حتى والتطبيق مفتوح
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        notification.request.content.userInfo["widget"] == nil ? [] : [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let id = (info["conversation"] as? String).flatMap(UUID.init), widget = info["widget"] as? String
        await MainActor.run {
            if let widget {
                Router.shared.showTemplates = false
                Router.shared.openWidget = widget
                Router.shared.tab = .library
                return
            }
            if let id { ChatStore.shared.open(id) }
            Router.shared.tab = .chat
        }
    }
}
