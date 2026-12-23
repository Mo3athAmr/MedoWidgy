import Foundation

/// المحادثة تنحفظ بصيغة Anthropic (role + content blocks)، ومحوّل OpenAI يترجمها وقت الإرسال.
struct LLMMessage: Codable, Hashable {
    var role: String
    var content: [JSONValue]

    static func user(_ blocks: [JSONValue]) -> LLMMessage { LLMMessage(role: "user", content: blocks) }

    var text: String {
        content.filter { $0["type"]?.stringValue == "text" }.compactMap { $0["text"]?.stringValue }.joined()
    }
}

struct LLMTool {
    var name: String
    var description: String
    var schema: JSONValue
}

struct LLMError: LocalizedError {
    var message: String
    var retryable = false
    /// الحقل اللي رفضه المزود في الطلب، إذا حدده
    var param: String?
    var errorDescription: String? { message }
}

enum LLMEvent {
    case text(String)
    case toolStarted(String)
    case searching
}

struct LLMUsage: Equatable, Sendable {
    var input = 0
    var cached = 0
    var output = 0
    /// اللي انكتب في الكاش، ضمن input. Claude يحسبه أغلى شوي
    var written = 0
    /// التكلفة بالدولار إذا المزود نفسه رجعها
    var cost: Double?
}

struct LLMReply: Sendable {
    var blocks: [JSONValue]
    var stopReason: String
    var usage = LLMUsage()
    /// عدد عمليات البحث المدمج داخل هذا الرد
    var searches = 0
}

struct LLMClient {
    var config: ProviderConfig
    var key: String
    /// معرّف ثابت للمحادثة، بعض البوابات تستخدمه للكاش
    var conversation = UUID().uuidString.lowercased()

    // MARK: العام

    func complete(system: String, messages: [LLMMessage], tools: [LLMTool],
                  onEvent: @escaping @MainActor (LLMEvent) -> Void) async throws -> LLMReply {
        if key.hasPrefix("sk-ant-oat") {
            throw LLMError(message: L("هذا توكن اشتراك، مو مفتاح API. توكن الاشتراك ما يشتغل داخل تطبيقات خارجية. سوّ مفتاح من Claude Console."))
        }
        var attempt = 0
        while true {
            let progress = Progressed()
            do {
                let reply: LLMReply
                switch config.kind {
                case .anthropic: reply = try await anthropic(system, messages, tools, progress, onEvent)
                case .openAI: reply = try await openAI(system, messages, tools, progress, onEvent)
                case .responses, .chatGPT: reply = try await responses(system, messages, tools, progress, onEvent)
                }
                await UsageLedger.shared.add(reply.usage, config)
                return reply
            } catch let error as LLMError where error.param == PlanLimit.code {
                await PlanLimit.shared.reached()
                throw error
            } catch let error as LLMError where error.retryable && attempt < 2 && !progress.started {
                attempt += 1
                try await Task.sleep(for: .seconds(Double(attempt * attempt) * 2))
            }
        }
    }

    /// إذا بدأ الرد يوصل ما نعيد المحاولة، عشان ما يتكرر النص.
    private final class Progressed { var started = false }

    func models() async throws -> [ModelInfo] {
        guard let url = config.endpoint("models") else { throw LLMError(message: L("رابط غير صالح")) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        try await authorize(&request)
        let (data, response) = try await URLSession.shared.data(for: request)
        try check(response, data)
        let json = JSONValue.parse(data) ?? .null
        if config.kind == .chatGPT {
            // قائمة الحساب نفسه، بترتيب OpenAI
            return (json["models"]?.arrayValue ?? []).filter { $0["visibility"]?.stringValue == "list" }.compactMap { item in
                guard let slug = item["slug"]?.stringValue else { return nil }
                return ModelInfo(id: slug, name: item["display_name"]?.stringValue ?? slug,
                                 vision: item["input_modalities"]?.arrayValue.map { $0.contains("image") },
                                 efforts: item["supported_reasoning_levels"]?.arrayValue?.compactMap { $0["effort"]?.stringValue })
            }
        }
        return (json["data"]?.arrayValue ?? []).compactMap { $0["id"]?.stringValue }.sorted().map { ModelInfo(id: $0, name: $0) }
    }

    private func authorize(_ request: inout URLRequest, forceRefresh: Bool = false) async throws {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("MedoWidgy/1.9 (iPhone)", forHTTPHeaderField: "User-Agent")
        if config.host == "opencode.ai" { request.setValue(conversation, forHTTPHeaderField: "x-opencode-session") }
        if config.kind == .chatGPT {
            request.setValue("Bearer " + (try await ChatGPTAuth.shared.accessToken(forceRefresh: forceRefresh)), forHTTPHeaderField: "Authorization")
        } else if config.kind == .anthropic {
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            if !key.isEmpty {
                request.setValue(key, forHTTPHeaderField: "x-api-key")
                if !config.isOfficialAnthropic { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
            }
        } else if !key.isEmpty {
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
    }

    private func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) else { return }
        let json = JSONValue.parse(data)
        let detail = json?["error"]?["message"]?.stringValue ?? json?["error"]?.stringValue
            ?? json?["message"]?.stringValue ?? String(decoding: data.prefix(300), as: UTF8.self)
        if var known = Self.planError(json?["error"]?["code"]?.stringValue) {
            known.param = known.param ?? json?["error"]?["param"]?.stringValue
            throw known
        }
        let hint: String
        switch http.statusCode {
        case 401, 403: hint = L("المفتاح غير صحيح أو ما له صلاحية.")
        case 404: hint = L("الرابط أو اسم الموديل غير صحيح.")
        case 413: hint = L("الطلب أكبر من المسموح. ابدأ محادثة جديدة.")
        case 429: hint = L("وصلت حد الاستخدام عند المزود.")
        case 500...599: hint = L("الخدمة مشغولة حالياً.")
        default: hint = L("المزود رفض الطلب.")
        }
        throw LLMError(message: "\(hint) (\(http.statusCode))\n\(detail)",
                       retryable: http.statusCode == 429 || http.statusCode >= 500, param: json?["error"]?["param"]?.stringValue)
    }

    /// يفتح الاتصال ويمرر كل سطر data: كـ JSON.
    private func stream(_ path: String, body: JSONValue, handle: (JSONValue) async throws -> Void) async throws {
        guard let url = config.endpoint(path) else { throw LLMError(message: L("رابط غير صالح")) }
        // المهلة بين كل قطعة وقطعة من الرد، والموديل القوي ممكن يفكر دقائق قبل أول قطعة
        var request = URLRequest(url: url, timeoutInterval: 900)
        request.httpMethod = "POST"
        request.httpBody = body.data
        try await authorize(&request)
        var (bytes, response) = try await URLSession.shared.bytes(for: request)
        if config.kind == .chatGPT, (response as? HTTPURLResponse)?.statusCode == 401 {
            try await authorize(&request, forceRefresh: true)
            (bytes, response) = try await URLSession.shared.bytes(for: request)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            var data = Data()
            for try await byte in bytes { data.append(byte); if data.count > 20_000 { break } }
            try check(response, data)
        }
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let event = JSONValue.parse(payload) else { continue }
            if let error = event["error"] ?? event["response"]?["error"] {
                if var known = Self.planError(error["code"]?.stringValue) {
                    known.param = known.param ?? error["param"]?.stringValue
                    throw known
                }
                throw LLMError(message: error["message"]?.stringValue ?? error.text, retryable: true)
            }
            try await handle(event)
        }
    }

    // MARK: Anthropic

    private func anthropic(_ system: String, _ messages: [LLMMessage], _ tools: [LLMTool], _ progress: Progressed,
                           _ onEvent: @escaping @MainActor (LLMEvent) -> Void) async throws -> LLMReply {
        var toolList: [JSONValue] = tools.map {
            ["name": .string($0.name), "description": .string($0.description), "input_schema": $0.schema]
        }
        if config.webSearch, !tools.isEmpty {
            toolList.append(["type": "web_search_20250305", "name": "web_search", "max_uses": 6])
        }
        let messages = messages.map(Self.anthropicOnly).filter { !$0.content.isEmpty }
        var list: [JSONValue] = messages.map { ["role": .string($0.role), "content": .array($0.content)] }
        // كاش: التعليمات ثابتة، وآخر رسالة تكبر مع كل خطوة
        if config.isOfficialAnthropic, let last = messages.last, last.role == "user", var tail = last.content.last {
            tail["cache_control"] = ["type": "ephemeral"]
            list[list.count - 1]["content"] = .array(last.content.dropLast() + [tail])
        }
        var systemBlock: JSONValue = ["type": "text", "text": .string(system)]
        if config.isOfficialAnthropic { systemBlock["cache_control"] = ["type": "ephemeral"] }

        var body: JSONValue = [
            "model": .string(config.model), "max_tokens": 32000, "stream": true,
            "system": .array([systemBlock]), "messages": .array(list)
        ]
        if !toolList.isEmpty { body["tools"] = .array(toolList) }
        if config.effort != .auto { body["output_config"] = ["effort": .string(config.effort.rawValue)] }

        var blocks: [Int: JSONValue] = [:]
        var partial: [Int: String] = [:]
        var stop = ""
        var usage = LLMUsage()
        var searches = 0
        try await stream("messages", body: body) { event in
            let index = event["index"]?.intValue ?? 0
            switch event["type"]?.stringValue {
            case "message_start":
                let u = event["message"]?["usage"]
                usage.cached = u?["cache_read_input_tokens"]?.intValue ?? 0
                usage.written = u?["cache_creation_input_tokens"]?.intValue ?? 0
                usage.input = (u?["input_tokens"]?.intValue ?? 0) + usage.cached + usage.written
            case "content_block_start":
                progress.started = true
                let block = event["content_block"] ?? [:]
                blocks[index] = block
                if block["type"]?.stringValue == "tool_use" { await onEvent(.toolStarted(block["name"]?.stringValue ?? "")) }
                if block["type"]?.stringValue == "server_tool_use" { searches += 1; await onEvent(.searching) }
            case "content_block_delta":
                guard let delta = event["delta"], var block = blocks[index] else { return }
                switch delta["type"]?.stringValue {
                case "text_delta":
                    let piece = delta["text"]?.stringValue ?? ""
                    block["text"] = .string((block["text"]?.stringValue ?? "") + piece)
                    await onEvent(.text(piece))
                case "input_json_delta":
                    partial[index, default: ""] += delta["partial_json"]?.stringValue ?? ""
                case "thinking_delta":
                    block["thinking"] = .string((block["thinking"]?.stringValue ?? "") + (delta["thinking"]?.stringValue ?? ""))
                case "signature_delta":
                    block["signature"] = .string((block["signature"]?.stringValue ?? "") + (delta["signature"]?.stringValue ?? ""))
                case "citations_delta":
                    if let citation = delta["citation"] {
                        block["citations"] = .array((block["citations"]?.arrayValue ?? []) + [citation])
                    }
                default: break
                }
                blocks[index] = block
            case "message_delta":
                stop = event["delta"]?["stop_reason"]?.stringValue ?? stop
                usage.output = event["usage"]?["output_tokens"]?.intValue ?? usage.output
            default: break
            }
        }
        for (index, json) in partial where !json.isEmpty {
            blocks[index]?["input"] = JSONValue.parse(json) ?? ["_invalid": true]
        }
        let ordered = blocks.keys.sorted().compactMap { blocks[$0] }.filter {
            !($0["type"]?.stringValue == "text" && ($0["text"]?.stringValue ?? "").isEmpty)
        }
        if stop.isEmpty { throw LLMError(message: L("انقطع الاتصال قبل ما يكتمل الرد."), retryable: true) }
        return LLMReply(blocks: ordered, stopReason: stop, usage: usage, searches: searches)
    }

    // MARK: OpenAI-compatible

    /// إذا المزود ما يعرف stream_options نعيد بدونها، والاستهلاك ما ينحسب عنده.
    private func openAI(_ system: String, _ messages: [LLMMessage], _ tools: [LLMTool], _ progress: Progressed,
                        _ onEvent: @escaping @MainActor (LLMEvent) -> Void) async throws -> LLMReply {
        do {
            return try await openAI(system, messages, tools, progress, countsUsage: true, onEvent)
        } catch let error as LLMError where !progress.started && (error.param == "stream_options" || error.message.contains("stream_options")) {
            return try await openAI(system, messages, tools, progress, countsUsage: false, onEvent)
        }
    }

    private func openAI(_ system: String, _ messages: [LLMMessage], _ tools: [LLMTool], _ progress: Progressed, countsUsage: Bool,
                        _ onEvent: @escaping @MainActor (LLMEvent) -> Void) async throws -> LLMReply {
        var list: [JSONValue] = [["role": "system", "content": .string(system)]]
        for message in messages { list += translate(message) }
        var body: JSONValue = ["model": .string(config.model), "stream": true, "messages": .array(list)]
        if !tools.isEmpty {
            body["tools"] = .array(tools.map {
                ["type": "function", "function": ["name": .string($0.name), "description": .string($0.description),
                                                  "parameters": $0.schema]]
            })
        }
        if config.effort != .auto { body["reasoning_effort"] = .string(config.effort.rawValue) }
        // بدونها أغلب المزودين ما يرسلون عدد التوكن مع البث
        if countsUsage { body["stream_options"] = ["include_usage": true] }

        var text = ""
        var calls: [Int: (id: String, name: String, args: String)] = [:]
        var finish = ""
        var usage = LLMUsage()
        try await stream("chat/completions", body: body) { event in
            if let u = event["usage"], u.objectValue != nil {
                usage = LLMUsage(input: u["prompt_tokens"]?.intValue ?? 0, cached: u["prompt_tokens_details"]?["cached_tokens"]?.intValue ?? 0,
                                 output: u["completion_tokens"]?.intValue ?? 0, written: u["prompt_tokens_details"]?["cache_write_tokens"]?.intValue ?? 0,
                                 cost: u["cost"]?.doubleValue)
            }
            guard let choice = event["choices"]?.arrayValue?.first else { return }
            progress.started = true
            if let piece = choice["delta"]?["content"]?.stringValue, !piece.isEmpty {
                text += piece
                await onEvent(.text(piece))
            }
            for call in choice["delta"]?["tool_calls"]?.arrayValue ?? [] {
                let index = call["index"]?.intValue ?? 0
                var current = calls[index] ?? (id: "", name: "", args: "")
                if let id = call["id"]?.stringValue, !id.isEmpty { current.id = id }
                if let name = call["function"]?["name"]?.stringValue, !name.isEmpty, current.name.isEmpty {
                    current.name = name
                    await onEvent(.toolStarted(name))
                }
                current.args += call["function"]?["arguments"]?.stringValue ?? ""
                calls[index] = current
            }
            finish = choice["finish_reason"]?.stringValue ?? finish
        }
        var blocks: [JSONValue] = text.isEmpty ? [] : [["type": "text", "text": .string(text)]]
        for index in calls.keys.sorted() {
            guard let call = calls[index] else { continue }
            let id = call.id.isEmpty ? "call_" + UUID().uuidString.prefix(12) : call.id
            blocks.append(["type": "tool_use", "id": .string(id), "name": .string(call.name),
                           "input": JSONValue.parse(call.args.isEmpty ? "{}" : call.args) ?? ["_invalid": true]])
        }
        if blocks.isEmpty && finish.isEmpty { throw LLMError(message: L("المزود ما رجع أي رد."), retryable: true) }
        return LLMReply(blocks: blocks, stopReason: calls.isEmpty ? "end_turn" : "tool_use", usage: usage)
    }

    private func translate(_ message: LLMMessage) -> [JSONValue] {
        func picture(_ block: JSONValue) -> JSONValue? {
            guard config.vision, let source = block["source"], let data = source["data"]?.stringValue else { return nil }
            return ["type": "image_url",
                    "image_url": ["url": .string("data:\(source["media_type"]?.stringValue ?? "image/jpeg");base64,\(data)")]]
        }
        if message.role == "assistant" {
            var out: JSONValue = ["role": "assistant", "content": .string(message.text)]
            let calls: [JSONValue] = message.content.filter { $0["type"]?.stringValue == "tool_use" }.map {
                ["id": $0["id"] ?? "", "type": "function",
                 "function": ["name": $0["name"] ?? "", "arguments": .string(($0["input"] ?? [:]).text)]]
            }
            if !calls.isEmpty { out["tool_calls"] = .array(calls) }
            return [out]
        }
        var out: [JSONValue] = []
        var parts: [JSONValue] = []
        for block in message.content {
            switch block["type"]?.stringValue {
            case "text": parts.append(["type": "text", "text": block["text"] ?? ""])
            case "image": if let p = picture(block) { parts.append(p) }
            case "tool_result":
                let inner = block["content"]?.arrayValue ?? []
                let text = inner.compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
                out.append(["role": "tool", "tool_call_id": block["tool_use_id"] ?? "", "content": .string(text)])
                // رسائل tool ما تقبل صور عند أغلب المزودين، فنرسلها كرسالة مستخدم بعدها
                parts += inner.compactMap(picture)
            default: break
            }
        }
        if !parts.isEmpty { out.append(["role": "user", "content": .array(parts)]) }
        return out
    }

    // MARK: OpenAI Responses (مفتاح API أو باقة ChatGPT)

    private static let toolSpace = "widgety"

    /// إذا رفض المزود حقل اختياري نعيد الطلب بدونه مرة وحدة، بدل ما يفشل الشغل كله.
    private func responses(_ system: String, _ messages: [LLMMessage], _ tools: [LLMTool], _ progress: Progressed,
                           _ onEvent: @escaping @MainActor (LLMEvent) -> Void) async throws -> LLMReply {
        do {
            return try await responses(system, messages, tools, progress, without: nil, onEvent)
        } catch let error as LLMError {
            guard let param = error.param, !progress.started,
                  ["prompt_cache_key", "include", "reasoning", "tools", "input"].contains(where: param.hasPrefix) else { throw error }
            return try await responses(system, messages, tools, progress, without: param, onEvent)
        }
    }

    private func responses(_ system: String, _ messages: [LLMMessage], _ tools: [LLMTool], _ progress: Progressed, without banned: String?,
                           _ onEvent: @escaping @MainActor (LLMEvent) -> Void) async throws -> LLMReply {
        let plan = config.kind == .chatGPT
        let functions: [JSONValue] = tools.map {
            ["type": "function", "name": .string($0.name), "description": .string($0.description), "parameters": $0.schema, "strict": false]
        }
        var toolList: [JSONValue] = []
        if !functions.isEmpty {
            // باقة ChatGPT تقبل أدوات التطبيق داخل namespace فقط
            toolList = plan ? [["type": "namespace", "name": .string(Self.toolSpace),
                                "description": "Tools of the MedoWidgy app for building Home Screen widgets.", "tools": .array(functions)]] : functions
            if config.webSearch, banned?.hasPrefix("tools") != true { toolList.append(["type": "web_search"]) }
        }
        var body: JSONValue = [
            "model": .string(config.model), "store": false, "stream": true, "include": ["reasoning.encrypted_content"],
            // التعليمات كأول رسالة، لأن الموديلات الجديدة ما تحط instructions في الكاش فتنحسب كاملة مع كل خطوة
            "input": .array([["type": "message", "role": "developer", "content": [["type": "input_text", "text": .string(system)]]]]
                            + messages.flatMap { responsesInput($0, plan: plan, plainSearch: banned?.hasPrefix("input") == true) }),
            "prompt_cache_key": .string(String(conversation.prefix(64)))
        ]
        if !toolList.isEmpty { body["tools"] = .array(toolList) }
        if config.effort != .auto { body["reasoning"] = ["effort": .string(config.effort.rawValue)] }
        if let banned, let field = banned.split(whereSeparator: { $0 == "." || $0 == "[" }).first, field != "tools", field != "input" { body[String(field)] = nil }
        if plan { body = Self.fitted(body, limit: 950_000) }

        var blocks: [JSONValue] = []
        var completed = false
        var incomplete: String?
        var usage = LLMUsage()
        var searches = 0
        try await stream("responses", body: body) { event in
            switch event["type"]?.stringValue {
            case "response.output_text.delta":
                progress.started = true
                await onEvent(.text(event["delta"]?.stringValue ?? ""))
            case "response.output_item.added":
                progress.started = true
                switch event["item"]?["type"]?.stringValue {
                case "function_call": await onEvent(.toolStarted(event["item"]?["name"]?.stringValue ?? ""))
                case "web_search_call": await onEvent(.searching)
                default: break
                }
            case "response.output_item.done":
                guard let item = event["item"] else { return }
                switch item["type"]?.stringValue {
                case "message":
                    let text = (item["content"]?.arrayValue ?? []).compactMap { ($0["text"] ?? $0["refusal"])?.stringValue }.joined()
                    if !text.isEmpty { blocks.append(["type": "text", "text": .string(text)]) }
                case "function_call":
                    let args = item["arguments"]?.stringValue ?? "{}"
                    var block: JSONValue = ["type": "tool_use", "id": item["call_id"] ?? "", "name": item["name"] ?? "",
                                            "input": JSONValue.parse(args.isEmpty ? "{}" : args) ?? ["_invalid": true]]
                    if let space = item["namespace"] { block["namespace"] = space }
                    blocks.append(block)
                case "reasoning":
                    // لازم يرجع كما هو مع الطلب الجاي، لأن المحادثة ما تنحفظ عندهم
                    var kept: JSONValue = ["type": "reasoning", "summary": item["summary"] ?? []]
                    if let id = item["id"] { kept["id"] = id }
                    guard let secret = item["encrypted_content"] else { return }
                    kept["encrypted_content"] = secret
                    blocks.append(["type": "openai_item", "item": kept, "model": .string(config.model)])
                case "web_search_call":
                    // بدون هذا ينسى الموديل أنه بحث، ويبحث من جديد في كل خطوة
                    searches += 1
                    blocks.append(["type": "openai_item", "item": item, "model": .string(config.model)])
                default: break
                }
            case "response.completed":
                completed = true
                let u = event["response"]?["usage"]
                usage = LLMUsage(input: u?["input_tokens"]?.intValue ?? 0, cached: u?["input_tokens_details"]?["cached_tokens"]?.intValue ?? 0,
                                 output: u?["output_tokens"]?.intValue ?? 0)
            case "response.incomplete":
                incomplete = event["response"]?["incomplete_details"]?["reason"]?.stringValue ?? "incomplete"
            default: break
            }
        }
        let calls = blocks.contains { $0["type"]?.stringValue == "tool_use" }
        if !completed, incomplete == nil { throw LLMError(message: L("انقطع الاتصال قبل ما يكتمل الرد."), retryable: true) }
        if let incomplete, blocks.isEmpty { throw LLMError(message: L("الموديل وقف قبل ما يكمل (\(incomplete)).")) }
        return LLMReply(blocks: blocks, stopReason: calls ? "tool_use" : "end_turn", usage: usage, searches: searches)
    }

    private func responsesInput(_ message: LLMMessage, plan: Bool, plainSearch: Bool = false) -> [JSONValue] {
        func picture(_ block: JSONValue) -> JSONValue? {
            guard config.vision, let source = block["source"], let data = source["data"]?.stringValue else { return nil }
            return ["type": "input_image", "image_url": .string("data:\(source["media_type"]?.stringValue ?? "image/jpeg");base64,\(data)")]
        }
        var out: [JSONValue] = []
        if message.role == "assistant" {
            for block in message.content {
                switch block["type"]?.stringValue {
                case "text":
                    out.append(["type": "message", "role": "assistant", "content": [["type": "output_text", "text": block["text"] ?? ""]]])
                case "tool_use":
                    var call: JSONValue = ["type": "function_call", "call_id": block["id"] ?? "", "name": block["name"] ?? "",
                                           "arguments": .string((block["input"] ?? [:]).text)]
                    if plan { call["namespace"] = block["namespace"] ?? .string(Self.toolSpace) }
                    out.append(call)
                case "openai_item":
                    // العنصر يرجع كما هو لنفس الموديل. مع موديل ثاني نسقط التفكير المشفر، ونكتب البحث كسطر عادي
                    guard let item = block["item"] else { break }
                    let isSearch = item["type"]?.stringValue == "web_search_call"
                    if block["model"]?.stringValue == config.model, !(isSearch && plainSearch) { out.append(item) }
                    else if isSearch {
                        let what = (item["action"]?["query"] ?? item["action"]?["url"])?.stringValue ?? "the web"
                        out.append(["type": "message", "role": "assistant", "content": [["type": "output_text", "text": .string("(Already searched: \(what))")]]])
                    }
                default: break
                }
            }
            return out
        }
        var parts: [JSONValue] = []
        for block in message.content {
            switch block["type"]?.stringValue {
            case "text": parts.append(["type": "input_text", "text": block["text"] ?? ""])
            case "image": if let image = picture(block) { parts.append(image) }
            case "tool_result":
                let inner: [JSONValue] = (block["content"]?.arrayValue ?? []).compactMap {
                    $0["type"]?.stringValue == "image" ? picture($0) : ["type": "input_text", "text": $0["text"] ?? ""]
                }
                out.append(["type": "function_call_output", "call_id": block["tool_use_id"] ?? "", "output": .array(inner)])
            default: break
            }
        }
        if !parts.isEmpty { out.append(["type": "message", "role": "user", "content": .array(parts)]) }
        return out
    }

    /// باقة ChatGPT ترفض الطلبات الكبيرة (حوالي 1 ميجا). نشيل أقدم لقطات المعاينة أولاً، وصور المستخدم آخر شي.
    static func fitted(_ body: JSONValue, limit: Int) -> JSONValue {
        var body = body
        var input = body["input"]?.arrayValue ?? []
        func isImage(_ value: JSONValue) -> Bool { value["type"]?.stringValue == "input_image" }
        for field in ["output", "content"] {
            for i in input.indices {
                while body.data.count > limit, var list = input[i][field]?.arrayValue, let n = list.firstIndex(where: isImage) {
                    list[n] = ["type": "input_text", "text": "[older screenshot removed]"]
                    input[i][field] = .array(list)
                    body["input"] = .array(input)
                }
            }
        }
        return body
    }

    /// Claude يرفض أي بلوك أو حقل من مزود ثاني، فننظف المحادثة إذا بدّل المستخدم المزود في نصها.
    static func anthropicOnly(_ message: LLMMessage) -> LLMMessage {
        LLMMessage(role: message.role, content: message.content.compactMap { block in
            if block["type"]?.stringValue == "openai_item" { return nil }
            guard block["namespace"] != nil, var fields = block.objectValue else { return block }
            fields["namespace"] = nil
            return .object(fields)
        })
    }

    static func planError(_ code: String?) -> LLMError? {
        switch code {
        case "subscription_sharing_usage_limit_exceeded", "subscription_sharing_workplace_individual_usage_limit_exceeded":
            return LLMError(message: L("وصلت حد باقتك في ChatGPT، أو الحد اللي حطيته لهذا التطبيق. افتح صفحة الاستهلاك تشوف كم باقي ومتى يرجع."), param: PlanLimit.code)
        case "subscription_sharing_user_not_eligible":
            return LLMError(message: L("حساب ChatGPT هذا ما يسمح باستخدام الباقة في تطبيقات ثانية."))
        case "subscription_sharing_usage_unavailable", "subscription_sharing_user_unavailable":
            return LLMError(message: L("خدمة باقة ChatGPT مشغولة حالياً. جرب بعد شوي."), retryable: true)
        case "subscription_sharing_unsupported_capability":
            return LLMError(message: L("باقتك أو الموديل ما يدعم خيار في الطلب. جرب تطفي البحث في الويب، أو خل مستوى التفكير «افتراضي الموديل»."))
        case "subscription_sharing_invalid_user", "chatpass_v2_scope_not_authorized", "chatpass_v2_invalid_authorization_context":
            return LLMError(message: L("ChatGPT ما قبل الصلاحية. سجل خروج من الإعدادات وادخل مرة ثانية."))
        default: return nil
        }
    }
}
