package com.authdog.sdk

import java.net.URI
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.nio.charset.StandardCharsets
import java.security.KeyFactory
import java.security.MessageDigest
import java.security.SecureRandom
import java.security.Signature
import java.security.spec.RSAPublicKeySpec
import java.math.BigInteger
import java.time.Duration
import java.util.Base64
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.coroutines.suspendCoroutine

data class SignInConfig(
    val issuer: String,
    val clientId: String,
    val redirectUri: String,
    val scopes: String = "openid email profile",
    val clientSecret: String? = null,
)

data class SignInSession(
    val accessToken: String,
    val idToken: String,
    val refreshToken: String?,
    val expiresIn: Int?,
)

sealed class SignInResult {
    data class Success(val session: SignInSession) : SignInResult()
    data object Cancelled : SignInResult()
}

private data class Discovery(
    val issuer: String,
    val authorizationEndpoint: String,
    val tokenEndpoint: String,
    val jwksUri: String,
)

private object SignInCache {
    private val documents = mutableMapOf<String, Discovery>()
    private val keySets = mutableMapOf<String, List<Map<String, Any?>>>()

    fun discovery(issuer: String): Discovery? = synchronized(this) { documents[issuer] }

    fun store(discovery: Discovery) {
        synchronized(this) { documents[discovery.issuer] = discovery }
    }

    fun jwks(uri: String): List<Map<String, Any?>>? = synchronized(this) { keySets[uri] }

    fun store(keys: List<Map<String, Any?>>, uri: String) {
        synchronized(this) { keySets[uri] = keys }
    }
}

/**
 * `browser` receives the authorize URL and redirect URI. Return the callback URL, or null when the person cancels.
 */
suspend fun AuthdogClient.signIn(
    config: SignInConfig,
    browser: suspend (String, String) -> String?,
): SignInResult {
    if (config.clientSecret != null) {
        throw InvalidConfigurationError("client secret is not allowed")
    }
    val clientId = required(config.clientId, "client id is required")
    val redirectUri = required(config.redirectUri, "redirect URI is required")
    val issuer = normalizeIssuer(config.issuer)
    val scopes = config.scopes.trim().ifEmpty { "openid email profile" }

    val verifier = randomUrlSafe(32)
    val challenge = sha256Base64Url(verifier)
    val state = randomUrlSafe(32)
    val nonce = randomUrlSafe(32)
    val discovery = loadDiscovery(issuer)
    val authorizeUrl = authorizeUrl(
        endpoint = discovery.authorizationEndpoint,
        clientId = clientId,
        redirectUri = redirectUri,
        scopes = scopes,
        state = state,
        nonce = nonce,
        challenge = challenge,
    )
    val callback = browser(authorizeUrl, redirectUri) ?: return SignInResult.Cancelled
    val params = readCallback(callback, redirectUri)
    if (params["state"] != state) {
        throw AuthenticationError("state mismatch")
    }
    val providerError = params["error"]
    if (!providerError.isNullOrEmpty()) {
        throw AuthenticationError(providerMessage(providerError, params["error_description"]))
    }
    val code = params["code"]
    if (code.isNullOrEmpty()) {
        throw AuthenticationError("invalid callback")
    }
    val token = exchangeCode(
        endpoint = discovery.tokenEndpoint,
        clientId = clientId,
        code = code,
        redirectUri = redirectUri,
        verifier = verifier,
    )
    val keys = loadJwks(discovery.jwksUri)
    verifyIdToken(token.idToken, issuer, clientId, nonce, keys)
    if (!accessTokenAudience(token.accessToken, clientId)) {
        throw AuthenticationError("invalid access token")
    }
    return SignInResult.Success(token)
}

private suspend fun AuthdogClient.loadDiscovery(issuer: String): Discovery {
    SignInCache.discovery(issuer)?.let { return it }
    val (status, text) = send(
        url = "$issuer/.well-known/openid-configuration",
        method = "GET",
        body = null,
        failure = "discovery failed",
    )
    val parsed = jsonObject(text)
    val authorizationEndpoint = parsed?.get("authorization_endpoint") as? String
    val tokenEndpoint = parsed?.get("token_endpoint") as? String
    val jwksUri = parsed?.get("jwks_uri") as? String
    if (
        status != 200 ||
        parsed?.get("issuer") != issuer ||
        authorizationEndpoint == null ||
        tokenEndpoint == null ||
        jwksUri == null ||
        !isHttpUrl(authorizationEndpoint) ||
        !isHttpUrl(tokenEndpoint) ||
        !isHttpUrl(jwksUri)
    ) {
        throw AuthenticationError("discovery failed")
    }
    val discovery = Discovery(issuer, authorizationEndpoint, tokenEndpoint, jwksUri)
    SignInCache.store(discovery)
    return discovery
}

private suspend fun AuthdogClient.loadJwks(jwksUri: String): List<Map<String, Any?>> {
    SignInCache.jwks(jwksUri)?.let { return it }
    val (status, text) = send(jwksUri, "GET", null, "invalid ID token")
    val parsed = jsonObject(text)
    val rawKeys = parsed?.get("keys") as? List<*>
    if (status != 200 || rawKeys == null) {
        throw AuthenticationError("invalid ID token")
    }
    val keys = rawKeys.mapNotNull { entry -> stringKeyMap(entry) }
    SignInCache.store(keys, jwksUri)
    return keys
}

private suspend fun AuthdogClient.exchangeCode(
    endpoint: String,
    clientId: String,
    code: String,
    redirectUri: String,
    verifier: String,
): SignInSession {
    val body = form(
        listOf(
            "grant_type" to "authorization_code",
            "client_id" to clientId,
            "code" to code,
            "redirect_uri" to redirectUri,
            "code_verifier" to verifier,
        ),
    )
    val (status, text) = send(endpoint, "POST", body, "token exchange failed")
    val parsed = jsonObject(text)
    if (status != 200) {
        val error = parsed?.get("error") as? String
        if (error != null && isErrorCode(error)) {
            throw AuthenticationError(error)
        }
        throw AuthenticationError("token exchange failed")
    }
    val accessToken = parsed?.get("access_token") as? String
    val idToken = parsed?.get("id_token") as? String
    if (parsed == null || accessToken == null || idToken == null) {
        throw AuthenticationError("token exchange failed")
    }
    return SignInSession(
        accessToken = accessToken,
        idToken = idToken,
        refreshToken = parsed["refresh_token"] as? String,
        expiresIn = optionalInt(parsed["expires_in"]),
    )
}

internal suspend fun AuthdogClient.discoverTokenEndpoint(issuer: String): String {
    return loadDiscovery(normalizeIssuer(issuer)).tokenEndpoint
}

internal suspend fun AuthdogClient.send(
    url: String,
    method: String,
    body: String?,
    failure: String,
): Pair<Int, String> = suspendCoroutine { continuation ->
    val worker = Thread {
        try {
            continuation.resume(sendBlocking(url, method, body, failure))
        } catch (error: Throwable) {
            continuation.resumeWithException(error)
        }
    }
    worker.isDaemon = true
    worker.name = "authdog-signin"
    worker.start()
}

private fun AuthdogClient.sendBlocking(url: String, method: String, body: String?, failure: String): Pair<Int, String> {
    try {
        val builder = HttpRequest.newBuilder()
            .uri(URI.create(url))
            .timeout(Duration.ofSeconds(timeoutSeconds))
            .header("Accept", "application/json")
            .header("User-Agent", userAgent)
        if (body != null) {
            builder.header("Content-Type", "application/x-www-form-urlencoded")
            builder.POST(HttpRequest.BodyPublishers.ofString(body, StandardCharsets.UTF_8))
        } else {
            builder.GET()
        }
        val response = httpClient.send(builder.build(), HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8))
        return response.statusCode() to response.body()
    } catch (error: AuthdogError) {
        throw error
    } catch (_: Exception) {
        throw AuthenticationError(failure)
    }
}

private fun required(value: String, message: String): String {
    val trimmed = value.trim()
    if (trimmed.isEmpty()) {
        throw InvalidConfigurationError(message)
    }
    return trimmed
}

private fun normalizeIssuer(issuer: String): String {
    val trimmed = issuer.trim().trimEnd('/')
    if (trimmed.isEmpty()) {
        throw InvalidConfigurationError("issuer is required")
    }
    if (!isHttpUrl(trimmed)) {
        throw InvalidConfigurationError("issuer must be http or https")
    }
    return trimmed
}

private fun isHttpUrl(value: String?): Boolean {
    if (value.isNullOrEmpty()) return false
    val uri = try {
        URI(value)
    } catch (_: Exception) {
        return false
    }
    val scheme = uri.scheme?.lowercase()
    return (scheme == "http" || scheme == "https") && !uri.host.isNullOrEmpty()
}

private fun authorizeUrl(
    endpoint: String,
    clientId: String,
    redirectUri: String,
    scopes: String,
    state: String,
    nonce: String,
    challenge: String,
): String {
    val query = form(
        listOf(
            "client_id" to clientId,
            "redirect_uri" to redirectUri,
            "response_type" to "code",
            "scope" to scopes,
            "state" to state,
            "nonce" to nonce,
            "code_challenge" to challenge,
            "code_challenge_method" to "S256",
        ),
    )
    val separator = if (endpoint.contains("?")) "&" else "?"
    return endpoint + separator + query
}

private fun readCallback(callback: String, redirectUri: String): Map<String, String> {
    val returned = try {
        URI(callback)
    } catch (_: Exception) {
        throw AuthenticationError("redirect URI mismatch")
    }
    val expected = try {
        URI(redirectUri)
    } catch (_: Exception) {
        throw AuthenticationError("redirect URI mismatch")
    }
    val returnedPath = returned.path ?: ""
    val expectedPath = expected.path ?: ""
    if (
        !returned.scheme.equals(expected.scheme, ignoreCase = true) ||
        returned.host != expected.host ||
        returnedPath != expectedPath
    ) {
        throw AuthenticationError("redirect URI mismatch")
    }
    return decodeForm(returned.rawQuery ?: "")
}

private fun providerMessage(code: String, description: String?): String {
    if (!isErrorCode(code)) {
        return "invalid callback"
    }
    if (description != null && description.length <= 200 && !description.contains("\n")) {
        return "$code: $description"
    }
    return code
}

private fun isErrorCode(value: String): Boolean {
    return value.isNotEmpty() && value.all { char -> char.isLetterOrDigit() || char == '_' }
}

private fun verifyIdToken(
    token: String,
    issuer: String,
    clientId: String,
    nonce: String,
    keys: List<Map<String, Any?>>,
) {
    val parts = token.split(".")
    if (parts.size != 3) {
        throw AuthenticationError("invalid ID token")
    }
    val header = jsonPart(parts[0])
    val payload = jsonPart(parts[1])
    if (header["alg"] != "RS256") {
        throw AuthenticationError("invalid ID token")
    }
    val jwk = selectKey(keys, header["kid"])
    val modulus = jwk["n"] as? String
    val exponent = jwk["e"] as? String
    if (modulus == null || exponent == null || !verifyRS256(modulus, exponent, "${parts[0]}.${parts[1]}", parts[2])) {
        throw AuthenticationError("invalid ID token")
    }
    val exp = optionalLong(payload["exp"])
    val now = System.currentTimeMillis() / 1000
    val audience = audienceMatches(payload["aud"], clientId)
    if (payload["iss"] != issuer || !audience || payload["nonce"] != nonce || exp == null || exp < now - 60) {
        throw AuthenticationError("invalid ID token")
    }
}

private fun accessTokenAudience(token: String, clientId: String): Boolean {
    val parts = token.split(".")
    if (parts.size != 3) return false
    return try {
        audienceMatches(jsonPart(parts[1])["aud"], clientId)
    } catch (_: Exception) {
        false
    }
}

private fun selectKey(keys: List<Map<String, Any?>>, kid: Any?): Map<String, Any?> {
    val rsa = keys.filter { key ->
        key["kty"] == "RSA" && key["n"] is String && key["e"] is String && (key["alg"] == null || key["alg"] == "RS256")
    }
    val match = if (kid is String) {
        rsa.firstOrNull { it["kid"] == kid }
    } else if (rsa.size == 1) {
        rsa[0]
    } else {
        null
    }
    return match ?: throw AuthenticationError("invalid ID token")
}

private fun audienceMatches(audience: Any?, clientId: String): Boolean {
    if (audience is String) return audience == clientId
    if (audience is List<*>) return audience.any { it == clientId }
    return false
}

private fun verifyRS256(modulus: String, exponent: String, message: String, signature: String): Boolean {
    return try {
        val key = KeyFactory.getInstance("RSA").generatePublic(
            RSAPublicKeySpec(BigInteger(1, base64UrlDecode(modulus)), BigInteger(1, base64UrlDecode(exponent))),
        )
        val verifier = Signature.getInstance("SHA256withRSA")
        verifier.initVerify(key)
        verifier.update(message.toByteArray(StandardCharsets.US_ASCII))
        verifier.verify(base64UrlDecode(signature))
    } catch (_: Exception) {
        false
    }
}

private fun jsonPart(part: String): Map<String, Any?> {
    return jsonObject(base64UrlDecode(part).toString(StandardCharsets.UTF_8))
        ?: throw AuthenticationError("invalid ID token")
}

private fun jsonObject(text: String): Map<String, Any?>? {
    return try {
        stringKeyMap(parseJson(text))
    } catch (_: Exception) {
        null
    }
}

private fun stringKeyMap(value: Any?): Map<String, Any?>? {
    val record = value as? Map<*, *> ?: return null
    return record.entries.associate { (key, entry) -> key.toString() to entry }
}

private fun optionalInt(value: Any?): Int? {
    val long = optionalLong(value) ?: return null
    if (long < Int.MIN_VALUE || long > Int.MAX_VALUE) return null
    return long.toInt()
}

private fun optionalLong(value: Any?): Long? {
    return when (value) {
        is Long -> value
        is Int -> value.toLong()
        is Double -> if (value.isFinite() && value % 1.0 == 0.0) value.toLong() else null
        else -> null
    }
}

private fun form(fields: List<Pair<String, String>>): String {
    return fields.joinToString("&") { (key, value) -> "${percentEncode(key)}=${percentEncode(value)}" }
}

private fun decodeForm(body: String): Map<String, String> {
    if (body.isEmpty()) return emptyMap()
    val params = linkedMapOf<String, String>()
    for (pair in body.split("&")) {
        val parts = pair.split("=", limit = 2)
        val key = percentDecode(parts[0])
        val value = percentDecode(if (parts.size == 2) parts[1] else "")
        params[key] = value
    }
    return params
}

private fun percentEncode(value: String): String {
    val allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    val out = StringBuilder()
    for (byte in value.toByteArray(StandardCharsets.UTF_8)) {
        val code = byte.toInt() and 0xFF
        val char = code.toChar()
        if (allowed.indexOf(char) >= 0) {
            out.append(char)
        } else {
            out.append('%')
            out.append(code.toString(16).uppercase().padStart(2, '0'))
        }
    }
    return out.toString()
}

private fun percentDecode(value: String): String {
    val bytes = mutableListOf<Byte>()
    var index = 0
    while (index < value.length) {
        val char = value[index]
        if (char == '%' && index + 2 < value.length) {
            val hex = value.substring(index + 1, index + 3)
            val code = hex.toIntOrNull(16)
            if (code != null) {
                bytes.add(code.toByte())
                index += 3
                continue
            }
        }
        if (char == '+') {
            bytes.add(' '.code.toByte())
        } else {
            bytes.add(char.code.toByte())
        }
        index++
    }
    return bytes.toByteArray().toString(StandardCharsets.UTF_8)
}

private fun randomUrlSafe(count: Int): String {
    val bytes = ByteArray(count)
    SecureRandom().nextBytes(bytes)
    return base64Url(bytes)
}

private fun sha256Base64Url(value: String): String {
    val digest = MessageDigest.getInstance("SHA-256").digest(value.toByteArray(StandardCharsets.UTF_8))
    return base64Url(digest)
}

private fun base64Url(bytes: ByteArray): String {
    return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
}

private fun base64UrlDecode(value: String): ByteArray {
    var text = value.replace('-', '+').replace('_', '/')
    while (text.length % 4 != 0) {
        text += "="
    }
    return Base64.getDecoder().decode(text)
}
