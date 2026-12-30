import Foundation
import Security

public struct StoredSession: Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String?
    public let idToken: String?
    public let expiresAt: Int?

    public init(accessToken: String, refreshToken: String?, idToken: String?, expiresAt: Int?) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.idToken = idToken
        self.expiresAt = expiresAt
    }

    public static func from(signIn session: SignInSession, now: Date = Date()) -> StoredSession {
        let expiresAt = session.expiresIn.map { Int(now.timeIntervalSince1970) + $0 }
        return StoredSession(
            accessToken: session.accessToken,
            refreshToken: session.refreshToken,
            idToken: session.idToken,
            expiresAt: expiresAt
        )
    }
}

public protocol SessionStore: Sendable {
    func load() async throws -> StoredSession?
    func save(_ session: StoredSession) async throws
    func clear() async throws
}

public final class MemorySessionStore: SessionStore, @unchecked Sendable {
    private let lock = NSLock()
    private var record: String?

    public init() {}

    public func raw() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return record
    }

    public func load() async throws -> StoredSession? {
        lock.lock()
        let record = record
        lock.unlock()
        guard let record else { return nil }
        return try decodeSession(record)
    }

    public func save(_ session: StoredSession) async throws {
        let encoded = try encodeSession(session)
        lock.lock()
        record = encoded
        lock.unlock()
    }

    public func clear() async throws {
        lock.lock()
        record = nil
        lock.unlock()
    }
}

public struct KeychainSessionStore: SessionStore {
    public static let recordName = "authdog.session"

    public init() {}

    public static func queryAttributes() -> [String: String] {
        [
            "class": "kSecClassGenericPassword",
            "service": recordName,
            "account": recordName,
            "accessible": "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly",
        ]
    }

    public func load() async throws -> StoredSession? {
        guard let data = try copy() else { return nil }
        guard let text = String(data: data, encoding: .utf8) else {
            throw AuthdogError.authenticationFailed("invalid session")
        }
        return try decodeSession(text)
    }

    public func save(_ session: StoredSession) async throws {
        let encoded = try encodeSession(session)
        try write(Data(encoded.utf8))
    }

    public func clear() async throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw AuthdogError.apiError("keychain failed")
        }
    }

    private func write(_ data: Data) throws {
        SecItemDelete(baseQuery() as CFDictionary)
        var query = baseQuery()
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        let status = SecItemAdd(query as CFDictionary, nil)
        if status != errSecSuccess {
            throw AuthdogError.apiError("keychain failed")
        }
    }

    private func copy() throws -> Data? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        query[kSecUseAuthenticationUI as String] = kSecUseAuthenticationUIFail
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw AuthdogError.apiError("keychain failed")
        }
        return data
    }

    private func baseQuery() -> [String: Any] {
        let attributes = Self.queryAttributes()
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: attributes["service"] ?? Self.recordName,
            kSecAttrAccount as String: attributes["account"] ?? Self.recordName,
        ]
    }
}

extension AuthdogClient {
    public func saveSession(_ session: StoredSession) async throws {
        let accessToken = session.accessToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if accessToken.isEmpty {
            throw AuthdogError.invalidConfiguration("access token is required")
        }
        try await sessionStore.save(
            StoredSession(
                accessToken: accessToken,
                refreshToken: blankToNil(session.refreshToken),
                idToken: blankToNil(session.idToken),
                expiresAt: session.expiresAt
            )
        )
    }

    public func loadSession() async throws -> StoredSession? {
        try await sessionStore.load()
    }

    public func signOut() async throws {
        try await sessionStore.clear()
    }

    public func refreshSession(issuer: String, clientId: String, now: Date = Date()) async throws -> StoredSession {
        let trimmedClient = clientId.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedClient.isEmpty {
            throw AuthdogError.invalidConfiguration("client id is required")
        }
        let current = try await sessionStore.load()
        guard let refreshToken = blankToNil(current?.refreshToken) else {
            throw AuthdogError.authenticationFailed("refresh token is required")
        }
        let endpoint = try await discoverTokenEndpoint(issuer)
        let body = sessionForm([
            ("grant_type", "refresh_token"),
            ("client_id", trimmedClient),
            ("refresh_token", refreshToken),
        ])
        let (status, text) = try await send(url: endpoint, method: "POST", body: body, failure: "token exchange failed")
        let object = sessionJSON(text)
        if status != 200 {
            if let code = object?["error"] as? String, code == "invalid_grant" {
                try await sessionStore.clear()
                throw AuthdogError.authenticationFailed("invalid_grant")
            }
            if let code = object?["error"] as? String, sessionErrorCode(code) {
                throw AuthdogError.authenticationFailed(code)
            }
            throw AuthdogError.authenticationFailed("token exchange failed")
        }
        guard let accessToken = object?["access_token"] as? String, !accessToken.isEmpty else {
            throw AuthdogError.authenticationFailed("token exchange failed")
        }
        let rotated = blankToNil(object?["refresh_token"] as? String) ?? refreshToken
        let idToken = blankToNil(object?["id_token"] as? String) ?? current?.idToken
        let expiresIn = object?["expires_in"] as? Int ?? (object?["expires_in"] as? NSNumber)?.intValue
        let next = StoredSession(
            accessToken: accessToken,
            refreshToken: rotated,
            idToken: idToken,
            expiresAt: expiresIn.map { Int(now.timeIntervalSince1970) + $0 }
        )
        try await sessionStore.save(next)
        return next
    }
}

private func blankToNil(_ value: String?) -> String? {
    let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
}

private func encodeSession(_ session: StoredSession) throws -> String {
    var object: [String: Any] = ["accessToken": session.accessToken]
    if let refreshToken = blankToNil(session.refreshToken) {
        object["refreshToken"] = refreshToken
    }
    if let idToken = blankToNil(session.idToken) {
        object["idToken"] = idToken
    }
    if let expiresAt = session.expiresAt {
        object["expiresAt"] = expiresAt
    }
    let data = try JSONSerialization.data(withJSONObject: object)
    guard let text = String(data: data, encoding: .utf8) else {
        throw AuthdogError.authenticationFailed("invalid session")
    }
    return text
}

private func decodeSession(_ text: String) throws -> StoredSession {
    guard
        let data = text.data(using: .utf8),
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
        let accessToken = object["accessToken"] as? String,
        !accessToken.isEmpty
    else {
        throw AuthdogError.authenticationFailed("invalid session")
    }
    let expiresAt = object["expiresAt"] as? Int ?? (object["expiresAt"] as? NSNumber)?.intValue
    return StoredSession(
        accessToken: accessToken,
        refreshToken: blankToNil(object["refreshToken"] as? String),
        idToken: blankToNil(object["idToken"] as? String),
        expiresAt: expiresAt
    )
}

private func sessionJSON(_ text: String) -> [String: Any]? {
    guard let data = text.data(using: .utf8) else { return nil }
    return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
}

private func sessionErrorCode(_ value: String) -> Bool {
    !value.isEmpty && value.unicodeScalars.allSatisfy { scalar in
        CharacterSet.alphanumerics.contains(scalar) || scalar == "_"
    }
}

private func sessionForm(_ fields: [(String, String)]) -> String {
    fields.map { key, value in
        "\(sessionEncode(key))=\(sessionEncode(value))"
    }.joined(separator: "&")
}

private func sessionEncode(_ value: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}
