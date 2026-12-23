import CoreGraphics
import Foundation

/// من التعريف إلى شجرة جاهزة للرسم. نفس الكود يشتغل في التطبيق (المعاينة) وفي الويدجت الحقيقي.
enum WidgetPipeline {
    struct Options {
        var now = Date()
        var forceLoad = false
        var state: JSONValue?
        var dataOverride: JSONValue?
        var useCache = true
        var single = false
        /// بيانات توضيحية من sample() بدل الشبكة، لمعرض القوالب فقط
        var sample = false
        var optionValues: [String: JSONValue]?
        /// الشجرة كما طلعت من السكربت، بدون تعديلات المستخدم (لشاشة التعديل والمقارنة)
        var raw = false
        /// متابعة سريعة لحدث شغال الآن: السكربت يجيب الشي المتغير بس
        var live = false
    }

    struct LoadResult {
        var data: JSONValue
        var error: String?
        var logs: [String]
        var updatedAt: Date?
    }

    static func context(_ def: WidgetDefinition, key: SizeKey?, size: CGSize, now: Date,
                        state: JSONValue, data: JSONValue, error: String?, updatedAt: Date?,
                        options: Options = Options()) -> JSONValue {
        var values = Dictionary((def.options ?? []).map { ($0.key, $0.default) }, uniquingKeysWith: { $1 })
        values.merge(options.optionValues ?? SharedStore.shared.optionValues(def.id)) { $1 }
        var ctx: [String: JSONValue] = [
            "now": .number((now.timeIntervalSince1970 * 1000).rounded()),
            "state": state,
            "data": data,
            "error": error.map { .string($0) } ?? .null,
            "updatedAt": updatedAt.map { .number(($0.timeIntervalSince1970 * 1000).rounded()) } ?? .null,
            "options": .object(values),
            "sample": .bool(options.sample),
            "live": .bool(options.live),
            "locale": .string(def.isEnglish ? "en" : "ar"),
            "timeZone": .string(TimeZone.current.identifier)
        ]
        if let key {
            ctx["family"] = .string(key.rawValue)
            ctx["width"] = .number(size.width)
            ctx["height"] = .number(size.height)
        }
        return .object(ctx)
    }

    static func load(_ def: WidgetDefinition, options: Options) async -> LoadResult {
        if let data = options.dataOverride { return LoadResult(data: data, error: nil, logs: [], updatedAt: options.now) }
        let store = SharedStore.shared
        let state = options.state ?? store.state(def.id)
        let cached = options.useCache && !options.sample ? store.cache(def.id) : nil
        // عدة نسخ من نفس الويدجت تتحدث مع بعض: نكتفي بطلب واحد
        let freshFor = min(Double(def.refreshMinutes) * 60 * 0.8, 600)
        if !options.forceLoad, let cached, Date().timeIntervalSince(cached.date) < freshFor {
            return LoadResult(data: cached.data, error: nil, logs: [], updatedAt: cached.date)
        }
        do {
            let ctx = context(def, key: nil, size: .zero, now: options.now, state: state,
                              data: cached?.data ?? .null, error: nil, updatedAt: nil, options: options)
            let out = try await ScriptEngine.run(def, call: options.sample ? .sample : .load, contexts: [ctx], timeout: def.usesServices ? 45 : 25)
            let data = out.results.first ?? .null
            let result = LoadResult(data: data, error: nil, logs: out.logs, updatedAt: Date())
            if options.useCache && !options.sample {
                store.setCache(def.id, data)
                await Alerts.check(def, before: cached?.data ?? .null, loaded: result)
            }
            return result
        } catch {
            // فشل التحديث: نعرض آخر بيانات محفوظة بدل ويدجت فاضي
            let result = LoadResult(data: cached?.data ?? .null, error: error.localizedDescription, logs: [],
                              updatedAt: cached.flatMap { $0.date == .distantPast ? nil : $0.date })
            if options.useCache && !options.sample { await Alerts.check(def, before: result.data, loaded: result) }
            return result
        }
    }

    static func render(_ def: WidgetDefinition, key: SizeKey, size: CGSize, loaded: LoadResult,
                       options: Options) async throws -> (frames: [RenderedWidget], logs: [String]) {
        let state = options.state ?? SharedStore.shared.state(def.id)
        var dates = [options.now]
        if !options.single, def.stepMinutes > 0 {
            let count = min(max(def.refreshMinutes / def.stepMinutes, 1), 12)
            dates = (0..<count).map { options.now.addingTimeInterval(Double($0 * def.stepMinutes) * 60) }
        }
        let contexts = dates.map {
            context(def, key: key, size: size, now: $0, state: state,
                    data: loaded.data, error: loaded.error, updatedAt: loaded.updatedAt, options: options)
        }
        let out = try await ScriptEngine.run(def, call: .render, contexts: contexts, timeout: 10)
        let urls = ImageStore.urls(in: .array(out.results))
        let images = urls.isEmpty ? [:] : await ImageStore.load(urls, hosts: def.openHosts)
        let trees = def.isEnglish ? out.results.map(leftToRight) : out.results
        let frames = zip(dates, trees).map { RenderedWidget(date: $0, tree: options.raw ? $1 : WidgetEdits.apply(def.edits, to: $1, size: key), images: images) }
        return (frames, out.logs)
    }

    /// الويدجت الإنجليزي من اليسار، إلا إذا السكربت حدد اتجاه بنفسه.
    static func leftToRight(_ tree: JSONValue) -> JSONValue {
        guard tree.objectValue != nil, tree["dir"] == nil else { return tree }
        var tree = tree
        tree["dir"] = "ltr"
        return tree
    }

    /// أحداث النشاط الحي القريبة، الأقرب أولاً. فارغة إذا ما فيه شي أو السكربت ما يدعمه.
    static func live(_ def: WidgetDefinition, loaded: LoadResult, options: Options, now: Date) async -> [LivePlan] {
        let state = options.state ?? SharedStore.shared.state(def.id)
        let ctx = context(def, key: .live, size: .zero, now: now, state: state, data: loaded.data, error: loaded.error,
                          updatedAt: loaded.updatedAt, options: options)
        guard let out = try? await ScriptEngine.run(def, call: .live, contexts: [ctx], timeout: 8).results.first else { return [] }
        let list = out.arrayValue ?? (out.objectValue == nil ? [] : [out])
        return list.compactMap { value in
            var tree = value
            if def.isEnglish {
                for part in ["compactLeading", "compactTrailing", "minimal"] { if let node = tree[part] { tree[part] = leftToRight(node) } }
                if let parts = tree["expanded"]?.objectValue { tree["expanded"] = .object(parts.mapValues(leftToRight)) }
            }
            if let edits = def.edits {
                if let colors = edits.colors { tree = TreeColors.replace(in: tree, colors) }
                if let font = edits.font { tree = TreeFonts.replace(in: tree, font) }
            }
            return LivePlan(tree)
        }.sorted { $0.start < $1.start }
    }

    /// ضغط زر داخل الويدجت.
    static func perform(widgetID: String, action: String, payload: String) async {
        let store = SharedStore.shared
        if action == "refresh" { store.expireCache(widgetID); return }
        guard let def = store.widget(widgetID) else { return }
        var ctx = context(def, key: nil, size: .zero, now: Date(), state: store.state(widgetID),
                          data: store.cache(widgetID)?.data ?? .null, error: nil, updatedAt: nil)
        ctx["action"] = ["name": .string(action), "payload": JSONValue.parse(payload) ?? .null]
        do {
            let out = try await ScriptEngine.run(def, call: .action, contexts: [ctx], timeout: 8)
            if let next = out.results.first, next.objectValue != nil {
                store.setState(widgetID, next)
                // تنبيه على حالة الويدجت، مثل اكتمال هدف الماء
                let data = store.cache(widgetID)?.data ?? .null
                await Alerts.check(def, before: data, loaded: LoadResult(data: data, error: nil, logs: [], updatedAt: nil))
            }
        } catch {
            store.recordError(widgetID, error.localizedDescription)
        }
    }
}
