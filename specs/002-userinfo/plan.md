# Implementation Plan: User Info

**Branch**: `002-userinfo` | **Date**: 2026-12-10 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/002-userinfo/spec.md`

## Summary

Add `getUserInfo(accessToken)` to the three clients. Each call is
`GET {baseUrl}/v1/userinfo` with the access token as the bearer
credential. Map the status codes the core SDKs already map. Tests use a
local stub, not `api.authdog.com`.

## Technical Context

**Language/Version**: TypeScript, Swift 5.9, Kotlin 2.1.21 / JDK 21, as in wave 001.

**Primary Dependencies**: Expo uses global `fetch`. iOS uses `URLSession`. Android uses `java.net.http.HttpClient`. No new packages.

**Storage**: N/A

**Testing**: vitest with a local HTTP stub, Swift tests with a local stub or `URLProtocol`, Kotlin tests with the JDK HTTP server.

**Target Platform**: Same as wave 001. Android stays on the JVM. `HttpClient` is available on JDK 21 and on Android API 34+; the wave-004 Android module can call the same function once minSdk allows it, or desugar it then.

**Project Type**: Library methods on the three existing clients.

**Performance Goals**: One round trip. No client-side retry. Timeout stays 10 seconds.

**Constraints**: Access token wins over the API key. Identity strings from wave 001. Do not log tokens.

**Scale/Scope**: One method and the profile types. No management namespaces.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- Same method, path, headers, and error messages on all three. Pass,
  once the contract tests exist. They are required before the method
  is called done.
- No new resource model: the profile fields match the core payload.
  Pass.
- Error hierarchy and the three stable messages. Pass.
- Test matrix from Principle IV is the task list for this wave. Gate
  stays open until those tests are in the tree.
- Platform HTTP stacks, no Alamofire, Axios, or OkHttp. Pass.
- Tokens stay out of the identity string and out of logs. Pass.

Post-design: the HTTP test gate is the only open item, and it is the
work of `/speckit-tasks`, not a design hole. Pass for planning.

## Project Structure

### Documentation (this feature)

```text
specs/002-userinfo/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
└── contracts/userinfo.md
```

### Source Code (repository root)

```text
expo/src/userinfo.ts
expo/tests/userinfo.test.ts
ios/Sources/Authdog/UserInfo.swift
ios/Tests/AuthdogTests/UserInfoTests.swift
android/src/main/kotlin/com/authdog/sdk/UserInfo.kt
android/src/test/kotlin/com/authdog/sdk/UserInfoTest.kt
```

**Structure Decision**: Add the call beside the existing client types.
Do not introduce a second package.

## Complexity Tracking

No constitution violations.
