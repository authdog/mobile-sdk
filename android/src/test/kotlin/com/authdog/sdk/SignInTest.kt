package com.authdog.sdk

import com.sun.net.httpserver.HttpServer
import java.math.BigInteger
import java.net.InetSocketAddress
import java.net.URI
import java.security.KeyPairGenerator
import java.security.MessageDigest
import java.security.Signature
import java.security.interfaces.RSAPublicKey
import java.util.Base64
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicBoolean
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

class SignInTest {
    @Test
    fun completesAuthorizationCodeWithPkceAndNoClientSecret() {
        withIssuer { issuer, requests, nonce, includeRefresh ->
            var authorize = ""
            val result = await {
                client().signIn(
                    SignInConfig(issuer = "$issuer/", clientId = "mobile-client", redirectUri = REDIRECT),
                ) { authorizeUrl, _ ->
                    authorize = authorizeUrl
                    val query = decodeForm(URI(authorizeUrl).rawQuery ?: "")
                    nonce.set(query["nonce"] ?: "")
                    "$REDIRECT?code=auth-code&state=${query["state"]}"
                }
            }
            val session = (result as SignInResult.Success).session
            assertEquals("mobile-client", jwtAudience(session.accessToken))
            assertEquals("refresh-token-value", session.refreshToken)
            assertEquals(3600, session.expiresIn)
            assertEquals(3, session.idToken.split(".").size)

            val query = decodeForm(URI(authorize).rawQuery ?: "")
            assertEquals("code", query["response_type"])
            assertEquals("S256", query["code_challenge_method"])
            assertEquals("mobile-client", query["client_id"])
            assertEquals(REDIRECT, query["redirect_uri"])
            assertEquals("openid email profile", query["scope"])
            assertTrue(query["nonce"].orEmpty().isNotEmpty())
            assertFalse(authorize.contains("client_secret"))
            assertFalse(authorize.contains("code_verifier"))
            assertEquals("127.0.0.1", URI(authorize).host)

            val token = requests.first { it.path.endsWith("/token") }
            val form = decodeForm(token.body)
            assertEquals("authorization_code", form["grant_type"])
            assertEquals("auth-code", form["code"])
            assertEquals(REDIRECT, form["redirect_uri"])
            assertEquals("mobile-client", form["client_id"])
            assertFalse(form.containsKey("client_secret"))
            assertFalse(token.body.contains("api-key-value"))
            assertEquals(null, token.authorization)
            assertEquals(USER_AGENT, token.userAgent)
            val verifier = form["code_verifier"] ?: ""
            assertTrue(verifier.length in 43..128)
            val digest = MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.UTF_8))
            assertEquals(base64Url(digest), query["code_challenge"])
            assertFalse(token.userAgent!!.contains(verifier))
            assertFalse(token.userAgent.contains("auth-code"))

            val discovery = requests.count { it.path.endsWith("/.well-known/openid-configuration") }
            await {
                client().signIn(
                    SignInConfig(issuer = issuer, clientId = "mobile-client", redirectUri = REDIRECT),
                ) { authorizeUrl, _ ->
                    val next = decodeForm(URI(authorizeUrl).rawQuery ?: "")
                    nonce.set(next["nonce"] ?: "")
                    "$REDIRECT?code=auth-code&state=${next["state"]}"
                }
            }
            val discoveryAfter = requests.count { it.path.endsWith("/.well-known/openid-configuration") }
            assertEquals(1, discovery)
            assertEquals(discovery, discoveryAfter)
            assertTrue(includeRefresh.get())
        }
    }

    @Test
    fun returnsASessionWhenTheTokenResponseHasNoRefreshToken() {
        withIssuer { issuer, _, nonce, includeRefresh ->
            includeRefresh.set(false)
            val result = await {
                client().signIn(
                    SignInConfig(issuer = issuer, clientId = "mobile-client", redirectUri = REDIRECT),
                ) { authorizeUrl, _ ->
                    val query = decodeForm(URI(authorizeUrl).rawQuery ?: "")
                    nonce.set(query["nonce"] ?: "")
                    "$REDIRECT?code=auth-code&state=${query["state"]}"
                }
            }
            val session = (result as SignInResult.Success).session
            assertEquals(null, session.refreshToken)
            assertEquals(null, session.expiresIn)
        }
    }

    @Test
    fun refusesAClientSecretBeforeAnyRequest() {
        withIssuer { issuer, requests, _, _ ->
            val error = assertFailsWith<InvalidConfigurationError> {
                await {
                    client().signIn(
                        SignInConfig(
                            issuer = issuer,
                            clientId = "mobile-client",
                            redirectUri = REDIRECT,
                            clientSecret = "super-secret",
                        ),
                    ) { _, _ -> null }
                }
            }
            assertEquals("client secret is not allowed", error.message)
            assertEquals(0, requests.size)
        }
    }

    @Test
    fun rejectsACallbackStateThatDoesNotMatch() {
        withIssuer { issuer, requests, _, _ ->
            val error = assertFailsWith<AuthenticationError> {
                await {
                    client().signIn(
                        SignInConfig(issuer = issuer, clientId = "mobile-client", redirectUri = REDIRECT),
                    ) { _, _ ->
                        "$REDIRECT?code=auth-code&state=other-state"
                    }
                }
            }
            assertEquals("state mismatch", error.message)
            assertFalse(requests.any { it.path.endsWith("/token") })
        }
    }

    @Test
    fun returnsTheProviderErrorCodeAndKeepsNoTokens() {
        withIssuer { issuer, requests, _, _ ->
            val error = assertFailsWith<AuthenticationError> {
                await {
                    client().signIn(
                        SignInConfig(issuer = issuer, clientId = "mobile-client", redirectUri = REDIRECT),
                    ) { authorizeUrl, _ ->
                        val state = decodeForm(URI(authorizeUrl).rawQuery ?: "")["state"]
                        "$REDIRECT?error=access_denied&state=$state"
                    }
                }
            }
            assertTrue(error.message!!.contains("access_denied"))
            assertFalse(requests.any { it.path.endsWith("/token") })
        }
    }

    @Test
    fun treatsAFailedCodeExchangeAsAnAuthenticationError() {
        withIssuer { issuer, _, _, _ ->
            val error = assertFailsWith<AuthenticationError> {
                await {
                    client().signIn(
                        SignInConfig(issuer = issuer, clientId = "mobile-client", redirectUri = REDIRECT),
                    ) { authorizeUrl, _ ->
                        val state = decodeForm(URI(authorizeUrl).rawQuery ?: "")["state"]
                        "$REDIRECT?code=again&state=$state"
                    }
                }
            }
            assertEquals("invalid_grant", error.message)
        }
    }

    @Test
    fun cancelLeavesNoTokenAndTheNextAttemptUsesANewState() {
        withIssuer { issuer, requests, _, _ ->
            val states = mutableListOf<String>()
            val browser: suspend (String, String) -> String? = { authorizeUrl, _ ->
                states.add(decodeForm(URI(authorizeUrl).rawQuery ?: "")["state"] ?: "")
                null
            }
            val first = await {
                client().signIn(
                    SignInConfig(issuer = issuer, clientId = "mobile-client", redirectUri = REDIRECT),
                    browser,
                )
            }
            val second = await {
                client().signIn(
                    SignInConfig(issuer = issuer, clientId = "mobile-client", redirectUri = REDIRECT),
                    browser,
                )
            }
            assertTrue(first is SignInResult.Cancelled)
            assertTrue(second is SignInResult.Cancelled)
            assertEquals(2, states.size)
            assertTrue(states[0] != states[1])
            assertFalse(requests.any { it.path.endsWith("/token") })
        }
    }
}

private const val REDIRECT = "myapp://callback"

private data class SeenRequest(
    val path: String,
    val body: String,
    val authorization: String?,
    val userAgent: String?,
)

private val signingPair = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair()

private fun client(): AuthdogClient {
    return AuthdogClient(
        AuthdogClientConfig(
            baseUrl = "https://api.authdog.com",
            apiKey = "api-key-value",
            timeoutSeconds = 3,
        ),
    )
}

private fun withIssuer(
    check: (
        String,
        MutableList<SeenRequest>,
        AtomicReference<String>,
        AtomicBoolean,
    ) -> Unit,
) {
    val requests = CopyOnWriteArrayList<SeenRequest>()
    val nonce = AtomicReference("")
    val includeRefresh = AtomicBoolean(true)
    val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
    server.createContext("/") { exchange ->
        try {
            val body = exchange.requestBody.readBytes().toString(Charsets.UTF_8)
            val path = exchange.requestURI.path
            requests.add(
                SeenRequest(
                    path = path,
                    body = body,
                    authorization = exchange.requestHeaders.getFirst("Authorization"),
                    userAgent = exchange.requestHeaders.getFirst("User-Agent"),
                ),
            )
            val port = server.address.port
            val issuer = "http://127.0.0.1:$port/env"
            val (status, response) = when {
                path.endsWith("/.well-known/openid-configuration") -> 200 to """
                    {"issuer":"$issuer","authorization_endpoint":"$issuer/authorize","token_endpoint":"$issuer/token","jwks_uri":"$issuer/jwks"}
                """.trim()
                path.endsWith("/jwks") -> 200 to jwks()
                path.endsWith("/token") -> tokenResponse(body, issuer, nonce.get(), includeRefresh.get())
                else -> 404 to "{}"
            }
            val bytes = response.toByteArray(Charsets.UTF_8)
            exchange.responseHeaders.set("Content-Type", "application/json")
            exchange.sendResponseHeaders(status, bytes.size.toLong())
            exchange.responseBody.use { stream -> stream.write(bytes) }
        } finally {
            exchange.close()
        }
    }
    server.start()
    try {
        val issuer = "http://127.0.0.1:${server.address.port}/env"
        check(issuer, requests, nonce, includeRefresh)
    } finally {
        server.stop(0)
    }
}

private fun tokenResponse(body: String, issuer: String, nonce: String, includeRefresh: Boolean): Pair<Int, String> {
    val form = decodeForm(body)
    if (form["code"] == "again") {
        return 400 to """{"error":"invalid_grant"}"""
    }
    val token = signJwt(
        """{"iss":"$issuer","aud":"mobile-client","nonce":"$nonce","exp":${System.currentTimeMillis() / 1000 + 3600},"sub":"user-1"}""",
    )
    val refresh = if (includeRefresh) ""","refresh_token":"refresh-token-value","expires_in":3600""" else ""
    return 200 to """{"access_token":"$token","id_token":"$token"$refresh}"""
}

private fun jwks(): String {
    val publicKey = signingPair.public as RSAPublicKey
    val n = base64Url(unsigned(publicKey.modulus))
    val e = base64Url(unsigned(publicKey.publicExponent))
    return """{"keys":[{"kty":"RSA","use":"sig","alg":"RS256","kid":"test","n":"$n","e":"$e"}]}"""
}

private fun signJwt(payload: String): String {
    val header = base64Url("""{"alg":"RS256","kid":"test","typ":"JWT"}""".toByteArray(Charsets.US_ASCII))
    val body = base64Url(payload.toByteArray(Charsets.UTF_8))
    val input = "$header.$body"
    val signer = Signature.getInstance("SHA256withRSA")
    signer.initSign(signingPair.private)
    signer.update(input.toByteArray(Charsets.US_ASCII))
    return "$input.${base64Url(signer.sign())}"
}

private fun unsigned(value: BigInteger): ByteArray {
    val bytes = value.toByteArray()
    return if (bytes.isNotEmpty() && bytes[0] == 0.toByte()) bytes.copyOfRange(1, bytes.size) else bytes
}

private fun base64Url(bytes: ByteArray): String {
    return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
}

private fun jwtAudience(token: String): String {
    val payload = token.split(".")[1]
    var text = payload.replace('-', '+').replace('_', '/')
    while (text.length % 4 != 0) text += "="
    val json = String(Base64.getDecoder().decode(text), Charsets.UTF_8)
    val marker = """"aud":""""
    val start = json.indexOf(marker)
    if (start < 0) return ""
    val from = start + marker.length
    return json.substring(from, json.indexOf('"', from))
}

private fun decodeForm(body: String): Map<String, String> {
    if (body.isEmpty()) return emptyMap()
    return body.split("&").associate { pair ->
        val parts = pair.split("=", limit = 2)
        percentDecode(parts[0]) to percentDecode(if (parts.size == 2) parts[1] else "")
    }
}

private fun percentDecode(value: String): String {
    val bytes = mutableListOf<Byte>()
    var index = 0
    while (index < value.length) {
        val char = value[index]
        if (char == '%' && index + 2 < value.length) {
            val code = value.substring(index + 1, index + 3).toIntOrNull(16)
            if (code != null) {
                bytes.add(code.toByte())
                index += 3
                continue
            }
        }
        bytes.add((if (char == '+') ' ' else char).code.toByte())
        index++
    }
    return bytes.toByteArray().toString(Charsets.UTF_8)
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
    if (!latch.await(20, java.util.concurrent.TimeUnit.SECONDS)) {
        error("timed out")
    }
    return result.get().getOrThrow()
}
