import SwiftUI

/// رسم متجهات حر: مسارات SVG ونصوص على إحداثيات الويدجت. هو اللي يعطي كل تصميم شخصيته.
struct CanvasNode: View {
    let node: JSONValue
    let scheme: ColorScheme
    @Environment(\.nodeContext) private var ctx

    var body: some View {
        GeometryReader { geo in
            let transform = self.transform(geo.size)
            let items = node["items"]?.arrayValue ?? []
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.offset) { item(at: $0.element, transform) }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        // الإحداثيات من اليسار دائماً، مثل SVG
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }

    private func transform(_ size: CGSize) -> CGAffineTransform {
        let w = node["w"]?.doubleValue ?? size.width, h = node["h"]?.doubleValue ?? size.height
        guard w > 0, h > 0 else { return .identity }
        var sx = size.width / w, sy = size.height / h
        switch node["mode"]?.stringValue {
        case "stretch": break
        case "fill": sx = max(sx, sy); sy = sx
        default: sx = min(sx, sy); sy = sx
        }
        let base = CGAffineTransform(translationX: (size.width - w * sx) / 2, y: (size.height - h * sy) / 2).scaledBy(x: sx, y: sy)
        // تصميم من اليمين انعرض من اليسار: الرسمة تنقلب، والنصوص تنتقل مكانها بدون ما تنعكس حروفها
        return node["mirror"]?.boolValue == true ? base.concatenating(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: size.width, ty: 0)) : base
    }

    @ViewBuilder private func item(at item: JSONValue, _ transform: CGAffineTransform) -> some View {
        let opacity = item[EditKey.hidden]?.boolValue == true ? 0 : item["opacity"]?.doubleValue ?? 1
        let zoom = item[EditKey.scale]?.doubleValue ?? 1
        let moveX = item[EditKey.dx]?.doubleValue ?? 0
        let moveY = item[EditKey.dy]?.doubleValue ?? 0
        let report = ctx.editing ? item[EditKey.key]?.stringValue : nil
        if let text = item["text"]?.stringValue {
            let scale = abs(transform.d) * zoom
            let origin = CGPoint(x: item["x"]?.doubleValue ?? 0, y: item["y"]?.doubleValue ?? 0).applying(transform)
            let point = CGPoint(x: origin.x + moveX, y: origin.y + moveY)
            Text(verbatim: text)
                .font(NodeStyle.font(scaled(item, scale), .null))
                .foregroundStyle(NodeStyle.color(item["color"], scheme) ?? .primary)
                .fixedSize()
                .background { if let report { Color.clear.modifier(ReportFrame(key: report)) } }
                .rotationEffect(.degrees(item["rotate"]?.doubleValue ?? 0))
                .position(point)
                .opacity(opacity)
        } else if let d = item["d"]?.stringValue, !d.isEmpty {
            let shift = CGAffineTransform(translationX: item["x"]?.doubleValue ?? 0, y: item["y"]?.doubleValue ?? 0)
            let plain = SVGPath.parse(d).applying(shift.concatenating(transform))
            let path = Self.moved(plain, zoom: zoom, dx: moveX, dy: moveY)
            let scale = abs(transform.d) * zoom
            ZStack {
                if let report {
                    Color.clear.anchorPreference(key: ElementFrames.self, value: .rect(path.boundingRect)) { [report: $0] }
                }
                if let fill = NodeStyle.fill(item["fill"], scheme) {
                    path.fill(fill, style: FillStyle(eoFill: item["evenOdd"]?.boolValue ?? false))
                }
                if let stroke = NodeStyle.fill(item["stroke"], scheme) {
                    path.trim(from: 0, to: item["trim"]?.doubleValue ?? 1)
                        .stroke(stroke, style: StrokeStyle(
                            lineWidth: (item["lineWidth"]?.doubleValue ?? 1) * scale,
                            lineCap: item["cap"]?.stringValue == "round" ? .round : .butt,
                            lineJoin: item["cap"]?.stringValue == "round" ? .round : .miter,
                            dash: (item["dash"]?.arrayValue ?? []).compactMap { $0.doubleValue.map { CGFloat($0 * scale) } }))
                }
            }
            .opacity(opacity)
        }
    }

    /// يكبّر الشكل حول وسطه ثم يحركه.
    private static func moved(_ path: Path, zoom: Double, dx: Double, dy: Double) -> Path {
        guard zoom != 1 || dx != 0 || dy != 0 else { return path }
        let box = path.boundingRect
        guard !box.isNull, box.midX.isFinite, box.midY.isFinite else { return path }
        let move = CGAffineTransform(translationX: box.midX + dx, y: box.midY + dy)
            .scaledBy(x: zoom, y: zoom)
            .translatedBy(x: -box.midX, y: -box.midY)
        return path.applying(move)
    }

    private func scaled(_ item: JSONValue, _ scale: CGFloat) -> JSONValue {
        var copy = item
        copy["size"] = .number((item["size"]?.doubleValue ?? 14) * scale)
        return copy
    }
}

/// قارئ مسارات SVG: M L H V C S Q T A Z بالصيغتين المطلقة والنسبية.
enum SVGPath {
    static func parse(_ text: String) -> Path {
        var path = Path()
        var scanner = Tokens(text)
        var current = CGPoint.zero, start = CGPoint.zero
        var lastCubic: CGPoint?, lastQuad: CGPoint?
        var command: UInt8 = 0

        while let next = scanner.command(after: command) {
            command = next
            let relative = command >= 97
            func point() -> CGPoint? {
                guard let x = scanner.number(), let y = scanner.number() else { return nil }
                return relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y)
            }
            var cubic: CGPoint?, quad: CGPoint?
            switch command & ~32 {
            case UInt8(ascii: "M"):
                guard let p = point() else { return path }
                path.move(to: p); current = p; start = p
                // الأزواج اللي بعد M تعتبر خطوط
                command = relative ? UInt8(ascii: "l") : UInt8(ascii: "L")
            case UInt8(ascii: "L"):
                guard let p = point() else { return path }
                path.addLine(to: p); current = p
            case UInt8(ascii: "H"):
                guard let x = scanner.number() else { return path }
                current.x = relative ? current.x + x : x
                path.addLine(to: current)
            case UInt8(ascii: "V"):
                guard let y = scanner.number() else { return path }
                current.y = relative ? current.y + y : y
                path.addLine(to: current)
            case UInt8(ascii: "C"):
                guard let a = point(), let b = point(), let p = point() else { return path }
                path.addCurve(to: p, control1: a, control2: b); cubic = b; current = p
            case UInt8(ascii: "S"):
                guard let b = point(), let p = point() else { return path }
                path.addCurve(to: p, control1: mirror(lastCubic, current), control2: b); cubic = b; current = p
            case UInt8(ascii: "Q"):
                guard let a = point(), let p = point() else { return path }
                path.addQuadCurve(to: p, control: a); quad = a; current = p
            case UInt8(ascii: "T"):
                guard let p = point() else { return path }
                let a = mirror(lastQuad, current)
                path.addQuadCurve(to: p, control: a); quad = a; current = p
            case UInt8(ascii: "A"):
                guard let rx = scanner.number(), let ry = scanner.number(), let turn = scanner.number(),
                      let large = scanner.flag(), let sweep = scanner.flag(), let p = point() else { return path }
                arc(&path, from: current, to: p, rx: abs(rx), ry: abs(ry), rotation: turn * .pi / 180, large: large, sweep: sweep)
                current = p
            case UInt8(ascii: "Z"):
                path.closeSubpath(); current = start
            default:
                return path
            }
            lastCubic = cubic
            lastQuad = quad
        }
        return path
    }

    private static func mirror(_ control: CGPoint?, _ p: CGPoint) -> CGPoint {
        control.map { CGPoint(x: 2 * p.x - $0.x, y: 2 * p.y - $0.y) } ?? p
    }

    /// تحويل قوس SVG إلى منحنيات بيزيه، حسب ملحق المواصفة F.6.
    private static func arc(_ path: inout Path, from p0: CGPoint, to p1: CGPoint, rx rx0: CGFloat, ry ry0: CGFloat,
                            rotation: CGFloat, large: Bool, sweep: Bool) {
        guard p0 != p1 else { return }
        guard rx0 > 0, ry0 > 0 else { path.addLine(to: p1); return }
        var rx = rx0, ry = ry0
        let c = cos(rotation), s = sin(rotation)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x = c * dx + s * dy, y = -s * dx + c * dy
        let fit = (x * x) / (rx * rx) + (y * y) / (ry * ry)
        if fit > 1 { rx *= sqrt(fit); ry *= sqrt(fit) }
        let top = rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x
        let bottom = rx * rx * y * y + ry * ry * x * x
        let k = (large == sweep ? -1 : 1) * sqrt(max(0, top / bottom))
        let cx = k * rx * y / ry, cy = -k * ry * x / rx
        let center = CGPoint(x: c * cx - s * cy + (p0.x + p1.x) / 2, y: s * cx + c * cy + (p0.y + p1.y) / 2)
        let a0 = atan2((y - cy) / ry, (x - cx) / rx)
        var sweepAngle = atan2((-y - cy) / ry, (-x - cx) / rx) - a0
        if sweep, sweepAngle < 0 { sweepAngle += 2 * .pi }
        if !sweep, sweepAngle > 0 { sweepAngle -= 2 * .pi }

        let count = max(1, Int((abs(sweepAngle) / (.pi / 2)).rounded(.up)))
        let step = sweepAngle / CGFloat(count)
        let t = 4 / 3 * tan(step / 4)
        func map(_ px: CGFloat, _ py: CGFloat) -> CGPoint {
            CGPoint(x: center.x + c * rx * px - s * ry * py, y: center.y + s * rx * px + c * ry * py)
        }
        for i in 0..<count {
            let a = a0 + CGFloat(i) * step, b = a + step
            path.addCurve(to: map(cos(b), sin(b)),
                          control1: map(cos(a) - t * sin(a), sin(a) + t * cos(a)),
                          control2: map(cos(b) + t * sin(b), sin(b) - t * cos(b)))
        }
    }

    private struct Tokens {
        private let bytes: [UInt8]
        private var i = 0
        init(_ text: String) { bytes = Array(text.utf8) }

        private mutating func skip() {
            while i < bytes.count, bytes[i] == 32 || bytes[i] == 44 || (bytes[i] >= 9 && bytes[i] <= 13) { i += 1 }
        }

        /// حرف الأمر الجديد، أو تكرار الأمر السابق إذا جاء رقم مباشرة.
        mutating func command(after previous: UInt8) -> UInt8? {
            skip()
            guard i < bytes.count else { return nil }
            let b = bytes[i]
            if (b >= 65 && b <= 90) || (b >= 97 && b <= 122) { i += 1; return b }
            return previous == 0 || previous & ~32 == UInt8(ascii: "Z") ? nil : previous
        }

        mutating func flag() -> Bool? {
            skip()
            guard i < bytes.count, bytes[i] == 48 || bytes[i] == 49 else { return nil }
            defer { i += 1 }
            return bytes[i] == 49
        }

        mutating func number() -> CGFloat? {
            skip()
            let start = i
            if i < bytes.count, bytes[i] == 43 || bytes[i] == 45 { i += 1 }
            var dot = false, digits = false
            while i < bytes.count {
                if bytes[i] >= 48 && bytes[i] <= 57 { digits = true }
                else if bytes[i] == 46 && !dot { dot = true }
                else { break }
                i += 1
            }
            guard digits else { i = start; return nil }
            if i < bytes.count, bytes[i] == 101 || bytes[i] == 69 {
                var j = i + 1
                if j < bytes.count, bytes[j] == 43 || bytes[j] == 45 { j += 1 }
                if j < bytes.count, bytes[j] >= 48 && bytes[j] <= 57 {
                    while j < bytes.count, bytes[j] >= 48 && bytes[j] <= 57 { j += 1 }
                    i = j
                }
            }
            return Double(String(decoding: bytes[start..<i], as: UTF8.self)).map { CGFloat($0) }
        }
    }
}
