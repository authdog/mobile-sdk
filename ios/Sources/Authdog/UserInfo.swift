import Foundation

public struct UserInfo: Equatable, Sendable {
    public let meta: UserInfoMeta
    public let session: UserInfoSession
    public let user: UserInfoUser
}

public struct UserInfoMeta: Equatable, Sendable {
    public let code: Int
    public let message: String
}

public struct UserInfoSession: Equatable, Sendable {
    public let remainingSeconds: Int
}

public struct UserName: Equatable, Sendable {
    public let id: String
    public let formatted: String?
    public let familyName: String
    public let givenName: String
    public let middleName: String?
    public let honorificPrefix: String?
    public let honorificSuffix: String?
}

public struct UserPhoto: Equatable, Sendable {
    public let id: String
    public let value: String
    public let type: String?
}

public struct UserEmail: Equatable, Sendable {
    public let id: String
    public let value: String
    public let type: String?
}

public struct UserVerification: Equatable, Sendable {
    public let id: String
    public let email: String
    public let verified: Bool
    public let createdAt: String
    public let updatedAt: String
}

public enum JsonValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JsonValue])
    case object([String: JsonValue])
}

public struct UserInfoUser: Equatable, Sendable {
    public let id: String
    public let externalId: String
    public let userName: String
    public let displayName: String
    public let nickName: String?
    public let profileUrl: String?
    public let title: String?
    public let userType: String?
    public let preferredLanguage: String?
    public let locale: String
    public let timezone: String?
    public let active: Bool
    public let names: UserName
    public let photos: [UserPhoto]
    public let phoneNumbers: [[String: JsonValue]]
    public let addresses: [[String: JsonValue]]
    public let emails: [UserEmail]
    public let verifications: [UserVerification]
    public let provider: String
    public let createdAt: String
    public let updatedAt: String
    public let environmentId: String
}

private struct InvalidProfile: Error {}

private let invalidProfile = "Failed to parse response: invalid profile"

extension AuthdogClient {
    public func getUserInfo(accessToken: String) async throws -> UserInfo {
        guard let url = URL(string: baseURL + "/v1/userinfo") else {
            throw AuthdogError.apiError("Request failed: invalid URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let secrets = [accessToken, apiKey ?? ""]
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw AuthdogError.apiError("Request failed: no HTTP response")
            }
            return try interpretUserInfo(status: http.statusCode, data: data)
        } catch let error as AuthdogError {
            throw error
        } catch {
            let reason = redact(error.localizedDescription, secrets: secrets)
            throw AuthdogError.apiError("Request failed: \(reason)")
        }
    }
}

private func interpretUserInfo(status: Int, data: Data) throws -> UserInfo {
    if status == 401 {
        throw AuthdogError.authenticationFailed("Unauthorized - invalid or expired token")
    }
    if status != 200 {
        if let known = knownServerError(data) {
            throw AuthdogError.apiError(known)
        }
        throw AuthdogError.apiError("HTTP error \(status)")
    }

    let json: Any
    do {
        json = try JSONSerialization.jsonObject(with: data)
    } catch {
        throw AuthdogError.apiError(invalidProfile)
    }
    guard let object = json as? [String: Any] else {
        throw AuthdogError.apiError(invalidProfile)
    }
    do {
        return try decodeUserInfo(object)
    } catch {
        throw AuthdogError.apiError(invalidProfile)
    }
}

private func knownServerError(_ data: Data) -> String? {
    guard
        let json = try? JSONSerialization.jsonObject(with: data),
        let object = json as? [String: Any],
        let message = object["error"] as? String,
        message == "GraphQL query failed" || message == "Failed to fetch user info"
    else {
        return nil
    }
    return message
}

private func redact(_ message: String, secrets: [String]) -> String {
    secrets.reduce(message) { partial, secret in
        guard !secret.isEmpty else { return partial }
        return partial.replacingOccurrences(of: secret, with: "[redacted]")
    }
}

private func decodeUserInfo(_ object: [String: Any]) throws -> UserInfo {
    UserInfo(
        meta: try decodeMeta(requireObject(object, "meta")),
        session: try decodeSession(requireObject(object, "session")),
        user: try decodeUser(requireObject(object, "user"))
    )
}

private func decodeMeta(_ object: [String: Any]) throws -> UserInfoMeta {
    UserInfoMeta(
        code: try requireInt(object, "code"),
        message: try requireString(object, "message")
    )
}

private func decodeSession(_ object: [String: Any]) throws -> UserInfoSession {
    UserInfoSession(remainingSeconds: try requireInt(object, "remainingSeconds"))
}

private func decodeUser(_ object: [String: Any]) throws -> UserInfoUser {
    UserInfoUser(
        id: try requireString(object, "id"),
        externalId: try requireString(object, "externalId"),
        userName: try requireString(object, "userName"),
        displayName: try requireString(object, "displayName"),
        nickName: try optionalString(object, "nickName"),
        profileUrl: try optionalString(object, "profileUrl"),
        title: try optionalString(object, "title"),
        userType: try optionalString(object, "userType"),
        preferredLanguage: try optionalString(object, "preferredLanguage"),
        locale: try requireString(object, "locale"),
        timezone: try optionalString(object, "timezone"),
        active: try requireBool(object, "active"),
        names: try decodeName(requireObject(object, "names")),
        photos: try requireArray(object, "photos").map { item in
            guard let record = item as? [String: Any] else { throw InvalidProfile() }
            return try decodePhoto(record)
        },
        phoneNumbers: try requireObjects(object, "phoneNumbers"),
        addresses: try requireObjects(object, "addresses"),
        emails: try requireArray(object, "emails").map { item in
            guard let record = item as? [String: Any] else { throw InvalidProfile() }
            return try decodeEmail(record)
        },
        verifications: try requireArray(object, "verifications").map { item in
            guard let record = item as? [String: Any] else { throw InvalidProfile() }
            return try decodeVerification(record)
        },
        provider: try requireString(object, "provider"),
        createdAt: try requireString(object, "createdAt"),
        updatedAt: try requireString(object, "updatedAt"),
        environmentId: try requireString(object, "environmentId")
    )
}

private func decodeName(_ object: [String: Any]) throws -> UserName {
    UserName(
        id: try requireString(object, "id"),
        formatted: try optionalString(object, "formatted"),
        familyName: try requireString(object, "familyName"),
        givenName: try requireString(object, "givenName"),
        middleName: try optionalString(object, "middleName"),
        honorificPrefix: try optionalString(object, "honorificPrefix"),
        honorificSuffix: try optionalString(object, "honorificSuffix")
    )
}

private func decodePhoto(_ object: [String: Any]) throws -> UserPhoto {
    UserPhoto(
        id: try requireString(object, "id"),
        value: try requireString(object, "value"),
        type: try optionalString(object, "type")
    )
}

private func decodeEmail(_ object: [String: Any]) throws -> UserEmail {
    UserEmail(
        id: try requireString(object, "id"),
        value: try requireString(object, "value"),
        type: try optionalString(object, "type")
    )
}

private func decodeVerification(_ object: [String: Any]) throws -> UserVerification {
    UserVerification(
        id: try requireString(object, "id"),
        email: try requireString(object, "email"),
        verified: try requireBool(object, "verified"),
        createdAt: try requireString(object, "createdAt"),
        updatedAt: try requireString(object, "updatedAt")
    )
}

private func requireObject(_ object: [String: Any], _ key: String) throws -> [String: Any] {
    guard let value = object[key], !(value is NSNull), let record = value as? [String: Any] else {
        throw InvalidProfile()
    }
    return record
}

private func requireArray(_ object: [String: Any], _ key: String) throws -> [Any] {
    guard let value = object[key], let array = value as? [Any] else {
        throw InvalidProfile()
    }
    return array
}

private func requireObjects(_ object: [String: Any], _ key: String) throws -> [[String: JsonValue]] {
    try requireArray(object, key).map { item in
        guard let record = item as? [String: Any] else { throw InvalidProfile() }
        var fields: [String: JsonValue] = [:]
        for (field, fieldValue) in record {
            fields[field] = try jsonValue(from: fieldValue)
        }
        return fields
    }
}

private func requireString(_ object: [String: Any], _ key: String) throws -> String {
    guard let value = object[key], !(value is NSNull), let string = value as? String else {
        throw InvalidProfile()
    }
    return string
}

private func optionalString(_ object: [String: Any], _ key: String) throws -> String? {
    guard let value = object[key] else { return nil }
    if value is NSNull { return nil }
    guard let string = value as? String else { throw InvalidProfile() }
    return string
}

private func requireBool(_ object: [String: Any], _ key: String) throws -> Bool {
    guard let value = object[key], isJSONBool(value), let bool = value as? Bool else {
        throw InvalidProfile()
    }
    return bool
}

private func requireInt(_ object: [String: Any], _ key: String) throws -> Int {
    guard let value = object[key], !(value is NSNull), !isJSONBool(value), let number = value as? NSNumber else {
        throw InvalidProfile()
    }
    let double = number.doubleValue
    guard double.isFinite, double.rounded() == double, double >= Double(Int.min), double <= Double(Int.max) else {
        throw InvalidProfile()
    }
    return Int(double)
}

private func isJSONBool(_ value: Any) -> Bool {
    CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
}

private func jsonValue(from value: Any) throws -> JsonValue {
    if value is NSNull {
        return .null
    }
    if isJSONBool(value), let bool = value as? Bool {
        return .bool(bool)
    }
    if let string = value as? String {
        return .string(string)
    }
    if let number = value as? NSNumber {
        return .number(number.doubleValue)
    }
    if let array = value as? [Any] {
        return .array(try array.map { try jsonValue(from: $0) })
    }
    if let object = value as? [String: Any] {
        var fields: [String: JsonValue] = [:]
        for (key, item) in object {
            fields[key] = try jsonValue(from: item)
        }
        return .object(fields)
    }
    throw InvalidProfile()
}
