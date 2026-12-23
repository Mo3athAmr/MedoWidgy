import Foundation

/// ويدجت في ملف واحد ‎.widgety يرسله المستخدم لغيره. بدون مفاتيح ولا بيانات محفوظة.
struct WidgetPackage: Codable, Identifiable {
    var format = "widgety"
    var version = 1
    var widget: WidgetDefinition

    var id: String { widget.id }

    struct Failure: LocalizedError { var errorDescription: String? { L("هذا الملف مو ويدجت من MedoWidgy، أو انخرب وقت النقل.") } }

    init(_ def: WidgetDefinition) { widget = def }

    /// يكتب ملف مؤقت جاهز للمشاركة.
    static func file(_ def: WidgetDefinition) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = def.name.filter { $0.isLetter || $0.isNumber || $0 == " " }.trimmingCharacters(in: .whitespaces)
        let url = folder.appendingPathComponent((name.isEmpty ? L("ويدجت") : name) + ".widgety")
        guard let data = try? JSONEncoder().encode(WidgetPackage(def)), (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    static func read(_ url: URL) throws -> WidgetPackage {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { throw Failure() }
        return try read(data)
    }

    /// الملف جاي من شخص ثاني: ناخذ منه المعروف فقط، ونعطيه معرّف جديد عشان ما يستبدل ويدجت عندك.
    static func read(_ data: Data) throws -> WidgetPackage {
        guard data.count < 2_000_000, var package = try? JSONDecoder().decode(WidgetPackage.self, from: data),
              package.format == "widgety", package.widget.script.contains("render"), !package.widget.sizes.isEmpty else { throw Failure() }
        var def = package.widget
        def.id = WidgetDefinition.newID()
        def.name = String(def.name.prefix(60))
        def.summary = String(def.summary.prefix(160))
        def.hosts = def.hosts.map { $0.lowercased() }.filter { $0.contains(".") && !$0.contains("/") }
        def.services = def.services?.map { $0.lowercased() }.filter { !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" } }
        def.device = def.device?.filter { DeviceSource(rawValue: $0) != nil }
        def.refreshMinutes = max(def.refreshMinutes, 15)
        def.stepMinutes = max(def.stepMinutes, 0)
        def.updatedAt = Date()
        package.widget = def
        return package
    }
}
