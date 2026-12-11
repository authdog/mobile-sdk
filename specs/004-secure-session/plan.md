# Implementation Plan: Secure Session

**Branch**: `004-secure-session` | **Date**: 2026-12-10 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/004-secure-session/spec.md`

## Summary

Persist the sign-in result in the platform secret store, read it back
on launch, refresh only when a refresh token was issued, and delete
the record on sign-out.

## Technical Context

**Language/Version**: Same as wave 001.

**Primary Dependencies**: iOS Keychain (`Security` framework, no wrapper). Android `EncryptedSharedPreferences` or Keystore-backed storage, which requires an Android library module. Expo `expo-secure-store` as a peer. Refresh POST uses the same HTTP stacks as wave 002.

**Storage**: One session record per app installation in the platform secret store.

**Testing**: In-memory store doubles in unit tests, plus one test per platform that the production store is the secure one (Keychain query, Android encrypted prefs, Expo secure store mock that is not AsyncStorage).

**Target Platform**: iOS Keychain, Android API chosen with the library module, Expo SDK 51+.

**Project Type**: A session type and three store adapters.

**Performance Goals**: Read on launch is one local secret-store fetch. Refresh is one token POST.

**Constraints**: Do not log tokens. Do not write UserDefaults, SharedPreferences in the clear, or AsyncStorage. Do not send a client secret on refresh.

**Scale/Scope**: One session per installation. No multi-account switcher.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- Secret store only. Pass by the store interface and the adapters.
- Refresh is conditional. Pass.
- Invalid grant clears the session. Pass.
- Android framework types arrive in this wave, as the constitution
  allows, in an Android library module. The JVM client keeps the
  session logic and stays what CI tests without an SDK. Pass.
- Sign-out deletes the record. Pass.

Post-design: Pass.

## Project Structure

### Documentation (this feature)

```text
specs/004-secure-session/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
└── contracts/session.md
```

### Source Code (repository root)

```text
expo/src/session.ts
ios/Sources/Authdog/Session.swift
android/src/main/kotlin/com/authdog/sdk/Session.kt
android/android/   # Android library module for the Keystore adapter
```

**Structure Decision**: Session rules (save, load, clear, refresh
decision) live in the tested JVM / Swift / TypeScript core. The
Android library module only implements the store. CI continues to run
`android:test` on the JVM. The module is compiled when an Android SDK
is present and is not required for the JVM tests.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| A second Android module | Keystore and encrypted preferences are Android framework APIs | Putting them in the JVM artifact would make every unit test need an Android SDK |
