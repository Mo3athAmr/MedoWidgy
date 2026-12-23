import Foundation

/// الأساس اللي يبني عليه المستخدم: قالب جاهز أو ويدجت من عنده.
struct ChatReference: Codable, Equatable, Identifiable {
    var isTemplate: Bool
    var definition: WidgetDefinition
    var id: String { definition.id }
}

struct ChatItem: Codable, Identifiable {
    enum Kind: Codable {
        case user(text: String, images: [Data])
        case assistant(String)
        case step(tool: String, note: String?, state: StepState)
        case widget(String)
        case failure(String)
        /// خدمة تنتظر مفتاح أو دخول
        case connect(String)
        /// ما عاد يُستخدم. باقي عشان المحادثات المحفوظة تنقرأ، وينحذف وقت التحميل.
        case handoff(String)
        /// قالب أو ويدجت اختاره المستخدم كأساس للتعديل
        case reference(ChatReference)
    }
    enum StepState: String, Codable { case running, done, failed }

    var id = UUID()
    var kind: Kind
}

/// قياس كل طلب: كم أخذ وقت وكم صرف. يظهر للمستخدم عشان ما ينصدم من الاستهلاك.
struct RunStats: Codable, Equatable {
    var started = Date()
    var ended: Date?
    var input = 0
    var cached = 0
    var output = 0
    var requests = 0

    mutating func add(_ usage: LLMUsage) {
        input += usage.input; cached += usage.cached; output += usage.output; requests += 1
    }
}

struct Conversation: Codable, Identifiable {
    var id = UUID()
    var title = L("محادثة جديدة")
    var updatedAt = Date()
    var items: [ChatItem] = []
    var transcript: [LLMMessage] = []
    /// المفتاح: معرّف رسالة المستخدم اللي بدأت الطلب
    var stats: [String: RunStats]?

    var widgetIDs: [String] {
        items.compactMap { item in
            switch item.kind {
            case .widget(let id): return id
            case .reference(let base): return base.id
            default: return nil
            }
        }
    }
}

/// صفوف العرض: كل خطوات الطلب الواحد تتجمع في صف واحد تحت رسالة المستخدم.
enum ChatRowModel: Identifiable {
    case item(ChatItem)
    case steps(id: UUID, [ChatItem], RunStats?)

    var id: UUID {
        switch self {
        case .item(let item): return item.id
        // معرّف مختلف عن رسالة المستخدم نفسها، وثابت مع زيادة الخطوات
        case .steps(let id, _, _): return id
        }
    }

    static func rows(_ conversation: Conversation) -> [ChatRowModel] {
        var out: [ChatRowModel] = []
        var user: ChatItem?
        var steps: [ChatItem] = [], rest: [ChatItem] = []
        func flush() {
            if let user { out.append(.item(user)) }
            if let first = steps.first { out.append(.steps(id: first.id, steps, user.flatMap { conversation.stats?[$0.id.uuidString] })) }
            out += rest.map { .item($0) }
            steps = []; rest = []
        }
        for item in conversation.items {
            switch item.kind {
            case .user: flush(); user = item
            case .step: steps.append(item)
            default: rest.append(item)
            }
        }
        flush()
        return out
    }
}

#if DEBUG
extension Conversation {
    /// ‎-demoChat running أو done عند التشغيل: محادثة ثابتة للقطات الشاشة.
    static func demo(running: Bool) -> Conversation {
        var chat = Conversation(title: L("أوقات الصلاة"))
        let user = ChatItem(kind: .user(text: L("سوّ لي ويدجت أوقات الصلاة في الرياض، وأبيه بسيط"), images: []))
        let tools = [("fetch_url", "api.aladhan.com"), ("write_widget", ""), ("render_widget", L("بعد العشاء، بدون نت")), ("edit_widget", "")]
        chat.items = [user] + (0..<4).flatMap { _ in tools }.map { ChatItem(kind: .step(tool: $0.0, note: $0.1, state: .done)) } + [ChatItem(kind: .widget("prayer"))]
        if !running { chat.items.append(ChatItem(kind: .assistant(L("جاهز. يعرض الصلاة الجاية والباقي عليها، ويتحدث لحاله كل يوم.")))) }
        chat.stats = [user.id.uuidString: RunStats(started: Date(timeIntervalSinceNow: -214), ended: running ? nil : Date(), input: 186_000, cached: 151_000, output: 9_400, requests: 8)]
        return chat
    }
}
#endif
