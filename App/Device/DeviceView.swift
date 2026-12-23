import SwiftUI

/// بيانات الآيفون اللي يقرأ منها الويدجت.
struct DeviceView: View {
    @State private var center = DeviceCenter.shared

    var body: some View {
        List {
            Section {
                ForEach(DeviceSource.allCases.filter(\.isPrivate)) { DeviceRow(source: $0) }
                if let problem = center.problem { Label(problem, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(.orange) }
            } footer: { Text(L("قراءة فقط وعلى جوالك. الويدجت اللي يستخدمها ما يقدر يرسلها لأي موقع. ولما تطلب من المساعد يصمم منها، يشوف الموديل عينة عشان يعرف شكلها.")) }
            if center.settings.isOn(.health) {
                Section {
                    NavigationLink { HealthView() } label: { Label(L("تفاصيل الصحة والأهداف"), systemImage: "heart.text.square") }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("بيانات الآيفون")).navigationBarTitleDisplayMode(.inline)
    }
}

struct DeviceRow: View {
    let source: DeviceSource
    @State private var center = DeviceCenter.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: source.symbol).foregroundStyle(source == .health ? .pink : .accentColor).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(source.title)
                Text(source == .location ? center.settings.place?.city ?? source.about : source.about).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if center.busy == source { ProgressView() } else {
                Toggle(source.title, isOn: Binding(get: { center.settings.isOn(source) }, set: { on in
                    if on { Task { await center.enable(source) } } else { center.disable(source) }
                })).labelsHidden()
            }
        }
        .padding(.vertical, 2)
    }
}

struct HealthView: View {
    @State private var center = DeviceCenter.shared

    private static let names: [(String, String, String)] = [
        ("steps", L("الخطوات"), ""), ("km", L("المسافة"), L("كم")), ("kcal", L("السعرات النشطة"), L("سعرة")), ("floors", L("الأدوار"), ""), ("exercise", L("التمرين"), L("دقيقة")), ("sleep", L("النوم"), L("ساعة")),
        ("heart", L("النبض"), L("بالدقيقة")), ("resting", L("نبض الراحة"), L("بالدقيقة")), ("oxygen", L("الأكسجين"), "%"), ("weight", L("الوزن"), L("كجم")), ("water", L("الماء"), L("لتر"))
    ]

    var body: some View {
        let today = center.health["today"], sources = center.health["sources"]?.arrayValue?.compactMap(\.stringValue) ?? []
        List {
            Section {
                ForEach(Self.names.filter { today?[$0.0]?.doubleValue != nil }, id: \.0) { key, title, unit in
                    LabeledContent(title, value: "\((today?[key]?.doubleValue ?? 0).formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en")))) \(unit)")
                }
                if sources.isEmpty { Text(L("ما وصلت قراءات للحين.")).foregroundStyle(.secondary) }
                Button(L("حدّث الآن")) { Task { await center.refresh(force: true) } }
            } header: { Text(L("اليوم")) } footer: { Text(explain(sources)) }

            Section {
                Stepper(L("هدف الخطوات: \(center.settings.stepGoal)"), value: bind(\.stepGoal), in: 1000...40000, step: 500)
                Stepper(L("هدف السعرات: \(center.settings.kcalGoal)"), value: bind(\.kcalGoal), in: 50...2000, step: 50)
                Stepper(L("هدف النوم: \(center.settings.sleepGoal.formatted(.number.locale(Locale(identifier: "en")))) ساعة"), value: bind(\.sleepGoal), in: 4...12, step: 0.5)
                Stepper(L("وزنك: \(Int(center.settings.weight)) كجم"), value: bind(\.weight), in: 30...200, step: 1)
            } header: { Text(L("الأهداف")) } footer: { Text(L("الوزن يستخدم لتقدير السعرات إذا ما وصلت من Apple Health.")) }

            if center.settings.healthBlocked {
                Section {
                    step(1, L("افتح تطبيق الاختصارات، ثم الأتمتة، وسوّ أتمتة لوقت محدد أو عند فتح تطبيق."))
                    step(2, L("أضف «البحث عن العينات الصحية» واختر النوع، مثل الطاقة النشطة، وتاريخ البدء اليوم."))
                    step(3, L("أضف «حساب الإحصائيات» واختر المجموع."))
                    step(4, L("أضف «سجّل قياس صحي» من MedoWidgy، واختر القياس وحط فيه النتيجة."))
                } header: { Text(L("السعرات والنوم والنبض من Apple Health")) } footer: { Text(L("كرر الخطوات 2 إلى 4 لكل قياس تبيه في نفس الأتمتة.")) }
            }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("الصحة")).navigationBarTitleDisplayMode(.inline)
        .task { await center.refresh() }
    }

    private func bind<T>(_ path: WritableKeyPath<DeviceSettings, T>) -> Binding<T> {
        Binding(get: { center.settings[keyPath: path] }, set: { value in center.change { $0[keyPath: path] = value } })
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) { Text("\(n)").font(.footnote.weight(.bold)).foregroundStyle(.tint); Text(text).font(.subheadline) }
    }

    private func explain(_ sources: [String]) -> String {
        var out = sources.contains("health") ? L("المصدر: Apple Health.") : sources.contains("motion") ? L("المصدر: حساس الحركة في الآيفون. يعطي الخطوات والمسافة والأدوار، والسعرات تقديرية.") : ""
        if center.settings.healthBlocked { out += L(" التوقيع الحالي ما يعطي صلاحية Apple Health، والطريقة البديلة مكتوبة تحت.") }
        else if sources.isEmpty { out = L("إذا رفضت الإذن، فعّله من تطبيق صحتي: صورتك، ثم التطبيقات، ثم MedoWidgy.") }
        return out + L(" الويدجت يتحدث كل ربع ساعة تقريباً حسب iOS، وفوراً إذا ضغطت زر التحديث فيه أو فتحت التطبيق.")
    }
}

/// حالة مصادر الآيفون اللي يحتاجها قالب، وزر التفعيل.
struct DeviceRows: View {
    let sources: [String]
    @State private var center = DeviceCenter.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(sources.compactMap(DeviceSource.init).filter(\.isPrivate)) { source in
                HStack(spacing: 12) {
                    Image(systemName: source.symbol).foregroundStyle(source == .health ? .pink : .accentColor).frame(width: 28)
                    Text(source.title).font(.subheadline.weight(.medium))
                    Spacer()
                    if center.busy == source { ProgressView() }
                    else if center.settings.isOn(source) { Label(L("مفعّل"), systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green) }
                    else { Button(L("فعّله")) { Task { await center.enable(source) } }.buttonStyle(.glass).font(.footnote) }
                }
            }
            if let problem = center.problem { Text(problem).font(.footnote).foregroundStyle(.orange) }
        }
    }
}
