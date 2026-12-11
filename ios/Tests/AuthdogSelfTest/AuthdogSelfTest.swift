import Foundation
import Authdog

@main
enum AuthdogSelfTest {
    static func main() {
        var failed = 0

        func check(_ name: String, _ body: () throws -> Void) {
            do {
                try body()
            } catch {
                failed += 1
                fputs("FAIL \(name): \(error)\n", stderr)
            }
        }

        check("trailing slash") {
            let client = try AuthdogClient(
                baseURL: "https://api.authdog.com/",
                apiKey: "super-secret-key"
            )
            try expect(client.baseURL == "https://api.authdog.com", "base URL")
            try expect(client.timeout == 10, "timeout")
            try expect(client.apiKey == "super-secret-key", "api key")
            try expect(AuthdogClient.userAgent == "authdog-ios-sdk/0.1.0", "user agent")
            try expect(!AuthdogClient.userAgent.contains("super-secret-key"), "user agent hides the key")
        }

        check("blank base URL") {
            try expectThrows("base URL is required") {
                _ = try AuthdogClient(baseURL: "  ")
            }
        }

        check("non-http base URL") {
            try expectThrows("base URL must be http or https") {
                _ = try AuthdogClient(baseURL: "api.authdog.com")
            }
        }

        failed += runUserInfoTests()
        failed += runSignInTests()

        if failed != 0 {
            fputs("\(failed) failed\n", stderr)
            exit(1)
        }
    }
}

private func expect(_ condition: Bool, _ name: String) throws {
    if !condition {
        throw AuthdogError.invalidConfiguration(name)
    }
}

private func expectThrows(_ message: String, _ body: () throws -> Void) throws {
    do {
        try body()
        throw AuthdogError.invalidConfiguration("expected throw: \(message)")
    } catch let error as AuthdogError {
        guard error == .invalidConfiguration(message) else {
            throw error
        }
    }
}
