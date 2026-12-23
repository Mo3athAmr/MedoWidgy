import CryptoKit
import Foundation
import ImageIO
import UIKit

typealias ImageMap = [String: UIImage]

/// الويدجت ما يقدر يحمّل صور وقت العرض، فنحمّلها ونصغّرها قبل.
enum ImageStore {
    /// التطبيق يحط هنا دالة تجيب الشعار الناقص. الويدجت يقرأ المحفوظ فقط.
    nonisolated(unsafe) static var logoLoader: (@Sendable (String) async -> UIImage?)?
    static let logoPrefix = "logo:"

    static func logoFile(_ slug: String) -> URL {
        let clean = slug.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return SharedStore.shared.root.appendingPathComponent("images").appendingPathComponent("logo-" + clean + ".png")
    }

    static func urls(in tree: JSONValue) -> [String] {
        var found: [String] = []
        func walk(_ v: JSONValue) {
            switch v {
            case .array(let a): a.forEach(walk)
            case .object(let o):
                if o["type"]?.stringValue == "image", let u = o["url"]?.stringValue, !found.contains(u) {
                    found.append(u)
                }
                o.keys.sorted().forEach { walk(o[$0] ?? .null) }
            default: break
            }
        }
        walk(tree)
        return found
    }

    static func load(_ urls: [String], hosts: [String]) async -> ImageMap {
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for url in urls.prefix(16) {
                group.addTask { (url, await image(url, hosts: hosts)) }
            }
            var map: ImageMap = [:]
            for await (url, image) in group { if let image { map[url] = image } }
            return map
        }
    }

    /// من الجهاز فقط وبدون انتظار، للنشاط الحي. أبل ترفضه إذا صورته أكبر من مكانها، فنصغرها.
    static func cached(_ urls: [String]) -> ImageMap {
        var map: ImageMap = [:]
        for raw in urls.prefix(8) {
            if let image = downsample(CGImageSourceCreateWithURL(file(raw) as CFURL, nil), side: 210) { map[raw] = image }
        }
        return map
    }

    private static func file(_ raw: String) -> URL {
        if raw.hasPrefix(logoPrefix) { return logoFile(String(raw.dropFirst(logoPrefix.count))) }
        let hash = SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined()
        return SharedStore.shared.root.appendingPathComponent("images").appendingPathComponent(String(hash.prefix(32)))
    }

    private static func image(_ raw: String, hosts: [String]) async -> UIImage? {
        if raw.hasPrefix(logoPrefix) {
            if let saved = downsample(CGImageSourceCreateWithURL(file(raw) as CFURL, nil), side: 240) { return saved }
            return await logoLoader?(String(raw.dropFirst(logoPrefix.count)))
        }
        guard let url = URL(string: raw), url.scheme == "https",
              ScriptHTTP.matches(url.host, hosts) else { return nil }
        let file = Self.file(raw)

        if let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
           let modified = attrs[.modificationDate] as? Date, Date().timeIntervalSince(modified) < 7 * 86400,
           let cached = downsample(CGImageSourceCreateWithURL(file as CFURL, nil)) { return cached }

        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("MedoWidgy/1.9 (iPhone)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 8_000_000,
              let small = downsample(CGImageSourceCreateWithData(data as CFData, nil)) else { return nil }
        if let png = small.pngData() { try? png.write(to: file, options: .atomic) }
        return small
    }

    private static func downsample(_ source: CGImageSource?, side: Int = 600) -> UIImage? {
        guard let source else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: side
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
