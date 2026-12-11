package com.authdog.sdk

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse

class AuthdogClientTest {
    @Test
    fun stripsTrailingSlashAndDefaultsTimeout() {
        val client = AuthdogClient(
            AuthdogClientConfig(
                baseUrl = "https://api.authdog.com/",
                apiKey = "super-secret-key",
            ),
        )

        assertEquals("https://api.authdog.com", client.baseUrl)
        assertEquals(10, client.timeoutSeconds)
        assertEquals("super-secret-key", client.apiKey)
        assertEquals(USER_AGENT, client.userAgent)
        assertFalse(client.userAgent.contains("super-secret-key"))
    }

    @Test
    fun rejectsEmptyBaseUrl() {
        val error = assertFailsWith<InvalidConfigurationError> {
            AuthdogClient(AuthdogClientConfig(baseUrl = "  "))
        }
        assertEquals("base URL is required", error.message)
    }

    @Test
    fun rejectsNonHttpBaseUrl() {
        val error = assertFailsWith<InvalidConfigurationError> {
            AuthdogClient(AuthdogClientConfig(baseUrl = "api.authdog.com"))
        }
        assertEquals("base URL must be http or https", error.message)
    }
}
