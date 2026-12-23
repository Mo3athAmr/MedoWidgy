import CoreLocation
import CoreMotion
import EventKit
import Foundation
import HealthKit
import UIKit

/// بيانات من الآيفون نفسه، يقرأها أي ويدجت يعلنها في ‎device. كل مصدر له إذن من المستخدم.
enum DeviceSource: String, CaseIterable, Identifiable, Sendable {
    case health, calendar, reminders, location, battery
    var id: String { rawValue }

    var title: String {
        switch self {
        case .health: return L("الصحة")
        case .calendar: return L("التقويم")
        case .reminders: return L("التذكيرات")
        case .location: return L("الموقع")
        case .battery: return L("البطارية والمساحة")
        }
    }

    var symbol: String {
        switch self {
        case .health: return "heart.fill"
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .location: return "location.fill"
        case .battery: return "battery.75percent"
        }
    }

    var about: String {
        switch self {
        case .health: return L("الخطوات والمسافة والسعرات والنوم والنبض")
        case .calendar: return L("مواعيدك من تقويم الآيفون")
        case .reminders: return L("مهامك من تطبيق التذكيرات")
        case .location: return L("مدينتك، للطقس والقبلة")
        case .battery: return L("نسبة الشحن والمساحة الفاضية")
        }
    }

    /// البطارية ما تحتاج إذن وما فيها شي خاص
    var isPrivate: Bool { self != .battery }
}

/// اللي شغّله المستخدم وإعداداته، في المساحة المشتركة.
struct DeviceSettings: Codable, Equatable {
    var enabled: Set<String> = []
    /// التوقيع ما فيه صلاحية Apple Health، فنعتمد على حساس الحركة
    var healthBlocked = false
    var stepGoal = 8000
    var kcalGoal = 400
    var sleepGoal = 8.0
    var weight = 75.0
    var place: Place?

    struct Place: Codable, Equatable { var lat: Double; var lon: Double; var city: String; var country: String; var date: Date }

    private static var file: URL { SharedStore.shared.root.appendingPathComponent("device.json") }
    static func load() -> DeviceSettings { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(DeviceSettings.self, from: $0) } ?? DeviceSettings() }
    func save() { try? JSONEncoder().encode(self).write(to: Self.file, options: .atomic) }
    func isOn(_ source: DeviceSource) -> Bool { source == .battery || enabled.contains(source.rawValue) }
}

enum DeviceData {
    static func read(_ source: DeviceSource, _ args: JSONValue) async throws -> JSONValue {
        let settings = DeviceSettings.load()
        guard settings.isOn(source) else { throw ScriptError(message: "not allowed yet") }
        switch source {
        case .health: return await HealthData.snapshot(settings)
        case .calendar: return try calendar(days: min(max(args["days"]?.intValue ?? 3, 1), 31))
        case .reminders: return try await reminders(limit: min(max(args["limit"]?.intValue ?? 20, 1), 60))
        case .location:
            guard let p = settings.place else { throw ScriptError(message: "location is not known yet") }
            return ["lat": .number(p.lat), "lon": .number(p.lon), "city": .string(p.city), "country": .string(p.country), "at": .number(ms(p.date))]
        case .battery: return await battery()
        }
    }

    static func ms(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }

    // MARK: التقويم والتذكيرات

    static func hex(_ color: CGColor?) -> JSONValue {
        guard let c = color?.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return .null }
        return .string(String(format: "#%02X%02X%02X", Int(max(0, min(1, c[0])) * 255), Int(max(0, min(1, c[1])) * 255), Int(max(0, min(1, c[2])) * 255)))
    }

    private static func calendar(days: Int) throws -> JSONValue {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw ScriptError(message: "not allowed yet") }
        let store = EKEventStore(), start = Calendar.current.startOfDay(for: Date())
        let found = store.events(matching: store.predicateForEvents(withStart: start, end: start.addingTimeInterval(Double(days) * 86400), calendars: nil))
        return .array(found.filter { $0.status != .canceled }.sorted { $0.startDate < $1.startDate }.prefix(60).map { event in
            ["id": .string(String((event.eventIdentifier ?? "").suffix(24)) + "\(Int(event.startDate.timeIntervalSince1970))"), "name": .string(String((event.title ?? L("موعد")).prefix(80))),
             "start": .number(ms(event.startDate)), "end": .number(ms(event.endDate)), "day": .bool(event.isAllDay),
             "place": .string(String((event.location ?? "").split(whereSeparator: \.isNewline).first ?? "").prefix(60).description), "calendar": .string(event.calendar.title), "color": hex(event.calendar.cgColor)]
        })
    }

    private static func reminders(limit: Int) async throws -> JSONValue {
        guard EKEventStore.authorizationStatus(for: .reminder) == .fullAccess else { throw ScriptError(message: "not allowed yet") }
        let store = EKEventStore()
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        let list: [JSONValue] = await withCheckedContinuation { done in
            store.fetchReminders(matching: predicate) { found in
                let sorted = (found ?? []).map { ($0, $0.dueDateComponents.flatMap { Calendar.current.date(from: $0) }) }
                    .sorted { ($0.1 ?? .distantFuture, $0.0.title ?? "") < ($1.1 ?? .distantFuture, $1.0.title ?? "") }
                done.resume(returning: sorted.prefix(limit).map { item, due in
                    ["name": .string(String((item.title ?? "").prefix(80))), "due": due.map { .number(ms($0)) } ?? .null, "timed": .bool(item.dueDateComponents?.hour != nil),
                     "important": .bool((1...4).contains(item.priority)), "list": .string(item.calendar?.title ?? ""), "color": hex(item.calendar?.cgColor)]
                })
            }
        }
        return .array(list)
    }

    @MainActor private static func battery() -> JSONValue {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = Double(UIDevice.current.batteryLevel), state = UIDevice.current.batteryState
        let disk = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        return ["level": level >= 0 ? .number((level * 100).rounded() / 100) : .null, "charging": .bool(state == .charging || state == .full), "lowPower": .bool(ProcessInfo.processInfo.isLowPowerModeEnabled),
                "freeGB": disk?.volumeAvailableCapacityForImportantUsage.map { .number((Double($0) / 1e8).rounded() / 10) } ?? .null,
                "totalGB": disk?.volumeTotalCapacity.map { .number((Double($0) / 1e9).rounded()) } ?? .null]
    }
}

// MARK: الصحة

/// يجمع اليوم وآخر 14 يوم من أفضل مصدر متوفر: Apple Health، ثم حساس الحركة، ثم القيم اللي يسجلها تطبيق الاختصارات.
enum HealthData {
    /// القيم اللي يقدر يسجلها اختصار، ونفسها حقول ‎today
    static let metrics = ["steps", "km", "kcal", "floors", "exercise", "heart", "resting", "hrv", "oxygen", "sleep", "weight", "water", "mindful"]
    /// تنجمع خلال اليوم. الباقي آخر قراءة
    static let sums: Set<String> = ["steps", "km", "kcal", "floors", "exercise", "water", "mindful", "sleep"]

    private static var cacheFile: URL { SharedStore.shared.root.appendingPathComponent("health.json") }
    private static var manualFile: URL { SharedStore.shared.root.appendingPathComponent("health-manual.json") }

    static func day(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static var manual: [String: [String: Double]] {
        (try? Data(contentsOf: manualFile)).flatMap { try? JSONDecoder().decode([String: [String: Double]].self, from: $0) } ?? [:]
    }

    static func record(_ metric: String, _ value: Double, date: Date = Date()) {
        guard metrics.contains(metric), value.isFinite, value >= 0 else { return }
        var all = manual
        all[day(date), default: [:]][metric] = value
        let old = day(date.addingTimeInterval(-20 * 86400))
        all = all.filter { $0.key > old }
        try? JSONEncoder().encode(all).write(to: manualFile, options: .atomic)
    }

    struct Day { var date: Date; var values: [String: Double] = [:] }
    struct Night { var from: Date; var to: Date; var deep = 0.0; var rem = 0.0; var core = 0.0; var awake = 0.0 }

    static func snapshot(_ settings: DeviceSettings, now: Date = Date()) async -> JSONValue {
        let start = Calendar.current.startOfDay(for: now)
        var days = (0..<14).reversed().compactMap { Calendar.current.date(byAdding: .day, value: -$0, to: start) }.map { Day(date: $0) }
        var hours = [Double](repeating: 0, count: 24), night: Night?
        var sources: Set<String> = []

        if !settings.healthBlocked, HKHealthStore.isHealthDataAvailable() {
            let found = await HealthKitReader().read(&days, &hours, now: now)
            if found.any { sources.insert("health") }
            night = found.night
        }
        if days[13].values["steps"] == nil {
            if await MotionReader().read(&days, &hours, now: now) { sources.insert("motion") }
        }
        let extra = manual
        for i in days.indices {
            for (metric, value) in extra[day(days[i].date)] ?? [:] where days[i].values[metric] == nil {
                days[i].values[metric] = value
                sources.insert("shortcuts")
            }
        }
        if sources.isEmpty {
            // الجهاز مقفول أو ما وصلنا شي: نعرض آخر قراءة إذا كانت من اليوم
            if let data = try? Data(contentsOf: cacheFile), let saved = JSONValue.parse(data), let at = saved["at"]?.doubleValue, at >= DeviceData.ms(start) { return saved }
        }
        let out = shape(days, hours, night, sources, settings, now: now)
        if !sources.isEmpty { try? out.data.write(to: cacheFile, options: .atomic) }
        return out
    }

    static func shape(_ days: [Day], _ hours: [Double], _ night: Night?, _ sources: Set<String>, _ settings: DeviceSettings, now: Date) -> JSONValue {
        var estimated = false
        let weight = days.reversed().compactMap { $0.values["weight"] }.first ?? settings.weight
        func values(_ day: Day) -> [String: JSONValue] {
            var v = day.values
            if v["kcal"] == nil, let km = v["km"] {
                // تقدير المشي الصافي: 0.57 سعرة لكل كيلو من الوزن في كل كيلومتر
                v["kcal"] = km * weight * 0.57
                estimated = true
            }
            return v.mapValues { .number(($0 * 100).rounded() / 100) }
        }
        let list: [JSONValue] = days.map { .object(values($0).merging(["at": .number(DeviceData.ms($0.date))]) { a, _ in a }) }
        var today = values(days.last ?? Day(date: now))
        // آخر قراءة معروفة لما اليوم ما فيه قياس
        for metric in metrics where !sums.contains(metric) && today[metric] == nil {
            if let last = days.reversed().compactMap({ $0.values[metric] }).first { today[metric] = .number((last * 100).rounded() / 100) }
        }
        return ["at": .number(DeviceData.ms(now)), "sources": .array(sources.sorted().map { .string($0) }), "estimatedKcal": .bool(estimated), "today": .object(today),
                "days": .array(list), "hours": .array(hours.map { .number($0.rounded()) }),
                "night": night.map { ["from": .number(DeviceData.ms($0.from)), "to": .number(DeviceData.ms($0.to)), "deep": .number($0.deep), "rem": .number($0.rem), "core": .number($0.core), "awake": .number($0.awake)] } ?? .null,
                "goals": ["steps": .number(Double(settings.stepGoal)), "kcal": .number(Double(settings.kcalGoal)), "sleep": .number(settings.sleepGoal)]]
    }
}

struct HealthKitReader {
    static let store = HKHealthStore()

    static let totals: [(String, HKQuantityTypeIdentifier, HKUnit)] = [
        ("steps", .stepCount, .count()), ("km", .distanceWalkingRunning, .meterUnit(with: .kilo)), ("kcal", .activeEnergyBurned, .kilocalorie()),
        ("floors", .flightsClimbed, .count()), ("exercise", .appleExerciseTime, .minute()), ("water", .dietaryWater, .liter())
    ]
    static let readings: [(String, HKQuantityTypeIdentifier, HKUnit)] = [
        ("heart", .heartRate, .count().unitDivided(by: .minute())), ("resting", .restingHeartRate, .count().unitDivided(by: .minute())),
        ("hrv", .heartRateVariabilitySDNN, .secondUnit(with: .milli)), ("oxygen", .oxygenSaturation, .percent()), ("weight", .bodyMass, .gramUnit(with: .kilo))
    ]
    static var types: Set<HKObjectType> {
        Set((totals + readings).map { HKQuantityType($0.1) as HKObjectType } + [HKCategoryType(.sleepAnalysis), HKCategoryType(.mindfulSession)])
    }

    func read(_ days: inout [HealthData.Day], _ hours: inout [Double], now: Date) async -> (any: Bool, night: HealthData.Night?) {
        guard let first = days.first?.date else { return (false, nil) }
        let start = Calendar.current.startOfDay(for: now), range = HKQuery.predicateForSamples(withStart: first, end: now)
        var any = false
        for (name, id, unit) in Self.totals {
            guard let all = try? await HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(id), predicate: range), options: .cumulativeSum, anchorDate: first,
                                                                             intervalComponents: DateComponents(day: 1)).result(for: Self.store) else { continue }
            for i in days.indices { if let sum = all.statistics(for: days[i].date)?.sumQuantity() { days[i].values[name] = sum.doubleValue(for: unit); any = true } }
        }
        for (name, id, unit) in Self.readings {
            guard let samples = try? await HKSampleQueryDescriptor(predicates: [.quantitySample(type: HKQuantityType(id), predicate: range)], sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
                                                                   limit: name == "heart" ? 1 : 40).result(for: Self.store) else { continue }
            for sample in samples.reversed() {
                guard let i = days.lastIndex(where: { $0.date <= sample.endDate }) else { continue }
                days[i].values[name] = sample.quantity.doubleValue(for: unit) * (name == "oxygen" ? 100 : 1)
                any = true
            }
        }
        if let all = try? await HKStatisticsCollectionQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: HKQuery.predicateForSamples(withStart: start, end: now)),
                                                                      options: .cumulativeSum, anchorDate: start, intervalComponents: DateComponents(hour: 1)).result(for: Self.store) {
            for s in all.statistics() { hours[min(Calendar.current.component(.hour, from: s.startDate), 23)] = s.sumQuantity()?.doubleValue(for: .count()) ?? 0 }
        }
        let sleep = (try? await HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: range)], sortDescriptors: [SortDescriptor(\.startDate)], limit: 3000).result(for: Self.store)) ?? []
        let night = Self.nights(sleep.map { (value: $0.value, from: $0.startDate, to: $0.endDate) }, &days)
        if !sleep.isEmpty { any = true }
        if let calm = try? await HKSampleQueryDescriptor(predicates: [.categorySample(type: HKCategoryType(.mindfulSession), predicate: range)], sortDescriptors: [SortDescriptor(\.startDate)], limit: 500).result(for: Self.store) {
            for s in calm { if let i = days.lastIndex(where: { $0.date <= s.startDate }) { days[i].values["mindful", default: 0] += s.endDate.timeIntervalSince(s.startDate) / 60 } }
        }
        return (any, night)
    }

    /// ساعات النوم لكل يوم صحيت فيه. الساعة والآيفون يسجلون نفس الليلة، فندمج الفترات المتداخلة وما نجمعها مرتين.
    static func nights(_ samples: [(value: Int, from: Date, to: Date)], _ days: inout [HealthData.Day]) -> HealthData.Night? {
        typealias V = HKCategoryValueSleepAnalysis
        let asleep = Set(V.allAsleepValues.map(\.rawValue))
        var last: HealthData.Night?
        for i in days.indices {
            // ليلة اليوم: من 6 مساء أمس إلى 6 مساء اليوم
            let to = days[i].date.addingTimeInterval(18 * 3600), from = to.addingTimeInterval(-86400)
            let mine = samples.filter { $0.to > from && $0.to <= to }
            let slept = merged(mine.filter { asleep.contains($0.value) }.map { ($0.from, $0.to) })
            let total = slept.reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 3600
            guard total > 0.3, let a = slept.first?.0, let b = slept.last?.1 else { continue }
            days[i].values["sleep"] = total
            func hours(_ value: V) -> Double { (merged(mine.filter { $0.value == value.rawValue }.map { ($0.from, $0.to) }).reduce(0) { $0 + $1.1.timeIntervalSince($1.0) } / 360).rounded() / 10 }
            last = HealthData.Night(from: a, to: b, deep: hours(.asleepDeep), rem: hours(.asleepREM), core: hours(.asleepCore), awake: hours(.awake))
        }
        return last
    }

    static func merged(_ list: [(Date, Date)]) -> [(Date, Date)] {
        list.sorted { $0.0 < $1.0 }.reduce(into: []) { out, item in
            if let end = out.last?.1, item.0 <= end { out[out.count - 1].1 = max(end, item.1) } else { out.append(item) }
        }
    }
}

/// حساس الحركة: خطوات ومسافة وأدوار لآخر 7 أيام. ما يحتاج صلاحية خاصة في التوقيع.
struct MotionReader {
    private static let pedometer = CMPedometer()
    static var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }

    static func query(_ from: Date, _ to: Date) async throws -> (steps: Double, km: Double?, floors: Double?)? {
        guard from < to else { return nil }
        return try await withCheckedThrowingContinuation { done in
            pedometer.queryPedometerData(from: from, to: to) { data, error in
                if let error { done.resume(throwing: error) } else {
                    done.resume(returning: data.map { ($0.numberOfSteps.doubleValue, $0.distance.map { $0.doubleValue / 1000 }, $0.floorsAscended?.doubleValue) })
                }
            }
        }
    }

    func read(_ days: inout [HealthData.Day], _ hours: inout [Double], now: Date) async -> Bool {
        guard Self.isAvailable, CMPedometer.authorizationStatus() == .authorized else { return false }
        var any = false
        for i in days.indices.suffix(7) {
            let end = min(Calendar.current.date(byAdding: .day, value: 1, to: days[i].date) ?? now, now)
            guard let found = try? await Self.query(days[i].date, end) else { continue }
            days[i].values["steps"] = found.steps
            if let km = found.km { days[i].values["km"] = km }
            if let floors = found.floors { days[i].values["floors"] = floors }
            any = true
        }
        let start = Calendar.current.startOfDay(for: now)
        for hour in 0...Calendar.current.component(.hour, from: now) {
            let from = start.addingTimeInterval(Double(hour) * 3600)
            if let found = try? await Self.query(from, min(from.addingTimeInterval(3600), now)) { hours[min(hour, 23)] = found.steps }
        }
        return any
    }
}

// MARK: الجسر مع السكربت

/// ‎device.health() وأخواتها داخل السكربت. متزامن ويشتغل داخل load فقط.
final class ScriptDevice: @unchecked Sendable {
    private let allowed: [String]
    private let open: Bool

    init(_ def: WidgetDefinition, open: Bool) { (allowed, self.open) = (def.device ?? [], open) }

    func call(_ name: String, _ args: String) -> String {
        func fail(_ message: String) -> String { JSONValue.object(["error": .string(message)]).text }
        guard open else { return fail("device is only available inside load(ctx)") }
        guard allowed.contains(name), let source = DeviceSource(rawValue: name) else { return fail("\(name) is not in the widget's device list") }
        let box = Box(), done = DispatchSemaphore(value: 0)
        let task = Task.detached {
            do { box.value = JSONValue.object(["data": try await DeviceData.read(source, JSONValue.parse(args) ?? [:])]).text } catch { box.value = fail(error.localizedDescription) }
            done.signal()
        }
        guard done.wait(timeout: .now() + 12) == .success else { task.cancel(); return fail("timed out") }
        return box.value
    }

    private final class Box: @unchecked Sendable { var value = "" }
}
