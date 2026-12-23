import Security
import XCTest
@testable import Widgety

@MainActor
final class AuthTests: XCTestCase {
    // MARK: رجعة المتصفح

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private func visit(_ port: UInt16, _ path: String) async throws -> HTTPURLResponse {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        let (_, response) = try await session.data(from: URL(string: "http://127.0.0.1:\(port)\(path)")!)
        return response as! HTTPURLResponse
    }

    func testLoopbackAcceptsOnlyItsOwnSignIn() async throws {
        let listener = LoopbackListener(state: "good")
        let port = try await listener.start()
        defer { listener.stop() }
        let foreign = try await visit(port, "/auth/callback?state=evil&code=stolen")
        XCTAssertEqual(foreign.statusCode, 400)
        let other = try await visit(port, "/favicon.ico")
        XCTAssertEqual(other.statusCode, 404)
        let real = try await visit(port, "/auth/callback?code=abc%2B1&state=good&client_id=oaiapp_1")
        XCTAssertEqual(real.statusCode, 302)
        XCTAssertEqual(real.value(forHTTPHeaderField: "Location"), "widgety://signed-in")
        let callback = try await listener.wait()
        XCTAssertEqual(callback.code, "abc+1")
        XCTAssertEqual(callback.clientID, "oaiapp_1")
    }

    func testLoopbackReportsRefusal() async throws {
        let listener = LoopbackListener(state: "s")
        let port = try await listener.start()
        defer { listener.stop() }
        _ = try await visit(port, "/auth/callback?error=access_denied&state=s")
        do { _ = try await listener.wait(); XCTFail("expected a cancellation") } catch { XCTAssertTrue(error is CancellationError) }
    }

    // MARK: التحقق من الهوية

    func testIDTokenChecks() throws {
        var error: Unmanaged<CFError>?
        let key = try XCTUnwrap(SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, &error))
        let der = [UInt8](SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(key)!, nil)! as Data)
        // PKCS#1: 30 82 LL LL 02 82 LL LL 00 [256 بايت] 02 03 [3 بايت]
        let n = Data(der[9..<265]), e = Data(der[267..<270])
        let jwks: JSONValue = ["keys": [["kid": "k", "kty": "RSA", "n": .string(ChatGPTAuth.base64URL(n)), "e": .string(ChatGPTAuth.base64URL(e))]]]
        func token(_ claims: JSONValue) -> String {
            let head: JSONValue = ["alg": "RS256", "kid": "k"]
            let signed = ChatGPTAuth.base64URL(head.data) + "." + ChatGPTAuth.base64URL(claims.data)
            let signature = SecKeyCreateSignature(key, .rsaSignatureMessagePKCS1v15SHA256, Data(signed.utf8) as CFData, nil)! as Data
            return signed + "." + ChatGPTAuth.base64URL(signature)
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let good: JSONValue = ["iss": "i", "aud": "a", "nonce": "n", "sub": "u1", "email": "x@y.z", "exp": 1_000_600]
        func verify(_ t: String) throws -> IDToken.Claims { try IDToken.verify(t, jwks: jwks, issuer: "i", audience: "a", nonce: "n", now: now) }
        XCTAssertEqual(try verify(token(good)).email, "x@y.z")
        for (field, value) in [("iss", "bad"), ("aud", "bad"), ("nonce", "bad"), ("exp", 999_000)] as [(String, JSONValue)] {
            var claims = good
            claims[field] = value
            XCTAssertThrowsError(try verify(token(claims)), field)
        }
        var forged = token(good).split(separator: ".").map(String.init)
        forged[1] = ChatGPTAuth.base64URL((["iss": "i", "aud": "a", "nonce": "n", "sub": "u2", "exp": 1_000_600] as JSONValue).data)
        XCTAssertThrowsError(try verify(forged.joined(separator: ".")))
    }

    // MARK: التفضيلات

    func testPreferencesFileRoundTrip() async {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        let first = Preferences(file: file)
        XCTAssertTrue(first.isEmpty)
        XCTAssertTrue(first.add("اللون الأصفر", to: .avoid))
        XCTAssertFalse(first.add("اللون الأصفر", to: .avoid))
        XCTAssertTrue(first.add("أشجع النصر", to: .notes))
        let second = Preferences(file: file)
        XCTAssertEqual(second.items[.avoid], ["اللون الأصفر"])
        XCTAssertTrue(second.markdown.contains("## لا تستخدم أبداً\n- اللون الأصفر"))
        XCTAssertTrue(second.remove("اللون الأصفر"))
        XCTAssertEqual(Preferences(file: file).items[.avoid] ?? [], [])
    }

    func testAgentSavesAndUsesPreferences() async {
        let line = "بدون أصفر " + UUID().uuidString.prefix(6)
        let out = await AgentTools(vision: false).run("update_preferences", ["add": [["section": "avoid", "text": .string(line)]]])
        XCTAssertEqual(out.note, "تجنّب: " + line)
        XCTAssertTrue(Prompts.agent(canSearch: false, vision: false).contains(line))
        XCTAssertTrue(Prompts.improverWithPreferences.contains(line))
        _ = await AgentTools(vision: false).run("update_preferences", ["remove": [.string(line)]])
        XCTAssertFalse(Prompts.agent(canSearch: false, vision: false).contains(line))
    }
}
