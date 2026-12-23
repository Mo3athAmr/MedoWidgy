import SwiftUI
import WebKit

/// شعارات الخدمات والمزودين. تنجاب من المصدر وقت الحاجة وتنحفظ PNG في المساحة المشتركة، فيقرأها الويدجت.
/// الشعارات أغلبها SVG والآيفون ما يفتحه مباشرة، فنرسمه مرة وحدة بصفحة ويب مخفية.
@MainActor
final class LogoStore {
    static let shared = LogoStore()
    /// ‎ai-openai: شعار مزود ذكاء، بلون واحد يتبع مظهر التطبيق. غيره: تطبيق من كومبوسيو بألوانه.
    nonisolated static let aiPrefix = "ai-"

    private var memory: [String: UIImage] = [:]
    private var running: [String: Task<UIImage?, Never>] = [:]
    private var failed: [String: Date] = [:]

    func setUp() {
        ImageStore.logoLoader = { slug in await LogoStore.shared.image(slug) }
    }

    func cached(_ slug: String) -> UIImage? {
        if let image = memory[slug] { return image }
        guard let image = UIImage(contentsOfFile: ImageStore.logoFile(slug).path) else { return nil }
        memory[slug] = image
        return image
    }

    func image(_ slug: String) async -> UIImage? {
        if let image = cached(slug) { return image }
        if let last = failed[slug], Date().timeIntervalSince(last) < 120 { return nil }
        if let task = running[slug] { return await task.value }
        let task = Task { await fetch(slug) }
        running[slug] = task
        let image = await task.value
        running[slug] = nil
        if let image {
            memory[slug] = image
            try? image.pngData()?.write(to: ImageStore.logoFile(slug), options: .atomic)
        } else { failed[slug] = Date() }
        return image
    }

    private func sources(_ slug: String) -> [String] {
        if slug.hasPrefix(Self.aiPrefix) { return ["https://models.dev/logos/\(slug.dropFirst(Self.aiPrefix.count)).svg"] }
        if let direct = ServiceBook.links().first(where: { $0.slug == slug })?.direct {
            if let logo = direct.logo { return ["https://logos.composio.dev/api/\(logo)"] }
            guard !direct.isLocal, !direct.host.isEmpty else { return [] }
            // موقع الخدمة نفسه، بدون جزء mcp أو api
            let parts = direct.host.split(separator: "."), site = parts.count > 2 && ["mcp", "api", "www", "docs"].contains(parts[0]) ? parts.dropFirst().joined(separator: ".") : direct.host
            return ["https://\(site)/apple-touch-icon.png", "https://\(site)/favicon.ico", "https://\(site)/favicon.svg"]
        }
        return [Composio.shared.toolkit(slug)?.logo, "https://logos.composio.dev/api/\(slug)"].compactMap { $0 }
    }

    private func fetch(_ slug: String) async -> UIImage? {
        for source in sources(slug) {
            guard let url = URL(string: source), url.scheme == "https",
                  let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12)),
                  (response as? HTTPURLResponse)?.statusCode == 200, data.count < 1_500_000 else { continue }
            if let image = UIImage(data: data) { return image.fitted(240) }
            if let image = await Self.draw(svg: data) { return image }
        }
        return nil
    }

    /// يرسم SVG على خلفية شفافة. داخل ‎<img> ما يشتغل أي سكربت من الملف.
    static func draw(svg data: Data, side: CGFloat = 80) async -> UIImage? {
        guard String(decoding: data.prefix(2000), as: UTF8.self).contains("<svg") else { return nil }
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: side, height: side), configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        // لازم تكون داخل نافذة عشان ترسم. نحطها خلف كل شي
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        window?.insertSubview(web, at: 0)
        defer { web.removeFromSuperview() }
        let waiter = Waiter()
        web.navigationDelegate = waiter
        web.loadHTMLString("""
        <html><head><meta name="viewport" content="width=\(Int(side)),initial-scale=1"></head><body style="margin:0;background:transparent">
        <img style="width:\(Int(side))px;height:\(Int(side))px;object-fit:contain;display:block" src="data:image/svg+xml;base64,\(data.base64EncodedString())"></body></html>
        """, baseURL: nil)
        guard await waiter.wait() else { return nil }
        let shot = WKSnapshotConfiguration()
        shot.rect = CGRect(x: 0, y: 0, width: side, height: side)
        shot.snapshotWidth = NSNumber(value: Double(side))
        guard let image = try? await web.takeSnapshot(configuration: shot), let cg = image.cgImage else { return nil }
        return UIImage(cgImage: cg)
    }

    private final class Waiter: NSObject, WKNavigationDelegate {
        private var continuation: CheckedContinuation<Bool, Never>?
        private var done: Bool?

        func wait() async -> Bool {
            if let done { return done }
            Task { try? await Task.sleep(for: .seconds(6)); finish(false) }
            return await withCheckedContinuation { continuation = $0 }
        }

        private func finish(_ ok: Bool) {
            guard done == nil else { return }
            done = ok
            continuation?.resume(returning: ok)
            continuation = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(false) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(false) }
    }

    // MARK: مزودين الذكاء

    /// شعار المزود من موقعه، أو من صاحب الموديل إذا اسمه مثل ‎google/gemini.
    static func ai(host: String) -> String? {
        let known = [("anthropic.com", "anthropic"), ("openai.com", "openai"), ("chatgpt.com", "openai"), ("openrouter.ai", "openrouter"), ("opencode.ai", "opencode"),
                     ("googleapis.com", "google"), ("groq.com", "groq"), ("deepseek.com", "deepseek"), ("x.ai", "xai"), ("mistral.ai", "mistral"), ("together.xyz", "togetherai"),
                     ("moonshot", "moonshotai"), ("z.ai", "zai"), ("bigmodel.cn", "zhipuai"), ("fireworks.ai", "fireworks-ai"), ("cerebras.ai", "cerebras"), ("huggingface.co", "huggingface"),
                     ("perplexity.ai", "perplexity"), ("cohere", "cohere"), ("nvidia.com", "nvidia"), ("azure.com", "azure"), ("minimax", "minimax"), ("dashscope", "alibaba")]
        return known.first { host == $0.0 || host.hasSuffix("." + $0.0) || (!$0.0.contains(".") && host.contains($0.0)) }.map { aiPrefix + $0.1 }
    }

    static func ai(model: String) -> String? {
        let name = model.lowercased()
        let owners = ["openai": "openai", "anthropic": "anthropic", "google": "google", "x-ai": "xai", "deepseek": "deepseek", "meta-llama": "llama", "mistralai": "mistral",
                      "qwen": "alibaba", "moonshotai": "moonshotai", "z-ai": "zai", "nvidia": "nvidia", "cohere": "cohere", "perplexity": "perplexity", "minimax": "minimax", "openrouter": "openrouter"]
        if let slash = name.firstIndex(of: "/") { return owners[String(name[..<slash])].map { aiPrefix + $0 } }
        let starts = [("gpt", "openai"), ("o1", "openai"), ("o3", "openai"), ("o4", "openai"), ("codex", "openai"), ("claude", "anthropic"), ("gemini", "google"), ("gemma", "google"),
                      ("grok", "xai"), ("deepseek", "deepseek"), ("llama", "llama"), ("mistral", "mistral"), ("qwen", "alibaba"), ("kimi", "moonshotai"), ("glm", "zai"), ("minimax", "minimax")]
        return starts.first { name.hasPrefix($0.0) }.map { aiPrefix + $0.1 }
    }
}

/// شعار بمقاس ثابت. وقت التحميل أو إذا ما توفر يظهر أول حرف من الاسم.
struct Logo: View {
    let slug: String?
    let name: String
    var side: CGFloat = 32
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).renderingMode(slug?.hasPrefix(LogoStore.aiPrefix) == true ? .template : .original)
                    .resizable().aspectRatio(contentMode: .fit).foregroundStyle(.primary)
            } else {
                Text(name.first.map { String($0).uppercased() } ?? "").font(.system(size: side * 0.5, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                    .frame(width: side, height: side).background(.quaternary.opacity(0.6), in: .circle)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
        .task(id: slug) {
            guard let slug else { image = nil; return }
            image = LogoStore.shared.cached(slug)
            if image == nil { image = await LogoStore.shared.image(slug) }
        }
    }
}
