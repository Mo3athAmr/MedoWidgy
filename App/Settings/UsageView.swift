import Charts
import SafariServices
import SwiftUI

/// كم صرف التطبيق من التوكن والفلوس، لكل مزود وموديل.
struct UsageView: View {
    @State private var ledger = UsageLedger.shared
    @State private var range: Int? = 30
    @State private var loading = false
    @State private var clearing = false

    var body: some View {
        let lines = ledger.since(range)
        let paid = lines.filter { !$0.plan }, plan = lines.filter(\.plan)
        List {
            Section {
                Picker(L("المدة"), selection: $range) {
                    Text(L("اليوم")).tag(Int?.some(1))
                    Text(L("7 أيام")).tag(Int?.some(7))
                    Text(L("30 يوم")).tag(Int?.some(30))
                    Text(L("الكل")).tag(Int?.none)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if lines.isEmpty {
                ContentUnavailableView(L("ما فيه استهلاك"), systemImage: "chart.bar", description: Text(L("كل طلب من الحين ينحسب هنا.")))
                    .listRowBackground(Color.clear)
            } else {
                Section { summary(lines, paid) }
                if (range ?? 30) > 1 { Section(L("حسب اليوم")) { days(lines) } }
                if !paid.isEmpty { group(L("مفاتيح API"), paid) }
                if !plan.isEmpty { group(L("باقة ChatGPT"), plan) }
                Section {
                    Button(L("صفّر العداد"), role: .destructive) { clearing = true }
                } footer: {
                    Text(L("يعد طلبات MedoWidgy فقط ومن هذي النسخة وطالع. التكلفة من المزود إذا رجعها، وإلا محسوبة من الأسعار المعلنة في models.dev، فالفاتورة الأدق عند المزود. الطلب اللي ينقطع بنصه ما ينحسب هنا."))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("الاستهلاك والتكلفة")).navigationBarTitleDisplayMode(.inline)
        .task { loading = true; await ledger.loadPrices(); loading = false }
        .refreshable { await ledger.loadPrices() }
        .confirmationDialog(L("ينمسح العداد من جوالك فقط."), isPresented: $clearing, titleVisibility: .visible) { Button(L("صفّر"), role: .destructive) { ledger.clear() } }
    }

    private func summary(_ lines: [UsageLine], _ paid: [UsageLine]) -> some View {
        let all = UsageLedger.merged(lines), costs = UsageLedger.byModel(paid).map(ledger.cost)
        return VStack(alignment: .leading, spacing: 18) {
            if !paid.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.money(costs.compactMap { $0 }.reduce(0, +))).font(.system(size: 44, weight: .bold, design: .rounded)).minimumScaleFactor(0.6).lineLimit(1)
                    Text(costs.contains { $0 == nil } ? (loading ? L("يجيب الأسعار") : L("تكلفة مفاتيح API، بدون موديلات سعرها غير معلن")) : L("تكلفة مفاتيح API")).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 14) {
                GridRow { number(L("المجموع"), all.total); number(L("الداخل"), all.input) }
                GridRow { number(L("الخارج"), all.output); number(L("من الكاش"), all.cached, note: all.input > 0 ? L("\(Int((Double(all.cached) / Double(all.input) * 100).rounded()))% من الداخل") : nil) }
            }
        }
        .padding(.vertical, 6)
    }

    private func number(_ title: String, _ value: Int, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Text(Self.tokens(value)).font(.title3.weight(.semibold)).monospacedDigit()
            if let note { Text(note).font(.caption).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func days(_ lines: [UsageLine]) -> some View {
        let format = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        let points = Dictionary(grouping: lines, by: \.day).compactMap { day, group -> (date: Date, line: UsageLine)? in
            (try? format.parse(day)).map { (date: $0, line: UsageLedger.merged(group)) }
        }.sorted { $0.date < $1.date }
        return Chart(points, id: \.date) { point in
            BarMark(x: .value(L("اليوم"), point.date, unit: .day), y: .value(L("جديد"), point.line.total - point.line.cached)).foregroundStyle(by: .value(L("النوع"), L("جديد")))
            BarMark(x: .value(L("اليوم"), point.date, unit: .day), y: .value(L("من الكاش"), point.line.cached)).foregroundStyle(by: .value(L("النوع"), L("من الكاش")))
        }
        .chartForegroundStyleScale([L("جديد"): Color.accentColor, L("من الكاش"): Color.accentColor.opacity(0.35)])
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 6)) { _ in AxisValueLabel(format: .dateTime.day().month(.defaultDigits).locale(Locale(identifier: "en_GB"))) } }
        .chartYAxis { AxisMarks { value in AxisGridLine(); AxisValueLabel { if let n = value.as(Double.self) { Text(Self.tokens(Int(n))) } } } }
        .frame(height: 170).padding(.vertical, 8)
    }

    private func group(_ title: String, _ lines: [UsageLine]) -> some View {
        Section(title) {
            ForEach(UsageLedger.byModel(lines)) { line in
                HStack(alignment: .top, spacing: 12) {
                    Logo(slug: LogoStore.ai(host: line.host) ?? LogoStore.ai(model: line.model), name: line.host, side: 26).padding(.top, 2)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(line.model).font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 8)
                            Text(line.plan ? L("ضمن الباقة") : ledger.cost(line).map(Self.money) ?? L("السعر غير معلن")).font(.subheadline).foregroundStyle(line.plan ? .secondary : .primary)
                        }
                        Text(L("داخل \(Self.tokens(line.input))، منها كاش \(Self.tokens(line.cached))")).font(.footnote).foregroundStyle(.secondary)
                        Text(L("خارج \(Self.tokens(line.output))، عدد الطلبات \(line.requests)")).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    static func tokens(_ n: Int) -> String {
        switch n {
        case ..<1000: return "\(n)"
        case ..<1_000_000: return L("\((Double(n) / 1000).formatted(.number.precision(.fractionLength(n < 100_000 ? 1 : 0)).locale(Locale(identifier: "en")))) ألف")
        default: return L("\((Double(n) / 1_000_000).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en")))) مليون")
        }
    }

    static func money(_ value: Double) -> String {
        value > 0 && value < 0.01 ? L("أقل من 0.01$") : String(format: "%.2f$", value)
    }
}

/// صفحة OpenAI الرسمية للباقي من الباقة ووقت رجوعه. ما فيه طريقة رسمية يقرأ التطبيق الرقم بنفسه.
struct PlanUsageButton: View {
    @State private var open = false
    var body: some View {
        Button { open = true } label: { Label(L("كم باقي من باقتي"), systemImage: "gauge.with.needle") }
            .fullScreenCover(isPresented: $open) { SafariPage(url: PlanLimit.page).ignoresSafeArea() }
    }
}

struct PlanUsageRow: View {
    @State private var limit = PlanLimit.shared
    @State private var ledger = UsageLedger.shared

    var body: some View {
        PlanUsageButton()
        if let date = limit.hitAt {
            Label(L("وصلت الحد \(date.formatted(.relative(presentation: .named)))"), systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange)
        }
        let today = UsageLedger.merged(ledger.since(1).filter(\.plan)), week = UsageLedger.merged(ledger.since(7).filter(\.plan))
        if week.requests > 0 {
            LabeledContent(L("صرف MedoWidgy اليوم"), value: UsageView.tokens(today.total))
            LabeledContent(L("آخر 7 أيام"), value: UsageView.tokens(week.total))
        }
    }
}

struct SafariPage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

/// اختيار الموديل. البحث يظهر إذا كانوا أكثر من عشرة.
struct ModelPickerView: View {
    @State private var settings = AppSettings.shared
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    /// كل كلمة لازم تكون موجودة، فـ «opus 5» يلقى claude-opus-5-6
    static func filter(_ models: [ModelInfo], _ query: String) -> [ModelInfo] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace)
        return words.isEmpty ? models : models.filter { model in
            let text = (model.name + " " + model.id).lowercased()
            return words.allSatisfy { text.contains($0) }
        }
    }

    var body: some View {
        let list = Self.filter(settings.models, query)
        List {
            if query.isEmpty, !settings.models.contains(where: { $0.id == settings.provider.model }), !settings.provider.model.isEmpty {
                Section { row(ModelInfo(id: settings.provider.model, name: settings.provider.model)) }
            }
            Section { ForEach(list) { row($0) } } header: { if settings.models.count > 10 { Text(L("العدد: \(list.count)")) } }
            if list.isEmpty { ContentUnavailableView.search(text: query).listRowBackground(Color.clear) }
        }
        .scrollContentBackground(.hidden)
        .background { Backdrop() }
        .navigationTitle(L("الموديل")).navigationBarTitleDisplayMode(.inline)
        .modifier(SearchIf(on: settings.models.count > 10, text: $query, prompt: L("ابحث باسم الموديل أو الشركة")))
    }

    private func row(_ model: ModelInfo) -> some View {
        Button { settings.choose(model.id); dismiss() } label: {
            HStack(spacing: 12) {
                Logo(slug: LogoStore.ai(model: model.id) ?? LogoStore.ai(host: settings.provider.host), name: model.name, side: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name).lineLimit(1)
                    if model.name != model.id { Text(model.id).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer()
                if model.id == settings.provider.model { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

struct SearchIf: ViewModifier {
    let on: Bool
    @Binding var text: String
    let prompt: String
    func body(content: Content) -> some View {
        if on { content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt).autocorrectionDisabled().textInputAutocapitalization(.never) } else { content }
    }
}
