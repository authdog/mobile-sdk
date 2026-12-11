# Implementation Plan: Hosted Sign-In

**Branch**: `003-hosted-sign-in` | **Date**: 2026-12-10 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/003-hosted-sign-in/spec.md`

## Summary

Add a sign-in method that reads the environment's OpenID discovery
document, opens the system browser with authorization code and PKCE
S256, and exchanges the code. No client secret. No embedded web view.

## Technical Context

**Language/Version**: Same as wave 001.

**Primary Dependencies**: iOS `ASWebAuthenticationSession`. Android Custom Tabs via the AndroidX browser library, added only on the Android module this wave introduces for the browser call. Expo `expo-web-browser` and `expo-auth-session`, as peers. PKCE uses the platform SHA-256.

**Storage**: Verifier, state, and nonce stay in memory for the attempt. Tokens returned to the caller. Wave 004 persists them.

**Testing**: Stub discovery and token endpoints. Browser session is an interface the tests replace with a scripted callback.

**Target Platform**: iOS 15+ (authentication session), Android with Custom Tabs, Expo SDK 51+.

**Project Type**: One sign-in method on each client, plus a small browser port.

**Performance Goals**: One discovery fetch per issuer per process, then one authorize redirect and one token POST.

**Constraints**: Public client. PKCE S256 required. Redirect URI exact match. Do not log the code, verifier, or tokens.

**Scale/Scope**: Authorization code only. No device-code grant. No management API.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- System browser, not a web view. Pass by design.
- Discovery, not a hardcoded authorize path. Pass.
- PKCE S256, no secret. Pass.
- Authentication errors for mismatch and provider errors. Pass.
- AndroidX browser is a UI dependency, not an HTTP stack. The token
  POST still uses the platform HTTP client. Pass.
- Tests must script the callback so CI does not open a browser. That
  is a task requirement, not a design hole.

Post-design: Pass.

## Project Structure

### Documentation (this feature)

```text
specs/003-hosted-sign-in/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
└── contracts/sign-in.md
```

### Source Code (repository root)

```text
expo/src/signIn.ts
ios/Sources/Authdog/SignIn.swift
android/src/main/kotlin/com/authdog/sdk/SignIn.kt
android-app/   # only if Custom Tabs cannot live on the JVM artifact
```

**Structure Decision**: Keep token exchange on the existing clients.
Isolate the browser behind a function tests can replace. Add an
Android library module only for the Custom Tabs call, and keep the
JVM artifact free of Android framework types so `android:test` still
runs without an SDK. If that split is unnecessary because the browser
function is injected, do not add the module in this wave.

## Complexity Tracking

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| Expo gains real peer dependencies | Opening the system browser requires the Expo web browser APIs | Reimplementing the browser session inside the package would duplicate Expo and miss its redirect handling |
