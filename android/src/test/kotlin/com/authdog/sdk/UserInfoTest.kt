package com.authdog.sdk

import com.sun.net.httpserver.HttpServer
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicReference
import kotlin.coroutines.Continuation
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.coroutines.startCoroutine
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class UserInfoTest {
    @Test
    fun readsProfileAndSendsTheAccessToken() {
        withUserInfo(200, PROFILE) { baseUrl, seen ->
            val client = client("$baseUrl/")
            val profile = await { client.getUserInfo("access-token-value") }

            assertEquals("Ada Lovelace", profile.user.displayName)
            assertEquals("ada@example.com", profile.user.emails.first().value)
            assertEquals(3600, profile.session.remainingSeconds)
            assertEquals("Ada", profile.user.names.givenName)
            assertEquals("Lovelace", profile.user.names.familyName)
            assertEquals(null, profile.user.nickName)
            assertEquals("+15555550100", profile.user.phoneNumbers.first()["value"])
            assertEquals(200, profile.meta.code)
            assertEquals("Success", profile.meta.message)

            val request = seen()
            assertEquals("/v1/userinfo", request.path)
            assertEquals("Bearer access-token-value", request.authorization)
            assertFalse(request.authorization!!.contains("api-key-value"))
            assertEquals("application/json", request.accept)
            assertEquals(USER_AGENT, request.userAgent)
            assertEquals("authdog-android-sdk/0.1.0", request.userAgent)
            assertFalse(request.userAgent!!.contains("api-key-value"))
            assertFalse(request.userAgent!!.contains("access-token-value"))
        }
    }

    @Test
    fun mapsUnauthorizedToAuthenticationError() {
        withUserInfo(401, """{"error":"GraphQL query failed"}""") { baseUrl, _ ->
            val error = assertFailsWith<AuthenticationError> {
                await { client(baseUrl).getUserInfo("access-token-value") }
            }
            assertEquals("Unauthorized - invalid or expired token", error.message)
        }
    }

    @Test
    fun mapsGraphQLFailure() {
        withUserInfo(500, """{"error":"GraphQL query failed"}""") { baseUrl, _ ->
            val error = assertFailsWith<APIError> {
                await { client(baseUrl).getUserInfo("access-token-value") }
            }
            assertEquals("GraphQL query failed", error.message)
        }
    }

    @Test
    fun mapsFetchUserInfoFailure() {
        withUserInfo(500, """{"error":"Failed to fetch user info"}""") { baseUrl, _ ->
            val error = assertFailsWith<APIError> {
                await { client(baseUrl).getUserInfo("access-token-value") }
            }
            assertEquals("Failed to fetch user info", error.message)
        }
    }

    @Test
    fun includesStatusCodeForAnotherHttpFailure() {
        withUserInfo(404, """{"error":"missing"}""") { baseUrl, _ ->
            val error = assertFailsWith<APIError> {
                await { client(baseUrl).getUserInfo("access-token-value") }
            }
            assertEquals("HTTP error 404", error.message)
            assertEquals(404, error.statusCode)
        }
    }

    @Test
    fun reportsDroppedConnectionAsApiError() {
        val socket = ServerSocket(0)
        val port = socket.localPort
        socket.close()
        val client = AuthdogClient(
            AuthdogClientConfig(baseUrl = "http://127.0.0.1:$port", timeoutSeconds = 2),
        )
        val error = assertFailsWith<APIError> {
            await { client.getUserInfo("access-token-value") }
        }
        assertTrue(error.message!!.startsWith("Request failed:"))
    }

    @Test
    fun rejectsASuccessBodyThatIsNotTheProfile() {
        withUserInfo(200, "not-json") { baseUrl, _ ->
            val error = assertFailsWith<APIError> {
                await { client(baseUrl).getUserInfo("access-token-value") }
            }
            assertEquals("Failed to parse response: invalid profile", error.message)
        }
        withUserInfo(200, """{"ok":true}""") { baseUrl, _ ->
            val error = assertFailsWith<APIError> {
                await { client(baseUrl).getUserInfo("access-token-value") }
            }
            assertEquals("Failed to parse response: invalid profile", error.message)
        }
    }

    @Test
    fun keepsEmptyAccessTokenAheadOfTheApiKey() {
        withUserInfo(401, "{}") { baseUrl, seen ->
            val error = assertFailsWith<AuthenticationError> {
                await { client(baseUrl).getUserInfo("") }
            }
            assertEquals("Unauthorized - invalid or expired token", error.message)
            assertTrue(seen().authorization == "Bearer" || seen().authorization == "Bearer ")
            assertFalse(seen().authorization!!.contains("api-key-value"))
        }
    }
}

private const val PROFILE = """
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

private data class Seen(
    val path: String,
    val authorization: String?,
    val accept: String?,
    val userAgent: String?,
)

private fun client(baseUrl: String): AuthdogClient {
    return AuthdogClient(
        AuthdogClientConfig(
            baseUrl = baseUrl,
            apiKey = "api-key-value",
            timeoutSeconds = 3,
        ),
    )
}

private fun withUserInfo(status: Int, body: String, check: (String, () -> Seen) -> Unit) {
    val seen = AtomicReference<Seen>()
    val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
    server.createContext("/") { exchange ->
        try {
            seen.set(
                Seen(
                    path = exchange.requestURI.rawPath,
                    authorization = exchange.requestHeaders.getFirst("Authorization"),
                    accept = exchange.requestHeaders.getFirst("Accept"),
                    userAgent = exchange.requestHeaders.getFirst("User-Agent"),
                ),
            )
            val bytes = body.trim().toByteArray(Charsets.UTF_8)
            exchange.responseHeaders.set("Content-Type", "application/json")
            exchange.sendResponseHeaders(status, bytes.size.toLong())
            exchange.responseBody.use { stream -> stream.write(bytes) }
        } finally {
            exchange.close()
        }
    }
    server.start()
    try {
        val baseUrl = "http://127.0.0.1:${server.address.port}"
        check(baseUrl) {
            seen.get() ?: error("no request")
        }
    } finally {
        server.stop(0)
    }
}

private fun <T> await(block: suspend () -> T): T {
    val latch = CountDownLatch(1)
    val result = AtomicReference<Result<T>>()
    block.startCoroutine(object : Continuation<T> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(value: Result<T>) {
            result.set(value)
            latch.countDown()
        }
    })
    latch.await()
    return result.get().getOrThrow()
}
