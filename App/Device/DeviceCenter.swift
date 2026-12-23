import AppIntents
import CoreLocation
import CoreMotion
import EventKit
import HealthKit
import Observation
import SwiftUI
import WidgetKit

/// أذونات بيانات الآيفون، وتحديثها ما دام التطبيق مفتوح.
@Observable @MainActor
final class DeviceCenter: NSObject, CLLocationManagerDelegate {
    static let shared = DeviceCenter()
    private(set) var settings = DeviceSettings.load()
    private(set) var health: JSONValue = .null
    private(set) var busy: DeviceSource?
    var problem: String?

    private let locator = CLLocationManager()
    private var waiting: CheckedContinuation<CLLocation?, Never>?
    private var permission: CheckedContinuation<Void, Never>?
    private var loop: Task<Void, Never>?

    private override init() {
        super.init()
        locator.delegate = self
        locator.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    func change(_ edit: (inout DeviceSettings) -> Void) {
        var next = settings
        edit(&next)
        guard next != settings else { return }
        settings = next
        next.save()
    }

    // MARK: التشغيل

    /// يطلب الإذن ويشغّل المصدر. يرجع true إذا صار جاهز.
    @discardableResult
    func enable(_ source: DeviceSource) async -> Bool {
        guard busy == nil else { return false }
        busy = source
        problem = nil
        defer { busy = nil }
        do {
            switch source {
            case .battery: return true
            case .health: try await askHealth()
            case .calendar: guard try await EKEventStore().requestFullAccessToEvents() else { throw denied(source) }
            case .reminders: guard try await EKEventStore().requestFullAccessToReminders() else { throw denied(source) }
            case .location: try await askLocation()
            }
        } catch {
            problem = error.localizedDescription
            return false
        }
        change { $0.enabled.insert(source.rawValue) }
        await refresh(force: true)
        return true
    }

    func disable(_ source: DeviceSource) {
        change { $0.enabled.remove(source.rawValue); if source == .location { $0.place = nil } }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func denied(_ source: DeviceSource) -> LLMError {
        LLMError(message: L("ما انعطى إذن \(source.title). فعّله من إعدادات الآيفون: التطبيقات، ثم MedoWidgy."))
    }

    /// Apple Health أولاً. إذا التوقيع ما يسمح به نستخدم حساس الحركة، والمستخدم يعرف الفرق من شاشة الصحة.
    private func askHealth() async throws {
        var ready = false
        if HKHealthStore.isHealthDataAvailable() {
            do {
                try await HealthKitReader.store.requestAuthorization(toShare: [], read: HealthKitReader.types)
                change { $0.healthBlocked = false }
                ready = true
            } catch { change { $0.healthBlocked = true } }
        }
        if MotionReader.isAvailable {
            // أول استعلام يطلع نافذة الإذن
            _ = try? await MotionReader.query(Date().addingTimeInterval(-3600), Date())
            if CMPedometer.authorizationStatus() == .authorized { ready = true }
        }
        guard ready else { throw LLMError(message: L("ما قدرنا نقرأ الصحة ولا الحركة. تأكد من الإذن في إعدادات الآيفون: التطبيقات، ثم MedoWidgy، ثم الحركة واللياقة.")) }
    }

    private func askLocation() async throws {
        if locator.authorizationStatus == .notDetermined {
            await withCheckedContinuation { permission = $0; locator.requestWhenInUseAuthorization() }
        }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(locator.authorizationStatus) else { throw denied(.location) }
        guard await updatePlace() else { throw LLMError(message: L("ما قدرنا نحدد موقعك الآن. جرب بعد شوي.")) }
    }

    private func updatePlace() async -> Bool {
        guard waiting == nil else { return false }
        let found = await withCheckedContinuation { waiting = $0; locator.requestLocation() }
        guard let found else { return false }
        let mark = try? await CLGeocoder().reverseGeocodeLocation(found, preferredLocale: Locale(identifier: Lang.isEnglish ? "en" : "ar")).first
        // نقرّب الموقع لحوالي كيلومتر، يكفي للطقس والقبلة
        func round2(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        change { $0.place = .init(lat: round2(found.coordinate.latitude), lon: round2(found.coordinate.longitude), city: mark?.locality ?? mark?.administrativeArea ?? L("موقعك"), country: mark?.country ?? "", date: Date()) }
        return true
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        Task { @MainActor in self.waiting?.resume(returning: last); self.waiting = nil }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.waiting?.resume(returning: nil); self.waiting = nil }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in if status != .notDetermined { self.permission?.resume(); self.permission = nil } }
    }

    // MARK: التحديث

    /// التطبيق مفتوح: نقرأ كل دقيقة، ونحدّث الويدجت إذا تغيرت الخطوات.
    func appeared() {
        loop?.cancel()
        loop = Task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func left() { loop?.cancel(); loop = nil }

    func refresh(force: Bool = false) async {
        var changed = force
        if settings.isOn(.health) {
            let before = health["today"]
            health = await HealthData.snapshot(settings)
            changed = changed || before != health["today"]
        }
        if settings.isOn(.location), Date().timeIntervalSince(settings.place?.date ?? .distantPast) > 3600 { if await updatePlace() { changed = true } }
        guard changed else { return }
        let store = SharedStore.shared
        for def in store.widgets() where !(def.device ?? []).isEmpty { store.expireCache(def.id) }
        WidgetCenter.shared.reloadAllTimelines()
    }
}

// MARK: الاختصارات

enum HealthMetric: String, AppEnum {
    case steps, km, kcal, floors, exercise, heart, resting, hrv, oxygen, sleep, weight, water, mindful
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "قياس صحي"
    static let caseDisplayRepresentations: [HealthMetric: DisplayRepresentation] = [
        .steps: "الخطوات", .km: "المسافة (كم)", .kcal: "السعرات النشطة", .floors: "الأدوار", .exercise: "دقائق التمرين", .heart: "نبض القلب", .resting: "نبض الراحة",
        .hrv: "تغير النبض", .oxygen: "الأكسجين (%)", .sleep: "ساعات النوم", .weight: "الوزن", .water: "الماء (لتر)", .mindful: "دقائق الهدوء"
    ]
}

/// يخلي تطبيق الاختصارات يقرأ من Apple Health ويرسل القيمة لMedoWidgy، حتى لو التوقيع ما يسمح بالقراءة المباشرة.
struct RecordHealthIntent: AppIntent {
    static let title: LocalizedStringResource = "سجّل قياس صحي"
    static let description = IntentDescription("يحفظ قيمة اليوم من Apple Health عشان تظهر في الويدجت.")
    @Parameter(title: "القياس") var metric: HealthMetric
    @Parameter(title: "القيمة") var value: Double

    static var parameterSummary: some ParameterSummary { Summary("سجّل \(\.$metric): \(\.$value)") }

    @MainActor func perform() async throws -> some IntentResult {
        HealthData.record(metric.rawValue, value)
        DeviceCenter.shared.change { $0.enabled.insert(DeviceSource.health.rawValue) }
        await DeviceCenter.shared.refresh(force: true)
        return .result()
    }
}
