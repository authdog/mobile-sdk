<h1 align="center">Authdog Mobile SDK</h1>

<p align="center">
<b>Authdog clients for Expo, iOS, and Android.</b>
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue.svg" /></a>
  <a href="https://github.com/authdog/mobile-sdk/actions/workflows/ci.yml"><img alt="Tests" src="https://img.shields.io/github/actions/workflow/status/authdog/mobile-sdk/ci.yml?branch=main&label=tests" /></a>
</p>

<p align="center">
  <a href="https://authdog.github.io/mobile-sdk/">Docs</a> ·
  <a href="#install">Install</a> ·
  <a href="#features">Features</a> ·
  <a href="#build-from-source">Build from source</a> ·
  <a href="#security">Security</a> ·
  <a href="#license">License</a>
</p>

```ts
import { AuthdogClient } from "@authdog/expo";

const client = new AuthdogClient({
  baseUrl: "https://api.authdog.com",
});
```

## Install

These packages are not on a registry yet. Node 20 or newer is required for the Expo package. iOS 15 or newer, and a JDK 21 for the Android tests.

```json
{
  "dependencies": {
    "@authdog/expo": "file:../mobile-sdk/expo"
  }
}
```

```swift
.package(url: "https://github.com/authdog/mobile-sdk.git", branch: "main")
```

A checkout can use `.package(path: "../mobile-sdk")` instead of the git URL. The Android client is the Gradle project `com.authdog:authdog-android` in `android/`.

```swift
let client = try AuthdogClient(baseURL: "https://api.authdog.com")
```

```kotlin
val client = AuthdogClient(
    AuthdogClientConfig(baseUrl = "https://api.authdog.com")
)
```

## Features

- One client shape on Expo, iOS, and Android: base URL, optional API key, 10 second timeout.
- A trailing slash on the base URL is removed. Anything other than `http` or `https` is rejected.
- `getUserInfo(accessToken)` reads the signed-in person from `GET /v1/userinfo`. The access token is the bearer credential. A constructor API key is not sent on that call.
- `signIn` opens the system browser for an authorization-code sign-in with PKCE S256. Discovery is read from the issuer as given. A client secret is refused. Expo calls optional peer `expo-web-browser`. iOS uses `ASWebAuthenticationSession`. Android takes the browser callback from the app.
- Authentication and API errors are separate types. The user-agent does not carry the API key, the authorization code, or the tokens.

## Build from source

Checkout the repo. Moon is 2.6.8, Node is 24.19.0, npm is 11.17.0, and the Android tests use JDK 21.0.2. iOS tests use `/usr/bin/swift` and do not run in the Ubuntu CI job.

```bash
proto use
moon run expo:test
```

| Task | Description |
| --- | --- |
| `moon run expo:test` | Run the Expo client tests. |
| `moon run expo:typecheck` | Typecheck the Expo client. |
| `moon run ios:test` | Run the Swift package tests. |
| `moon run android:test` | Run the Android client unit tests. |

## Security

This client does not persist tokens. Do not log the API key or an access token.

## License

[MIT](LICENSE)
