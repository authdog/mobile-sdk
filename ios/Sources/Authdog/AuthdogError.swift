public enum AuthdogError: Error, Equatable, Sendable {
    case invalidConfiguration(String)
    case authenticationFailed(String)
    case apiError(String)
}
