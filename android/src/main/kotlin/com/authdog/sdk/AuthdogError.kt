package com.authdog.sdk

open class AuthdogError(message: String) : Exception(message)

class AuthenticationError(message: String) : AuthdogError(message)

class APIError(message: String, val statusCode: Int? = null) : AuthdogError(message)

class InvalidConfigurationError(message: String) : AuthdogError(message)
