import Foundation
import Network
import Observation
import UIKit
import WidgetKit

@Observable @MainActor
final class ChatStore {
    static let shared = ChatStore()

    private(set) var conversations: [Conversation] = []
    var currentID: UUID
    /// المحادثة اللي يشتغل عليها الوكيل الآن. تقدر تتصفح غيرها وهو شغال.
    private(set) var runningID: UUID?
    private(set) var status = ""
    /// يتغير مع كل تعديل على أي ويدجت، عشان المعاينات تعيد الرسم.
    private(set) var widgetRevision = 0
    /// نص ينتقل من المحسّن أو المكتبة إلى خانة الكتابة.
    var draftText = ""
    /// قالب أو ويدجت ينتظر كلام المستخدم. يظهر كامل في المحادثة قبل الإرسال.
    private(set) var pending: ChatReference?

    private var task: Task<Void, Never>?
    /// الطلب الجاري للموديل لحاله: نقطعه لما يقاطع المستخدم بدون ما نوقف الشغل كله.
    private var request: Task<LLMReply, Error>?
    private var steering: [[JSONValue]] = []
    /// أساس الرسالة الجاية، يقرأه الوكيل قبل ما يبدأ
    private var opening: ChatReference?
    private let file = URL.applicationSupportDirectory.appendingPathComponent("chats.json")

    private init() {
        var saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Conversation].self, from: $0) } ?? []
        // بطاقات «تطبيق Claude» من نسخة سابقة
        for c in saved.indices { saved[c].items.removeAll { if case .handoff = $0.kind { return true } else { return false } } }
        // خطوة كانت شغالة وقت ما انقفل التطبيق
        for c in saved.indices {
            for i in saved[c].items.indices {
                if case .step(let tool, let note, .running) = saved[c].items[i].kind { saved[c].items[i].kind = .step(tool: tool, note: note, state: .failed) }
            }
        }
        saved.sort { $0.updatedAt > $1.updatedAt }
        if saved.first?.items.isEmpty != true { saved.insert(Conversation(), at: 0) }
        #if DEBUG
        if let state = UserDefaults.standard.string(forKey: "demoChat") {
            var demo = Conversation.demo(running: state == "running")
            saved.insert(demo, at: 0)
        }
        #endif
        conversations = saved
        currentID = saved[0].id
        #if DEBUG
        if UserDefaults.standard.string(forKey: "demoChat") == "running" { runningID = currentID; status = L("يعدّل التصميم") }
        #endif
    }

    #if DEBUG
    /// محادثة جاهزة للقطات الشاشة، بدون ما تنحفظ
    func show(_ demo: Conversation) { conversations.removeAll { $0.title == demo.title }; conversations.insert(demo, at: 0); currentID = demo.id }
    #endif

    private var index: Int { conversations.firstIndex { $0.id == currentID } ?? 0 }
    var current: Conversation { conversations[index] }
    /// هل المحادثة المفتوحة هي الشغالة
    var isRunning: Bool { runningID == currentID }
    var isBusyElsewhere: Bool { runningID != nil && runningID != currentID }

    func newConversation() {
        guard !current.items.isEmpty else { return }
        conversations.removeAll { $0.items.isEmpty }
        conversations.insert(Conversation(), at: 0)
        currentID = conversations[0].id
    }

    func open(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        currentID = id
    }

    func delete(_ ids: Set<UUID>) {
        if let runningID, ids.contains(runningID) { stop() }
        conversations.removeAll { ids.contains($0.id) }
        if conversations.isEmpty { conversations = [Conversation()] }
        if !conversations.contains(where: { $0.id == currentID }) { currentID = conversations[0].id }
        save()
    }

    func widgetsChanged() {
        widgetRevision += 1
        WidgetCenter.shared.reloadAllTimelines()
        Task { await LiveCenter.shared.syncAll() }
    }

    /// ينشر المسودة كما هي، حتى لو توقف الوكيل قبل ما ينشرها.
    func publishDraft(_ id: String) {
        guard var def = SharedStore.shared.draft(id) else { return }
        def.updatedAt = Date()
        SharedStore.shared.publish(def)
        widgetsChanged()
    }

    // MARK: الأساس (‎# والقوالب)

    /// يفتح القالب أو الويدجت كامل في المحادثة. محادثة عن شي ثاني ما نخلطها معه.
    func attach(_ def: WidgetDefinition, template: Bool) {
        if !current.items.isEmpty, !isRunning, template || !current.widgetIDs.contains(def.id) { newConversation() }
        pending = ChatReference(isTemplate: template, definition: def)
    }

    func detach() { pending = nil }

    // MARK: الإرسال

    func send(_ text: String, images: [UIImage] = [], colors: [ImageColors] = []) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isBusyElsewhere, !clean.isEmpty || !images.isEmpty else { return }
        let jpegs = images.compactMap { $0.fitted(1000).jpegData(compressionQuality: 0.75) }
        var blocks: [JSONValue] = jpegs.map {
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": .string($0.base64EncodedString())]]
        }
        if !colors.isEmpty {
            let lines = colors.enumerated().map { "Picture \($0.offset + 1)\($0.element.isolated ? ", subject only without its background" : ""): \($0.element.description)" }
            blocks.append(["type": "text", "text": .string("Exact colors measured by the app from the attached pictures, with their share. Trust these values over your own reading of the picture; decide from the picture which belong to the subject. If the user wants quieter colors use the calmer versions:\n" + lines.joined(separator: "\n"))])
        }
        let fallback = pending == nil ? L("سوّ ويدجت مستوحى من هذي الصورة.") : L("طبّق ألوان هذي الصورة على هذا التصميم، بدون ما تغير أي شي ثاني.")
        blocks.append(["type": "text", "text": .string(clean.isEmpty ? fallback : clean)])

        let i = index
        if conversations[i].items.isEmpty { conversations[i].title = String((clean.isEmpty ? L("من صورة") : clean).prefix(40)) }
        if let base = pending, !isRunning {
            pending = nil
            var ready = base
            if base.isTemplate {
                // نسخة خاصة كمسودة: الوكيل يعدل عليها بدل ما يعيد كتابة القالب من جديد
                ready.definition.id = WidgetDefinition.newID()
                ready.definition.updatedAt = Date()
                SharedStore.shared.saveDraft(ready.definition)
            }
            conversations[i].items.append(ChatItem(kind: .reference(ready)))
            opening = ready
        }
        conversations[i].items.append(ChatItem(kind: .user(text: clean, images: jpegs)))
        conversations[i].updatedAt = Date()

        if isRunning {
            // مقاطعة: نوقف الرد الجاري فقط، ونكمل من نفس السياق مع الكلام الجديد
            steering.append(blocks)
            status = L("يقرأ تعديلك")
            request?.cancel()
            return
        }
        conversations[i].transcript = Self.appending(blocks, to: conversations[i].transcript)
        start()
    }

    /// يكمل من نفس المكان بعد انقطاع أو حد استخدام.
    func resume() {
        guard runningID == nil, let last = current.transcript.last else { return }
        let i = index
        if case .failure = conversations[i].items.last?.kind { conversations[i].items.removeLast() }
        if last.role == "assistant" {
            conversations[i].transcript.append(.user([["type": "text", "text": .string(L("كمّل من وين وقفت."))]]))
        }
        start()
    }

    func stop() {
        task?.cancel()
        request?.cancel()
    }

    static func appending(_ blocks: [JSONValue], to transcript: [LLMMessage]) -> [LLMMessage] {
        var out = transcript
        if out.last?.role == "user" { out[out.count - 1].content += blocks } else { out.append(.user(blocks)) }
        return out
    }

    private func start() {
        let id = currentID
        runningID = id
        steering = []
        setStatus(L("يفكر"))
        BackgroundWork.shared.begin(title: current.title)
        // السؤال عن الإشعارات ما يوقف الشغل
        BackgroundWork.shared.askPermission()
        task = Task {
            let ok = await run(id)
            runningID = nil
            status = ""
            request = nil
            save()
            BackgroundWork.shared.end(success: ok)
        }
    }

    private func setStatus(_ text: String) {
        status = text
        BackgroundWork.shared.update(text)
    }

    private func update(_ id: UUID, _ change: (inout Conversation) -> Void) {
        guard let i = conversations.firstIndex(where: { $0.id == id }) else { return }
        change(&conversations[i])
        conversations[i].updatedAt = Date()
    }

    private func conversation(_ id: UUID) -> Conversation? { conversations.first { $0.id == id } }

    private func count(_ usage: LLMUsage, _ id: UUID, _ run: String) {
        update(id) { $0.stats?[run]?.add(usage) }
    }

    // MARK: حلقة الوكيل

    private func run(_ id: UUID) async -> Bool {
        let settings = AppSettings.shared
        var client = settings.client
        client.conversation = id.uuidString.lowercased()
        var tools = AgentTools(vision: settings.provider.vision)
        let nativeSearch = settings.provider.kind.hasNativeSearch && settings.provider.webSearch
        let system = Prompts.agent(canSearch: settings.provider.webSearch, vision: settings.provider.vision)

        guard let conversation = conversation(id) else { return false }
        for block in conversation.transcript.flatMap(\.content) where block["type"]?.stringValue == "tool_use" { tools.track(block["name"]?.stringValue ?? "", block["input"] ?? [:]) }
        for widget in conversation.widgetIDs { tools.track(widget: widget) }
        var runKey = openStats(id)
        defer { update(id) { $0.stats?[runKey]?.ended = Date() } }

        var guardian = RunGuard()
        var published: String?

        await introduce(id, tools)
        tools.target = conversation.widgetIDs.last
        tools.lock = tools.target == nil ? .none : ScopeLock.detect(lastRequest(id))
        if tools.lock != .none { note(tools.lock.rule, id) }

        do {
            while true {
                try Task.checkCancellation()
                if absorbSteering(id, &guardian) {
                    // الخطوات الجاية تنحسب على الرسالة الجديدة
                    update(id) { $0.stats?[runKey]?.ended = Date() }
                    runKey = openStats(id)
                    tools.lock = tools.target == nil ? .none : ScopeLock.detect(lastRequest(id))
                    if tools.lock != .none { note(tools.lock.rule, id) }
                }
                guard let current = self.conversation(id) else { return false }
                setStatus(L("يفكر"))

                // نوقف البحث المدمج إذا استهلك نصيبه، والباقي بنفس الأدوات عشان الكاش
                client.config.webSearch = nativeSearch && guardian.allowsSearch
                let definitions = AgentTools.definitions + AgentTools.serviceTools + (settings.provider.webSearch && !nativeSearch ? [AgentTools.searchTool] : [])
                guard let reply = try await ask(client, id, system, Self.trimmed(current.transcript), definitions) else { continue }
                count(reply.usage, id, runKey)
                guardian.searched(reply.searches)

                let calls = reply.blocks.filter { $0["type"]?.stringValue == "tool_use" }
                if calls.isEmpty {
                    if !reply.blocks.isEmpty { update(id) { $0.transcript.append(LLMMessage(role: "assistant", content: reply.blocks)) } }
                    if reply.stopReason == "pause_turn", !guardian.isStalled { continue }
                    if !steering.isEmpty { continue }
                    if reply.stopReason == "refusal" {
                        update(id) { $0.items.append(ChatItem(kind: .failure(L("الموديل اعتذر عن هذا الطلب. جرب تصيغه بشكل ثاني.")))) }
                        return false
                    }
                    // خلص ونسي النشر: المسودة السليمة ما تضيع
                    if let ready = guardian.ready { publishDraft(ready); published = ready }
                    done(id, published)
                    return true
                }

                var results: [JSONValue] = []
                for call in calls {
                    let name = call["name"]?.stringValue ?? "", input = call["input"] ?? [:]
                    let step = ChatItem(kind: .step(tool: name, note: nil, state: .running))
                    update(id) { $0.items.append(step) }
                    setStatus(AgentTools.label(name).title)

                    var outcome: ToolOutcome
                    switch guardian.check(name, input) {
                    case .refuse(let why): outcome = .text(why, error: true, note: L("تخطى التكرار"))
                    case .go:
                        tools.track(name, input)
                        outcome = Task.isCancelled ? .text("Stopped by the user.", error: true) : await tools.run(name, input)
                        guardian.finished(name, ok: !outcome.isError, widget: outcome.widgetID)
                    }
                    finish(step, id, note: outcome.note, state: outcome.isError ? .failed : .done)
                    if let service = outcome.connect { ask(for: service, id) }
                    if let widget = outcome.widgetID {
                        tools.track(widget: widget)
                        widgetRevision += 1
                        if tools.target == nil { tools.target = widget }
                        if name == "publish_widget", !outcome.isError { published = widget }
                        show(widget, id)
                    }
                    var result: JSONValue = ["type": "tool_result", "tool_use_id": call["id"] ?? "", "content": .array(outcome.blocks)]
                    if outcome.isError { result["is_error"] = true }
                    results.append(result)
                }
                // الطلب ونتائجه ينحفظون مع بعض، عشان الإيقاف ما يخرب المحادثة
                update(id) {
                    $0.transcript.append(LLMMessage(role: "assistant", content: reply.blocks))
                    $0.transcript.append(.user(results))
                }
                save()

                if guardian.isStalled {
                    if let ready = guardian.ready ?? published {
                        if guardian.ready != nil { publishDraft(ready) }
                        update(id) { $0.items.append(ChatItem(kind: .assistant(L("جهزت لك الويدجت. وقفت التجارب لأنها صارت تتكرر بدون فايدة.")))) }
                        done(id, ready)
                        return true
                    }
                    throw LLMError(message: L("الوكيل صار يكرر نفس الخطوات، فوقفته عشان ما يصرف باقتك. وضّح الطلب أكثر أو جرب موديل أقوى."))
                }
            }
        } catch {
            let cancelled = Task.isCancelled || error is CancellationError
            update(id) { c in
                for n in c.items.indices {
                    if case .step(let tool, let note, .running) = c.items[n].kind { c.items[n].kind = .step(tool: tool, note: note, state: .failed) }
                }
                c.items.append(ChatItem(kind: .failure(cancelled ? L("توقف.") : error.localizedDescription)))
            }
            if !cancelled {
                BackgroundWork.shared.notify(title: L("توقف الشغل على الويدجت"), body: error.localizedDescription, conversation: id)
            }
            return false
        }
    }

    private func lastRequest(_ id: UUID) -> String {
        for item in (conversation(id)?.items ?? []).reversed() { if case .user(let text, _) = item.kind { return text } }
        return ""
    }

    private func note(_ text: String, _ id: UUID) {
        update(id) { $0.transcript = Self.appending([["type": "text", "text": .string(text)]], to: $0.transcript) }
    }

    /// يعطي الوكيل القالب كامل بسكربته وصورته، أو آخر نسخة إذا المستخدم عدّل بيده بينهم.
    private func introduce(_ id: UUID, _ tools: AgentTools) async {
        let base = opening
        opening = nil
        guard let widget = base?.id ?? conversation(id)?.widgetIDs.last, let def = SharedStore.shared.working(widget) else { return }
        let edited = SharedStore.shared.takeHandEdited(widget)
        guard base != nil || edited else { return }
        setStatus(L("يقرأ التصميم"))
        var intro: String
        if let base {
            intro = base.isTemplate
                ? "The user picked the ready-made template «\(def.name)» as the base. The app already made a copy for them: widget id \(def.id), saved as a draft. Work on this copy with edit_widget, recolor_widget, set_font or fill_template. Do not rewrite it and do not start another widget."
                : "The user picked their own widget «\(def.name)», id \(def.id), to change. Work on it directly."
            intro += " Change only what the user asks. Everything else stays exactly as it is, then publish_widget.\n"
        } else {
            intro = "The user edited this widget by hand since you last saw it. This is how it looks now. Keep their changes.\n"
        }
        let colors = await tools.palette(def).map { $0.now == $0.original ? $0.now : "\($0.now) (was \($0.original))" }.joined(separator: ", ")
        var blocks: [JSONValue] = [["type": "text", "text": .string(intro + "Palette: \(colors)\n" + tools.describe(def))]]
        if tools.vision { blocks += await tools.pictures(def) }
        update(id) { $0.transcript = Self.appending(blocks, to: $0.transcript) }
    }

    /// طلب واحد للموديل. يعيد المحاولة لحاله إذا انقطع النت، ويرجع nil إذا قاطعه المستخدم.
    private func ask(_ client: LLMClient, _ id: UUID, _ system: String, _ messages: [LLMMessage], _ definitions: [LLMTool]) async throws -> LLMReply? {
        var attempt = 0
        while true {
            let kept = conversation(id)?.items.count ?? 0
            let live = LiveText()
            let work = Task {
                try await client.complete(system: system, messages: messages, tools: definitions) { [weak self] event in
                    self?.receive(event, id, live)
                }
            }
            request = work
            do {
                let reply = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                return reply
            } catch {
                // نشيل النص الناقص، عشان ما يتكرر مع المحاولة الجاية. رسايل المستخدم الجديدة تبقى
                update(id) { c in
                    c.items = c.items.enumerated().filter { n, item in
                        if n < kept { return true }
                        if case .user = item.kind { return true }
                        return false
                    }.map(\.element)
                }
                try Task.checkCancellation()
                if !steering.isEmpty { return nil }
                attempt += 1
                guard Self.isTemporary(error), attempt <= (error is LLMError ? 3 : 8) else { throw error }
                setStatus(L("انقطع الاتصال، يحاول يرجع"))
                await Self.waitForNetwork()
                try await Task.sleep(for: .seconds(min(Double(attempt * attempt), 20)))
            }
        }
    }

    private final class LiveText { var item: UUID? }

    private func receive(_ event: LLMEvent, _ id: UUID, _ live: LiveText) {
        switch event {
        case .text(let piece):
            setStatus(L("يكتب"))
            if live.item == nil {
                let item = ChatItem(kind: .assistant(""))
                live.item = item.id
                update(id) { $0.items.append(item) }
            }
            update(id) { c in
                guard let n = c.items.lastIndex(where: { $0.id == live.item }), case .assistant(let old) = c.items[n].kind else { return }
                c.items[n].kind = .assistant(old + piece)
            }
        case .toolStarted(let name): setStatus(AgentTools.label(name).title)
        case .searching:
            setStatus(L("يبحث في الويب"))
            live.item = nil
            update(id) { $0.items.append(ChatItem(kind: .step(tool: "web_search", note: nil, state: .done))) }
        }
    }

    /// يفتح عداد الوقت والاستهلاك لآخر رسالة من المستخدم.
    private func openStats(_ id: UUID) -> String {
        let user = conversation(id)?.items.last { if case .user = $0.kind { return true } else { return false } }
        let key = (user?.id ?? id).uuidString
        update(id) { c in
            var stats = c.stats ?? [:]
            if stats[key] == nil { stats[key] = RunStats() }
            stats[key]?.ended = nil
            c.stats = stats
        }
        return key
    }

    private func absorbSteering(_ id: UUID, _ guardian: inout RunGuard) -> Bool {
        guard !steering.isEmpty else { return false }
        let blocks = steering.flatMap { $0 }
        steering = []
        guardian.steer()
        let intro: JSONValue = ["type": "text", "text": "The user adds this while you work. Keep everything already built and decided, and apply this as a change to it:"]
        update(id) { $0.transcript = Self.appending([intro] + blocks, to: $0.transcript) }
        return true
    }

    private func finish(_ step: ChatItem, _ id: UUID, note: String?, state: ChatItem.StepState) {
        update(id) { c in
            guard let n = c.items.lastIndex(where: { $0.id == step.id }), case .step(let tool, _, _) = c.items[n].kind else { return }
            c.items[n].kind = .step(tool: tool, note: note, state: state)
        }
    }

    /// بطاقة وحدة لكل ويدجت بعد آخر رسالة للمستخدم، تظهر من أول مسودة وتتحدث في مكانها.
    private func show(_ widget: String, _ id: UUID) {
        update(id) { c in
            let from = c.items.lastIndex { if case .user = $0.kind { return true } else { return false } } ?? 0
            let shown = c.items[from...].contains { if case .widget(widget) = $0.kind { return true } else { return false } }
            if !shown { c.items.append(ChatItem(kind: .widget(widget))) }
        }
    }

    /// بطاقة المفتاح أو الدخول، مرة وحدة لكل خدمة في آخر المحادثة
    private func ask(for service: String, _ id: UUID) {
        update(id) { c in
            c.items.removeAll { if case .connect(service) = $0.kind { return true } else { return false } }
            c.items.append(ChatItem(kind: .connect(service)))
        }
    }

    /// اكتمل الربط: المحادثة تكمل لحالها من مكانها.
    func connected(_ service: String) {
        guard !isBusyElsewhere, current.items.contains(where: { if case .connect(service) = $0.kind { return true } else { return false } }) else { return }
        send(L("ربطت \(ServiceBook.links().first { $0.slug == service }?.name ?? service). كمّل."))
    }

    private func done(_ id: UUID, _ widget: String?) {
        guard let widget, let def = SharedStore.shared.widget(widget) else {
            BackgroundWork.shared.notify(title: L("رد الوكيل عليك"), body: conversation(id)?.title ?? "", conversation: id)
            return
        }
        BackgroundWork.shared.notify(title: L("ويدجت «\(def.name)» جاهز 🎉"), body: L("اضغط عشان تشوفه وتضيفه لشاشتك."), conversation: id)
    }

    // MARK: الشبكة والسياق

    static func isTemporary(_ error: Error) -> Bool {
        if let error = error as? LLMError { return error.retryable }
        guard let error = error as? URLError else { return false }
        return [.networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotConnectToHost, .cannotFindHost,
                .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .cancelled].contains(error.code)
    }

    private static func waitForNetwork() async {
        for await path in NWPathMonitor() where path.status == .satisfied { return }
    }

    /// لقطات المعاينة القديمة تكلف وما تفيد. نشيلها على دفعات من ثلاث، عشان بداية المحادثة تبقى ثابتة ويشتغل الكاش.
    static func trimmed(_ messages: [LLMMessage]) -> [LLMMessage] {
        var out = messages
        let withShots = out.indices.filter { i in
            out[i].role == "user" && out[i].content.contains { block in
                block["content"]?.arrayValue?.contains { $0["type"]?.stringValue == "image" } ?? false
            }
        }
        let drop = max(0, (withShots.count - 2) / 3 * 3)
        for i in withShots.prefix(drop) { out[i].content = out[i].content.map(stripped) }
        return out
    }

    private static func stripped(_ block: JSONValue) -> JSONValue {
        guard let inner = block["content"]?.arrayValue else { return block }
        var copy = block
        copy["content"] = .array(inner.filter { $0["type"]?.stringValue != "image" })
        return copy
    }

    private func save() {
        let light = conversations.filter { !$0.items.isEmpty }.prefix(60).map { c -> Conversation in
            var c = c
            c.transcript = c.transcript.map { LLMMessage(role: $0.role, content: $0.content.map(Self.stripped)) }
            return c
        }
        let file = file
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? JSONEncoder().encode(Array(light)).write(to: file, options: .atomic)
        }
    }
}
