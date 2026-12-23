import UIKit

/// يجهز بيانات قالب النادي: رقمه عند ESPN، وأطقم الموسم الثلاثة بألوانها، بدون ما نصرف على الموديل.
/// الأطقم من رسومات ويكيبيديا، ويقدر الوكيل يدققها بصور حقيقية بعدها.
struct ClubKits {
    struct Kit { var file: String; var palette: [(hex: String, share: Double)]; var picture: UIImage; var pattern: String }
    struct Failure: LocalizedError { var message: String; var errorDescription: String? { message } }

    var id: Int
    var name: String
    var league: String
    var arabic: String
    var kits: [Kit]
    var opponents: [String]

    static let patterns = ["waves", "diamonds", "checks", "stripes", "hoops", "pinstripes", "halves", "sash", "chevrons", "zigzag", "plain"]
    private static let big: Set<String> = ["stripes", "hoops", "halves", "sash"]

    // MARK: البحث

    static func lookup(_ query: String) async throws -> ClubKits {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw Failure(message: L("اكتب اسم النادي.")) }
        let isArabic = clean.unicodeScalars.contains { (0x600...0x6FF).contains($0.value) }
        var page = "", arabic = isArabic ? clean : ""
        if isArabic {
            // ويكيبيديا العربية تعطينا اسم الصفحة الإنجليزية
            let hits = try await wiki("ar", ["generator": "search", "gsrsearch": "نادي \(clean) كرة قدم", "gsrlimit": "6", "prop": "langlinks", "lllang": "en", "lllimit": "50"])
            let pages = (hits["query"]?["pages"]?.arrayValue ?? []).sorted { ($0["index"]?.intValue ?? 99) < ($1["index"]?.intValue ?? 99) }
            page = pages.compactMap { $0.at(path: "langlinks[0].title")?.stringValue }.first { !$0.contains("season") && !$0.contains("List of") } ?? ""
        } else {
            let hits = try await wiki("en", ["list": "search", "srsearch": "\(clean) association football club", "srlimit": "6"])
            page = (hits["query"]?["search"]?.arrayValue ?? []).compactMap { $0["title"]?.stringValue }.first { !$0.contains("season") && !$0.contains("List of") } ?? ""
        }
        guard !page.isEmpty else { throw Failure(message: L("ما لقيت نادي بهذا الاسم. جرب الاسم الكامل.")) }

        async let source = wikitext(page)
        async let team = espn(page)
        let (text, found) = try await (source, team)
        let kits = await self.kits(in: text)
        guard !kits.isEmpty else { throw Failure(message: L("ما لقيت رسومات أطقم \(page) في ويكيبيديا.")) }
        if arabic.isEmpty {
            let links = try? await wiki("en", ["titles": page, "prop": "langlinks", "lllang": "ar", "redirects": "1"])
            arabic = links?.at(path: "query.pages[0].langlinks[0].title")?.stringValue ?? found.name
        }
        for word in ["نادي ", " لكرة القدم", " السعودي"] { arabic = arabic.replacingOccurrences(of: word, with: "") }
        let list = try? await json("https://site.api.espn.com/apis/site/v2/sports/soccer/\(found.league)/teams")
        let opponents = list?.at(path: "sports[0].leagues[0].teams")?.arrayValue?.compactMap { $0["team"]?["displayName"]?.stringValue } ?? []
        return ClubKits(id: found.id, name: found.name, league: found.league, arabic: arabic, kits: kits, opponents: opponents)
    }

    private static func espn(_ page: String) async throws -> (id: Int, name: String, league: String) {
        // «Al Hilal SFC» و «FC Barcelona» تنكتب عندهم بدون الاختصار
        let name = page.replacingOccurrences(of: #"\s*\(.*\)|\b(A\.?F\.?C|F\.?C|C\.?F|S\.?F\.?C|S\.?C|A\.?C|Club|Saudi)\b\.?"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "-", with: " ").trimmingCharacters(in: .whitespaces)
        for query in [name, page, String(name.split(separator: " ").last ?? "")] where query.count > 2 {
            let safe = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            let hits = try await json("https://site.web.api.espn.com/apis/common/v3/search?query=\(safe)&limit=10&type=team&sport=soccer")
            let teams = (hits["items"]?.arrayValue ?? []).filter {
                let title = $0["displayName"]?.stringValue ?? ""
                return $0["sport"]?.stringValue == "soccer" && !title.contains("Women") && !title.hasSuffix(" W") && !title.contains("U2")
            }
            if let first = teams.first, let id = first["id"]?.intValue {
                return (id, first["displayName"]?.stringValue ?? name, first["defaultLeagueSlug"]?.stringValue ?? first["league"]?.stringValue ?? "")
            }
        }
        throw Failure(message: L("ESPN ما عنده جدول لهذا النادي (\(page))."))
    }

    // MARK: الأطقم

    private static func kits(in text: String) async -> [Kit] {
        func field(_ name: String) -> String {
            guard let range = text.range(of: "\\|\\s*\(name)\\s*=[^\\n|]*", options: .regularExpression) else { return "" }
            return text[range].components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces) ?? ""
        }
        var out: [Kit] = []
        for n in 1...3 {
            let body = field("body\(n)").replacingOccurrences(of: "#", with: "")
            let pattern = field("pattern_b\(n)")
            guard UIColor(kit: "#" + body) != nil || !pattern.isEmpty else { continue }
            var overlay: UIImage?
            if !pattern.isEmpty, let safe = "Kit_body\(pattern).png".replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let url = URL(string: "https://commons.wikimedia.org/wiki/Special:FilePath/\(safe)") {
                overlay = (try? await data(url)).flatMap(UIImage.init(data:))
            }
            let picture = compose(UIColor(kit: "#" + body) ?? .white, overlay)
            out.append(Kit(file: pattern, palette: palette(picture), picture: picture, pattern: guess(picture)))
        }
        return out
    }

    private static let grid = CGSize(width: 38, height: 59)

    private static func compose(_ base: UIColor, _ overlay: UIImage?) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: grid, format: format).image { context in
            base.setFill()
            context.fill(CGRect(origin: .zero, size: grid))
            context.cgContext.interpolationQuality = .none
            overlay?.draw(in: CGRect(origin: .zero, size: grid))
        }
    }

    /// كل بكسل RGB من صورة مصغرة.
    static func pixels(_ image: UIImage, _ w: Int, _ h: Int) -> [SIMD3<Double>] {
        // الذاكرة يملكها السياق نفسه، ونقرأ منها قبل ما ينتهي
        guard let cg = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [] }
        let area = CGRect(x: 0, y: 0, width: w, height: h)
        context.setFillColor(UIColor.white.cgColor)
        context.fill(area)
        context.draw(cg, in: area)
        guard let raw = context.data else { return [] }
        let count: Int = w * h
        let bytes = raw.bindMemory(to: UInt8.self, capacity: count * 4)
        var out: [SIMD3<Double>] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let at: Int = i * 4
            let red = Double(bytes[at])
            let green = Double(bytes[at + 1])
            let blue = Double(bytes[at + 2])
            out.append(SIMD3<Double>(red, green, blue))
        }
        return out
    }

    /// أكثر الألوان حضوراً. الدرجات المتقاربة تنحسب لون واحد.
    static func palette(_ image: UIImage, count: Int = 5) -> [(hex: String, share: Double)] {
        let all = pixels(image, 38, 59)
        guard !all.isEmpty else { return [] }
        var groups: [(sum: SIMD3<Double>, n: Double)] = []
        for p in all {
            let near = groups.firstIndex { group -> Bool in
                let average: SIMD3<Double> = group.sum / group.n
                return distance(average, p) < 42
            }
            if let near {
                groups[near].sum += p
                groups[near].n += 1
            } else {
                groups.append((sum: p, n: 1))
            }
        }
        let total = Double(all.count)
        var out: [(hex: String, share: Double)] = []
        for group in groups.sorted(by: { $0.n > $1.n }).prefix(count) where group.n / total > 0.015 {
            let average: SIMD3<Double> = group.sum / group.n
            let percent: Double = (group.n / total * 100).rounded()
            out.append((hex: Self.hex(average), share: percent / 100))
        }
        return out
    }

    /// أقلام طولية أو عرضية أو نصفين، من توزيع اللون الثاني على صدر القميص.
    private static func guess(_ image: UIImage) -> String {
        let colors = palette(image)
        guard colors.count > 1, colors[1].share > 0.2, let a = rgb(colors[0].hex), let b = rgb(colors[1].hex), distance(a, b) > 70 else { return "" }
        let all = pixels(image, 38, 59)
        guard all.count == 38 * 59 else { return "" }
        let isSecond: [Bool] = all.map { p -> Bool in distance(p, b) < distance(p, a) }
        let xs = 9..<29, ys = 16..<52
        var columns: [Double] = [], rows: [Double] = []
        for x in xs {
            var hits = 0
            for y in ys where isSecond[y * 38 + x] { hits += 1 }
            columns.append(Double(hits) / Double(ys.count))
        }
        for y in ys {
            var hits = 0
            for x in xs where isSecond[y * 38 + x] { hits += 1 }
            rows.append(Double(hits) / Double(xs.count))
        }
        func spread(_ v: [Double]) -> Double { (v.max() ?? 0) - (v.min() ?? 0) }
        func changes(_ v: [Double]) -> Int {
            var count = 0
            for i in 1..<v.count where (v[i] > 0.5) != (v[i - 1] > 0.5) { count += 1 }
            return count
        }
        if spread(columns) > 0.7, spread(columns) > spread(rows) + 0.2 { return changes(columns) == 1 ? "halves" : "stripes" }
        if spread(rows) > 0.7, spread(rows) > spread(columns) + 0.2, changes(rows) > 2 { return "hoops" }
        return ""
    }

    /// صورة وحدة فيها الأطقم جنب بعض، يشوفها الموديل.
    var sheet: UIImage {
        let size = CGSize(width: 190, height: 295)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let step: CGFloat = size.width + 16
        let full = CGSize(width: CGFloat(kits.count) * step + 16, height: size.height + 32)
        return UIGraphicsImageRenderer(size: full, format: format).image { context in
            UIColor(white: 0.5, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2000, height: 2000))
            context.cgContext.interpolationQuality = .none
            for (i, kit) in kits.enumerated() {
                let x: CGFloat = 16 + CGFloat(i) * step
                kit.picture.draw(in: CGRect(origin: CGPoint(x: x, y: 16), size: size))
            }
        }
    }

    // MARK: إعداد القالب

    /// إعداد كامل وجاهز. الوكيل يحسنه، ويشتغل لحاله بدون وكيل.
    /// أطقم مضبوطة باليد. ألوان الرسومات في ويكيبيديا تطلع فاقعة لبعض الأندية
    private static let tuned: [Int: String] = [
        83: ##"[{"collar":"round","trim":"#9A233C","patternOpacity":1,"corner":"#D2A839","accent":"#D2A839","cornerLines":3,"patternCount":7,"patternColor":"#671629","pattern":"stripes","shirt":{"stripe":"#9A233C","body":"#0F284F","dot":"#D2A839","detail":"#D2A839"},"ink":"#FFFBF2","piping":"#D2A839","bg":["#2C4977","#0F284F","#0F284F"],"sub":"#F2EAF0"},{"trim":"#741CCD","bg":["#020202","#1F0937","#741CCD"],"pattern":"diamonds","collar":"round","shirt":{"detail":"#741CCD","dot":"#D2A839","body":"#020202","stripe":null},"accent":"#FFE49F","piping":"#020202","cornerLines":3,"corner":"#D2A839","ink":"#FFFBF2","sub":"#E9DFF6"},{"trim":"#262F5B","collar":"v","patternOpacity":1,"corner":"#262F5B","accent":"#262F5B","cornerLines":3,"patternColor":"#03B9C8","pattern":"halves","shirt":{"stripe":null,"body":"#89DAD4","dot":"#262F5B","detail":"#262F5B"},"ink":"#0D1720","piping":"#03B9C8","bg":["#91DDD7","#89DAD4","#76BBB6"],"sub":"#193238"}]"##
    ]

    var config: JSONValue {
        let subtle = ["waves", "diamonds", "checks"]
        let list: [JSONValue] = kits.enumerated().map { index, kit in
            let base = kit.palette.first?.hex ?? "#FFFFFF"
            var others: [String] = []
            for color in kit.palette.dropFirst() {
                if let x = Self.rgb(color.hex), let y = Self.rgb(base), Self.distance(x, y) > 60 { others.append(color.hex) }
            }
            let second = others.first ?? (Self.contrast("#101418", base) > 6 ? "#1A2A3A" : "#F4EAD4")
            var bg = [Self.mix(base, "#FFFFFF", 0.07), base, Self.mix(base, "#000000", 0.14)]
            var fabric: JSONValue = ["pattern": .string(kit.pattern.isEmpty ? subtle[index % 3] : kit.pattern)]
            var grounds = bg
            var inks = ["#FFFBF2", "#0D1720"]
            if Self.big.contains(kit.pattern) {
                // القلم الثاني يخف لين يصير النص مقروء على اللونين
                var opacity = 1.0
                func best(_ o: Double) -> Double {
                    let mid = Self.mix(base, second, o)
                    var top = 0.0
                    for ink in inks {
                        var low = Self.contrast(ink, mid)
                        for ground in bg { low = min(low, Self.contrast(ink, ground)) }
                        top = max(top, low)
                    }
                    return top
                }
                while opacity > 0.12, best(opacity) < 4.6 { opacity -= 0.08 }
                fabric["patternColor"] = .string(second)
                fabric["patternOpacity"] = .number((opacity * 100).rounded() / 100)
                grounds.append(Self.mix(base, second, opacity))
            }
            func worst(_ ink: String) -> Double { grounds.map { Self.contrast(ink, $0) }.min() ?? 0 }
            if inks.allSatisfy({ worst($0) < 4.5 }) {
                // لون متوسط الإضاءة: قماش بدرجة وحدة، وحبر أبيض أو أسود صريح
                bg = [base, base, base]
                grounds = [base]
                inks = ["#FFFFFF", "#000000"]
                if fabric["patternOpacity"] != nil { fabric["patternOpacity"] = 0.08 }
            }
            inks.sort { worst($0) > worst($1) }
            let ink = inks[0]
            func readable(_ color: String, _ target: Double) -> String {
                var t = 0.0
                while t < 1, worst(Self.mix(color, ink, t)) < target { t += 0.1 }
                return Self.mix(color, ink, min(t, 1))
            }
            let shirtStripe: JSONValue = kit.pattern == "stripes" ? .string(second) : .null
            fabric["bg"] = .array(bg.map { .string($0) })
            fabric["ink"] = .string(ink)
            fabric["sub"] = .string(readable(Self.mix(base, ink, 0.75), 4.5))
            fabric["accent"] = .string(readable(others.last ?? second, 4.5))
            fabric["trim"] = .string(second)
            fabric["piping"] = .string(others.dropFirst().first ?? base)
            fabric["corner"] = .string(second)
            fabric["cornerLines"] = 3
            fabric["collar"] = .string(index == 2 ? "v" : "round")
            fabric["shirt"] = ["body": .string(base), "detail": .string(second), "dot": .string(others.last ?? second), "stripe": shirtStripe]
            return fabric
        }
        return ["id": .number(Double(id)), "name": .string(Lang.isEnglish ? name : arabic), "league": .string(league), "names": [:], "crests": [:], "kits": Self.tuned[id].flatMap(JSONValue.parse) ?? .array(list)]
    }

    /// يرجع قائمة المشاكل بكلام يفهمه الموديل. فارغة يعني سليم.
    static func problems(_ config: JSONValue) -> [String] {
        var out: [String] = []
        if (config["id"]?.intValue ?? 0) <= 0 { out.append("id must be the ESPN team id") }
        if (config["name"]?.stringValue ?? "").isEmpty { out.append("name is empty") }
        let kits = config["kits"]?.arrayValue ?? []
        if !(1...3).contains(kits.count) { out.append("kits must hold home, away and third (1 to 3 entries)") }
        for (i, kit) in kits.enumerated() {
            let bg = kit["bg"]?.arrayValue?.compactMap(\.stringValue) ?? []
            guard bg.count == 3, bg.allSatisfy({ rgb($0) != nil }) else { out.append("kit \(i): bg must be 3 colors like #A1B2C3"); continue }
            for key in ["ink", "sub", "accent", "trim"] where rgb(kit[key]?.stringValue ?? "") == nil { out.append("kit \(i): \(key) must be a color like #A1B2C3") }
            for key in ["patternColor", "piping", "corner"] { if let value = kit[key]?.stringValue, rgb(value) == nil { out.append("kit \(i): \(key) must be a color like #A1B2C3") } }
            for key in ["body", "detail", "dot"] where rgb(kit["shirt"]?[key]?.stringValue ?? "") == nil { out.append("kit \(i): shirt.\(key) must be a color") }
            let pattern = kit["pattern"]?.stringValue ?? ""
            if !patterns.contains(pattern) { out.append("kit \(i): pattern must be one of \(patterns.joined(separator: ", "))") }
            if !["round", "v"].contains(kit["collar"]?.stringValue ?? "") { out.append("kit \(i): collar must be round or v") }
            var grounds = bg
            if big.contains(pattern), let second = kit["patternColor"]?.stringValue, rgb(second) != nil {
                grounds.append(mix(bg[1], second, kit["patternOpacity"]?.doubleValue ?? 1))
            }
            for (key, need) in [("ink", 4.5), ("sub", 3.2), ("accent", 3.2)] {
                guard let color = kit[key]?.stringValue, rgb(color) != nil else { continue }
                let worst = grounds.map { contrast(color, $0) }.min() ?? 0
                if worst < need { out.append("kit \(i): \(key) \(color) has contrast \(String(format: "%.1f", worst)) on this shirt, needs \(need). Change it, or lower patternOpacity") }
            }
        }
        return out
    }

    // MARK: ألوان

    static func rgb(_ hex: String) -> SIMD3<Double>? {
        guard hex.count == 7, hex.hasPrefix("#"), let n = Int(hex.dropFirst(), radix: 16) else { return nil }
        let red = Double((n >> 16) & 255)
        let green = Double((n >> 8) & 255)
        let blue = Double(n & 255)
        return SIMD3<Double>(red, green, blue)
    }
    static func hex(_ c: SIMD3<Double>) -> String { String(format: "#%02X%02X%02X", Int(c.x.rounded()), Int(c.y.rounded()), Int(c.z.rounded())) }
    static func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let d: SIMD3<Double> = a - b
        let squares: SIMD3<Double> = d * d
        return squares.sum().squareRoot()
    }
    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        guard let x = rgb(a), let y = rgb(b) else { return a }
        let first: SIMD3<Double> = x * (1 - t)
        let second: SIMD3<Double> = y * t
        return hex(first + second)
    }
    static func contrast(_ a: String, _ b: String) -> Double {
        func light(_ hex: String) -> Double {
            guard let c = rgb(hex) else { return 0 }
            func f(_ v: Double) -> Double {
                let part: Double = v / 255
                if part <= 0.03928 { return part / 12.92 }
                return pow((part + 0.055) / 1.055, 2.4)
            }
            let red: Double = 0.2126 * f(c.x)
            let green: Double = 0.7152 * f(c.y)
            let blue: Double = 0.0722 * f(c.z)
            return red + green + blue
        }
        let x = light(a), y = light(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    // MARK: الشبكة

    private static func data(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 20)
        // ويكيبيديا تطلب من التطبيقات تعرّف نفسها
        request.setValue("MedoWidgy/1.9 (open source iPhone app)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure(message: L("ما رد \(url.host ?? L("المصدر")).")) }
        return data
    }

    private static func json(_ url: String) async throws -> JSONValue {
        guard let link = URL(string: url), let value = JSONValue.parse(try await data(link)) else { throw Failure(message: L("رد غير مفهوم من المصدر.")) }
        return value
    }

    private static func wiki(_ language: String, _ query: [String: String]) async throws -> JSONValue {
        var parts = URLComponents(string: "https://\(language).wikipedia.org/w/api.php")!
        parts.queryItems = (["action": "query", "format": "json", "formatversion": "2"].merging(query) { $1 }).sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let value = JSONValue.parse(try await data(parts.url!)) else { throw Failure(message: L("رد غير مفهوم من ويكيبيديا.")) }
        return value
    }

    private static func wikitext(_ page: String) async throws -> String {
        let reply = try await wiki("en", ["prop": "revisions", "rvprop": "content", "rvslots": "main", "rvsection": "0", "titles": page, "redirects": "1"])
        return reply.at(path: "query.pages[0].revisions[0].slots.main.content")?.stringValue ?? ""
    }
}

private extension UIColor {
    convenience init?(kit hex: String) {
        guard let c = ClubKits.rgb(hex.uppercased()) else { return nil }
        self.init(red: c.x / 255, green: c.y / 255, blue: c.z / 255, alpha: 1)
    }
}
