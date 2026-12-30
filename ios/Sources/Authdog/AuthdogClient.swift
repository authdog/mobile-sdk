import Foundation

public struct AuthdogClient: Sendable {
    public static let version = "0.1.0"
    public static let userAgent = "authdog-ios-sdk/\(version)"

    public let baseURL: String
    public let apiKey: String?
    public let timeout: TimeInterval
    public let sessionStore: any SessionStore
    let session: URLSession

    public init(
        baseURL: String,
        apiKey: String? = nil,
        timeout: TimeInterval = 10,
        session: URLSession? = nil,
        sessionStore: (any SessionStore)? = nil
    ) throws {
        self.baseURL = try Self.normalizeBaseURL(baseURL)
        self.apiKey = apiKey
        self.timeout = timeout
        self.session = session ?? Self.defaultSession()
        self.sessionStore = sessionStore ?? KeychainSessionStore()
    }

    private static func defaultSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(
            configuration: configuration,
            delegate: RedirectStopper.shared,
            delegateQueue: nil
        )
    }

    static func normalizeBaseURL(_ baseURL: String) throws -> String {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if trimmed.isEmpty {
            throw AuthdogError.invalidConfiguration("base URL is required")
        }

        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty
        else {
            throw AuthdogError.invalidConfiguration("base URL must be http or https")
        }

        return trimmed
    }
}

/// Stops a redirect so the access token is not sent on a second hop.
final class RedirectStopper: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    static let shared = RedirectStopper()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
