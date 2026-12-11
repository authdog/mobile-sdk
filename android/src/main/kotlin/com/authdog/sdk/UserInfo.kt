package com.authdog.sdk

import java.net.URI
import java.net.http.HttpRequest
import java.net.http.HttpResponse
import java.nio.charset.StandardCharsets
import java.time.Duration
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.coroutines.suspendCoroutine

data class UserInfo(
    val meta: UserInfoMeta,
    val session: UserInfoSession,
    val user: UserInfoUser,
)

data class UserInfoMeta(
    val code: Int,
    val message: String,
)

data class UserInfoSession(
    val remainingSeconds: Int,
)

data class UserName(
    val id: String,
    val formatted: String?,
    val familyName: String,
    val givenName: String,
    val middleName: String?,
    val honorificPrefix: String?,
    val honorificSuffix: String?,
)

data class UserPhoto(
    val id: String,
    val value: String,
    val type: String?,
)

data class UserEmail(
    val id: String,
    val value: String,
    val type: String?,
)

data class UserVerification(
    val id: String,
    val email: String,
    val verified: Boolean,
    val createdAt: String,
    val updatedAt: String,
)

data class UserInfoUser(
    val id: String,
    val externalId: String,
    val userName: String,
    val displayName: String,
    val nickName: String?,
    val profileUrl: String?,
    val title: String?,
    val userType: String?,
    val preferredLanguage: String?,
    val locale: String,
    val timezone: String?,
    val active: Boolean,
    val names: UserName,
    val photos: List<UserPhoto>,
    val phoneNumbers: List<Map<String, Any?>>,
    val addresses: List<Map<String, Any?>>,
    val emails: List<UserEmail>,
    val verifications: List<UserVerification>,
    val provider: String,
    val createdAt: String,
    val updatedAt: String,
    val environmentId: String,
)

private class ProfileShapeException : Exception()

private const val INVALID_PROFILE = "Failed to parse response: invalid profile"

suspend fun AuthdogClient.getUserInfo(accessToken: String): UserInfo =
    suspendCoroutine { continuation ->
        val worker = Thread {
            try {
                continuation.resume(loadUserInfo(accessToken))
            } catch (error: Throwable) {
                continuation.resumeWithException(error)
            }
        }
        worker.isDaemon = true
        worker.name = "authdog-userinfo"
        worker.start()
    }

private fun AuthdogClient.loadUserInfo(accessToken: String): UserInfo {
    val secrets = listOfNotNull(accessToken.takeIf { it.isNotEmpty() }, apiKey?.takeIf { it.isNotEmpty() })
    try {
        val request = HttpRequest.newBuilder()
            .uri(URI.create("$baseUrl/v1/userinfo"))
            .timeout(Duration.ofSeconds(timeoutSeconds))
            .header("Authorization", "Bearer $accessToken")
            .header("Accept", "application/json")
            .header("User-Agent", userAgent)
            .GET()
            .build()
        val response = httpClient.send(request, HttpResponse.BodyHandlers.ofString(StandardCharsets.UTF_8))
        return interpretUserInfo(response.statusCode(), response.body())
    } catch (error: AuthdogError) {
        throw error
    } catch (error: Exception) {
        throw APIError("Request failed: ${redact(error.message ?: "Unknown error", secrets)}")
    }
}

private fun interpretUserInfo(status: Int, body: String): UserInfo {
    if (status == 401) {
        throw AuthenticationError("Unauthorized - invalid or expired token")
    }
    if (status != 200) {
        knownServerError(body)?.let { throw APIError(it) }
        throw APIError("HTTP error $status", status)
    }
    val parsed = try {
        parseJson(body)
    } catch (_: IllegalArgumentException) {
        throw APIError(INVALID_PROFILE)
    }
    return try {
        decodeUserInfo(parsed)
    } catch (_: ProfileShapeException) {
        throw APIError(INVALID_PROFILE)
    }
}

private fun knownServerError(body: String): String? {
    val parsed = try {
        parseJson(body)
    } catch (_: IllegalArgumentException) {
        return null
    }
    val record = parsed as? Map<*, *> ?: return null
    val message = record["error"] as? String ?: return null
    return if (message == "GraphQL query failed" || message == "Failed to fetch user info") message else null
}

private fun redact(message: String, secrets: List<String>): String {
    var result = message
    for (secret in secrets) {
        if (secret.isNotEmpty()) {
            result = result.replace(secret, "[redacted]")
        }
    }
    return result
}

private fun decodeUserInfo(value: Any?): UserInfo {
    val root = value as? Map<*, *> ?: throw ProfileShapeException()
    return UserInfo(
        meta = decodeMeta(requireMap(root, "meta")),
        session = decodeSession(requireMap(root, "session")),
        user = decodeUser(requireMap(root, "user")),
    )
}

private fun decodeMeta(record: Map<*, *>): UserInfoMeta {
    return UserInfoMeta(
        code = requireInt(record, "code"),
        message = requireString(record, "message"),
    )
}

private fun decodeSession(record: Map<*, *>): UserInfoSession {
    return UserInfoSession(remainingSeconds = requireInt(record, "remainingSeconds"))
}

private fun decodeUser(record: Map<*, *>): UserInfoUser {
    return UserInfoUser(
        id = requireString(record, "id"),
        externalId = requireString(record, "externalId"),
        userName = requireString(record, "userName"),
        displayName = requireString(record, "displayName"),
        nickName = optionalString(record, "nickName"),
        profileUrl = optionalString(record, "profileUrl"),
        title = optionalString(record, "title"),
        userType = optionalString(record, "userType"),
        preferredLanguage = optionalString(record, "preferredLanguage"),
        locale = requireString(record, "locale"),
        timezone = optionalString(record, "timezone"),
        active = requireBool(record, "active"),
        names = decodeName(requireMap(record, "names")),
        photos = requireList(record, "photos").map { decodePhoto(it as? Map<*, *> ?: throw ProfileShapeException()) },
        phoneNumbers = requireOpenObjects(record, "phoneNumbers"),
        addresses = requireOpenObjects(record, "addresses"),
        emails = requireList(record, "emails").map { decodeEmail(it as? Map<*, *> ?: throw ProfileShapeException()) },
        verifications = requireList(record, "verifications").map {
            decodeVerification(it as? Map<*, *> ?: throw ProfileShapeException())
        },
        provider = requireString(record, "provider"),
        createdAt = requireString(record, "createdAt"),
        updatedAt = requireString(record, "updatedAt"),
        environmentId = requireString(record, "environmentId"),
    )
}

private fun decodeName(record: Map<*, *>): UserName {
    return UserName(
        id = requireString(record, "id"),
        formatted = optionalString(record, "formatted"),
        familyName = requireString(record, "familyName"),
        givenName = requireString(record, "givenName"),
        middleName = optionalString(record, "middleName"),
        honorificPrefix = optionalString(record, "honorificPrefix"),
        honorificSuffix = optionalString(record, "honorificSuffix"),
    )
}

private fun decodePhoto(record: Map<*, *>): UserPhoto {
    return UserPhoto(
        id = requireString(record, "id"),
        value = requireString(record, "value"),
        type = optionalString(record, "type"),
    )
}

private fun decodeEmail(record: Map<*, *>): UserEmail {
    return UserEmail(
        id = requireString(record, "id"),
        value = requireString(record, "value"),
        type = optionalString(record, "type"),
    )
}

private fun decodeVerification(record: Map<*, *>): UserVerification {
    return UserVerification(
        id = requireString(record, "id"),
        email = requireString(record, "email"),
        verified = requireBool(record, "verified"),
        createdAt = requireString(record, "createdAt"),
        updatedAt = requireString(record, "updatedAt"),
    )
}

private fun requireMap(record: Map<*, *>, key: String): Map<*, *> {
    return record[key] as? Map<*, *> ?: throw ProfileShapeException()
}

private fun requireList(record: Map<*, *>, key: String): List<*> {
    return record[key] as? List<*> ?: throw ProfileShapeException()
}

private fun requireOpenObjects(record: Map<*, *>, key: String): List<Map<String, Any?>> {
    return requireList(record, key).map { item ->
        val map = item as? Map<*, *> ?: throw ProfileShapeException()
        map.entries.associate { (entryKey, entryValue) ->
            val name = entryKey as? String ?: throw ProfileShapeException()
            name to entryValue
        }
    }
}

private fun requireString(record: Map<*, *>, key: String): String {
    return record[key] as? String ?: throw ProfileShapeException()
}

private fun optionalString(record: Map<*, *>, key: String): String? {
    if (!record.containsKey(key) || record[key] == null) {
        return null
    }
    return record[key] as? String ?: throw ProfileShapeException()
}

private fun requireBool(record: Map<*, *>, key: String): Boolean {
    return record[key] as? Boolean ?: throw ProfileShapeException()
}

private fun requireInt(record: Map<*, *>, key: String): Int {
    return when (val value = record[key]) {
        is Int -> value
        is Long -> {
            if (value in Int.MIN_VALUE.toLong()..Int.MAX_VALUE.toLong()) value.toInt() else throw ProfileShapeException()
        }
        is Double -> {
            if (value.isFinite() && value % 1.0 == 0.0 && value >= Int.MIN_VALUE && value <= Int.MAX_VALUE) {
                value.toInt()
            } else {
                throw ProfileShapeException()
            }
        }
        else -> throw ProfileShapeException()
    }
}

internal fun parseJson(text: String): Any? {
    val parser = JsonParser(text)
    val value = parser.parseValue()
    parser.skipWs()
    if (!parser.isDone()) {
        throw IllegalArgumentException("trailing JSON")
    }
    return value
}

private class JsonParser(private val text: String) {
    private var index = 0

    fun isDone(): Boolean = index >= text.length

    fun parseValue(): Any? {
        skipWs()
        if (isDone()) fail("unexpected end")
        return when (text[index]) {
            '{' -> parseObject()
            '[' -> parseArray()
            '"' -> parseString()
            't' -> parseLiteral("true", true)
            'f' -> parseLiteral("false", false)
            'n' -> parseLiteral("null", null)
            else -> parseNumber()
        }
    }

    fun skipWs() {
        while (index < text.length) {
            when (text[index]) {
                ' ', '\n', '\r', '\t' -> index++
                else -> return
            }
        }
    }

    private fun parseObject(): Map<String, Any?> {
        expect('{')
        skipWs()
        val map = linkedMapOf<String, Any?>()
        if (peek() == '}') {
            index++
            return map
        }
        while (true) {
            skipWs()
            if (peek() != '"') fail("expected key")
            val key = parseString()
            skipWs()
            expect(':')
            map[key] = parseValue()
            skipWs()
            when (peek()) {
                ',' -> index++
                '}' -> {
                    index++
                    return map
                }
                else -> fail("expected comma or end of object")
            }
        }
    }

    private fun parseArray(): List<Any?> {
        expect('[')
        skipWs()
        if (peek() == ']') {
            index++
            return emptyList()
        }
        val values = mutableListOf<Any?>()
        while (true) {
            values.add(parseValue())
            skipWs()
            when (peek()) {
                ',' -> index++
                ']' -> {
                    index++
                    return values
                }
                else -> fail("expected comma or end of array")
            }
        }
    }

    private fun parseString(): String {
        expect('"')
        val out = StringBuilder()
        while (index < text.length) {
            val char = text[index++]
            when (char) {
                '"' -> return out.toString()
                '\\' -> {
                    if (index >= text.length) fail("bad escape")
                    when (val escaped = text[index++]) {
                        '"' -> out.append('"')
                        '\\' -> out.append('\\')
                        '/' -> out.append('/')
                        'b' -> out.append('\b')
                        'f' -> out.append('\u000C')
                        'n' -> out.append('\n')
                        'r' -> out.append('\r')
                        't' -> out.append('\t')
                        'u' -> {
                            if (index + 4 > text.length) fail("bad unicode")
                            val hex = text.substring(index, index + 4)
                            index += 4
                            out.append(hex.toInt(16).toChar())
                        }
                        else -> fail("bad escape")
                    }
                }
                else -> {
                    if (char.code < 0x20) fail("control character")
                    out.append(char)
                }
            }
        }
        fail("unterminated string")
    }

    private fun parseLiteral(literal: String, value: Any?): Any? {
        if (!text.startsWith(literal, index)) fail("expected $literal")
        index += literal.length
        return value
    }

    private fun parseNumber(): Any {
        val start = index
        if (peek() == '-') index++
        if (isDone() || !text[index].isDigit()) fail("invalid number")
        if (text[index] == '0') {
            index++
        } else {
            while (index < text.length && text[index].isDigit()) index++
        }
        var floating = false
        if (index < text.length && text[index] == '.') {
            floating = true
            index++
            if (isDone() || !text[index].isDigit()) fail("invalid number")
            while (index < text.length && text[index].isDigit()) index++
        }
        if (index < text.length && (text[index] == 'e' || text[index] == 'E')) {
            floating = true
            index++
            if (index < text.length && (text[index] == '+' || text[index] == '-')) index++
            if (isDone() || !text[index].isDigit()) fail("invalid number")
            while (index < text.length && text[index].isDigit()) index++
        }
        val literal = text.substring(start, index)
        if (!floating) {
            return literal.toLongOrNull() ?: literal.toDouble()
        }
        return literal.toDouble()
    }

    private fun peek(): Char {
        if (isDone()) fail("unexpected end")
        return text[index]
    }

    private fun expect(char: Char) {
        if (isDone() || text[index] != char) fail("expected $char")
        index++
    }

    private fun fail(message: String): Nothing {
        throw IllegalArgumentException(message)
    }
}
