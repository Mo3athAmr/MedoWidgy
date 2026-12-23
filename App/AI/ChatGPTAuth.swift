import AuthenticationServices
import CryptoKit
import Foundation
import Network
import Observation
import Security
import UIKit

/// تسجيل الدخول الرسمي «Sign in with ChatGPT» للمشاريع الشخصية والمفتوحة، واستخدام باقة المستخدم.
/// المرجع: developers.openai.com/siwc/token-sharing-open-source
@Observable @MainActor
final class ChatGPTAuth: NSObject {
    static let shared = ChatGPTAuth()

    nonisolated static let resource = "https://api.openai.com/v1"
    nonisolated static let planScope = "chatgpt.tokens.use.direct"
    nonisolated private static let issuer = "https://auth.openai.com"
    nonisolated private static let tokenURL = "https://auth.openai.com/api/accounts/oauth/token"

    struct Session: Codable, Equatable {
        var clientID: String
        var subject: String
        var email: String?
        var idToken: String
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
    }

    private(set) var session: Session?
    private(set) var isSigningIn = false
    private var refreshTask: Task<Session, Error>?
    private var webSession: ASWebAuthenticationSession?

    private override init() {
        session = SecretStore.appData("chatgpt.session").flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
    }

    func store(_ value: Session?) {
        session = value
        SecretStore.setAppData(value.flatMap { try? JSONEncoder().encode($0) }, for: "chatgpt.session")
    }

    /// معرّف ثابت لهذا الجهاز، مطلوب قبل أول تسجيل.
    private var hostID: String {
        if let data = SecretStore.appData("chatgpt.host") { return String(decoding: data, as: UTF8.self) }
        let id = "urn:uuid:" + UUID().uuidString.lowercased()
        SecretStore.setAppData(Data(id.utf8), for: "chatgpt.host")
        return id
    }

    /// العميل المسجل لآخر حساب. يبقى بعد الخروج عشان الدخول الجاي ما يسوي تسجيل جديد.
    private var savedClient: String? {
        get { SecretStore.appData("chatgpt.client").map { String(decoding: $0, as: UTF8.self) } }
        set { SecretStore.setAppData(newValue.map { Data($0.utf8) }, for: "chatgpt.client") }
    }

    // MARK: الدخول

    func signIn(newAccount: Bool = false) async throws {
        guard !isSigningIn else { return }
        isSigningIn = true
        defer { isSigningIn = false }
        if newAccount { savedClient = nil }

        let known = savedClient
        let verifier = Self.random(), state = Self.random(), nonce = Self.random()
        let listener = LoopbackListener(state: state)
        let port = try await listener.start()
        defer { listener.stop() }
        let redirect = "http://127.0.0.1:\(port)/auth/callback"

        var parts = URLComponents(string: Self.issuer + "/api/accounts/authorize")!
        var items: [URLQueryItem] = [.init(name: "client_id", value: known ?? "dynamic_agent_client")]
        if known == nil { items.append(.init(name: "agent_name_hint", value: "MedoWidgy")) }
        items += [
            .init(name: "ext_agent_host_id", value: hostID),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: redirect),
            .init(name: "scope", value: "openid profile email offline_access resource.invoke " + Self.planScope),
            .init(name: "resource", value: Self.resource),
            .init(name: "state", value: state),
            .init(name: "nonce", value: nonce),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))))
        ]
        parts.queryItems = items

        let callback = try await openBrowser(parts.url!, listener: listener)
        if let known, let returned = callback.clientID, returned != known {
            throw LLMError(message: L("رجع حساب مختلف عن المسجل. اختر «حساب ثاني» وجرب مرة ثانية."))
        }
        guard let clientID = known ?? callback.clientID, clientID != "dynamic_agent_client" else {
            throw LLMError(message: L("ChatGPT ما كمّل تسجيل التطبيق. جرب مرة ثانية."))
        }

        let tokens = try await Self.token([
            "grant_type": "authorization_code", "client_id": clientID, "code": callback.code,
            "code_verifier": verifier, "redirect_uri": redirect, "resource": Self.resource
        ])
        guard let access = tokens["access_token"]?.stringValue, let refresh = tokens["refresh_token"]?.stringValue,
              let idToken = tokens["id_token"]?.stringValue else {
            throw LLMError(message: L("رد تسجيل الدخول ناقص. جرب مرة ثانية."))
        }
        let claims = try await IDToken.verify(idToken, issuer: Self.issuer, audience: clientID, nonce: nonce)
        savedClient = clientID
        guard (tokens["scope"]?.stringValue ?? "").split(separator: " ").contains(Substring(Self.planScope)) else {
            throw LLMError(message: L("سجلت دخولك، لكن ما سمحت باستخدام باقتك. ادخل مرة ثانية وفعّل «Use your ChatGPT plan»."))
        }
        store(Session(clientID: clientID, subject: claims.subject, email: claims.email, idToken: idToken, accessToken: access,
                      refreshToken: refresh, expiresAt: Date().addingTimeInterval(tokens["expires_in"]?.doubleValue ?? 3600)))
    }

    func openBrowser(_ url: URL, listener: LoopbackListener) async throws -> LoopbackListener.Callback {
        // المتصفح يرجع إلى 127.0.0.1 داخل الجهاز، والمستمع يحوّله إلى widgety:// فتنقفل الصفحة لحالها.
        let session = ASWebAuthenticationSession(url: url, callback: .customScheme("widgety")) { _, error in
            if error != nil { listener.finish(.failure(CancellationError())) }
        }
        session.presentationContextProvider = self
        webSession = session
        defer { session.cancel(); webSession = nil }
        guard session.start() else { throw LLMError(message: L("ما قدرنا نفتح صفحة الدخول.")) }
        return try await withTaskCancellationHandler {
            try await listener.wait()
        } onCancel: {
            listener.finish(.failure(CancellationError()))
        }
    }

    func signOut() async {
        guard let current = session else { return }
        store(nil)
        var request = URLRequest(url: URL(string: Self.issuer + "/api/accounts/oauth/revoke")!, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.form(["token": current.refreshToken, "token_type_hint": "refresh_token", "client_id": current.clientID])
        _ = try? await URLSession.shared.data(for: request)
    }

    // MARK: التوكن

    /// توكن صالح دائماً. التجديد يصير مرة وحدة حتى لو طلبه أكثر من مكان، لأن refresh token يتغير كل مرة.
    func accessToken(forceRefresh: Bool = false) async throws -> String {
        guard let current = session else { throw LLMError(message: L("سجل دخولك بحساب ChatGPT من الإعدادات.")) }
        if !forceRefresh, current.expiresAt.timeIntervalSinceNow > 120 { return current.accessToken }
        if let refreshTask { return try await refreshTask.value.accessToken }
        let task = Task { () throws -> Session in
            let tokens = try await Self.token(["grant_type": "refresh_token", "client_id": current.clientID,
                                               "refresh_token": current.refreshToken, "resource": Self.resource])
            guard let access = tokens["access_token"]?.stringValue else { throw LLMError(message: L("ما قدرنا نجدد الدخول."), retryable: true) }
            var next = current
            next.accessToken = access
            next.refreshToken = tokens["refresh_token"]?.stringValue ?? current.refreshToken
            next.idToken = tokens["id_token"]?.stringValue ?? current.idToken
            next.expiresAt = Date().addingTimeInterval(tokens["expires_in"]?.doubleValue ?? 3600)
            return next
        }
        refreshTask = task
        defer { refreshTask = nil }
        do {
            let next = try await task.value
            store(next)
            return next.accessToken
        } catch let error as SignInExpired {
            store(nil)
            throw LLMError(message: error.message)
        }
    }

    struct SignInExpired: Error { var message = L("انتهى تسجيل الدخول أو انلغى من ChatGPT. ادخل مرة ثانية من الإعدادات.") }

    nonisolated private static func token(_ fields: [String: String]) async throws -> JSONValue {
        var request = URLRequest(url: URL(string: tokenURL)!, timeoutInterval: 25)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form(fields)
        let (data, response) = try await URLSession.shared.data(for: request)
        let json = JSONValue.parse(data) ?? .null
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let code = json["error"]?.stringValue ?? json["error"]?["code"]?.stringValue ?? ""
            let dead = ["invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired",
                        "refresh_token_invalidated", "refresh_token_reused"]
            if fields["grant_type"] == "refresh_token", dead.contains(code) { throw SignInExpired() }
            throw LLMError(message: L("ChatGPT رفض تسجيل الدخول (\(status)) \(code) \(json["error_description"]?.stringValue ?? "")"),
                           retryable: status >= 500)
        }
        return json
    }

    nonisolated static func form(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(fields.sorted { $0.key < $1.key }.map {
            $0.key + "=" + ($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&").utf8)
    }

    nonisolated static func random() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    nonisolated static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

extension ChatGPTAuth: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first ?? ASPresentationAnchor()
        }
    }
}

/// خادم صغير على 127.0.0.1 يستقبل رجعة المتصفح مرة وحدة فقط.
final class LoopbackListener: @unchecked Sendable {
    struct Callback: Sendable { var code: String; var clientID: String?; var issuer: String? }

    private let state: String
    private let queue = DispatchQueue(label: "widgety.loopback")
    private var listener: NWListener?
    private var started: CheckedContinuation<UInt16, Error>?
    private var waiter: CheckedContinuation<Callback, Error>?
    private var result: Result<Callback, Error>?

    init(state: String) { self.state = state }

    /// منفذ ثابت لما الخدمة تسجل عنوان الرجوع مرة وحدة
    func start(port: UInt16? = nil) async throws -> UInt16 {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port.flatMap(NWEndpoint.Port.init(rawValue:)) ?? .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] in self?.receive($0) }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                self.started = continuation
                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.started?.resume(returning: listener.port?.rawValue ?? 0)
                        self.started = nil
                    case .failed(let error):
                        self.started?.resume(throwing: error)
                        self.started = nil
                    default: break
                    }
                }
                listener.start(queue: self.queue)
            }
        }
    }

    func wait() async throws -> Callback {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                if let result = self.result { continuation.resume(with: result) } else { self.waiter = continuation }
            }
        }
    }

    func finish(_ value: Result<Callback, Error>) {
        queue.async {
            guard self.result == nil else { return }
            self.result = value
            self.waiter?.resume(with: value)
            self.waiter = nil
        }
    }

    func stop() { queue.async { self.listener?.cancel(); self.listener = nil } }

    private func receive(_ connection: NWConnection) {
        connection.start(queue: queue)
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, done, error in
            guard let self else { return connection.cancel() }
            let all = buffer + (data ?? Data())
            if let end = all.range(of: Data("\r\n".utf8)) {
                self.respond(connection, String(decoding: all[all.startIndex..<end.lowerBound], as: UTF8.self))
            } else if done || error != nil || all.count > 32768 {
                connection.cancel()
            } else {
                self.read(connection, all)
            }
        }
    }

    private func respond(_ connection: NWConnection, _ line: String) {
        let parts = line.split(separator: " ")
        let url = parts.count > 1 && parts[0] == "GET" ? URLComponents(string: "http://127.0.0.1" + parts[1]) : nil
        func value(_ name: String) -> String? { url?.queryItems?.first { $0.name == name }?.value }

        var head = "HTTP/1.1 404 Not Found\r\n"
        if url?.path == "/auth/callback" {
            // طلب بحالة مختلفة ممكن يكون من صفحة ثانية: نتجاهله وما نوقف الدخول
            if value("state") == state {
                head = "HTTP/1.1 302 Found\r\nLocation: widgety://signed-in\r\n"
                if let error = value("error") {
                    finish(.failure(error == "access_denied" ? CancellationError()
                                    : LLMError(message: value("error_description") ?? error)))
                } else if let code = value("code") {
                    finish(.success(Callback(code: code, clientID: value("client_id"), issuer: value("iss"))))
                }
            } else {
                head = "HTTP/1.1 400 Bad Request\r\n"
            }
        }
        let response = head + "Content-Length: 0\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}

/// التحقق من هوية الحساب: توقيع RS256 والمصدر والجمهور والصلاحية و nonce.
enum IDToken {
    struct Claims { var subject: String; var email: String? }

    static func verify(_ token: String, issuer: String, audience: String, nonce: String) async throws -> Claims {
        let url = URL(string: issuer + "/.well-known/jwks.json")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return try verify(token, jwks: JSONValue.parse(data) ?? .null, issuer: issuer, audience: audience, nonce: nonce, now: Date())
    }

    static func verify(_ token: String, jwks: JSONValue, issuer: String, audience: String, nonce: String, now: Date) throws -> Claims {
        func fail(_ why: String) -> LLMError { LLMError(message: L("هوية الحساب ما انتحقق منها (\(why)). جرب مرة ثانية.")) }
        let parts = token.split(separator: ".").map(String.init)
        guard parts.count == 3, let header = decode(parts[0]).flatMap({ JSONValue.parse($0) }),
              let claims = decode(parts[1]).flatMap({ JSONValue.parse($0) }), let signature = decode(parts[2]),
              header["alg"]?.stringValue == "RS256" else { throw fail("format") }
        let keys = jwks["keys"]?.arrayValue ?? []
        guard let jwk = keys.first(where: { $0["kid"] == header["kid"] }) ?? (keys.count == 1 ? keys.first : nil),
              let n = jwk["n"]?.stringValue.flatMap(decode), let e = jwk["e"]?.stringValue.flatMap(decode),
              let key = publicKey(n, e) else { throw fail("key") }
        guard SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, Data((parts[0] + "." + parts[1]).utf8) as CFData,
                                    signature as CFData, nil) else { throw fail("signature") }
        let audiences = claims["aud"]?.arrayValue?.compactMap(\.stringValue) ?? [claims["aud"]?.stringValue ?? ""]
        guard claims["iss"]?.stringValue == issuer else { throw fail("iss") }
        guard audiences.contains(audience) else { throw fail("aud") }
        guard claims["nonce"]?.stringValue == nonce else { throw fail("nonce") }
        guard let exp = claims["exp"]?.doubleValue, exp > now.timeIntervalSince1970 - 60 else { throw fail("exp") }
        guard let subject = claims["sub"]?.stringValue, !subject.isEmpty else { throw fail("sub") }
        return Claims(subject: subject, email: claims["email"]?.stringValue)
    }

    static func decode(_ text: String) -> Data? {
        var s = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        return Data(base64Encoded: s)
    }

    /// مفتاح RSA بصيغة PKCS#1: SEQUENCE { INTEGER n, INTEGER e }
    private static func publicKey(_ n: Data, _ e: Data) -> SecKey? {
        func tlv(_ tag: UInt8, _ body: Data) -> Data {
            var length = Data()
            if body.count < 128 { length = Data([UInt8(body.count)]) } else {
                var bytes: [UInt8] = [], v = body.count
                while v > 0 { bytes.insert(UInt8(v & 255), at: 0); v >>= 8 }
                length = Data([0x80 | UInt8(bytes.count)] + bytes)
            }
            return Data([tag]) + length + body
        }
        func integer(_ d: Data) -> Data { tlv(2, (d.first ?? 0) >= 128 ? Data([0]) + d : d) }
        let der = tlv(0x30, integer(n) + integer(e))
        return SecKeyCreateWithData(der as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPublic] as CFDictionary, nil)
    }
}
