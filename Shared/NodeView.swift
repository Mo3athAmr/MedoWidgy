import AppIntents
import SwiftUI
import WidgetKit

/// يرسم عقدة واحدة من الشجرة، ثم يطبق عليها الخصائص المشتركة.
struct NodeView: View {
    let node: JSONValue
    @Environment(\.nodeContext) private var ctx
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if node["type"]?.stringValue == "spacer" {
            content.modifier(NodeBox(node: node, scheme: scheme))
        } else if ctx.editing || node[EditKey.touched] != nil {
            placed.modifier(EditedPlacement(node: node))
        } else {
            content.modifier(NodeBox(node: node, scheme: scheme))
        }
    }

    /// العنصر بعد التكبير. النسخة الأصلية تبقى مخفية تحته، فما يتحرك أي عنصر جنبه.
    @ViewBuilder private var placed: some View {
        let scale = node[EditKey.scale]?.doubleValue ?? 1
        if abs(scale - 1) > 0.001 {
            let plain = NodeScale.stripped(node)
            NodeView(node: plain)
                .environment(\.nodeContext, still)
                .hidden()
                .overlay {
                    GeometryReader { geo in
                        ScaledNode(node: grown(plain, scale), key: node[EditKey.key], scheme: scheme)
                            .frame(width: geo.size.width * scale + 1.5, height: geo.size.height * scale + 1.5)
                            .position(x: geo.size.width / 2, y: geo.size.height / 2)
                    }
                }
        } else {
            reporting(content).modifier(NodeBox(node: node, scheme: scheme))
        }
    }

    /// يكبر حول وسطه، فإزاحته الأصلية تبقى كما هي.
    private func grown(_ plain: JSONValue, _ scale: Double) -> JSONValue {
        var out = NodeScale.apply(plain, scale)
        out["x"] = plain["x"]
        out["y"] = plain["y"]
        return out
    }

    private var still: NodeContext {
        var copy = ctx
        copy.editing = false
        return copy
    }

    /// النص بدون خلفية نقيس حروفه نفسها، لا الصندوق اللي حوله.
    @ViewBuilder private func reporting(_ view: some View) -> some View {
        if ctx.editing, node["background"] == nil, let key = node[EditKey.key]?.stringValue {
            view.modifier(ReportFrame(key: key))
        } else {
            view
        }
    }

    private var children: [JSONValue] {
        if let list = node["children"]?.arrayValue { return list.filter { $0.objectValue != nil } }
        return node["child"].map { [$0] } ?? []
    }

    private var tint: Color { NodeStyle.color(node["color"], scheme) ?? .primary }

    private var kids: some View {
        ForEach(Array(children.enumerated()), id: \.offset) { NodeView(node: $0.element) }
    }

    @ViewBuilder private var content: some View {
        switch node["type"]?.stringValue ?? "" {
        case "vstack":
            VStack(alignment: NodeStyle.horizontal(node["align"]), spacing: node["spacing"]?.doubleValue ?? 6) { kids }
        case "hstack":
            HStack(alignment: NodeStyle.vertical(node["align"]), spacing: node["spacing"]?.doubleValue ?? 6) { kids }
        case "zstack":
            ZStack(alignment: NodeStyle.alignment(node["align"])) { kids }
        case "grid":
            grid
        case "text":
            text
        case "date":
            date
        case "symbol":
            symbol
        case "image":
            image
        case "spacer":
            Spacer(minLength: node["min"]?.doubleValue ?? 0)
        case "divider":
            Rectangle().fill(NodeStyle.color(node["color"], scheme) ?? Color.primary.opacity(0.12))
                .frame(height: node["thickness"]?.doubleValue ?? 1)
        case "progress":
            if let from = node["from"]?.doubleValue, let to = node["to"]?.doubleValue, to > from { timed(from / 1000, to / 1000) } else { progress }
        case "ring":
            ring
        case "chart":
            ChartShape(values: chartValues, kind: node["kind"]?.stringValue ?? "line",
                       color: NodeStyle.color(node["color"], scheme) ?? .accentColor,
                       lineWidth: node["lineWidth"]?.doubleValue ?? 2,
                       lower: node["min"]?.doubleValue, upper: node["max"]?.doubleValue,
                       highlight: node["highlight"]?.intValue)
        case "shape":
            shape
        case "canvas":
            CanvasNode(node: node, scheme: scheme)
        case "button":
            button
        case "link":
            if ctx.interactive, let url = node["url"]?.stringValue.flatMap({ URL(string: $0) }) {
                Link(destination: url) { kids }
            } else {
                kids
            }
        default:
            EmptyView()
        }
    }

    // MARK: النصوص

    private func font(_ n: JSONValue, _ base: JSONValue) -> Font { NodeStyle.font(n, base) }

    private var plainText: Text {
        guard let spans = node["spans"]?.arrayValue else {
            return Text(verbatim: node["value"]?.stringValue ?? "").font(font(node, node)).foregroundStyle(tint)
        }
        return spans.reduce(Text(verbatim: "")) { result, span in
            result + Text(verbatim: span["value"]?.stringValue ?? "")
                .font(font(span, node))
                .foregroundStyle(NodeStyle.color(span["color"], scheme) ?? tint)
        }
    }

    private var textAlign: TextAlignment {
        switch node["align"]?.stringValue {
        case "center": return .center
        case "trailing": return .trailing
        default: return .leading
        }
    }

    private var text: some View {
        plainText
            .tracking(node["tracking"]?.doubleValue ?? 0)
            .strikethrough(node["strikethrough"]?.boolValue ?? false)
            .monospacedDigitIf(node["monospacedDigit"]?.boolValue ?? false)
            .lineLimit(max(node["lines"]?.intValue ?? 1, 1))
            .minimumScaleFactor(node["minScale"]?.doubleValue ?? 0.75)
            .multilineTextAlignment(textAlign)
            .lineSpacing(node["lineSpacing"]?.doubleValue ?? 0)
    }

    /// وقت حي يتحرك لحاله بدون تحديث الويدجت.
    private var date: some View {
        let target = Date(timeIntervalSince1970: (node["value"]?.doubleValue ?? 0) / 1000)
        let now = Date()
        let label: Text
        switch node["style"]?.stringValue {
        case "timer":
            if target > now {
                label = Text(timerInterval: now...target, countsDown: true)
            } else if node["hours"]?.boolValue == false {
                // وقت المباراة: 63:12 مو 1:03:12
                label = Text(timerInterval: target...target.addingTimeInterval(6 * 3600), countsDown: false, showsHours: false)
            } else {
                label = Text(target, style: .timer)
            }
        case "offset": label = Text(target, style: .offset)
        case "time": label = Text(target, style: .time)
        case "date": label = Text(target, style: .date)
        default: label = Text(target, style: .relative)
        }
        return label
            .font(font(node, node))
            .monospacedDigit()
            .foregroundStyle(tint)
            .lineLimit(1)
            .minimumScaleFactor(node["minScale"]?.doubleValue ?? 0.6)
            .multilineTextAlignment(textAlign)
    }

    // MARK: الرموز والصور

    private var symbol: some View {
        let name = node["name"]?.stringValue ?? "questionmark"
        let palette = (node["colors"]?.arrayValue ?? []).compactMap { NodeStyle.color($0, scheme) }
        return Image(systemName: UIImage(systemName: name) == nil ? "questionmark.square.dashed" : name)
            .font(.system(size: node["size"]?.doubleValue ?? 17, weight: NodeStyle.weight(node["weight"])))
            .symbolStyle(node["mode"]?.stringValue, tint: tint, palette: palette)
    }

    @ViewBuilder private var image: some View {
        let radius = node["radius"]?.doubleValue ?? 0
        if let ui = ctx.images[node["url"]?.stringValue ?? ""] {
            Image(uiImage: ui)
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .aspectRatio(contentMode: node["mode"]?.stringValue == "fill" ? .fill : .fit)
        } else if let name = node["fallback"]?.stringValue, UIImage(systemName: name) != nil {
            Image(systemName: name).resizable().aspectRatio(contentMode: .fit)
                .foregroundStyle(.secondary).padding(4)
        } else {
            RoundedRectangle(cornerRadius: radius).fill(Color.primary.opacity(0.08))
        }
    }

    // MARK: الأشكال والقياسات

    private var fraction: Double {
        let v = node["value"]?.doubleValue ?? 0
        return v.isFinite ? min(max(v, 0), 1) : 0
    }

    /// شريط يمشي لحاله مع الوقت بدون أي تحديث
    @ViewBuilder private func timed(_ from: Double, _ to: Double) -> some View {
        if ctx.interactive {
        ProgressView(timerInterval: Date(timeIntervalSince1970: from)...Date(timeIntervalSince1970: to), countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
            .progressViewStyle(.linear)
            .tint(NodeStyle.color(node["color"], scheme) ?? .accentColor)
            .scaleEffect(y: (node["thickness"]?.doubleValue ?? 4) / 4)
            .frame(height: node["thickness"]?.doubleValue ?? 4)
        } else {
            // المعاينة واللقطات ما ترسم الشريط المتحرك، فنرسمه ثابت على الوقت الحالي
            bar(min(max((Date().timeIntervalSince1970 - from) / (to - from), 0), 1))
        }
    }

    private var progress: some View { bar(fraction) }

    private func bar(_ fraction: Double) -> some View {
        let height = node["thickness"]?.doubleValue ?? 8
        let fill = NodeStyle.fill(node["fill"], scheme) ?? AnyShapeStyle(NodeStyle.color(node["color"], scheme) ?? .accentColor)
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(NodeStyle.color(node["track"], scheme) ?? Color.primary.opacity(0.12))
                Capsule().fill(fill)
                    .frame(width: fraction == 0 ? 0 : max(geo.size.width * fraction, height))
                    .widgetAccentable()
            }
        }
        .frame(height: height)
    }

    private var ring: some View {
        let line = node["lineWidth"]?.doubleValue ?? 8
        let size = node["size"]?.doubleValue.map { CGFloat($0) }
        let fill = NodeStyle.fill(node["fill"], scheme) ?? AnyShapeStyle(NodeStyle.color(node["color"], scheme) ?? .accentColor)
        return ZStack {
            Circle().stroke(NodeStyle.color(node["track"], scheme) ?? Color.primary.opacity(0.12), lineWidth: line)
            Circle().trim(from: 0, to: fraction)
                .stroke(fill, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .widgetAccentable()
            kids
        }
        .padding(line / 2)
        .frame(width: size, height: size)
        .aspectRatio(1, contentMode: .fit)
    }

    private var chartValues: [Double] {
        (node["values"]?.arrayValue ?? []).compactMap { $0.doubleValue }.filter(\.isFinite)
    }

    @ViewBuilder private var shape: some View {
        let fill = NodeStyle.fill(node["fill"] ?? node["color"], scheme) ?? AnyShapeStyle(Color.primary)
        switch node["kind"]?.stringValue {
        case "circle": Circle().fill(fill)
        case "capsule": Capsule().fill(fill)
        default: RoundedRectangle(cornerRadius: node["radius"]?.doubleValue ?? 0, style: .continuous).fill(fill)
        }
    }

    private var grid: some View {
        let columns = max(node["columns"]?.intValue ?? 2, 1)
        let spacing = node["spacing"]?.doubleValue ?? 8
        let rows = stride(from: 0, to: children.count, by: columns).map { Array(children[$0..<min($0 + columns, children.count)]) }
        return VStack(spacing: node["rowSpacing"]?.doubleValue ?? spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { row in
                HStack(alignment: NodeStyle.vertical(node["align"]), spacing: spacing) {
                    ForEach(0..<columns, id: \.self) { i in
                        Group {
                            if i < row.element.count { NodeView(node: row.element[i]) } else { Color.clear.frame(height: 1) }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    @ViewBuilder private var button: some View {
        if ctx.interactive, ctx.live {
            Button(intent: LiveActionIntent(widgetID: ctx.widgetID,
                                            action: node["action"]?.stringValue ?? "refresh",
                                            payload: (node["payload"] ?? .null).text)) { kids }
                .buttonStyle(.plain)
        } else if ctx.interactive {
            Button(intent: WidgetActionIntent(widgetID: ctx.widgetID,
                                              action: node["action"]?.stringValue ?? "refresh",
                                              payload: (node["payload"] ?? .null).text)) { kids }
                .buttonStyle(.plain)
        } else {
            kids
        }
    }
}

private struct ScaledNode: View {
    let node: JSONValue
    let key: JSONValue?
    let scheme: ColorScheme
    @Environment(\.nodeContext) private var ctx

    var body: some View {
        if ctx.editing, let key = key?.stringValue {
            NodeView(node: node).modifier(ReportFrame(key: key))
        } else {
            NodeView(node: node)
        }
    }
}

/// مكان كل عنصر على الويدجت، يجمعها من الشجرة كلها.
struct ElementFrames: PreferenceKey {
    static let defaultValue: [String: Anchor<CGRect>] = [:]
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

struct ReportFrame: ViewModifier {
    let key: String
    func body(content: Content) -> some View {
        content.background {
            Color.clear.anchorPreference(key: ElementFrames.self, value: .bounds) { [key: $0] }
        }
    }
}

/// يطبق مكان المستخدم على العنصر بعد ما ياخذ مكانه الأصلي في التصميم.
private struct EditedPlacement: ViewModifier {
    let node: JSONValue
    @Environment(\.nodeContext) private var ctx
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        let dx = node[EditKey.dx]?.doubleValue ?? 0
        let dy = node[EditKey.dy]?.doubleValue ?? 0
        reported(content)
            .environment(\.layoutDirection, direction)
            // الإزاحة بنقاط الشاشة: يمين يعني يمين حتى في الواجهة العربية
            .offset(x: dx, y: dy)
            .environment(\.layoutDirection, .leftToRight)
            .opacity(node[EditKey.hidden]?.boolValue == true ? 0 : 1)
            .layoutPriority(node["priority"]?.doubleValue ?? 0)
            .zIndex(node[EditKey.z]?.doubleValue ?? 0)
    }

    @ViewBuilder private func reported(_ content: Content) -> some View {
        if ctx.editing, node["background"] != nil, abs((node[EditKey.scale]?.doubleValue ?? 1) - 1) <= 0.001,
           let key = node[EditKey.key]?.stringValue {
            content.modifier(ReportFrame(key: key))
        } else {
            content
        }
    }
}

/// الخصائص المشتركة، بترتيب ثابت: حشوة، حجم، خلفية، قص، حدود، ظل، تحويلات.
private struct NodeBox: ViewModifier {
    let node: JSONValue
    let scheme: ColorScheme

    private var type: String { node["type"]?.stringValue ?? "" }
    private func number(_ key: String) -> CGFloat? { node[key]?.doubleValue.map { CGFloat($0) } }
    private func fills(_ key: String) -> Bool { node[key]?.stringValue == "fill" }

    /// مكان المحتوى داخل مساحته إذا التصميم ما حدده: يتبع محاذاته هو. نص موسّط داخل عرض محدد يتوسط فعلاً وما يميل لطرفه.
    /// نص له حد أقصى للعرض ياخذ قد كلامه فقط، فيبقى لاصق باللي جنبه وموسّط مع اللي فوقه
    private var hug: CGFloat? { type == "text" && node["width"] == nil && node["anchor"] == nil ? number("maxWidth") : nil }

    private var natural: Alignment {
        guard ["text", "date", "vstack", "zstack"].contains(type) else { return .leading }
        switch node["align"]?.stringValue {
        case "center": return .center
        case "trailing": return .trailing
        default: return .leading
        }
    }

    func body(content: Content) -> some View {
        if type == "spacer" {
            content
        } else {
            let radius = number("radius") ?? 0
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            content
                .padding(NodeStyle.insets(node["padding"]))
                .modifier(HugIfNeeded(limit: hug))
                .frame(width: fills("width") ? nil : number("width"), height: fills("height") ? nil : number("height"),
                       alignment: NodeStyle.alignment(node["anchor"], ["symbol", "button", "ring"].contains(type) ? .center : natural))
                .frame(maxWidth: fills("width") ? .infinity : hug == nil ? number("maxWidth") : nil,
                       maxHeight: fills("height") ? .infinity : number("maxHeight"),
                       alignment: NodeStyle.alignment(node["anchor"], natural))
                .background { if let fill = NodeStyle.fill(node["background"], scheme) { shape.fill(fill) } }
                .modifier(ClipIfNeeded(active: radius > 0 || node["clip"]?.boolValue == true, shape: shape))
                .overlay {
                    if let border = NodeStyle.color(node["border"], scheme) {
                        shape.strokeBorder(border, lineWidth: number("borderWidth") ?? 1)
                    }
                }
                .shadow(color: number("shadow") == nil ? .clear : Color.black.opacity(0.22),
                        radius: number("shadow") ?? 0, y: (number("shadow") ?? 0) / 3)
                .rotationEffect(.degrees(node["rotation"]?.doubleValue ?? 0))
                .offset(x: number("x") ?? 0, y: number("y") ?? 0)
                .opacity(node["opacity"]?.doubleValue ?? 1)
                .blur(radius: number("blur") ?? 0)
                .layoutPriority(node["priority"]?.doubleValue ?? 0)
                .widgetAccentable(node["accentable"]?.boolValue ?? false)
        }
    }
}

private struct HugIfNeeded: ViewModifier {
    let limit: CGFloat?
    func body(content: Content) -> some View {
        if let limit { Hug(limit: limit) { content } } else { content }
    }
}

private struct Hug: Layout {
    let limit: CGFloat

    private func offer(_ proposal: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: min(proposal.width ?? limit, limit), height: proposal.height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(offer(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center, proposal: offer(proposal))
    }
}

private struct ClipIfNeeded: ViewModifier {
    let active: Bool
    let shape: RoundedRectangle
    func body(content: Content) -> some View {
        if active { content.clipShape(shape) } else { content }
    }
}

private extension View {
    @ViewBuilder func monospacedDigitIf(_ on: Bool) -> some View {
        if on { monospacedDigit() } else { self }
    }
}

private extension View {
    @ViewBuilder func symbolStyle(_ mode: String?, tint: Color, palette: [Color]) -> some View {
        if palette.count >= 2 {
            symbolRenderingMode(.palette).foregroundStyle(palette[0], palette[1])
        } else if mode == "multicolor" {
            symbolRenderingMode(.multicolor)
        } else if mode == "hierarchical" {
            symbolRenderingMode(.hierarchical).foregroundStyle(tint)
        } else {
            symbolRenderingMode(.monochrome).foregroundStyle(tint)
        }
    }
}

/// رسم بياني خفيف: خط أو مساحة أو أعمدة.
struct ChartShape: View {
    var values: [Double]
    var kind: String
    var color: Color
    var lineWidth: Double
    var lower: Double?
    var upper: Double?
    var highlight: Int?

    var body: some View {
        GeometryReader { geo in
            let low = lower ?? (kind == "bar" ? min(values.min() ?? 0, 0) : values.min() ?? 0)
            let high = upper ?? values.max() ?? 1
            let span = high - low == 0 ? 1 : high - low
            if values.count < 2 && kind != "bar" {
                EmptyView()
            } else if kind == "bar" {
                let gap = min(6, geo.size.width / CGFloat(max(values.count, 1)) * 0.3)
                HStack(alignment: .bottom, spacing: gap) {
                    ForEach(Array(values.enumerated()), id: \.offset) { item in
                        let ratio = min(max((item.element - low) / span, 0), 1)
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(highlight == nil || highlight == item.offset ? color : color.opacity(0.35))
                            .frame(maxWidth: .infinity)
                            .frame(height: max(geo.size.height * ratio, 3))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            } else {
                let inset = lineWidth / 2 + 1
                let points = values.enumerated().map { i, v in
                    CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(values.count - 1),
                            y: inset + (geo.size.height - inset * 2) * (1 - min(max((v - low) / span, 0), 1)))
                }
                ZStack(alignment: .topLeading) {
                    if kind == "area" {
                        smooth(points, closeAt: geo.size.height)
                            .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)],
                                                 startPoint: .top, endPoint: .bottom))
                    }
                    smooth(points, closeAt: nil)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }
                // الزمن يمشي من اليسار لليمين حتى في الواجهة العربية
                .environment(\.layoutDirection, .leftToRight)
            }
        }
    }

    private func smooth(_ points: [CGPoint], closeAt bottom: CGFloat?) -> Path {
        Path { path in
            guard let first = points.first, let last = points.last else { return }
            path.move(to: first)
            for (a, b) in zip(points, points.dropFirst()) {
                let mid = (a.x + b.x) / 2
                path.addCurve(to: b, control1: CGPoint(x: mid, y: a.y), control2: CGPoint(x: mid, y: b.y))
            }
            if let bottom {
                path.addLine(to: CGPoint(x: last.x, y: bottom))
                path.addLine(to: CGPoint(x: first.x, y: bottom))
                path.closeSubpath()
            }
        }
    }
}

// MARK: الجذر

/// محتوى الويدجت بدون الخلفية (الخلفية لازم تروح لـ containerBackground).
struct WidgetContentView: View {
    let tree: JSONValue
    let images: ImageMap
    let widgetID: String
    let key: SizeKey
    var interactive = false
    /// للقياس فقط: نترك المحتوى يأخذ ارتفاعه الطبيعي
    var measuring = false
    var editing = false
    var live = false

    var body: some View {
        let node = tree["content"] ?? .null
        NodeView(node: node)
            .frame(maxWidth: .infinity, maxHeight: measuring ? nil : .infinity,
                   alignment: NodeStyle.alignment(tree["align"], key.isAccessory ? .center : .topLeading))
            .padding(NodeStyle.insets(tree["padding"], key.isAccessory ? 0 : 16))
            .environment(\.nodeContext, NodeContext(images: images, widgetID: widgetID, interactive: interactive, editing: editing, live: live))
            .environment(\.layoutDirection, tree["dir"]?.stringValue == "ltr" ? .leftToRight : .rightToLeft)
            .environment(\.locale, Locale(identifier: tree["dir"]?.stringValue == "ltr"
                                          ? "en_US" : "ar_SA@calendar=gregorian;numbers=latn"))
            .dynamicTypeSize(.large)
    }
}

struct WidgetBackdropView: View {
    let tree: JSONValue
    let images: ImageMap
    var editing = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Rectangle().fill(NodeStyle.fill(tree["background"], scheme)
                             ?? AnyShapeStyle(scheme == .dark ? Color(white: 0.11) : Color.white))
            if let node = tree["backdrop"] {
                NodeView(node: node)
                    .environment(\.nodeContext, NodeContext(images: images, editing: editing))
                    .environment(\.layoutDirection, tree["dir"]?.stringValue == "ltr" ? .leftToRight : .rightToLeft)
            }
        }
        .clipped()
    }
}
