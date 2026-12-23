import SwiftUI

/// عنصر واحد كما يظهر في قائمة الطبقات.
struct ElementInfo: Identifiable, Hashable {
    var id: String
    var title: String
    var symbol: String
    var depth: Int
    var isGroup: Bool
    /// مجموعة تنمسك كقطعة وحدة، مثل زر فيه رسمة
    var isButton: Bool
    var isText: Bool
    /// قطعة مفردة من رسمة، تظهر في التعديل الكامل فقط
    var isPiece: Bool
    var color: String?
    /// النص ثابت في التصميم فينفع يتعدل. الأرقام والبيانات الحية لا.
    var editableText: String?
    var parents: [String]
}

struct EditGuide: Hashable {
    var vertical: Bool
    var position: CGFloat
    var from: CGFloat
    var to: CGFloat
}

@Observable @MainActor
final class EditorModel {
    let definition: WidgetDefinition
    /// قيم إعدادات القالب، ومعها ‎sample عشان تظهر بيانات المثال
    private let sample: Bool
    private let optionValues: [String: JSONValue]?

    private(set) var frames: [SizeKey: RenderedWidget] = [:]
    private(set) var problem: String?
    private(set) var edits: WidgetEdits
    var size: SizeKey { didSet { if size != oldValue { selection = nil; guides = [] } } }
    var selection: String?
    /// مكان كل عنصر الآن بنقاط الويدجت
    var rects: [String: CGRect] = [:]
    private(set) var guides: [EditGuide] = []
    private(set) var snaps = 0

    private var past: [WidgetEdits] = []
    private var future: [WidgetEdits] = []
    private var lastTag: String?
    private var lastTime = Date.distantPast

    private var dragStart: (edit: ElementEdit, rect: CGRect)?
    private var before: WidgetEdits?

    init(_ def: WidgetDefinition, sample: Bool = false, optionValues: [String: JSONValue]? = nil, size: SizeKey? = nil) {
        definition = def
        self.sample = sample
        self.optionValues = optionValues
        edits = def.edits ?? WidgetEdits()
        self.size = size.flatMap { def.sizes.contains($0) ? $0 : nil } ?? def.sizes.first ?? .small
    }

    var bounds: CGSize { PreviewRenderer.size(size) }
    /// هامش الأمان: النص المهم يبقى داخله
    var margin: CGFloat { size.isAccessory ? 2 : 12 }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var hasChanges: Bool { edits.cleaned != definition.edits?.cleaned }

    func load() async {
        var options = WidgetPipeline.Options(useCache: !sample, single: true, sample: sample, optionValues: optionValues)
        options.raw = true
        var loaded = await WidgetPipeline.load(definition, options: options)
        if sample { loaded.error = nil }
        for key in definition.sizes {
            do {
                let result = try await WidgetPipeline.render(definition, key: key, size: PreviewRenderer.size(key), loaded: loaded, options: options)
                if let frame = result.frames.first { frames[key] = frame }
            } catch { problem = error.localizedDescription }
        }
    }

    /// الويدجت مع كل التعديلات، وكل عنصر معه اسمه.
    var current: RenderedWidget? {
        guard var frame = frames[size] else { return nil }
        frame.tree = WidgetEdits.apply(edits, to: frame.tree, size: size, marking: true)
        return frame
    }

    // MARK: العناصر

    var elements: [ElementInfo] {
        guard let tree = current?.tree else { return [] }
        var out: [ElementInfo] = []
        if let node = tree["content"] { collect(node, 0, [], &out) }
        if let node = tree["backdrop"] { collect(node, 0, [], &out) }
        return out
    }

    func info(_ id: String) -> ElementInfo? { elements.first { $0.id == id } }

    private func collect(_ node: JSONValue, _ depth: Int, _ parents: [String], _ out: inout [ElementInfo]) {
        guard let key = node[EditKey.key]?.stringValue else { return }
        let type = node["type"]?.stringValue
        guard type != "spacer" else { return }
        let kids = (node["children"]?.arrayValue ?? []) + (node["child"].map { [$0] } ?? [])
        let items = node["items"]?.arrayValue ?? []
        let isGroup = !kids.isEmpty && type != "ring"
        let isText = type == "text" || type == "date" || node["text"] != nil
        var literal: String?
        if type != "date", isText {
            let shown = node[type == nil ? "text" : "value"]?.stringValue ?? ""
            let original = edits[size, key].text?.from ?? shown
            if original.count > 1, isWritten(original) { literal = original }
        }
        let color = TreeColors.field(node).flatMap { node[$0]?.stringValue }
        out.append(ElementInfo(id: key, title: title(node, type), symbol: symbol(node, type), depth: depth, isGroup: isGroup,
                               isButton: type == "button", isText: isText, isPiece: type == nil && node["text"] == nil,
                               color: TreeColors.field(node) == nil ? nil : (color ?? "primary"), editableText: literal, parents: parents))
        for child in kids { collect(child, depth + 1, parents + [key], &out) }
        for item in items { collect(item, depth + 1, parents + [key], &out) }
    }

    private func isWritten(_ text: String) -> Bool {
        let script = definition.script
        return script.contains("'\(text)'") || script.contains("\"\(text)\"")
    }

    private func title(_ node: JSONValue, _ type: String?) -> String {
        switch type {
        case "text":
            let plain = node["value"]?.stringValue ?? (node["spans"]?.arrayValue ?? []).compactMap { $0["value"]?.stringValue }.joined()
            let short = plain.trimmingCharacters(in: .whitespacesAndNewlines).prefix(26)
            return short.isEmpty ? L("نص") : String(short)
        case "date": return L("عداد أو وقت")
        case "symbol": return L("رمز")
        case "image": return L("صورة")
        case "canvas": return L("رسمة")
        case "progress": return L("شريط تقدم")
        case "ring": return L("حلقة")
        case "chart": return L("رسم بياني")
        case "shape": return L("شكل")
        case "divider": return L("خط فاصل")
        case "button": return L("زر")
        case nil: return node["text"]?.stringValue.map { String($0.prefix(26)) } ?? L("شكل")
        default: return L("مجموعة")
        }
    }

    private func symbol(_ node: JSONValue, _ type: String?) -> String {
        switch type {
        case "text": return "textformat"
        case "date": return "timer"
        case "symbol": return "star"
        case "image": return "photo"
        case "canvas": return "scribble.variable"
        case "progress": return "minus"
        case "ring": return "circle.dashed"
        case "chart": return "chart.xyaxis.line"
        case "button": return "hand.tap"
        case nil: return node["text"] != nil ? "textformat" : "skew"
        case "shape", "divider": return "rectangle"
        default: return "square.stack"
        }
    }

    // MARK: الاختيار

    /// أصغر عنصر تحت الإصبع. ما داخل الزر ينمسك معه، عشان يبقى الضغط شغال في مكانه.
    func pick(_ point: CGPoint, full: Bool) -> String? {
        let all = elements
        let buttons = Set(all.filter(\.isButton).map(\.id))
        func area(_ rect: CGRect) -> CGFloat { rect.width * rect.height }
        var hits: [(id: String, area: CGFloat)] = []
        for item in all where edits[size, item.id].hidden != true {
            guard let rect = rects[item.id] else { continue }
            if item.isGroup && !item.isButton { continue }
            if item.isPiece && !full { continue }
            if item.parents.contains(where: buttons.contains) { continue }
            // رسمة تغطي الويدجت كله مو عنصر يتحرك باللمس
            if area(rect) > bounds.width * bounds.height * 0.8 { continue }
            let grow = max(0, (30 - min(rect.width, rect.height)) / 2)
            if rect.insetBy(dx: -grow, dy: -grow).contains(point) { hits.append((item.id, area(rect))) }
        }
        hits.sort { $0.area < $1.area }
        guard let first = hits.first else { return nil }
        // ضغطة ثانية على نفس المكان تنتقل للعنصر اللي تحته
        if let now = hits.firstIndex(where: { $0.id == selection }), hits.count > 1 { return hits[(now + 1) % hits.count].id }
        return first.id
    }

    var selectedRect: CGRect? { selection.flatMap { rects[$0] } }

    /// نص أو رمز تعدى هامش الأمان
    var isPastMargin: Bool {
        guard let rect = selectedRect, let selection, let item = info(selection), item.isText || item.symbol == "star" else { return false }
        let safe = CGRect(origin: .zero, size: bounds).insetBy(dx: margin - 1, dy: margin - 1)
        return !safe.contains(rect)
    }

    // MARK: التغيير والتراجع

    /// كل تغيير يمر من هنا. التغييرات المتتالية على نفس الشي تنحسب تراجع واحد.
    func change(_ tag: String, _ edit: (inout WidgetEdits) -> Void) {
        var next = edits
        edit(&next)
        guard next != edits else { return }
        if lastTag != tag || Date().timeIntervalSince(lastTime) > 1.2 { remember(edits) }
        lastTag = tag
        lastTime = Date()
        edits = next
    }

    private func remember(_ state: WidgetEdits) {
        past.append(state)
        if past.count > 80 { past.removeFirst() }
        future = []
    }

    func undo() {
        guard let last = past.popLast() else { return }
        future.append(edits)
        edits = last
        lastTag = nil
    }

    func redo() {
        guard let next = future.popLast() else { return }
        past.append(edits)
        edits = next
        lastTag = nil
    }

    func edit(_ id: String, _ tag: String, _ body: (inout ElementEdit) -> Void) {
        let name = info(id)?.title
        change(tag + id) { all in
            var item = all[size, id]
            body(&item)
            item.name = name ?? item.name
            all[size, id] = item
        }
    }

    func resetElement(_ id: String) { change("reset") { $0[size, id] = ElementEdit() } }
    func resetSize() { change("reset") { $0.sizes?[size.rawValue] = nil } }
    func resetAll() { change("reset") { $0 = WidgetEdits() } }

    // MARK: التحريك

    func beginMove() {
        guard let selection, let rect = rects[selection] else { return }
        dragStart = (edits[size, selection], rect)
        before = edits
    }

    func move(_ shift: CGSize) {
        guard let selection, let start = dragStart else { return }
        var rect = start.rect.offsetBy(dx: shift.width, dy: shift.height)
        let (dx, dy, lines) = snap(rect, ignoring: selection)
        rect = clamp(rect.offsetBy(dx: dx, dy: dy))
        show(lines)
        var item = start.edit
        item.dx = rounded((start.edit.dx ?? 0) + Double(rect.minX - start.rect.minX))
        item.dy = rounded((start.edit.dy ?? 0) + Double(rect.minY - start.rect.minY))
        item.name = info(selection)?.title ?? item.name
        edits[size, selection] = item
    }

    /// التكبير حول وسط العنصر.
    func resize(_ factor: CGFloat) {
        guard let selection, let start = dragStart, factor.isFinite else { return }
        let old = start.edit.scale ?? 1
        let room = largest(start.rect)
        var scale = min(max(old * Double(min(factor, room)), 0.35), 4)
        if abs(scale - 1) < 0.035 { scale = 1 }
        var item = start.edit
        item.scale = scale == 1 ? nil : (scale * 1000).rounded() / 1000
        item.name = info(selection)?.title ?? item.name
        edits[size, selection] = item
    }

    func endGesture() {
        if let before, before != edits { remember(before) }
        before = nil
        dragStart = nil
        lastTag = nil
        guides = []
    }

    func nudge(_ dx: Double, _ dy: Double) {
        guard let selection, let rect = rects[selection] else { return }
        let next = clamp(rect.offsetBy(dx: dx, dy: dy))
        let x = Double(next.minX - rect.minX), y = Double(next.minY - rect.minY)
        edit(selection, "move") { item in
            item.dx = rounded((item.dx ?? 0) + x)
            item.dy = rounded((item.dy ?? 0) + y)
        }
    }

    func center(vertical: Bool) {
        guard let rect = selectedRect else { return }
        if vertical { nudge(0, Double(bounds.height / 2 - rect.midY)) } else { nudge(Double(bounds.width / 2 - rect.midX), 0) }
    }

    func setScale(_ value: Double) {
        guard let selection else { return }
        edit(selection, "scale") { $0.scale = abs(value - 1) < 0.01 ? nil : (value * 100).rounded() / 100 }
    }

    private func rounded(_ value: Double) -> Double { (value * 2).rounded() / 2 }

    /// أكبر تكبير يبقى داخل الويدجت
    private func largest(_ rect: CGRect) -> CGFloat {
        guard rect.width > 1, rect.height > 1 else { return 4 }
        return max(1, min(bounds.width * 1.05 / rect.width, bounds.height * 1.05 / rect.height))
    }

    /// حدود الويدجت توقف العنصر. إذا أكبر من الويدجت يبقى جزء منه ظاهر.
    private func clamp(_ rect: CGRect) -> CGRect {
        func fit(_ low: CGFloat, _ length: CGFloat, _ room: CGFloat) -> CGFloat {
            if length <= room { return min(max(low, 0), room - length) }
            return min(max(low, room - length), 0)
        }
        return CGRect(x: fit(rect.minX, rect.width, bounds.width), y: fit(rect.minY, rect.height, bounds.height),
                      width: rect.width, height: rect.height)
    }

    // MARK: خطوط المحاذاة

    private struct Line { var at: CGFloat; var from: CGFloat; var to: CGFloat; var strong: Bool }

    private func snap(_ rect: CGRect, ignoring id: String) -> (CGFloat, CGFloat, [EditGuide]) {
        let all = elements
        let own = all.first { $0.id == id }
        var xs: [Line] = [], ys: [Line] = []
        let w = bounds.width, h = bounds.height
        for (at, strong) in [(w / 2, true), (margin, false), (w - margin, false)] { xs.append(Line(at: at, from: 0, to: h, strong: strong)) }
        for (at, strong) in [(h / 2, true), (margin, false), (h - margin, false)] { ys.append(Line(at: at, from: 0, to: w, strong: strong)) }
        for item in all where item.id != id && !item.isGroup && !item.isPiece {
            if item.parents.contains(id) || own?.parents.contains(item.id) == true { continue }
            guard let other = rects[item.id], other.width < w * 0.9 || other.height < h * 0.9 else { continue }
            for at in [other.minX, other.midX, other.maxX] {
                xs.append(Line(at: at, from: min(other.minY, rect.minY), to: max(other.maxY, rect.maxY), strong: false))
            }
            for at in [other.minY, other.midY, other.maxY] {
                ys.append(Line(at: at, from: min(other.minX, rect.minX), to: max(other.maxX, rect.maxX), strong: false))
            }
        }
        let x = nearest(xs, [rect.minX, rect.midX, rect.maxX])
        let y = nearest(ys, [rect.minY, rect.midY, rect.maxY])
        var lines: [EditGuide] = []
        if let line = x?.line { lines.append(EditGuide(vertical: true, position: line.at, from: line.from, to: line.to)) }
        if let line = y?.line { lines.append(EditGuide(vertical: false, position: line.at, from: line.from, to: line.to)) }
        return (x?.shift ?? 0, y?.shift ?? 0, lines)
    }

    private func nearest(_ lines: [Line], _ points: [CGFloat]) -> (shift: CGFloat, line: Line)? {
        var best: (shift: CGFloat, line: Line)?
        var low: CGFloat = 4.5
        for line in lines {
            for point in points {
                let gap = line.at - point
                // المنتصف له أفضلية بسيطة
                let cost = abs(gap) - (line.strong ? 1.5 : 0)
                if abs(gap) < 5, cost < low { low = cost; best = (gap, line) }
            }
        }
        return best
    }

    private func show(_ lines: [EditGuide]) {
        let new = lines.filter { line in !guides.contains { $0.vertical == line.vertical && $0.position == line.position } }
        if !new.isEmpty { snaps += 1 }
        guides = lines
    }

    // MARK: ألوان الويدجت

    /// ألوان التصميم الأصلية بكل المقاسات، ومعها اللون الحالي لكل واحد.
    var palette: [(original: String, now: String)] {
        var out: [String] = []
        for key in definition.sizes where !key.isAccessory {
            guard let tree = frames[key]?.tree else { continue }
            for color in TreeColors.list(in: tree) where !out.contains(color) { out.append(color) }
        }
        return out.prefix(24).map { ($0, edits.colors?[$0] ?? $0) }
    }

    func setColor(_ original: String, _ new: String?) {
        change("palette" + original) { all in
            var map = all.colors ?? [:]
            map[original] = new
            all.colors = map.isEmpty ? nil : map
        }
    }

    enum Tone { case calmer, deeper, lighter }

    /// يغيّر ألوان الويدجت كلها بنفس المقدار، فالعلاقة بينها تبقى. النص الأبيض والأسود ما يتغير.
    func tone(_ tone: Tone) {
        let list = palette
        change("tone") { all in
            var map = all.colors ?? [:]
            for item in list where item.now.hasPrefix("#") {
                switch tone {
                case .calmer: map[item.original] = ColorLab.shift(item.now, chroma: 0.82)
                case .deeper: map[item.original] = ColorLab.shift(item.now, chroma: 1.02, light: -0.03)
                case .lighter: map[item.original] = ColorLab.shift(item.now, light: 0.03)
                }
            }
            all.colors = map
        }
        lastTag = nil
    }

    func setFont(_ id: String?) { change("font") { $0.font = id } }
}
