import AuthenticationServices
import CryptoKit
import Foundation
import Security
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

public struct SignInConfiguration: Equatable, Sendable {
    public var issuer: String
    public var clientId: String
    public var redirectURI: String
    public var scopes: String
    public var clientSecret: String?

    public init(
        issuer: String,
        clientId: String,
        redirectURI: String,
        scopes: String = "openid email profile",
        clientSecret: String? = nil
    ) {
        self.issuer = issuer
        self.clientId = clientId
        self.redirectURI = redirectURI
        self.scopes = scopes
        self.clientSecret = clientSecret
    }
}

public struct SignInSession: Equatable, Sendable {
    public let accessToken: String
    public let idToken: String
    public let refreshToken: String?
    public let expiresIn: Int?
}

public enum SignInResult: Equatable, Sendable {
    case success(SignInSession)
    case cancelled
}

extension AuthdogClient {
    /// `browser` receives the authorize URL and redirect URI. Return the callback URL, or nil when the person cancels.
    public func signIn(
        _ configuration: SignInConfiguration,
        browser: (@Sendable (URL, String) async -> URL?)? = nil
    ) async throws -> SignInResult {
        if configuration.clientSecret != nil {
            throw AuthdogError.invalidConfiguration("client secret is not allowed")
        }
        let clientId = try required(configuration.clientId, "client id is required")
        let redirectURI = try required(configuration.redirectURI, "redirect URI is required")
        let issuer = try normalizeIssuer(configuration.issuer)
        let scopes = configuration.scopes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "openid email profile"
            : configuration.scopes

        let verifier = randomUrlSafe(32)
        let challenge = sha256Base64Url(verifier)
        let state = randomUrlSafe(32)
        let nonce = randomUrlSafe(32)
        let discovery = try await loadDiscovery(issuer)
        guard let authorizeURL = authorizeURL(
            endpoint: discovery.authorizationEndpoint,
            clientId: clientId,
            redirectURI: redirectURI,
            scopes: scopes,
            state: state,
            nonce: nonce,
            challenge: challenge
        ) else {
            throw AuthdogError.authenticationFailed("discovery failed")
        }

        let callback: URL?
        if let browser {
            callback = await browser(authorizeURL, redirectURI)
        } else {
            callback = try await SystemBrowser.shared.open(url: authorizeURL, redirectURI: redirectURI)
        }
        guard let callback else {
            return .cancelled
        }

        let params = try readCallback(callback, redirectURI: redirectURI)
        guard params["state"] == state else {
            throw AuthdogError.authenticationFailed("state mismatch")
        }
        if let providerError = params["error"] {
            throw AuthdogError.authenticationFailed(providerMessage(providerError, params["error_description"]))
        }
        guard let code = params["code"], !code.isEmpty else {
            throw AuthdogError.authenticationFailed("invalid callback")
        }

        let token = try await exchangeCode(
            endpoint: discovery.tokenEndpoint,
            clientId: clientId,
            code: code,
            redirectURI: redirectURI,
            verifier: verifier
        )
        let keys = try await loadJwks(discovery.jwksURI)
        try verifyIdToken(token.idToken, issuer: issuer, clientId: clientId, nonce: nonce, keys: keys)
        guard accessTokenAudience(token.accessToken, clientId: clientId) else {
            throw AuthdogError.authenticationFailed("invalid access token")
        }
        return .success(token)
    }

    private func loadDiscovery(_ issuer: String) async throws -> Discovery {
        if let cached = SignInCache.shared.discovery(issuer) {
            return cached
        }
        let (status, text) = try await send(
            url: issuer + "/.well-known/openid-configuration",
            method: "GET",
            body: nil,
            failure: "discovery failed"
        )
        guard status == 200, let object = jsonObject(text) else {
            throw AuthdogError.authenticationFailed("discovery failed")
        }
        guard
            object["issuer"] as? String == issuer,
            let authorizationEndpoint = object["authorization_endpoint"] as? String,
            let tokenEndpoint = object["token_endpoint"] as? String,
            let jwksURI = object["jwks_uri"] as? String,
            isHttpURL(authorizationEndpoint),
            isHttpURL(tokenEndpoint),
            isHttpURL(jwksURI)
        else {
            throw AuthdogError.authenticationFailed("discovery failed")
        }
        let discovery = Discovery(
            issuer: issuer,
            authorizationEndpoint: authorizationEndpoint,
            tokenEndpoint: tokenEndpoint,
            jwksURI: jwksURI
        )
        SignInCache.shared.store(discovery)
        return discovery
    }

    private func loadJwks(_ jwksURI: String) async throws -> [[String: Any]] {
        if let cached = SignInCache.shared.jwks(jwksURI) {
            return cached
        }
        let (status, text) = try await send(url: jwksURI, method: "GET", body: nil, failure: "invalid ID token")
        guard status == 200, let object = jsonObject(text), let keys = object["keys"] as? [[String: Any]] else {
            throw AuthdogError.authenticationFailed("invalid ID token")
        }
        SignInCache.shared.store(keys, for: jwksURI)
        return keys
    }

    private func exchangeCode(
        endpoint: String,
        clientId: String,
        code: String,
        redirectURI: String,
        verifier: String
    ) async throws -> SignInSession {
        let body = form([
            ("grant_type", "authorization_code"),
            ("client_id", clientId),
            ("code", code),
            ("redirect_uri", redirectURI),
            ("code_verifier", verifier),
        ])
        let (status, text) = try await send(url: endpoint, method: "POST", body: body, failure: "token exchange failed")
        let object = jsonObject(text)
        if status != 200 {
            if let code = object?["error"] as? String, isErrorCode(code) {
                throw AuthdogError.authenticationFailed(code)
            }
            throw AuthdogError.authenticationFailed("token exchange failed")
        }
        guard
            let accessToken = object?["access_token"] as? String,
            let idToken = object?["id_token"] as? String
        else {
            throw AuthdogError.authenticationFailed("token exchange failed")
        }
        let expiresIn = object?["expires_in"] as? Int ?? (object?["expires_in"] as? NSNumber)?.intValue
        return SignInSession(
            accessToken: accessToken,
            idToken: idToken,
            refreshToken: object?["refresh_token"] as? String,
            expiresIn: expiresIn
        )
    }

    func discoverTokenEndpoint(_ issuer: String) async throws -> String {
        try await loadDiscovery(try normalizeIssuer(issuer)).tokenEndpoint
    }

    func send(url: String, method: String, body: String?, failure: String) async throws -> (Int, String) {
        guard let target = URL(string: url) else {
            throw AuthdogError.authenticationFailed(failure)
        }
        var request = URLRequest(url: target)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        if let body {
            request.httpBody = Data(body.utf8)
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AuthdogError.authenticationFailed(failure)
            }
            return (http.statusCode, String(data: data, encoding: .utf8) ?? "")
        } catch let error as AuthdogError {
            throw error
        } catch {
            throw AuthdogError.authenticationFailed(failure)
        }
    }
}

private struct Discovery: Sendable {
    let issuer: String
    let authorizationEndpoint: String
    let tokenEndpoint: String
    let jwksURI: String
}

private final class SignInCache: @unchecked Sendable {
    static let shared = SignInCache()
    private var documents: [String: Discovery] = [:]
    private var keySets: [String: [[String: Any]]] = [:]
    private let lock = NSLock()

    func discovery(_ issuer: String) -> Discovery? {
        lock.lock()
        defer { lock.unlock() }
        return documents[issuer]
    }

    func store(_ discovery: Discovery) {
        lock.lock()
        defer { lock.unlock() }
        documents[discovery.issuer] = discovery
    }

    func jwks(_ uri: String) -> [[String: Any]]? {
        lock.lock()
        defer { lock.unlock() }
        return keySets[uri]
    }

    func store(_ keys: [[String: Any]], for uri: String) {
        lock.lock()
        defer { lock.unlock() }
        keySets[uri] = keys
    }
}

private final class SystemBrowser: NSObject, ASWebAuthenticationPresentationContextProviding, @unchecked Sendable {
    static let shared = SystemBrowser()
    private var session: ASWebAuthenticationSession?

    func open(url: URL, redirectURI: String) async throws -> URL? {
        let scheme = URL(string: redirectURI)?.scheme
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { callback, error in
                if let authError = error as? ASWebAuthenticationSessionError, authError.code == .canceledLogin {
                    continuation.resume(returning: nil)
                    return
                }
                if error != nil {
                    continuation.resume(throwing: AuthdogError.authenticationFailed("browser failed"))
                    return
                }
                continuation.resume(returning: callback)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.session = session
            DispatchQueue.main.async {
                session.start()
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
        #else
        return NSApplication.shared.windows.first ?? ASPresentationAnchor()
        #endif
    }
}

private func required(_ value: String, _ message: String) throws -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
        throw AuthdogError.invalidConfiguration(message)
    }
    return trimmed
}

private func normalizeIssuer(_ issuer: String) throws -> String {
    var trimmed = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
    while trimmed.hasSuffix("/") {
        trimmed.removeLast()
    }
    if trimmed.isEmpty {
        throw AuthdogError.invalidConfiguration("issuer is required")
    }
    guard
        let url = URL(string: trimmed),
        let scheme = url.scheme?.lowercased(),
        scheme == "http" || scheme == "https",
        let host = url.host,
        !host.isEmpty
    else {
        throw AuthdogError.invalidConfiguration("issuer must be http or https")
    }
    return trimmed
}

private func authorizeURL(
    endpoint: String,
    clientId: String,
    redirectURI: String,
    scopes: String,
    state: String,
    nonce: String,
    challenge: String
) -> URL? {
    guard var components = URLComponents(string: endpoint) else { return nil }
    components.queryItems = [
        URLQueryItem(name: "client_id", value: clientId),
        URLQueryItem(name: "redirect_uri", value: redirectURI),
        URLQueryItem(name: "response_type", value: "code"),
        URLQueryItem(name: "scope", value: scopes),
        URLQueryItem(name: "state", value: state),
        URLQueryItem(name: "nonce", value: nonce),
        URLQueryItem(name: "code_challenge", value: challenge),
        URLQueryItem(name: "code_challenge_method", value: "S256"),
    ]
    return components.url
}

private func readCallback(_ callback: URL, redirectURI: String) throws -> [String: String] {
    guard let expected = URL(string: redirectURI) else {
        throw AuthdogError.authenticationFailed("redirect URI mismatch")
    }
    if callback.scheme != expected.scheme || callback.host != expected.host || callback.path != expected.path {
        throw AuthdogError.authenticationFailed("redirect URI mismatch")
    }
    var params: [String: String] = [:]
    URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.forEach { item in
        params[item.name] = item.value ?? ""
    }
    return params
}

private func providerMessage(_ code: String, _ description: String?) -> String {
    guard isErrorCode(code) else { return "invalid callback" }
    if let description, description.count <= 200, !description.contains("\n") {
        return "\(code): \(description)"
    }
    return code
}

private func isErrorCode(_ value: String) -> Bool {
    !value.isEmpty && value.unicodeScalars.allSatisfy { scalar in
        CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
    }
}

private func isHttpURL(_ value: String) -> Bool {
    guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else { return false }
    return scheme == "http" || scheme == "https"
}

private func jsonObject(_ text: String) -> [String: Any]? {
    guard let data = text.data(using: .utf8),
          let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return nil }
    return object
}

private func form(_ fields: [(String, String)]) -> String {
    fields.map { key, value in
        "\(percentEncode(key))=\(percentEncode(value))"
    }.joined(separator: "&")
}

private func percentEncode(_ value: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

private func randomUrlSafe(_ count: Int) -> String {
    var bytes = [UInt8](repeating: 0, count: count)
    _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
    return base64UrlEncode(Data(bytes))
}

private func sha256Base64Url(_ value: String) -> String {
    let digest = SHA256.hash(data: Data(value.utf8))
    return base64UrlEncode(Data(digest))
}

private func base64UrlEncode(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

private func base64UrlDecode(_ value: String) -> Data? {
    var text = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    while text.count % 4 != 0 {
        text.append("=")
    }
    return Data(base64Encoded: text)
}

private func verifyIdToken(
    _ token: String,
    issuer: String,
    clientId: String,
    nonce: String,
    keys: [[String: Any]]
) throws {
    let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
    guard parts.count == 3, let header = jsonPart(parts[0]), let payload = jsonPart(parts[1]) else {
        throw AuthdogError.authenticationFailed("invalid ID token")
    }
    guard header["alg"] as? String == "RS256" else {
        throw AuthdogError.authenticationFailed("invalid ID token")
    }
    guard
        let jwk = selectKey(keys, kid: header["kid"]),
        let modulus = jwk["n"] as? String,
        let exponent = jwk["e"] as? String,
        let signature = base64UrlDecode(parts[2]),
        let modulusBytes = base64UrlDecode(modulus),
        let exponentBytes = base64UrlDecode(exponent),
        verifyRS256(modulus: modulusBytes, exponent: exponentBytes, message: Data("\(parts[0]).\(parts[1])".utf8), signature: signature)
    else {
        throw AuthdogError.authenticationFailed("invalid ID token")
    }
    let now = Date().timeIntervalSince1970
    let exp = (payload["exp"] as? NSNumber)?.doubleValue ?? -1
    guard
        payload["iss"] as? String == issuer,
        audienceMatches(payload["aud"], clientId),
        payload["nonce"] as? String == nonce,
        exp >= now - 60
    else {
        throw AuthdogError.authenticationFailed("invalid ID token")
    }
}

private func accessTokenAudience(_ token: String, clientId: String) -> Bool {
    let parts = token.split(separator: ".").map(String.init)
    guard parts.count == 3, let payload = jsonPart(parts[1]) else { return false }
    return audienceMatches(payload["aud"], clientId)
}

private func selectKey(_ keys: [[String: Any]], kid: Any?) -> [String: Any]? {
    let rsa = keys.filter { key in
        key["kty"] as? String == "RSA" && key["n"] != nil && key["e"] != nil && (key["alg"] == nil || key["alg"] as? String == "RS256")
    }
    if let kid = kid as? String {
        return rsa.first { $0["kid"] as? String == kid }
    }
    return rsa.count == 1 ? rsa[0] : nil
}

private func audienceMatches(_ audience: Any?, _ clientId: String) -> Bool {
    if let value = audience as? String {
        return value == clientId
    }
    if let values = audience as? [String] {
        return values.contains(clientId)
    }
    return false
}

private func jsonPart(_ part: String) -> [String: Any]? {
    guard let data = base64UrlDecode(part) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

private func verifyRS256(modulus: Data, exponent: Data, message: Data, signature: Data) -> Bool {
    let keyData = derSequence(derInteger(modulus) + derInteger(exponent))
    let attributes: [CFString: Any] = [
        kSecAttrKeyType: kSecAttrKeyTypeRSA,
        kSecAttrKeyClass: kSecAttrKeyClassPublic,
        kSecAttrKeySizeInBits: modulus.count * 8,
    ]
    var error: Unmanaged<CFError>?
    guard let key = SecKeyCreateWithData(keyData as CFData, attributes as CFDictionary, &error) else {
        return false
    }
    return SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, signature as CFData, nil)
}

private func derInteger(_ data: Data) -> Data {
    var body = data
    if body.first == 0x00 {
        // JWK integers are unsigned. A single 0x00 stays. Extra leading zeros are kept only as the sign byte below.
    }
    if let first = body.first, first >= 0x80 {
        body.insert(0x00, at: 0)
    }
    return Data([0x02]) + derLength(body.count) + body
}

private func derSequence(_ content: Data) -> Data {
    Data([0x30]) + derLength(content.count) + content
}

private func derLength(_ length: Int) -> Data {
    if length < 0x80 {
        return Data([UInt8(length)])
    }
    var value = length
    var bytes: [UInt8] = []
    while value > 0 {
        bytes.insert(UInt8(value & 0xFF), at: 0)
        value >>= 8
    }
    return Data([0x80 | UInt8(bytes.count)]) + Data(bytes)
}
