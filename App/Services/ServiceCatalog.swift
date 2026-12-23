import Foundation

/// خدمات نعرف عنوانها وطريقة دخولها. أي خدمة غيرها تنضاف بالرابط، أو يلقاها المساعد في سجل MCP الرسمي.
struct ServiceEntry: Identifiable, Hashable, Sendable {
    var name: String
    var about: String
    var kind: DirectLink.Kind
    /// ‎<…> جزء يكتبه المستخدم، مثل عنوان جهازه
    var url: String
    var auth: DirectLink.Auth?
    var authName: String?
    var headers: [String: String]?
    var help: String?
    var keyPage: String?
    var logo: String?
    var tools: [ServiceTool] = []
    var id: String { name + url }
    var needsAddress: Bool { url.isEmpty || url.contains("<") }

    static func find(_ query: String) -> [ServiceEntry] {
        let words = query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard !words.isEmpty else { return all }
        return all.filter { entry in words.contains { (entry.name + " " + entry.about + " " + (entry.logo ?? "")).lowercased().contains($0) } }
    }

    static func known(_ host: String) -> Bool { all.contains { !$0.needsAddress && URL(string: $0.url)?.host == host } }

    private static func get(_ name: String, _ about: String, _ path: String, _ query: [String: String]? = nil) -> ServiceTool {
        let call = ServiceEndpoint(path: path, query: query)
        return ServiceTool(slug: name, name: name, about: about, readOnly: true, fields: call.slots, call: call)
    }

    static var all: [ServiceEntry] { mcp + api }

    private static var mcp: [ServiceEntry] { [
        .init(name: "Notion", about: L("صفحاتك وقواعد بياناتك. ملاحظات ومهام"), kind: .mcp, url: "https://mcp.notion.com/mcp", auth: .oauth, logo: "notion"),
        .init(name: "Linear", about: L("مهام فريقك ومشاريعه"), kind: .mcp, url: "https://mcp.linear.app/mcp", auth: .oauth, logo: "linear"),
        .init(name: "GitHub", about: L("المستودعات والطلبات والمشاكل. كود"), kind: .mcp, url: "https://api.githubcopilot.com/mcp/readonly", auth: .bearer, help: L("أنشئ Fine-grained token بصلاحيات قراءة فقط."), keyPage: "https://github.com/settings/personal-access-tokens", logo: "github"),
        .init(name: "Todoist", about: L("مهامك اليومية"), kind: .mcp, url: "https://ai.todoist.net/mcp", auth: .oauth, logo: "todoist"),
        .init(name: "Sentry", about: L("أخطاء تطبيقاتك"), kind: .mcp, url: "https://mcp.sentry.dev/mcp", auth: .oauth, logo: "sentry"),
        .init(name: "Stripe", about: L("مدفوعاتك وعملاؤك. متجر ودخل"), kind: .mcp, url: "https://mcp.stripe.com", auth: .bearer, help: L("أنشئ Restricted key بصلاحيات قراءة فقط."), keyPage: "https://dashboard.stripe.com/apikeys", logo: "stripe"),
        .init(name: "Supabase", about: L("جداول قاعدة بياناتك"), kind: .mcp, url: "https://mcp.supabase.com/mcp?read_only=true", auth: .oauth, logo: "supabase"),
        .init(name: "monday", about: L("لوحات العمل والمهام"), kind: .mcp, url: "https://mcp.monday.com/mcp", auth: .oauth, logo: "monday"),
        .init(name: "ClickUp", about: L("المهام والمشاريع"), kind: .mcp, url: "https://mcp.clickup.com/mcp", auth: .oauth, logo: "clickup"),
        .init(name: "Canva", about: L("تصاميمك ومجلداتك"), kind: .mcp, url: "https://mcp.canva.com/mcp", auth: .oauth, logo: "canva"),
        .init(name: "PostHog", about: L("تحليلات موقعك وتطبيقك. زوار"), kind: .mcp, url: "https://mcp.posthog.com/mcp", auth: .oauth, logo: "posthog"),
        .init(name: "Hugging Face", about: L("نماذج وبيانات الذكاء الاصطناعي"), kind: .mcp, url: "https://huggingface.co/mcp", logo: "hugging_face"),
        .init(name: "DeepWiki", about: L("يشرح أي مستودع عام على GitHub"), kind: .mcp, url: "https://mcp.deepwiki.com/mcp"),
        .init(name: "Microsoft Learn", about: L("شروحات مايكروسوفت"), kind: .mcp, url: "https://learn.microsoft.com/api/mcp"),
        .init(name: "Cloudflare Docs", about: L("شروحات كلاودفلير"), kind: .mcp, url: "https://docs.mcp.cloudflare.com/mcp", logo: "cloudflare"),
        .init(name: "Zapier", about: L("آلاف التطبيقات من رابط واحد"), kind: .mcp, url: "", help: L("من صفحة Zapier MCP أنشئ خادم وانسخ رابطه أو مفتاحه."), keyPage: "https://mcp.zapier.com", logo: "zapier"),
        .init(name: "n8n", about: L("أتمتة على خادمك. أي سير عمل"), kind: .mcp, url: "", help: L("أضف MCP Server Trigger في n8n وانسخ رابطه."))
    ] }

    private static var api: [ServiceEntry] { [
        .init(name: "RSS", about: L("خلاصة أي موقع أخبار أو مدونة أو بودكاست"), kind: .api, url: ""),
        .init(name: "Google Sheets", about: L("جدول منشور أو مفتوح لأي شخص معه الرابط. مبيعات ومصروف"), kind: .api, url: "", logo: "googlesheets"),
        .init(name: L("تقويم ICS"), about: L("تقويم Google أو Outlook أو الدوري من رابط iCal"), kind: .api, url: "", help: L("في تقويم Google: إعدادات التقويم، ثم العنوان السري بتنسيق iCal.")),
        .init(name: "Home Assistant", about: L("أجهزة بيتك الذكي وحرارته واستهلاكه"), kind: .api, url: "http://homeassistant.local:8123/api", auth: .bearer, help: L("من ملفك في Home Assistant: الأمان، ثم Long-lived access tokens. العنوان المحلي يشتغل وأنت في البيت."),
              tools: [get("states", L("كل الأجهزة وحالاتها"), "/states"), get("state", L("حالة جهاز واحد"), "/states/{entity_id}")]),
        .init(name: "Airtable", about: L("جداولك في Airtable"), kind: .api, url: "https://api.airtable.com/v0", auth: .bearer, help: L("أنشئ Personal access token بصلاحيات data.records:read و schema.bases:read."), keyPage: "https://airtable.com/create/tokens", logo: "airtable",
              tools: [get("bases", L("قواعدك"), "/meta/bases"), get("tables", L("جداول قاعدة وحقولها"), "/meta/bases/{base}/tables"), get("records", L("صفوف جدول"), "/{base}/{table}", ["maxRecords": "{maxRecords}", "view": "{view}", "filterByFormula": "{filterByFormula}"])]),
        .init(name: "Moyasar", about: L("مدفوعات متجرك في ميسر"), kind: .api, url: "https://api.moyasar.com/v1", auth: .basic, help: L("المفتاح السري من لوحة ميسر، API Keys."), keyPage: "https://dashboard.moyasar.com",
              tools: [get("payments", L("آخر المدفوعات"), "/payments", ["page": "{page}", "status": "{status}"]), get("invoices", L("الفواتير"), "/invoices", ["page": "{page}"])])
    ] }
}
