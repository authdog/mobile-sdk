import CryptoKit
import Foundation
import Security
import Authdog

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private final class ResultBox: @unchecked Sendable {
    var result: Result<Void, Error>?
}

private struct CapturedRequest {
    let method: String
    let path: String
    let body: String
    let authorization: String?
    let userAgent: String?
}

private final class SignInStub: @unchecked Sendable {
    let lock = NSLock()
    var nonce = ""
    var includeRefresh = true
    var requests: [CapturedRequest] = []
    let privateKey: SecKey
    let modulus: String
    let exponent: String

    init() {
        var error: Unmanaged<CFError>?
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits: 2048,
        ]
        guard
            let privateKey = SecKeyCreateRandomKey(attributes as CFDictionary, &error),
            let publicKey = SecKeyCopyPublicKey(privateKey),
            let external = SecKeyCopyExternalRepresentation(publicKey, &error) as Data?,
            let parts = pkcs1Integers(external)
        else {
            fatalError("unable to create signing key")
        }
        self.privateKey = privateKey
        self.modulus = base64Url(parts.0)
        self.exponent = base64Url(parts.1)
    }

    func reset() {
        lock.lock()
        nonce = ""
        includeRefresh = true
        requests = []
        lock.unlock()
    }

    func record(_ request: URLRequest, body: String) {
        let captured = CapturedRequest(
            method: request.httpMethod ?? "",
            path: request.url?.path ?? "",
            body: body,
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            userAgent: request.value(forHTTPHeaderField: "User-Agent")
        )
        lock.lock()
        requests.append(captured)
        lock.unlock()
    }

    func snapshot() -> [CapturedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    func setNonce(_ value: String) {
        lock.lock()
        nonce = value
        lock.unlock()
    }

    func currentNonce() -> String {
        lock.lock()
        defer { lock.unlock() }
        return nonce
    }

    func setRefresh(_ value: Bool) {
        lock.lock()
        includeRefresh = value
        lock.unlock()
    }

    func wantsRefresh() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return includeRefresh
    }
}

private final class Capture: @unchecked Sendable {
    var authorize = ""
    var states: [String] = []
}

private let signInStub = SignInStub()
private let redirectURI = "myapp://callback"

func runSignInTests() -> Int {
    var failed = 0

    func check(_ name: String, _ body: @escaping () async throws -> Void) {
        do {
            try signInSync(body)
        } catch {
            failed += 1
            fputs("FAIL \(name): \(error)\n", stderr)
        }
    }

    check("authorization code") {
        signInStub.reset()
        let issuer = "http://127.0.0.1:9/success"
        let seen = Capture()
        let result = try await makeSignInClient().signIn(
            SignInConfiguration(issuer: issuer + "/", clientId: "mobile-client", redirectURI: redirectURI)
        ) { url, _ in
            seen.authorize = url.absoluteString
            let items = queryItems(url)
            signInStub.setNonce(items["nonce"] ?? "")
            let state = items["state"] ?? ""
            return URL(string: "\(redirectURI)?code=auth-code&state=\(state)")
        }
        guard case let .success(session) = result else {
            throw CheckFailure("not success")
        }
        let audience = try jwtAudience(session.accessToken)
        try expectSignIn(audience == "mobile-client", "audience \(audience)")
        try expectSignIn(session.refreshToken == "refresh-token-value", "refresh")
        try expectSignIn(session.expiresIn == 3600, "expires")
        try expectSignIn(session.idToken.split(separator: ".").count == 3, "id token")

        let authorizeURL = try requiredURL(seen.authorize)
        let authorizeItems = queryItems(authorizeURL)
        try expectSignIn(authorizeItems["response_type"] == "code", "response type")
        try expectSignIn(authorizeItems["code_challenge_method"] == "S256", "s256")
        try expectSignIn(authorizeItems["client_id"] == "mobile-client", "client id")
        try expectSignIn(authorizeItems["redirect_uri"] == redirectURI, "redirect")
        try expectSignIn(authorizeItems["scope"] == "openid email profile", "scope")
        try expectSignIn(authorizeItems["nonce"]?.isEmpty == false, "nonce")
        try expectSignIn(!seen.authorize.contains("client_secret"), "secret in authorize")
        try expectSignIn(!seen.authorize.contains("code_verifier"), "verifier in authorize")
        try expectSignIn(authorizeURL.host == "127.0.0.1", "host")

        let token = try signInStub.snapshot().first { $0.path.hasSuffix("/token") }.orThrow("no token request")
        let form = decodeForm(token.body)
        try expectSignIn(form["grant_type"] == "authorization_code", "grant")
        try expectSignIn(form["code"] == "auth-code", "code")
        try expectSignIn(form["redirect_uri"] == redirectURI, "token redirect")
        try expectSignIn(form["client_id"] == "mobile-client", "token client")
        try expectSignIn(form["client_secret"] == nil, "token secret")
        try expectSignIn(!token.body.contains("api-key-value"), "api key body")
        try expectSignIn(token.authorization == nil, "authorization header")
        try expectSignIn(token.userAgent == AuthdogClient.userAgent, "user agent")
        let verifier = form["code_verifier"] ?? ""
        try expectSignIn(verifier.count >= 43 && verifier.count <= 128, "verifier length \(verifier.count)")
        let digest = SHA256.hash(data: Data(verifier.utf8))
        try expectSignIn(authorizeItems["code_challenge"] == base64Url(Data(digest)), "challenge")
        try expectSignIn(token.userAgent?.contains(verifier) != true, "user agent verifier")
        try expectSignIn(token.userAgent?.contains("auth-code") != true, "user agent code")

        let discoveryCount = signInStub.snapshot().filter { $0.path.hasSuffix("/.well-known/openid-configuration") }.count
        _ = try await makeSignInClient().signIn(
            SignInConfiguration(issuer: issuer, clientId: "mobile-client", redirectURI: redirectURI)
        ) { url, _ in
            let items = queryItems(url)
            signInStub.setNonce(items["nonce"] ?? "")
            return URL(string: "\(redirectURI)?code=auth-code&state=\(items["state"] ?? "")")
        }
        let discoveryAfter = signInStub.snapshot().filter { $0.path.hasSuffix("/.well-known/openid-configuration") }.count
        try expectSignIn(discoveryCount == 1 && discoveryAfter == discoveryCount, "discovery cache \(discoveryAfter)")
    }

    check("missing refresh token") {
        signInStub.reset()
        signInStub.setRefresh(false)
        let result = try await makeSignInClient().signIn(
            SignInConfiguration(issuer: "http://127.0.0.1:9/refresh", clientId: "mobile-client", redirectURI: redirectURI)
        ) { url, _ in
            let items = queryItems(url)
            signInStub.setNonce(items["nonce"] ?? "")
            return URL(string: "\(redirectURI)?code=auth-code&state=\(items["state"] ?? "")")
        }
        guard case let .success(session) = result else {
            throw CheckFailure("not success")
        }
        try expectSignIn(session.refreshToken == nil, "refresh present")
        try expectSignIn(session.expiresIn == nil, "expires present")
    }

    check("client secret") {
        signInStub.reset()
        do {
            _ = try await makeSignInClient().signIn(
                SignInConfiguration(
                    issuer: "http://127.0.0.1:9/secret",
                    clientId: "mobile-client",
                    redirectURI: redirectURI,
                    clientSecret: "super-secret"
                )
            ) { _, _ in nil }
            throw CheckFailure("expected configuration error")
        } catch let error as AuthdogError {
            guard case .invalidConfiguration("client secret is not allowed") = error else {
                throw CheckFailure("got \(error)")
            }
        }
        try expectSignIn(signInStub.snapshot().isEmpty, "secret made a request")
    }

    check("state mismatch") {
        signInStub.reset()
        do {
            _ = try await makeSignInClient().signIn(
                SignInConfiguration(issuer: "http://127.0.0.1:9/state", clientId: "mobile-client", redirectURI: redirectURI)
            ) { _, _ in
                URL(string: "\(redirectURI)?code=auth-code&state=other-state")
            }
            throw CheckFailure("expected authentication error")
        } catch let error as AuthdogError {
            guard case .authenticationFailed("state mismatch") = error else {
                throw CheckFailure("got \(error)")
            }
        }
        try expectSignIn(!signInStub.snapshot().contains { $0.path.hasSuffix("/token") }, "token after mismatch")
    }

    check("provider error") {
        signInStub.reset()
        do {
            _ = try await makeSignInClient().signIn(
                SignInConfiguration(issuer: "http://127.0.0.1:9/denied", clientId: "mobile-client", redirectURI: redirectURI)
            ) { url, _ in
                let state = queryItems(url)["state"] ?? ""
                return URL(string: "\(redirectURI)?error=access_denied&state=\(state)")
            }
            throw CheckFailure("expected authentication error")
        } catch let error as AuthdogError {
            guard case let .authenticationFailed(message) = error, message.contains("access_denied") else {
                throw CheckFailure("got \(error)")
            }
        }
        try expectSignIn(!signInStub.snapshot().contains { $0.path.hasSuffix("/token") }, "token after provider error")
    }

    check("invalid grant") {
        signInStub.reset()
        do {
            _ = try await makeSignInClient().signIn(
                SignInConfiguration(issuer: "http://127.0.0.1:9/grant", clientId: "mobile-client", redirectURI: redirectURI)
            ) { url, _ in
                let state = queryItems(url)["state"] ?? ""
                return URL(string: "\(redirectURI)?code=again&state=\(state)")
            }
            throw CheckFailure("expected authentication error")
        } catch let error as AuthdogError {
            guard case .authenticationFailed("invalid_grant") = error else {
                throw CheckFailure("got \(error)")
            }
        }
    }

    check("cancel") {
        signInStub.reset()
        let seen = Capture()
        let browser: @Sendable (URL, String) async -> URL? = { url, _ in
            seen.states.append(queryItems(url)["state"] ?? "")
            return nil
        }
        let first = try await makeSignInClient().signIn(
            SignInConfiguration(issuer: "http://127.0.0.1:9/cancel", clientId: "mobile-client", redirectURI: redirectURI),
            browser: browser
        )
        let second = try await makeSignInClient().signIn(
            SignInConfiguration(issuer: "http://127.0.0.1:9/cancel", clientId: "mobile-client", redirectURI: redirectURI),
            browser: browser
        )
        guard case .cancelled = first, case .cancelled = second else {
            throw CheckFailure("not cancelled")
        }
        try expectSignIn(seen.states.count == 2 && seen.states[0] != seen.states[1], "states")
        try expectSignIn(!signInStub.snapshot().contains { $0.path.hasSuffix("/token") }, "token after cancel")
    }

    return failed
}

private func signInSync(_ body: @escaping () async throws -> Void) throws {
    let box = ResultBox()
    let semaphore = DispatchSemaphore(value: 0)
    Task.detached {
        do {
            try await body()
            box.result = .success(())
        } catch {
            box.result = .failure(error)
        }
        semaphore.signal()
    }
    if semaphore.wait(timeout: .now() + 20) == .timedOut {
        throw CheckFailure("timed out")
    }
    try box.result?.get()
}

private func makeSignInClient() throws -> AuthdogClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [SignInURLProtocol.self]
    configuration.urlCache = nil
    let session = URLSession(configuration: configuration)
    return try AuthdogClient(
        baseURL: "https://api.authdog.com",
        apiKey: "api-key-value",
        timeout: 3,
        session: session
    )
}

private func queryItems(_ url: URL) -> [String: String] {
    var items: [String: String] = [:]
    URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.forEach { item in
        items[item.name] = item.value ?? ""
    }
    return items
}

private func decodeForm(_ body: String) -> [String: String] {
    var items: [String: String] = [:]
    if body.isEmpty { return items }
    for pair in body.split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
        let key = parts[0].removingPercentEncoding ?? parts[0]
        let value = parts.count == 2 ? (parts[1].removingPercentEncoding ?? parts[1]) : ""
        items[key] = value
    }
    return items
}

private func bodyString(_ request: URLRequest) -> String {
    if let body = request.httpBody {
        return String(data: body, encoding: .utf8) ?? ""
    }
    guard let stream = request.httpBodyStream else { return "" }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let count = stream.read(buffer, maxLength: 1024)
        if count <= 0 { break }
        data.append(buffer, count: count)
    }
    return String(data: data, encoding: .utf8) ?? ""
}

private func jwtAudience(_ token: String) throws -> String {
    let parts = token.split(separator: ".")
    guard parts.count == 3, let data = base64UrlDecode(String(parts[1])) else {
        throw CheckFailure("access token")
    }
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    return json?["aud"] as? String ?? ""
}

private func requiredURL(_ value: String) throws -> URL {
    guard let url = URL(string: value) else { throw CheckFailure("url") }
    return url
}

private func expectSignIn(_ condition: Bool, _ name: String) throws {
    if !condition { throw CheckFailure(name) }
}

private extension Optional {
    func orThrow(_ name: String) throws -> Wrapped {
        guard let self else { throw CheckFailure(name) }
        return self
    }
}

private func base64Url(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

private func base64UrlDecode(_ value: String) -> Data? {
    var text = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while text.count % 4 != 0 { text.append("=") }
    return Data(base64Encoded: text)
}

private func pkcs1Integers(_ data: Data) -> (Data, Data)? {
    var index = 0
    func readByte() -> UInt8? {
        guard index < data.count else { return nil }
        let byte = data[index]
        index += 1
        return byte
    }
    func readLength() -> Int? {
        guard let first = readByte() else { return nil }
        if first < 0x80 { return Int(first) }
        let count = Int(first & 0x7F)
        var length = 0
        for _ in 0..<count {
            guard let byte = readByte() else { return nil }
            length = (length << 8) | Int(byte)
        }
        return length
    }
    func readInteger() -> Data? {
        guard readByte() == 0x02, let length = readLength(), index + length <= data.count else { return nil }
        var bytes = data.subdata(in: index..<(index + length))
        index += length
        if bytes.first == 0x00 { bytes.removeFirst() }
        return bytes
    }
    guard readByte() == 0x30, readLength() != nil, let modulus = readInteger(), let exponent = readInteger() else {
        return nil
    }
    return (modulus, exponent)
}

private func signJwt(payload: [String: Any]) throws -> String {
    let header = Data(#"{"alg":"RS256","kid":"test","typ":"JWT"}"#.utf8)
    let body = try JSONSerialization.data(withJSONObject: payload)
    let encodedHeader = base64Url(header)
    let encodedBody = base64Url(body)
    let input = Data("\(encodedHeader).\(encodedBody)".utf8)
    var error: Unmanaged<CFError>?
    guard let signature = SecKeyCreateSignature(
        signInStub.privateKey,
        .rsaSignatureMessagePKCS1v15SHA256,
        input as CFData,
        &error
    ) as Data? else {
        throw CheckFailure("sign \(String(describing: error?.takeRetainedValue()))")
    }
    return "\(encodedHeader).\(encodedBody).\(base64Url(signature))"
}

private func issuer(from url: URL) -> String {
    let text = url.absoluteString
    for suffix in ["/token", "/jwks", "/.well-known/openid-configuration", "/authorize"] {
        if let range = text.range(of: suffix) {
            return String(text[..<range.lowerBound])
        }
    }
    return text
}

private final class SignInURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = bodyString(request)
        signInStub.record(request, body: body)
        do {
            let (response, data) = try respond(request, body: body)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private func respond(_ request: URLRequest, body requestBody: String) throws -> (HTTPURLResponse, Data) {
        guard let url = request.url else { throw URLError(.badURL) }
        let path = url.path
        let issuer = issuer(from: url)
        let body: String
        var status = 200
        if path.hasSuffix("/.well-known/openid-configuration") {
            body = """
            {"issuer":"\(issuer)","authorization_endpoint":"\(issuer)/authorize","token_endpoint":"\(issuer)/token","jwks_uri":"\(issuer)/jwks"}
            """
        } else if path.hasSuffix("/jwks") {
            body = """
            {"keys":[{"kty":"RSA","use":"sig","alg":"RS256","kid":"test","n":"\(signInStub.modulus)","e":"\(signInStub.exponent)"}]}
            """
        } else if path.hasSuffix("/token") {
            let form = decodeForm(requestBody)
            if form["code"] == "again" {
                status = 400
                body = #"{"error":"invalid_grant"}"#
            } else {
                let token = try signJwt(payload: [
                    "iss": issuer,
                    "aud": "mobile-client",
                    "nonce": signInStub.currentNonce(),
                    "exp": Int(Date().timeIntervalSince1970) + 3600,
                    "sub": "user-1",
                ])
                if signInStub.wantsRefresh() {
                    body = #"{"access_token":"\#(token)","id_token":"\#(token)","refresh_token":"refresh-token-value","expires_in":3600}"#
                } else {
                    body = #"{"access_token":"\#(token)","id_token":"\#(token)"}"#
                }
            }
        } else {
            status = 404
            body = "{}"
        }
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil) else {
            throw URLError(.badServerResponse)
        }
        return (response, Data(body.utf8))
    }
}
