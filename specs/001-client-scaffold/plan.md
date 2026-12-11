# Implementation Plan: Client Scaffold

**Branch**: `001-client-scaffold` | **Date**: 2026-12-10 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/001-client-scaffold/spec.md`

## Summary

Stand up a moon workspace with three client packages that construct an
Authdog client, reject a bad base URL, and test that behavior. No HTTP
call yet. That is wave 002.

## Technical Context

**Language/Version**: TypeScript on Node 24.19.0 (package engines `>=20`); Swift tools 5.9, built with the Command Line Tools Swift 6.3 toolchain; Kotlin 2.1.21 on JDK 21.0.2+13.

**Primary Dependencies**: vitest and TypeScript for Expo. Swift Package Manager with no third-party packages. Gradle 8.12.1 and kotlin-test for Android. Moon 2.6.8 and proto.

**Storage**: N/A

**Testing**: `vitest`, `swift run AuthdogSelfTest`, `gradle test` (JUnit 5).

**Target Platform**: Expo apps (the package itself tests on Node), iOS 15+ / macOS 12+ for the Swift package, Android via a JVM library until wave 004.

**Project Type**: Three libraries in one moon workspace.

**Performance Goals**: Construction is local and finishes in well under a millisecond. No network.

**Constraints**: Moon must not rewrite `package.json` or the npm lockfile. iOS tests do not run on the Ubuntu CI image. Android tests must not need an Android SDK.

**Scale/Scope**: One client type and three error types per platform. No profile fetch.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- Three clients, one contract: the config rules and the two error
  messages match across Expo, iOS, and Android. Pass.
- No invented endpoints: this wave performs no HTTP. Pass.
- Structured errors: base, authentication, and API types exist.
  Configuration uses the two required messages. Pass.
- Test-first coverage: constructor cases are tested. HTTP cases belong
  to wave 002 and are not claimed here. Pass.
- Idiomatic packaging: `@authdog/expo`, root `Package.swift`, Gradle
  project `com.authdog:authdog-android`. Pass.
- SemVer: `0.1.0` on each package. Pass.
- Thin clients: no HTTP stack and no extra frameworks. Pass.
- Secrets: the API key is stored and tested absent from the identity
  string. Nothing is persisted. Pass.

Post-design: same gates. Pass.

## Project Structure

### Documentation (this feature)

```text
specs/001-client-scaffold/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/client.md
└── checklists/requirements.md
```

### Source Code (repository root)

```text
Package.swift
expo/
├── package.json
├── src/
└── tests/
ios/
├── Sources/Authdog/
└── Tests/AuthdogTests/
android/
├── build.gradle.kts
└── src/
.moon/
.prototools
.github/workflows/ci.yml
```

**Structure Decision**: Three moon projects, `expo`, `ios`, and
`android`. There is no root library. The Swift manifest stays at the
repository root so Swift Package Manager can resolve
`github.com/authdog/mobile-sdk`.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| Android is a JVM library, not an Android Gradle library | CI and this machine have no Android SDK, and constructor tests do not need one | An Android library module would not compile here, so the scaffold could not be verified |
| iOS tests are `runInCI: false` | The CI workflow is Ubuntu and has no Xcode | A Linux Swift toolchain would not match the iOS package's platform |
