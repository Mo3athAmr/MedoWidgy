import Foundation
import JavaScriptCore

struct ScriptError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// يشغّل سكربت الويدجت داخل JavaScriptCore بدون أي وصول للنظام غير http المقيّد بالمواقع المعلنة.
enum ScriptEngine {
    enum Call: String { case load, render, action, sample, live, scenes, alert }

    struct Output: Sendable {
        var results: [JSONValue]
        var logs: [String]
    }

    /// كل عنصر في contexts استدعاء مستقل، بنفس محرك JavaScript توفيراً للذاكرة.
    static func run(_ def: WidgetDefinition, call: Call, contexts: [JSONValue],
                    timeout: TimeInterval = 25) async throws -> Output {
        try await onThread(timeout: timeout) {
            guard let js = JSContext() else { throw ScriptError(message: L("تعذر تشغيل محرك JavaScript")) }
            let logs = LogBox()
            let http = ScriptHTTP(hosts: def.openHosts, allowNetwork: call == .load, readOnly: def.isPrivate)
            let services = ScriptServices(def, open: call == .load)

            var thrown: String?
            js.exceptionHandler = { _, value in
                let line = value?.objectForKeyedSubscript("line")?.toString() ?? "?"
                thrown = "\(value?.toString() ?? L("خطأ غير معروف")) (line \(line))"
            }

            let log: @convention(block) (String) -> Void = { logs.add($0) }
            let fetch: @convention(block) (String, String) -> String = { http.send($0, options: $1) }
            js.setObject(log, forKeyedSubscript: "__log" as NSString)
            js.setObject(fetch, forKeyedSubscript: "__http" as NSString)
            let service: @convention(block) (String, String, String) -> String = { services.call($0, $1, $2) }
            js.setObject(service, forKeyedSubscript: "__service" as NSString)
            let phone = ScriptDevice(def, open: call == .load)
            let device: @convention(block) (String, String) -> String = { phone.call($0, $1) }
            js.setObject(device, forKeyedSubscript: "__device" as NSString)
            let reader: @convention(block) (String, String, String) -> String = { text, type, format in
                do { return JSONValue.object(["data": try DataReader.read(Data(text.utf8), type: type, format: format.isEmpty ? nil : format)]).text } catch { return JSONValue.object(["error": .string(error.localizedDescription)]).text }
            }
            js.setObject(reader, forKeyedSubscript: "__read" as NSString)
            js.evaluateScript(Prelude.source)
            if let thrown { throw ScriptError(message: "prelude: " + thrown) }
            js.evaluateScript(def.script, withSourceURL: URL(string: "widget.js"))
            if let thrown { throw ScriptError(message: thrown) }

            var results: [JSONValue] = []
            for context in contexts {
                js.setObject(context.text, forKeyedSubscript: "__ctx" as NSString)
                let value = js.evaluateScript("__call('\(call.rawValue)')")
                if let thrown { throw ScriptError(message: "\(call.rawValue)(): " + thrown) }
                guard let text = value?.toString(), let parsed = JSONValue.parse(text) else {
                    throw ScriptError(message: L("\(call.rawValue)() رجعت قيمة غير صالحة"))
                }
                results.append(parsed)
            }
            return Output(results: results, logs: logs.lines)
        }
    }

    private static func onThread<T: Sendable>(timeout: TimeInterval,
                                              _ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            let once = Once(continuation)
            let thread = Thread {
                autoreleasepool {
                    once.finish(Result { try work() })
                }
            }
            thread.stackSize = 2 << 20
            thread.qualityOfService = .userInitiated
            thread.start()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                once.finish(.failure(ScriptError(message: L("السكربت تجاوز الوقت المسموح (\(Int(timeout)) ثانية)"))))
            }
        }
    }
}

private final class Once<T>: @unchecked Sendable {
    private var continuation: CheckedContinuation<T, Error>?
    private let lock = NSLock()
    init(_ continuation: CheckedContinuation<T, Error>) { self.continuation = continuation }

    func finish(_ result: Result<T, Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }
}

private final class LogBox {
    private(set) var lines: [String] = []
    func add(_ line: String) {
        guard lines.count < 40 else { return }
        lines.append(String(line.prefix(600)))
    }
}

/// طلبات الشبكة: https فقط، وفقط للمواقع المعلنة في تعريف الويدجت.
final class ScriptHTTP: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let hosts: [String]
    private let allowNetwork: Bool
    private let readOnly: Bool
    private var requests = 0

    init(hosts: [String], allowNetwork: Bool, readOnly: Bool = false) {
        self.readOnly = readOnly
        self.hosts = hosts
        self.allowNetwork = allowNetwork
    }

    static func matches(_ host: String?, _ allowed: [String]) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return allowed.contains { item in
            let a = item.lowercased()
            return !a.isEmpty && (host == a || host.hasSuffix("." + a))
        }
    }

    /// يستبدل {{secret:NAME}} بالقيمة، بشرط أن الموقع هو نفسه اللي انحفظ له المفتاح.
    static func fillSecrets(_ text: String, host: String?) throws -> String {
        var out = text
        while let open = out.range(of: "{{secret:"),
              let close = out.range(of: "}}", range: open.upperBound..<out.endIndex) {
            let name = String(out[open.upperBound..<close.lowerBound])
            guard !name.hasPrefix("_") else { throw ScriptError(message: "secret \(name) is private to the app") }
            guard let entry = SecretStore.widgetSecret(name) else {
                throw ScriptError(message: "secret \(name) is not set yet. The user must enter it in the app.")
            }
            guard matches(host, [entry.host]) else {
                throw ScriptError(message: "secret \(name) is only allowed for \(entry.host)")
            }
            out.replaceSubrange(open.lowerBound..<close.upperBound, with: entry.value)
        }
        return out
    }

    static func request(url raw: String, options: JSONValue) throws -> URLRequest {
        // المفتاح ممكن يكون داخل الرابط، فنستخرج الموقع قبل الاستبدال.
        let probe = raw.components(separatedBy: "{{secret:").first ?? raw
        guard let host = URL(string: probe)?.host else { throw ScriptError(message: "invalid URL") }
        let filled = try fillSecrets(raw, host: host)
        guard let url = URL(string: filled), url.scheme == "https", url.host == host else {
            throw ScriptError(message: "invalid URL. Only https is allowed: " + raw)
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = options["method"]?.stringValue ?? "GET"
        request.setValue("MedoWidgy/1.9 (iPhone)", forHTTPHeaderField: "User-Agent")
        for (name, value) in options["headers"]?.objectValue ?? [:] {
            guard let value = value.stringValue else { continue }
            request.setValue(try fillSecrets(value, host: host), forHTTPHeaderField: name)
        }
        if let body = options["body"]?.stringValue {
            request.httpBody = Data(body.utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }
        return request
    }

    func send(_ raw: String, options: String) -> String {
        func fail(_ message: String) -> String {
            JSONValue.object(["status": 0, "body": "", "error": .string(message)]).text
        }
        guard allowNetwork else { return fail("network is only available inside load(ctx)") }
        requests += 1
        guard requests <= 12 else { return fail("too many requests (max 12 per load)") }

        let request: URLRequest
        do { request = try Self.request(url: raw, options: JSONValue.parse(options) ?? [:]) }
        catch { return fail(error.localizedDescription) }
        if readOnly, request.httpMethod != "GET" { return fail("a widget that uses services can only GET") }
        guard Self.matches(request.url?.host, hosts) else {
            return fail("host \(request.url?.host ?? "?") is not in the widget's hosts list")
        }

        let box = ResponseBox()
        let done = DispatchSemaphore(value: 0)
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        let task = session.dataTask(with: request) { data, response, error in
            box.data = data
            box.status = (response as? HTTPURLResponse)?.statusCode ?? 0
            box.type = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
            box.error = error
            done.signal()
        }
        task.resume()
        let timedOut = done.wait(timeout: .now() + 14) == .timedOut
        session.invalidateAndCancel()
        if timedOut { return fail("timed out") }
        if let error = box.error { return fail(error.localizedDescription) }
        guard let data = box.data, data.count < 4_000_000 else { return fail("response too large (max 4 MB)") }
        return JSONValue.object([
            "status": .number(Double(box.status)),
            "body": .string(String(decoding: data, as: UTF8.self)),
            "type": .string(box.type)
        ]).text
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        let ok = request.url?.scheme == "https" && Self.matches(request.url?.host, hosts)
        completionHandler(ok ? request : nil)
    }

    private final class ResponseBox: @unchecked Sendable {
        var data: Data?
        var status = 0
        var type = ""
        var error: Error?
    }
}
