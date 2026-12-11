import Foundation

public struct AuthdogClient: Sendable {
    public static let version = "0.1.0"
    public static let userAgent = "authdog-ios-sdk/\(version)"

    public let baseURL: String
    public let apiKey: String?
    public let timeout: TimeInterval

    public init(baseURL: String, apiKey: String? = nil, timeout: TimeInterval = 10) throws {
        self.baseURL = try Self.normalizeBaseURL(baseURL)
        self.apiKey = apiKey
        self.timeout = timeout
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
