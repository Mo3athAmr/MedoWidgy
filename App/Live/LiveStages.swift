import SwiftUI

// MARK: المراحل

/// مرحلة وحدة من حياة النشاط الحي ببيانات تجريبية: قبل، أثناء، نهاية.
struct LiveStage: Identifiable, @unchecked Sendable {
    var id: Int
    var name: String
    var lock: JSONValue
    var island: JSONValue?
    var images: ImageMap
    var title: String
    var line: String
}

extension WidgetPipeline {
    /// true إذا السكربت كتب مراحله بنفسه
    static func hasScenes(_ def: WidgetDefinition) -> Bool { def.script.contains("function scenes(") }

    /// يمشّي النشاط الحي بكل مراحله الآن. إذا السكربت ما فيه scenes نعرض وضعه الحالي وشكله بعد النهاية.
    static func stages(_ def: WidgetDefinition, sample: Bool = false, values: [String: JSONValue]? = nil) async throws -> [LiveStage] {
        let now = Date()
        var options = Options(now: now, useCache: !sample, single: true, sample: sample, optionValues: sample ? values ?? [:] : values)
        let loaded = await load(def, options: options)
        let state = options.state ?? (sample ? [:] : SharedStore.shared.state(def.id))
        let ctx = context(def, key: .live, size: .zero, now: now, state: state, data: loaded.data, error: nil, updatedAt: loaded.updatedAt, options: options)
        let written = hasScenes(def) ? try await ScriptEngine.run(def, call: .scenes, contexts: [ctx], timeout: 8).results.first?.arrayValue ?? [] : []
        if written.isEmpty {
            let plan = await live(def, loaded: loaded, options: options, now: now).first
            var out = [try await stage(0, plan == nil ? L("الشكل الحالي") : L("الحدث الجاي"), def, loaded, options, at: now)]
            if let plan, plan.hasAfter, plan.end > now {
                options.now = plan.end.addingTimeInterval(1)
                out.append(try await stage(1, L("بعد النهاية"), def, loaded, options, at: options.now))
            }
            return out
        }
        // المراحل بيانات حقيقية الشكل، مو مثال المعرض
        options.sample = false
        let base = (options.optionValues ?? (sample ? [:] : SharedStore.shared.optionValues(def.id)))
        var out: [LiveStage] = []
        for (n, item) in written.prefix(6).enumerated() {
            var one = options
            one.state = item["state"] ?? state
            one.optionValues = base.merging(item["options"]?.objectValue ?? [:]) { $1 }
            var data = loaded
            data.error = nil
            if let own = item.objectValue?["data"] { data.data = own }
            out.append(try await stage(n, item["name"]?.stringValue ?? L("مرحلة \(n + 1)"), def, data, one, at: now))
        }
        return out
    }

    private static func stage(_ n: Int, _ name: String, _ def: WidgetDefinition, _ loaded: LoadResult, _ options: Options, at date: Date) async throws -> LiveStage {
        let size = await PreviewRenderer.size(.live)
        guard let frame = try await render(def, key: .live, size: size, loaded: loaded, options: options).frames.first else { throw ScriptError(message: L("render() رجعت فاضية")) }
        let plan = await live(def, loaded: loaded, options: options, now: date).first
        var images = frame.images
        if let plan { images.merge(await ImageStore.load(ImageStore.urls(in: plan.island), hosts: def.openHosts)) { $1 } }
        return LiveStage(id: n, name: name, lock: frame.tree, island: plan?.island, images: images, title: plan?.title ?? def.name, line: plan?.line ?? "")
    }
}

