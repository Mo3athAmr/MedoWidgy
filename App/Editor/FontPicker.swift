import SwiftUI
import UniformTypeIdentifiers

/// كل خط مكتوب بنفسه، والمعاينة فوق تتغير أول ما تضغطه.
struct FontPicker: View {
    let selected: String?
    /// اسم الخيار الأول: الخط اللي اختاره التصميم نفسه
    var original = L("خط التصميم")
    let choose: (String?) -> Void

    @State private var kind = Kind.arabic
    @State private var importing = false
    @State private var problem: String?
    @State private var tick = 0
    @State private var showAll = false

    enum Kind: String, CaseIterable, Identifiable {
        case arabic = "عربي", latin = "إنجليزي", system = "النظام"
        var id: String { rawValue }
    }

    private var families: [(id: String, title: String)] {
        _ = tick
        switch kind {
        case .system: return FontCatalog.system
        case .arabic: return FontCatalog.all.filter(\.arabic).map { ($0.id, $0.title) }
        case .latin: return FontCatalog.all.filter(\.latin).map { ($0.id, $0.title) }
        }
    }

    /// أفضل 12 لكل لغة. المستورد والخط المختار الآن يظهرون دائماً.
    private var shown: [(id: String, title: String)] {
        let all = families
        guard kind != .system, !showAll else { return all }
        let best = kind == .arabic ? FontCatalog.bestArabic : FontCatalog.bestLatin
        let imported = Set(FontCatalog.all.filter(\.imported).map(\.id))
        let top = best.compactMap { id in all.first { $0.id == id } }
        let extra = all.filter { item in !best.contains(item.id) && (item.id == selected || imported.contains(item.id)) }
        return top + extra
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker(L("اللغة"), selection: $kind) { ForEach(Kind.allCases) { Text(L(raw: $0.rawValue)).tag($0) } }.pickerStyle(.segmented)
                Button(L("استورد خط"), systemImage: "plus") { importing = true }.labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                cell(nil, original)
                ForEach(shown, id: \.id) { cell($0.id, $0.title) }
            }
            let rest = families.count - shown.count
            if rest > 0 || (showAll && kind != .system) {
                Button { withAnimation(.snappy) { showAll.toggle() } } label: {
                    Label(showAll ? L("أقل") : L("المزيد (\(rest))"), systemImage: showAll ? "chevron.up" : "chevron.down").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).font(.subheadline)
            }
            if kind == .latin { Text(L("الخط الإنجليزي بدون حروف عربية يغيّر الأرقام والكلمات الإنجليزية فقط.")).font(.caption).foregroundStyle(.secondary) }
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.font], allowsMultipleSelection: true) { result in
            problem = nil
            guard let files = try? result.get() else { return }
            for file in files {
                do { try FontCatalog.add(file) } catch { problem = error.localizedDescription }
            }
            tick += 1
        }
    }

    private func cell(_ id: String?, _ title: String) -> some View {
        let on = selected == id
        let sample = kind == .arabic ? L("ويدجت 25") : "Widget 25"
        let font: Font = id.flatMap { FontCatalog.font($0, size: 21, weight: "bold") } ?? .system(size: 21, weight: .bold)
        return Button { choose(id) } label: {
            VStack(spacing: 3) {
                Text(sample).font(font).lineLimit(1).minimumScaleFactor(0.6).frame(height: 30)
                Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9).padding(.horizontal, 8)
            .background(on ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05), in: .rect(cornerRadius: 14))
            .overlay { if on { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, lineWidth: 1.5) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
