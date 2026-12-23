import CoreImage
import UIKit
import Vision

/// حساب الألوان بمساحة OKLab، لأن فرق الأرقام فيها قريب من فرق العين.
enum ColorLab {
    struct Lab { var l: Double; var a: Double; var b: Double }

    static func lab(_ rgb: SIMD3<Double>) -> Lab {
        func linear(_ v: Double) -> Double {
            let c: Double = v / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linear(rgb.x), g = linear(rgb.y), b = linear(rgb.z)
        let x: Double = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
        let y: Double = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
        let z: Double = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
        let l = cbrt(x), m = cbrt(y), s = cbrt(z)
        let light: Double = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        let green: Double = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let blue: Double = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return Lab(l: light, a: green, b: blue)
    }

    static func rgb(_ c: Lab) -> SIMD3<Double> {
        let l: Double = c.l + 0.3963377774 * c.a + 0.2158037573 * c.b
        let m: Double = c.l - 0.1055613458 * c.a - 0.0638541728 * c.b
        let s: Double = c.l - 0.0894841775 * c.a - 1.2914855480 * c.b
        let x = l * l * l, y = m * m * m, z = s * s * s
        let r: Double = 4.0767416621 * x - 3.3077115913 * y + 0.2309699292 * z
        let g: Double = -1.2684380046 * x + 2.6097574011 * y - 0.3413193965 * z
        let b: Double = -0.0041960863 * x - 0.7034186147 * y + 1.7076147010 * z
        func gamma(_ v: Double) -> Double {
            let c = min(max(v, 0), 1)
            let out = c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
            return out * 255
        }
        return SIMD3<Double>(gamma(r), gamma(g), gamma(b))
    }

    /// يغيّر نفس اللون: أهدأ أو أغمق أو أفتح، ويبقى أصله واضح.
    static func shift(_ hex: String, chroma: Double = 1, light: Double = 0) -> String {
        guard let value = ClubKits.rgb(hex) else { return hex }
        var c = lab(value)
        c.a *= chroma
        c.b *= chroma
        c.l = min(max(c.l + light, 0), 1)
        return ClubKits.hex(rgb(c))
    }

    static func calm(_ hex: String) -> String { shift(hex, chroma: 0.62, light: 0.015) }

    /// اسم تقريبي، عشان ما يلخبط الموديل بين الكحلي والأزرق.
    static func name(_ hex: String) -> String {
        guard let value = ClubKits.rgb(hex) else { return "" }
        let c = lab(value)
        let chroma = (c.a * c.a + c.b * c.b).squareRoot()
        if chroma < 0.03 { return c.l > 0.93 ? "white" : c.l < 0.25 ? "black" : c.l > 0.7 ? "light gray" : c.l < 0.45 ? "dark gray" : "gray" }
        var hue = atan2(c.b, c.a) * 180 / .pi
        if hue < 0 { hue += 360 }
        let tone = c.l < 0.38 ? "dark " : c.l > 0.8 ? "light " : ""
        let base: String
        switch hue {
        case ..<15: base = c.l < 0.5 ? "garnet" : "pink"
        case ..<45: base = c.l < 0.4 ? "maroon" : "red"
        case ..<75: base = c.l < 0.5 ? "brown" : "orange"
        case ..<115: base = c.l < 0.6 ? "olive gold" : "yellow"
        case ..<165: base = "green"
        case ..<215: base = "teal"
        case ..<275: base = "blue"
        case ..<320: base = "purple"
        default: base = c.l < 0.5 ? "burgundy" : "magenta"
        }
        return tone + base
    }
}

/// ألوان صورة المستخدم كما هي، محسوبة على الجوال: نعزل القميص أو الشي الرئيسي عن الخلفية، ثم نجمع ألوانه.
struct ImageColors: Equatable, Sendable {
    struct Swatch: Equatable, Sendable, Identifiable {
        var hex: String
        var share: Double
        var id: String { hex }
    }
    var swatches: [Swatch]
    /// انعزل الموضوع عن خلفية الصورة
    var isolated: Bool

    var description: String {
        swatches.map { swatch -> String in
            let percent = Int((swatch.share * 100).rounded())
            return "\(swatch.hex) \(ColorLab.name(swatch.hex)) \(percent)% (calmer: \(ColorLab.calm(swatch.hex)))"
        }.joined(separator: ", ")
    }

    static func analyze(_ image: UIImage) async -> ImageColors {
        let small = image.fitted(320)
        return await Task.detached(priority: .userInitiated) { measure(small) }.value
    }

    private static func measure(_ image: UIImage) -> ImageColors {
        guard let cg = image.cgImage else { return ImageColors(swatches: [], isolated: false) }
        let side = 120.0
        let ratio = min(1, side / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * ratio)), h = max(1, Int(Double(cg.height) * ratio))
        let pixels = ClubKits.pixels(image, w, h)
        guard pixels.count == w * h else { return ImageColors(swatches: [], isolated: false) }
        var keep = subject(cg, w, h)
        let found = keep != nil
        if keep == nil { keep = withoutBackground(pixels, w, h) }
        var points: [SIMD3<Double>] = []
        for i in 0..<pixels.count where keep?[i] ?? true { points.append(pixels[i]) }
        if points.count < 60 { points = pixels }
        return ImageColors(swatches: cluster(points), isolated: found || points.count < pixels.count)
    }

    /// Vision يفصل الموضوع عن الخلفية على الجهاز، بدون إنترنت وبدون تكلفة.
    private static func subject(_ cg: CGImage, _ w: Int, _ h: Int) -> [Bool]? {
        #if targetEnvironment(simulator)
        return nil
        #else
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cg)
        guard (try? handler.perform([request])) != nil, let result = request.results?.first, !result.allInstances.isEmpty,
              let buffer = try? result.generateScaledMaskForImage(forInstances: result.allInstances, from: handler) else { return nil }
        let mask = CIImage(cvPixelBuffer: buffer)
        guard let flat = CIContext().createCGImage(mask, from: mask.extent) else { return nil }
        let values = ClubKits.pixels(UIImage(cgImage: flat), w, h)
        guard values.count == w * h else { return nil }
        let keep = values.map { $0.x > 200 }
        let share = Double(keep.filter { $0 }.count) / Double(keep.count)
        return share > 0.04 ? keep : nil
        #endif
    }

    /// احتياط: خلفية بلون واحد تنشال من الأطراف للداخل، فالقميص الأبيض ما يضيع مع خلفيته البيضاء.
    private static func withoutBackground(_ pixels: [SIMD3<Double>], _ w: Int, _ h: Int) -> [Bool]? {
        guard w > 8, h > 8 else { return nil }
        var border: [Int] = []
        for x in 0..<w { border.append(x); border.append((h - 1) * w + x) }
        for y in 0..<h { border.append(y * w); border.append(y * w + w - 1) }
        var sum = SIMD3<Double>(0, 0, 0)
        for i in border { sum += pixels[i] }
        let average: SIMD3<Double> = sum / Double(border.count)
        let close = border.filter { ClubKits.distance(pixels[$0], average) < 30 }
        guard Double(close.count) > Double(border.count) * 0.7 else { return nil }
        var keep = [Bool](repeating: true, count: pixels.count)
        var queue = close
        for i in close { keep[i] = false }
        while let i = queue.popLast() {
            let x = i % w, y = i / w
            var next: [Int] = []
            if x > 0 { next.append(i - 1) }
            if x < w - 1 { next.append(i + 1) }
            if y > 0 { next.append(i - w) }
            if y < h - 1 { next.append(i + w) }
            for j in next where keep[j] && ClubKits.distance(pixels[j], average) < 30 {
                keep[j] = false
                queue.append(j)
            }
        }
        return keep
    }

    /// تجميع k-means. وزن الإضاءة أقل، عشان ظل الثنية ما ينحسب لون ثاني.
    static func cluster(_ points: [SIMD3<Double>]) -> [Swatch] {
        guard !points.isEmpty else { return [] }
        let labs = points.map { ColorLab.lab($0) }
        let space = labs.map { SIMD3<Double>($0.l * 0.45, $0.a, $0.b) }
        func gap(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
            let d: SIMD3<Double> = a - b
            return (d * d).sum()
        }
        // البداية من نقاط بعيدة عن بعض، فنفس الصورة تعطي نفس النتيجة كل مرة
        var centers: [SIMD3<Double>] = []
        var total = SIMD3<Double>(0, 0, 0)
        for p in space { total += p }
        centers.append(total / Double(space.count))
        var nearest = space.map { gap($0, centers[0]) }
        while centers.count < 10 {
            // نتجاهل أبعد نص بالمية: غالباً لمعة أو حرف
            let order = nearest.sorted()
            let limit = order[min(order.count - 1, Int(Double(order.count) * 0.995))]
            guard limit > 0.0012, let pick = nearest.indices.first(where: { nearest[$0] >= limit }) else { break }
            let center = space[pick]
            centers.append(center)
            for i in space.indices { nearest[i] = min(nearest[i], gap(space[i], center)) }
        }
        var owner = [Int](repeating: 0, count: space.count)
        for _ in 0..<14 {
            for i in space.indices {
                var best = 0, low = Double.infinity
                for (n, center) in centers.enumerated() {
                    let d = gap(space[i], center)
                    if d < low { low = d; best = n }
                }
                owner[i] = best
            }
            var sums = [SIMD3<Double>](repeating: SIMD3<Double>(0, 0, 0), count: centers.count)
            var counts = [Double](repeating: 0, count: centers.count)
            for i in space.indices { sums[owner[i]] += space[i]; counts[owner[i]] += 1 }
            for n in centers.indices where counts[n] > 0 { centers[n] = sums[n] / counts[n] }
        }
        // دمج المتقارب
        var groups: [(center: SIMD3<Double>, members: [Int])] = []
        for n in centers.indices {
            let members = owner.indices.filter { owner[$0] == n }
            if members.isEmpty { continue }
            if let g = groups.firstIndex(where: { gap($0.center, centers[n]) < 0.0042 }) {
                let a = Double(groups[g].members.count), b = Double(members.count)
                let mixed: SIMD3<Double> = groups[g].center * a + centers[n] * b
                groups[g].center = mixed / (a + b)
                groups[g].members += members
            } else {
                groups.append((center: centers[n], members: members))
            }
        }
        // الظل يضرب اللون كله بنفس النسبة: إذا لون أغمق وبنفس نسبة الصبغة، فهو نفس القماش في الظل
        groups.sort { $0.center.x > $1.center.x }
        var fabrics: [(center: SIMD3<Double>, members: [Int])] = []
        for group in groups {
            let light = max(group.center.x / 0.45, 0.001)
            let same = fabrics.firstIndex { other -> Bool in
                let base = max(other.center.x / 0.45, 0.001)
                let da: Double = group.center.y / light - other.center.y / base
                let db: Double = group.center.z / light - other.center.z / base
                return light / base > 0.7 && (da * da + db * db).squareRoot() < 0.05
            }
            if let same { fabrics[same].members += group.members } else { fabrics.append(group) }
        }
        var out: [Swatch] = []
        for group in fabrics.sorted(by: { $0.members.count > $1.members.count }) {
            let share = Double(group.members.count) / Double(points.count)
            let chroma = (group.center.y * group.center.y + group.center.z * group.center.z).squareRoot()
            guard share > 0.03 || (share > 0.008 && chroma > 0.08) else { continue }
            // اللون الحقيقي في الجزء المضاء من القماش، لا في ظله ولا في لمعته
            let sorted = group.members.sorted { labs[$0].l < labs[$1].l }
            let from = Int(Double(sorted.count) * 0.6), to = max(from + 1, Int(Double(sorted.count) * 0.9))
            var sum = SIMD3<Double>(0, 0, 0)
            for i in sorted[from..<min(to, sorted.count)] { sum += SIMD3<Double>(labs[i].l, labs[i].a, labs[i].b) }
            let mean: SIMD3<Double> = sum / Double(min(to, sorted.count) - from)
            out.append(Swatch(hex: ClubKits.hex(ColorLab.rgb(ColorLab.Lab(l: mean.x, a: mean.y, b: mean.z))), share: (share * 1000).rounded() / 1000))
            if out.count == 7 { break }
        }
        return out
    }
}
