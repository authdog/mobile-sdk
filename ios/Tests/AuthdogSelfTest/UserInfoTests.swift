import Foundation
import Authdog

private let profileJSON = """
{
  "meta": {"code": 200, "message": "Success"},
  "session": {"remainingSeconds": 3600},
  "user": {
    "id": "user-1",
    "externalId": "google-oauth20:1",
    "userName": "ada",
    "displayName": "Ada Lovelace",
    "nickName": null,
    "profileUrl": null,
    "title": null,
    "userType": null,
    "preferredLanguage": null,
    "locale": "en",
    "timezone": null,
    "active": true,
    "names": {
      "id": "name-1",
      "formatted": null,
      "familyName": "Lovelace",
      "givenName": "Ada",
      "middleName": null,
      "honorificPrefix": null,
      "honorificSuffix": null
    },
    "photos": [{"id": "photo-1", "value": "https://example.com/a.jpg", "type": "photo"}],
    "phoneNumbers": [{"id": "phone-1", "value": "+15555550100", "type": "mobile"}],
    "addresses": [{"locality": "London"}],
    "emails": [{"id": "email-1", "value": "ada@example.com", "type": "work"}],
    "verifications": [{
      "id": "ver-1",
      "email": "ada@example.com",
      "verified": true,
      "createdAt": "2024-01-01T00:00:00.000Z",
      "updatedAt": "2024-01-02T00:00:00.000Z"
    }],
    "provider": "google-oauth20",
    "createdAt": "2023-04-01T20:27:30.924Z",
    "updatedAt": "2025-10-05T10:12:33.000Z",
    "environmentId": "env-1"
  }
}
"""

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

private final class ResultBox: @unchecked Sendable {
    var result: Result<Void, Error>?
}

func runUserInfoTests() -> Int {
    var failed = 0

    func check(_ name: String, _ body: @escaping () async throws -> Void) {
        do {
            try sync(body)
        } catch {
            failed += 1
            fputs("FAIL \(name): \(error)\n", stderr)
        }
    }

    check("profile") {
        let captured = CapturedRequest()
        UserInfoURLProtocol.handler = { request in
            captured.request = request
            return try http(request, status: 200, body: profileJSON)
        }
        let profile = try await makeClient().getUserInfo(accessToken: "access-token-value")
        try expect(profile.user.displayName == "Ada Lovelace", "display name")
        try expect(profile.user.emails.first?.value == "ada@example.com", "email")
        try expect(profile.session.remainingSeconds == 3600, "session")
        try expect(profile.user.names.givenName == "Ada", "given name")
        try expect(profile.user.names.familyName == "Lovelace", "family name")
        try expect(profile.user.nickName == nil, "nickname")
        if case let .string(phone) = profile.user.phoneNumbers.first?["value"] {
            try expect(phone == "+15555550100", "phone")
        } else {
            throw CheckFailure("phone missing")
        }
        let request = try captured.require()
        try expect(request.url?.path == "/v1/userinfo", "path \(request.url?.path ?? "nil")")
        try expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer access-token-value", "authorization")
        try expect(request.value(forHTTPHeaderField: "Accept") == "application/json", "accept")
        try expect(request.value(forHTTPHeaderField: "User-Agent") == AuthdogClient.userAgent, "user agent")
        try expect(AuthdogClient.userAgent == "authdog-ios-sdk/0.1.0", "version")
        try expect(request.value(forHTTPHeaderField: "User-Agent")?.contains("api-key-value") != true, "user agent key")
        try expect(request.value(forHTTPHeaderField: "User-Agent")?.contains("access-token-value") != true, "user agent token")
        try expect(request.value(forHTTPHeaderField: "Authorization")?.contains("api-key-value") != true, "authorization key")
    }

    check("unauthorized") {
        UserInfoURLProtocol.handler = { request in
            try http(request, status: 401, body: #"{"error":"GraphQL query failed"}"#)
        }
        try await expectAuth("Unauthorized - invalid or expired token") {
            _ = try await makeClient().getUserInfo(accessToken: "access-token-value")
        }
    }

    check("graphql failure") {
        UserInfoURLProtocol.handler = { request in
            try http(request, status: 500, body: #"{"error":"GraphQL query failed"}"#)
        }
        try await expectAPI("GraphQL query failed") {
            _ = try await makeClient().getUserInfo(accessToken: "access-token-value")
        }
    }

    check("fetch user info failure") {
        UserInfoURLProtocol.handler = { request in
            try http(request, status: 500, body: #"{"error":"Failed to fetch user info"}"#)
        }
        try await expectAPI("Failed to fetch user info") {
            _ = try await makeClient().getUserInfo(accessToken: "access-token-value")
        }
    }

    check("other http status") {
        UserInfoURLProtocol.handler = { request in
            try http(request, status: 404, body: #"{"error":"missing"}"#)
        }
        try await expectAPI("HTTP error 404") {
            _ = try await makeClient().getUserInfo(accessToken: "access-token-value")
        }
    }

    check("transport failure") {
        UserInfoURLProtocol.handler = { _ in
            throw URLError(.cannotConnectToHost)
        }
        do {
            _ = try await makeClient().getUserInfo(accessToken: "access-token-value")
            throw CheckFailure("expected an API error")
        } catch let error as AuthdogError {
            guard case let .apiError(message) = error, message.hasPrefix("Request failed:") else {
                throw CheckFailure("got \(error)")
            }
        }
    }

    check("malformed profile") {
        UserInfoURLProtocol.handler = { request in
            try http(request, status: 200, body: "not-json")
        }
        try await expectAPI("Failed to parse response: invalid profile") {
            _ = try await makeClient().getUserInfo(accessToken: "access-token-value")
        }
    }

    check("wrong profile shape") {
        UserInfoURLProtocol.handler = { request in
            try http(request, status: 200, body: #"{"ok":true}"#)
        }
        try await expectAPI("Failed to parse response: invalid profile") {
            _ = try await makeClient().getUserInfo(accessToken: "access-token-value")
        }
    }

    check("empty access token") {
        let captured = CapturedRequest()
        UserInfoURLProtocol.handler = { request in
            captured.request = request
            return try http(request, status: 401, body: "{}")
        }
        try await expectAuth("Unauthorized - invalid or expired token") {
            _ = try await makeClient().getUserInfo(accessToken: "")
        }
        let authorization = try captured.require().value(forHTTPHeaderField: "Authorization")
        try expect(
            authorization == "Bearer" || authorization == "Bearer ",
            "authorization \(authorization ?? "nil")"
        )
        try expect(authorization?.contains("api-key-value") != true, "api key leaked")
    }

    return failed
}

private func sync(_ body: @escaping () async throws -> Void) throws {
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
    if semaphore.wait(timeout: .now() + 15) == .timedOut {
        throw CheckFailure("timed out")
    }
    try box.result?.get()
}

private func makeClient() throws -> AuthdogClient {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [UserInfoURLProtocol.self]
    let session = URLSession(configuration: configuration)
    return try AuthdogClient(
        baseURL: "http://127.0.0.1:9/",
        apiKey: "api-key-value",
        session: session
    )
}

private func http(_ request: URLRequest, status: Int, body: String) throws -> (HTTPURLResponse, Data) {
    guard let url = request.url else {
        throw URLError(.badURL)
    }
    guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil) else {
        throw URLError(.badServerResponse)
    }
    return (response, Data(body.utf8))
}

private func expect(_ condition: Bool, _ name: String) throws {
    if !condition {
        throw CheckFailure(name)
    }
}

private func expectAuth(_ message: String, _ body: () async throws -> Void) async throws {
    do {
        try await body()
        throw CheckFailure("expected authentication error")
    } catch let error as AuthdogError {
        guard error == .authenticationFailed(message) else {
            throw CheckFailure("got \(error)")
        }
    }
}

private func expectAPI(_ message: String, _ body: () async throws -> Void) async throws {
    do {
        try await body()
        throw CheckFailure("expected API error")
    } catch let error as AuthdogError {
        guard case let .apiError(actual) = error, actual == message else {
            throw CheckFailure("got \(error)")
        }
    }
}

private final class CapturedRequest: @unchecked Sendable {
    var request: URLRequest?
    func require() throws -> URLRequest {
        guard let request else { throw CheckFailure("no request") }
        return request
    }
}

private final class UserInfoURLProtocol: URLProtocol, @unchecked Sendable {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
