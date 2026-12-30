package com.authdog.sdk

import java.net.URI
import java.net.http.HttpClient
import java.time.Duration

const val SDK_VERSION: String = "0.1.0"
const val USER_AGENT: String = "authdog-android-sdk/$SDK_VERSION"

private const val DEFAULT_TIMEOUT_SECONDS: Long = 10

data class AuthdogClientConfig(
    val baseUrl: String,
    val apiKey: String? = null,
    val timeoutSeconds: Long = DEFAULT_TIMEOUT_SECONDS,
    val sessionStore: SessionStore? = null,
)

class AuthdogClient(config: AuthdogClientConfig) {
    val baseUrl: String = normalizeBaseUrl(config.baseUrl)
    val apiKey: String? = config.apiKey
    val timeoutSeconds: Long = config.timeoutSeconds
    val userAgent: String = USER_AGENT
    val sessionStore: SessionStore? = config.sessionStore
    internal val httpClient: HttpClient = HttpClient.newBuilder()
        .connectTimeout(Duration.ofSeconds(config.timeoutSeconds))
        .followRedirects(HttpClient.Redirect.NEVER)
        .build()
}

fun normalizeBaseUrl(baseUrl: String): String {
    val trimmed = baseUrl.trim().trimEnd('/')
    if (trimmed.isEmpty()) {
        throw InvalidConfigurationError("base URL is required")
    }

    val uri = try {
        URI(trimmed)
    } catch (_: Exception) {
        throw InvalidConfigurationError("base URL must be http or https")
    }

    val scheme = uri.scheme?.lowercase()
    if ((scheme != "http" && scheme != "https") || uri.host.isNullOrEmpty()) {
        throw InvalidConfigurationError("base URL must be http or https")
    }

    return trimmed
}
