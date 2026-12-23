import Foundation
import Observation

/// ملف User-Preferences.md: ذوق المستخدم. يقرأه الوكيل مع كل طلب، ويحدّثه لما يذكر المستخدم تفضيل دائم.
@Observable @MainActor
final class Preferences {
    static let shared = Preferences()

    enum Section: String, CaseIterable, Identifiable {
        case likes, avoid, style, notes
        var id: String { rawValue }
        var title: String { L(raw: arabic) }
        fileprivate var arabic: String {
            switch self {
            case .likes: return "أفضّل"
            case .avoid: return "لا تستخدم أبداً"
            case .style: return "الخطوط والأسلوب"
            case .notes: return "عني"
            }
        }
        var example: String {
            switch self {
            case .likes: return L("مثال: الأخضر الغامق والبيج")
            case .avoid: return L("مثال: اللون الأصفر")
            case .style: return L("مثال: خط كوفي، وأرقام كبيرة")
            case .notes: return L("مثال: أشجع النصر، وأسكن الرياض")
            }
        }
    }

    private(set) var items: [Section: [String]]
    let file: URL

    init(file: URL = SharedStore.shared.root.appendingPathComponent("User-Preferences.md")) {
        self.file = file
        items = Self.parse((try? String(contentsOf: file, encoding: .utf8)) ?? "")
    }

    var isEmpty: Bool { items.values.allSatisfy(\.isEmpty) }

    var markdown: String {
        L("# تفضيلات المستخدم\n") + Section.allCases.map { section in
            "\n## \(section.title)\n" + (items[section] ?? []).map { "- \($0)\n" }.joined()
        }.joined()
    }

    static func parse(_ text: String) -> [Section: [String]] {
        var out: [Section: [String]] = [:]
        var current: Section?
        for line in text.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("## ") { current = Section.allCases.first { [$0.arabic, Lang.table[$0.arabic] ?? ""].contains(String(line.dropFirst(3))) } }
            else if line.hasPrefix("- "), let current { out[current, default: []].append(String(line.dropFirst(2))) }
        }
        return out
    }

    @discardableResult
    func add(_ text: String, to section: Section) -> Bool {
        let clean = String(text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces).prefix(200))
        guard !clean.isEmpty, !(items[section] ?? []).contains(clean), items.values.flatMap({ $0 }).count < 60 else { return false }
        items[section, default: []].append(clean)
        save()
        return true
    }

    @discardableResult
    func remove(_ text: String) -> Bool {
        var found = false
        for section in Section.allCases {
            let before = items[section] ?? []
            items[section] = before.filter { $0 != text }
            if before.count != items[section]?.count { found = true }
        }
        if found { save() }
        return found
    }

    private func save() { try? markdown.write(to: file, atomically: true, encoding: .utf8) }
}
