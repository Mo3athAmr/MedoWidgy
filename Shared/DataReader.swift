import Foundation

/// يحوّل أي رد من الإنترنت إلى JSON: خلاصات RSS، جداول CSV، تقويمات ICS، XML، أو نص.
enum DataReader {
    enum Format: String, CaseIterable, Sendable { case json, feed, xml, csv, ics, text }

    static func read(_ data: Data, type: String = "", format: String? = nil) throws -> JSONValue {
        let kind = format.flatMap { Format(rawValue: $0 == "rss" ? "feed" : $0) } ?? detect(data, type: type)
        switch kind {
        case .json:
            if let json = JSONValue.parse(data) { return json }
            // بعض الخدمات تحط حماية قبل الـJSON
            let text = String(decoding: data, as: UTF8.self)
            if let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }), let json = JSONValue.parse(String(text[start...])) { return json }
            throw ScriptError(message: "the reply is not JSON: " + text.prefix(120))
        case .feed, .xml:
            guard let tree = XMLTree.parse(data) else { throw ScriptError(message: "the reply is not valid XML") }
            if kind == .xml { return tree.json }
            guard let feed = feed(tree) else { throw ScriptError(message: "this XML is not a feed") }
            return feed
        case .csv: return csv(String(decoding: data, as: UTF8.self))
        case .ics: return ["events": .array(Calendars.events(String(decoding: data, as: UTF8.self), now: Date()))]
        case .text: return ["text": .string(String(String(decoding: data, as: UTF8.self).prefix(20000)))]
        }
    }

    static func detect(_ data: Data, type: String) -> Format {
        let head = String(decoding: data.prefix(1200), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: "\u{FEFF}")))
        let type = type.lowercased(), low = head.lowercased()
        if head.hasPrefix("{") || head.hasPrefix("[") || head.hasPrefix(")]}'") { return .json }
        if head.hasPrefix("BEGIN:VCALENDAR") { return .ics }
        if low.hasPrefix("<!doctype html") || low.hasPrefix("<html") { return .text }
        if head.hasPrefix("<") { return ["<rss", "<feed", "<rdf:rdf"].contains(where: low.contains) ? .feed : (low.hasPrefix("<?xml") || type.contains("xml") ? .xml : .text) }
        if type.contains("json") { return .json }
        return type.contains("csv") || type.contains("tab-separated") ? .csv : .text
    }

    // MARK: التواريخ

    static func date(_ text: String?) -> Double? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            iso.formatOptions = options
            if let date = iso.date(from: text) { return (date.timeIntervalSince1970 * 1000).rounded() }
        }
        let other = DateFormatter()
        other.locale = Locale(identifier: "en_US_POSIX")
        for format in ["EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm Z", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            other.dateFormat = format
            if let date = other.date(from: text) { return (date.timeIntervalSince1970 * 1000).rounded() }
        }
        return nil
    }

    // MARK: الخلاصات

    private static func feed(_ root: XMLTree) -> JSONValue? {
        let channel = root.child("channel") ?? root
        let entries = [channel.all("item"), root.all("item"), root.all("entry")].first { !$0.isEmpty } ?? []
        guard ["rss", "feed", "rdf:RDF"].contains(root.name) else { return nil }
        return ["title": .string(plain(channel.child("title")?.text ?? "", 120)), "items": .array(entries.prefix(60).map { item in
            var out: [String: JSONValue] = ["title": .string(plain(item.child("title")?.text ?? "", 240))]
            let links = item.all("link")
            let link = links.first { $0.attributes["rel"] == "alternate" }?.attributes["href"] ?? links.first?.attributes["href"] ?? links.first?.text
            if let link { out["link"] = .string(link.trimmingCharacters(in: .whitespacesAndNewlines)) }
            let body = ["content:encoded", "content", "description", "summary"].compactMap { item.child($0)?.text }.first { !$0.isEmpty } ?? ""
            let short = ["description", "summary"].compactMap { item.child($0)?.text }.first { !$0.isEmpty } ?? body
            if !short.isEmpty { out["summary"] = .string(plain(short, 280)) }
            if let date = ["pubDate", "published", "updated", "dc:date"].lazy.compactMap({ date(item.child($0)?.text) }).first { out["date"] = .number(date) }
            if let who = item.child("dc:creator")?.text ?? item.child("author")?.child("name")?.text ?? item.child("author")?.text, !who.isEmpty { out["author"] = .string(plain(who, 80)) }
            let media = (item.all("media:content") + item.all("media:thumbnail") + item.all("enclosure") + (item.child("media:group")?.all("media:thumbnail") ?? []))
                .first { ($0.attributes["type"] ?? $0.attributes["medium"] ?? "image").hasPrefix("image") }?.attributes["url"]
            if let image = media ?? body.firstMatch(of: /<img[^>]+src=["']([^"']+)/).map({ String($0.1) }), image.hasPrefix("https") {
                out["image"] = .string(image.replacingOccurrences(of: "&amp;", with: "&"))
            }
            return .object(out)
        })]
    }

    static func plain(_ html: String, _ limit: Int) -> String {
        var text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        for (code, mark) in ["&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&#8217;": "’", "&lt;": "<", "&gt;": ">", "&amp;": "&"] { text = text.replacingOccurrences(of: code, with: mark) }
        return String(text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces).prefix(limit))
    }

    // MARK: الجداول

    static func csv(_ raw: String) -> JSONValue {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").replacingOccurrences(of: "\u{FEFF}", with: "")
        let first = text.prefix { $0 != "\n" }
        let mark = [",", ";", "\t"].max { a, b in first.components(separatedBy: a).count < first.components(separatedBy: b).count } ?? ","
        let split = mark.utf8.first!, quote = UInt8(ascii: "\""), line = UInt8(ascii: "\n")
        var rows: [[String]] = [], row: [String] = [], cell: [UInt8] = [], quoted = false
        let bytes = Array(text.utf8)
        var i = 0
        func close() { row.append(String(decoding: cell, as: UTF8.self)); cell = [] }
        while i < bytes.count, rows.count < 2001 {
            let c = bytes[i]
            if quoted {
                if c == quote { if i + 1 < bytes.count, bytes[i + 1] == quote { cell.append(quote); i += 1 } else { quoted = false } } else { cell.append(c) }
            } else if c == quote { quoted = true } else if c == split { close() } else if c == line { close(); rows.append(row); row = [] } else { cell.append(c) }
            i += 1
        }
        if !cell.isEmpty || !row.isEmpty { close(); rows.append(row) }
        rows.removeAll { $0.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guard let head = rows.first else { return ["columns": [], "rows": []] }
        var names: [String] = []
        for (n, name) in head.enumerated() {
            let clean = name.trimmingCharacters(in: .whitespaces)
            names.append(clean.isEmpty || names.contains(clean) ? (clean.isEmpty ? "column" : clean) + "\(n + 1)" : clean)
        }
        let body = rows.dropFirst().map { row in JSONValue.object(Dictionary(uniqueKeysWithValues: names.enumerated().map { ($0.element, $0.offset < row.count ? number(row[$0.offset]) : .null) })) }
        return ["columns": .array(names.map { .string($0) }), "rows": .array(Array(body))]
    }

    /// رقم إذا كان رقم فعلاً. الأرقام اللي تبدأ بصفر مثل الجوال تبقى نص.
    private static func number(_ cell: String) -> JSONValue {
        let text = cell.trimmingCharacters(in: .whitespaces)
        if text.wholeMatch(of: /-?(0|[1-9]\d{0,14})(\.\d+)?/) != nil, let value = Double(text) { return .number(value) }
        if text.wholeMatch(of: /-?[1-9]\d{0,2}(,\d{3})+(\.\d+)?/) != nil, let value = Double(text.replacingOccurrences(of: ",", with: "")) { return .number(value) }
        return .string(text)
    }
}

/// شجرة XML صغيرة.
final class XMLTree: NSObject, XMLParserDelegate {
    let name: String
    let attributes: [String: String]
    private(set) var children: [XMLTree] = []
    private(set) var text = ""
    private var stack: [XMLTree] = []

    init(_ name: String, _ attributes: [String: String] = [:]) { self.name = name; self.attributes = attributes }

    static func parse(_ data: Data) -> XMLTree? {
        let holder = XMLTree("")
        holder.stack = [holder]
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = holder
        _ = parser.parse()
        // ملف انقطع آخره: اللي انقرأ منه يكفي
        return holder.children.first
    }

    func child(_ name: String) -> XMLTree? { children.first { $0.name == name } }
    func all(_ name: String) -> [XMLTree] { children.filter { $0.name == name } }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        guard stack.count < 60 else { return parser.abortParsing() }
        let node = XMLTree(name, attributes)
        stack.last?.children.append(node)
        stack.append(node)
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) { if stack.count > 1 { stack.removeLast() } }
    func parser(_ parser: XMLParser, foundCharacters string: String) { stack.last?.text += string }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { stack.last?.text += String(decoding: block, as: UTF8.self) }

    /// الخصائص تبدأ بـ @، والعناصر المتكررة قائمة.
    var json: JSONValue {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if children.isEmpty, attributes.isEmpty { return .string(words) }
        var out: [String: JSONValue] = [:]
        for (key, value) in attributes { out["@" + key] = .string(value) }
        for (key, group) in Dictionary(grouping: children, by: \.name) { out[key] = group.count == 1 ? group[0].json : .array(group.map(\.json)) }
        if !words.isEmpty { out["text"] = .string(words) }
        return .object(out)
    }
}

/// تقويمات ICS، مع المواعيد المتكررة لشهرين قدام.
enum Calendars {
    private struct Event {
        var fields: [String: (value: String, zone: TimeZone?)] = [:]
        var skips: Set<Double> = []
    }

    static func events(_ raw: String, now: Date) -> [JSONValue] {
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\n ", with: "").replacingOccurrences(of: "\n\t", with: "")
        var list: [Event] = [], current: Event?, inner = 0
        for line in text.split(separator: "\n") {
            if line == "BEGIN:VEVENT" { current = Event(); inner = 0; continue }
            if line == "END:VEVENT" { if let event = current { list.append(event) }; current = nil; continue }
            guard current != nil else { continue }
            if line.hasPrefix("BEGIN:") { inner += 1; continue }
            if line.hasPrefix("END:") { inner -= 1; continue }
            guard inner == 0, let colon = split(line) else { continue }
            let parts = line[..<colon].split(separator: ";"), value = String(line[line.index(after: colon)...])
            let zone = parts.dropFirst().first { $0.hasPrefix("TZID=") }.map { $0.dropFirst(5).replacingOccurrences(of: "\"", with: "") }.flatMap(Self.zone)
            let key = parts.first.map { $0.uppercased() } ?? ""
            if key == "EXDATE" { for one in value.split(separator: ",") { if let day = date(String(one), zone) { current?.skips.insert(day.timeIntervalSince1970) } } }
            else if current?.fields[key] == nil { current?.fields[key] = (value, zone) }
        }
        // موعد تغير من سلسلة: نسخته الجديدة موجودة لحالها، فنشيل القديمة
        var moved: [String: Set<Double>] = [:]
        for event in list { if let id = event.fields["RECURRENCE-ID"], let at = date(id.value, id.zone) { moved[event.fields["UID"]?.value ?? "", default: []].insert(at.timeIntervalSince1970) } }
        let from = now.addingTimeInterval(-86400), to = now.addingTimeInterval(62 * 86400)
        var out: [(Date, JSONValue)] = []
        for event in list {
            guard event.fields["STATUS"]?.value != "CANCELLED", let begin = event.fields["DTSTART"], let start = date(begin.value, begin.zone) else { continue }
            let whole = begin.value.count == 8
            let end = event.fields["DTEND"].flatMap { date($0.value, $0.zone) } ?? start.addingTimeInterval(whole ? 86400 : 3600)
            var times = [start]
            if event.fields["RECURRENCE-ID"] == nil, let rule = event.fields["RRULE"]?.value { times = repeats(rule, start, begin.zone ?? .current, until: to) }
            let skips = event.skips.union(event.fields["RECURRENCE-ID"] == nil ? moved[event.fields["UID"]?.value ?? ""] ?? [] : [])
            for time in times where !skips.contains(time.timeIntervalSince1970) {
                let finish = time.addingTimeInterval(end.timeIntervalSince(start))
                guard finish > from, time < to else { continue }
                var item: [String: JSONValue] = ["name": .string(clean(event.fields["SUMMARY"]?.value ?? "")), "start": .number(time.timeIntervalSince1970 * 1000), "end": .number(finish.timeIntervalSince1970 * 1000), "day": .bool(whole)]
                if let place = event.fields["LOCATION"]?.value, !place.isEmpty { item["place"] = .string(clean(place)) }
                out.append((time, .object(item)))
            }
        }
        return out.sorted { $0.0 < $1.0 }.prefix(200).map(\.1)
    }

    /// أول نقطتين خارج علامات التنصيص
    private static func split(_ line: Substring) -> Substring.Index? {
        var quoted = false
        for i in line.indices { if line[i] == "\"" { quoted.toggle() } else if line[i] == ":", !quoted { return i } }
        return nil
    }

    private static func clean(_ text: String) -> String {
        String(text.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\N", with: " ").replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";").replacingOccurrences(of: "\\\\", with: "\\").prefix(200))
    }

    private static func zone(_ name: String) -> TimeZone? {
        TimeZone(identifier: name) ?? ["Arab Standard Time": "Asia/Riyadh", "Arabian Standard Time": "Asia/Dubai", "Egypt Standard Time": "Africa/Cairo", "GMT Standard Time": "Europe/London", "UTC": "UTC",
                                       "Eastern Standard Time": "America/New_York", "Central Standard Time": "America/Chicago", "Pacific Standard Time": "America/Los_Angeles", "W. Europe Standard Time": "Europe/Berlin", "Romance Standard Time": "Europe/Paris"][name].flatMap(TimeZone.init(identifier:))
    }

    static func date(_ value: String, _ zone: TimeZone?) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = value.hasSuffix("Z") ? TimeZone(identifier: "UTC") : zone ?? .current
        formatter.dateFormat = value.count == 8 ? "yyyyMMdd" : value.hasSuffix("Z") ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd'T'HHmmss"
        return formatter.date(from: value)
    }

    private static func repeats(_ rule: String, _ start: Date, _ zone: TimeZone, until limit: Date) -> [Date] {
        var fields: [String: String] = [:]
        for part in rule.split(separator: ";") { let pair = part.split(separator: "=", maxSplits: 1); if pair.count == 2 { fields[pair[0].uppercased()] = String(pair[1]) } }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let step = max(Int(fields["INTERVAL"] ?? "") ?? 1, 1), most = Int(fields["COUNT"] ?? "") ?? .max
        let last = min(fields["UNTIL"].flatMap { date($0, zone) }.map { $0.addingTimeInterval(fields["UNTIL"]!.count == 8 ? 86399 : 0) } ?? limit, limit)
        let names = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]
        let days = (fields["BYDAY"] ?? "").split(separator: ",").compactMap { item -> (Int, Int)? in names[String(item.suffix(2))].map { (Int(item.dropLast(2)) ?? 0, $0) } }
        let unit: Calendar.Component
        switch fields["FREQ"] { case "DAILY": unit = .day; case "WEEKLY": unit = .weekOfYear; case "MONTHLY": unit = .month; case "YEARLY": unit = .year; default: return [start] }
        let clock = calendar.dateComponents([.hour, .minute, .second], from: start)
        func at(_ day: Date) -> Date? { calendar.date(bySettingHour: clock.hour ?? 0, minute: clock.minute ?? 0, second: clock.second ?? 0, of: day) }
        var out: [Date] = [], total = 0
        for n in 0..<6000 {
            guard let base = calendar.date(byAdding: unit, value: n * step, to: start) else { break }
            var found: [Date] = [base]
            if unit == .weekOfYear, !days.isEmpty {
                // الأسبوع يبدأ الاثنين في المعيار
                let back = (calendar.component(.weekday, from: base) + 5) % 7
                found = days.compactMap { day in calendar.date(byAdding: .day, value: (day.1 + 5) % 7 - back, to: base).flatMap(at) }.sorted()
            } else if unit == .month, !days.isEmpty {
                let month = calendar.dateComponents([.year, .month], from: calendar.date(byAdding: .month, value: n * step, to: calendar.dateInterval(of: .month, for: start)!.start)!)
                let count = calendar.range(of: .day, in: .month, for: calendar.date(from: month)!)!.count
                found = days.flatMap { nth, weekday -> [Date] in
                    let all = (1...count).compactMap { d -> Date? in calendar.date(from: DateComponents(year: month.year, month: month.month, day: d)).flatMap { calendar.component(.weekday, from: $0) == weekday ? at($0) : nil } }
                    if nth == 0 { return all }
                    let i = nth > 0 ? nth - 1 : all.count + nth
                    return all.indices.contains(i) ? [all[i]] : []
                }.sorted()
            } else if unit == .day, !days.isEmpty { found = days.contains { $0.1 == calendar.component(.weekday, from: base) } ? [base] : [] }
            else if unit == .month || unit == .year, calendar.component(.day, from: base) != calendar.component(.day, from: start) { found = [] }
            for time in found where time >= start {
                guard time <= last, total < most else { return out }
                total += 1
                out.append(time)
            }
            if base > last { break }
        }
        return out
    }
}
