import CoreText
import SwiftUI
import UIKit

/// عائلة خطوط بأوزانها. تنحفظ في الويدجت باسم ‎family:الاسم، ونختار الوزن الأقرب وقت الرسم.
struct FontFamily: Identifiable, Hashable, Sendable {
    struct Face: Hashable, Sendable { var name: String; var weight: Double }
    var id: String
    var title: String
    var arabic: Bool
    var latin: Bool
    var faces: [Face]
    var imported = false
}

enum FontCatalog {
    static let prefix = "family:"

    /// خطوط النظام بأشكالها. ما لها ملفات.
    static var system: [(id: String, title: String)] { [
        ("family:system", L("خط النظام")), ("family:rounded", L("النظام المدوّر")), ("family:serif", L("النظام الكلاسيكي")),
        ("family:condensed", L("النظام المضغوط")), ("family:mono", L("النظام الثابت"))
    ] }

    private static var titles: [String: String] { [
        "Thmanyah Sans": L("ثمانية سانس"), "Thmanyah Serif Display": L("ثمانية سيريف عناوين"), "Thmanyah Serif Text": L("ثمانية سيريف نصوص"),
        "Tajawal": L("تجوال"), "Cairo": L("القاهرة"), "Noto Kufi Arabic": L("نوتو كوفي"), "Noto Naskh Arabic": L("نوتو نسخ"), "Almarai": L("المراعي"),
        "IBM Plex Sans Arabic": L("بلكس عربي"), "Amiri": L("أميري"), "Lalezar": L("لاله زار"), "Rakkas": L("رقّاص"), "Aref Ruqaa": L("عارف رقعة"),
        "Geeza Pro": L("جيزة"), "Damascus": L("دمشق"), "Al Nile": L("النيل"), "Farah": L("فرح")
    ] }

    /// عائلات موجودة في كل آيفون
    private static let builtIn = ["Geeza Pro", "Damascus", "Al Nile", "Farah", "Avenir Next", "Futura", "Helvetica Neue", "Gill Sans", "Optima",
                                  "Didot", "Bodoni 72", "Baskerville", "Georgia", "Palatino", "Rockwell", "Copperplate", "American Typewriter",
                                  "DIN Alternate", "DIN Condensed", "Menlo", "Marker Felt", "Noteworthy", "Snell Roundhand", "Chalkboard SE"]

    static let bestArabic = ["thmanyah sans", "thmanyah serif display", "thmanyah serif text", "Tajawal", "Almarai", "IBM Plex Sans Arabic",
                             "Cairo", "Noto Kufi Arabic", "Noto Naskh Arabic", "Amiri", "Lalezar", "Aref Ruqaa"].map { prefix + $0 }
    static let bestLatin = ["thmanyah sans", "thmanyah serif display", "Poppins", "Bebas Neue", "Anton", "DM Serif Display",
                            "Futura", "Avenir Next", "Didot", "Georgia", "Righteous", "Menlo"].map { prefix + $0 }

    static var importedFolder: URL { SharedStore.shared.root.appendingPathComponent("fonts", isDirectory: true) }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [FontFamily]?

    /// كل العائلات المتوفرة على هذا الجهاز: المضمّنة، ثم المستوردة، ثم خطوط آبل.
    static var all: [FontFamily] {
        lock.lock()
        defer { lock.unlock() }
        if let cache { return cache }
        let list = scan()
        cache = list
        return list
    }

    static func refresh() {
        lock.lock()
        cache = nil
        lock.unlock()
    }

    private static func fontFiles(_ folder: URL?) -> [URL] {
        guard let folder else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { ["ttf", "otf"].contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func scan() -> [FontFamily] {
        var out = group(fontFiles(Bundle.main.resourceURL), imported: false)
        for family in group(fontFiles(importedFolder), imported: true) where !out.contains(where: { $0.id == family.id }) { out.append(family) }
        // ثمانية أول، ثم العربي
        out.sort { a, b in
            let x = rank(a), y = rank(b)
            return x == y ? a.title < b.title : x < y
        }
        for name in builtIn where !out.contains(where: { $0.id == prefix + name }) {
            let faces = UIFont.fontNames(forFamilyName: name).filter { !$0.lowercased().contains("italic") && !$0.lowercased().contains("oblique") }
                .compactMap { face in UIFont(name: face, size: 12).map { FontFamily.Face(name: face, weight: weight(of: $0.fontDescriptor)) } }
            guard let first = faces.first, let font = UIFont(name: first.name, size: 12) else { continue }
            out.append(FontFamily(id: prefix + name, title: titles[name] ?? name, arabic: has(font, "ع"), latin: has(font, "g"), faces: faces))
        }
        return out
    }

    private static func rank(_ family: FontFamily) -> Int {
        if family.id.lowercased().contains("thmanyah") { return 0 }
        return family.arabic ? 1 : 2
    }

    private static func group(_ files: [URL], imported: Bool) -> [FontFamily] {
        var out: [FontFamily] = []
        for file in files {
            CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
            guard let list = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] else { continue }
            for item in list {
                guard let name = CTFontDescriptorCopyAttribute(item, kCTFontNameAttribute) as? String,
                      !name.lowercased().contains("italic"), let font = UIFont(name: name, size: 12) else { continue }
                let family = familyName(font, face: name)
                let face = FontFamily.Face(name: name, weight: nameWeight(name) ?? weight(of: font.fontDescriptor))
                if let i = out.firstIndex(where: { $0.id == prefix + family }) {
                    if !out[i].faces.contains(where: { $0.name == name }) { out[i].faces.append(face) }
                } else {
                    out.append(FontFamily(id: prefix + family, title: arabicTitle(family), arabic: has(font, "ع"), latin: has(font, "g"),
                                          faces: [face], imported: imported))
                }
            }
        }
        return out
    }

    private static func arabicTitle(_ family: String) -> String {
        if let title = titles[family] { return title }
        let low = family.lowercased()
        guard low.contains("thmanyah") else { return family }
        return low.contains("display") ? L("ثمانية سيريف عناوين") : low.contains("text") ? L("ثمانية سيريف نصوص") : low.contains("serif") ? L("ثمانية سيريف") : L("ثمانية سانس")
    }

    /// بعض الملفات تسمي كل وزن كعائلة لحالها، مثل «Almarai ExtraBold». نشيل اسم الوزن من الآخر.
    private static func familyName(_ font: UIFont, face: String) -> String {
        var words = font.familyName.split(separator: " ").map(String.init)
        while words.count > 1, let last = words.last?.lowercased(), weightNames[last] != nil { words.removeLast() }
        return words.joined(separator: " ")
    }

    private static let weightNames: [String: Double] = [
        "thin": -0.6, "extralight": -0.6, "ultralight": -0.8, "light": -0.4, "regular": 0, "book": 0, "medium": 0.23,
        "semibold": 0.3, "demibold": 0.3, "bold": 0.4, "extrabold": 0.56, "heavy": 0.56, "black": 0.62
    ]

    private static func nameWeight(_ face: String) -> Double? {
        guard let tail = face.split(separator: "-").last?.lowercased() else { return nil }
        return weightNames[tail]
    }

    private static func weight(of descriptor: UIFontDescriptor) -> Double {
        let traits = descriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        return (traits?[.weight] as? NSNumber)?.doubleValue ?? 0
    }

    private static func has(_ font: UIFont, _ letter: String) -> Bool {
        var units = Array(letter.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        return CTFontGetGlyphsForCharacters(font as CTFont, &units, &glyphs, units.count)
    }

    static func family(_ id: String) -> FontFamily? { all.first { $0.id == id } }

    static func title(_ id: String) -> String {
        system.first { $0.id == id }?.title ?? family(id)?.title ?? id.replacingOccurrences(of: prefix, with: "")
    }

    static func exists(_ id: String) -> Bool { system.contains { $0.id == id } || family(id) != nil }

    /// اسم خط فيه وزنه، مثل Tajawal-Bold
    static func impliedWeight(_ face: String) -> String? {
        guard !face.hasPrefix(prefix), let value = nameWeight(face), value != 0 else { return nil }
        return value > 0.6 ? "black" : value > 0.5 ? "heavy" : value > 0.35 ? "bold" : value > 0.25 ? "semibold" : value > 0 ? "medium" : "light"
    }

    private static func number(_ weight: String?) -> Double {
        switch weight {
        case "ultraLight": return -0.8
        case "thin": return -0.6
        case "light": return -0.4
        case "medium": return 0.23
        case "semibold": return 0.3
        case "bold": return 0.4
        case "heavy": return 0.56
        case "black": return 0.62
        default: return 0
        }
    }

    static func font(_ id: String, size: Double, weight: String?) -> Font? {
        let value = NodeStyle.weight(weight.map { .string($0) })
        switch id {
        case "family:system": return .system(size: size, weight: value)
        case "family:rounded": return .system(size: size, weight: value, design: .rounded)
        case "family:serif": return .system(size: size, weight: value, design: .serif)
        case "family:mono": return .system(size: size, weight: value, design: .monospaced)
        case "family:condensed": return Font.system(size: size, weight: value).width(.condensed)
        default: break
        }
        guard let faces = family(id)?.faces else { return nil }
        let target = number(weight)
        guard let face = faces.min(by: { abs($0.weight - target) < abs($1.weight - target) }) else { return nil }
        return .custom(face.name, fixedSize: size)
    }

    // MARK: الاستيراد

    struct ImportError: LocalizedError { var errorDescription: String? { L("هذا الملف مو خط صالح. لازم يكون TTF أو OTF.") } }

    /// ينسخ الملف للمساحة المشتركة، فيشوفه التطبيق والويدجت.
    static func add(_ file: URL) throws {
        let access = file.startAccessingSecurityScopedResource()
        defer { if access { file.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: file)
        guard ["ttf", "otf"].contains(file.pathExtension.lowercased()), data.count < 12_000_000,
              CTFontManagerCreateFontDescriptorFromData(data as CFData) != nil else { throw ImportError() }
        try FileManager.default.createDirectory(at: importedFolder, withIntermediateDirectories: true)
        try data.write(to: importedFolder.appendingPathComponent(file.lastPathComponent), options: .atomic)
        refresh()
    }

    static func remove(_ family: FontFamily) {
        guard family.imported else { return }
        for file in fontFiles(importedFolder) {
            guard let list = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor] else { continue }
            let names = list.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
            if names.contains(where: { name in family.faces.contains { $0.name == name } }) {
                CTFontManagerUnregisterFontsForURL(file as CFURL, .process, nil)
                try? FileManager.default.removeItem(at: file)
            }
        }
        refresh()
    }
}
