---

description: "Task list for hosted sign-in through the system browser"
---

# Tasks: Hosted Sign-In

**Input**: Design documents from `/specs/003-hosted-sign-in/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/sign-in.md, quickstart.md

**Tests**: Required by constitution Principle IV, spec FR-007, and plan.md. Each client covers a successful authorization-code exchange, a missing refresh token, a client secret, a state mismatch, a provider error, a failed exchange, and cancel followed by a new state. Tests script the browser and never open one. iOS runs in `ios/Tests/AuthdogSelfTest/` because that is the executable `moon run ios:test` builds. Android stays a JVM library: the browser is a callback, so no AndroidX module is added.

**Organization**: One phase per user story. US2 and US3 extend the same `signIn` function as US1, so they are implemented after US1. Each story stays independently testable against a local stub.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (e.g., US1, US2, US3)
- Include exact file paths in descriptions

## Path Conventions

- Expo: `expo/src/`, `expo/tests/`
- iOS: `ios/Sources/Authdog/`, `ios/Tests/AuthdogSelfTest/`
- Android: `android/src/main/kotlin/com/authdog/sdk/`, `android/src/test/kotlin/com/authdog/sdk/`

## Phase 1: Setup

**Purpose**: Point the workspace at this wave and declare the Expo browser peer

- [x] T001 Set `.specify/feature.json` to `specs/003-hosted-sign-in`
- [x] T002 Declare optional peer `expo-web-browser` in `expo/package.json` so `npm ci` still installs without it

---

## Phase 2: Foundational

**Purpose**: PKCE, discovery cache, and a browser callback the tests can replace. No new HTTP package.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

- [x] T003 [P] Add the browser callback, PKCE S256 helpers, and the process-wide discovery cache in `expo/src/signIn.ts`
- [x] T004 [P] Add the browser callback, PKCE S256 helpers, and the process-wide discovery cache in `ios/Sources/Authdog/SignIn.swift`
- [x] T005 [P] Add the browser callback, PKCE S256 helpers, and the process-wide discovery cache in `android/src/main/kotlin/com/authdog/sdk/SignIn.kt`

**Checkpoint**: Each client can build an authorize URL and cache one discovery document per issuer. The browser is injected in tests.

---

## Phase 3: User Story 1 - Sign in through the system browser (Priority: P1) 🎯 MVP

**Goal**: `signIn` returns an access token and an ID token from the issuer after a scripted browser callback.

**Independent Test**: Point the client at a stub issuer, return a code from the browser callback, and read an access token whose audience is the client id.

### Tests for User Story 1

- [x] T006 [P] [US1] Cover the code exchange, PKCE S256, exact redirect, no client secret, access-token audience, refresh token, and one discovery fetch per issuer in `expo/tests/signIn.test.ts`
- [x] T007 [P] [US1] Cover those same success checks in `ios/Tests/AuthdogSelfTest/SignInTests.swift`
- [x] T008 [P] [US1] Cover those same success checks in `android/src/test/kotlin/com/authdog/sdk/SignInTest.kt`

### Implementation for User Story 1

- [x] T009 [P] [US1] Implement the code flow in `expo/src/signIn.ts` for data-model.md `Sign-in configuration.issuer`, `Sign-in configuration.client id`, `Sign-in configuration.redirect URI`, `Sign-in configuration.scopes`, `Attempt.state`, `Attempt.nonce`, `Attempt.code verifier`, `Attempt.code challenge`, `Result.access token`, `Result.ID token`, `Result.refresh token`, `Result.expires in`, and `Callback.code`, and export it from `expo/src/client.ts` and `expo/src/index.ts`
- [x] T010 [P] [US1] Implement that same code flow in `ios/Sources/Authdog/SignIn.swift`, using `ASWebAuthenticationSession` when no browser callback is passed
- [x] T011 [P] [US1] Implement that same code flow in `android/src/main/kotlin/com/authdog/sdk/SignIn.kt`, with the browser callback required so the artifact stays on the JVM

**Checkpoint**: A stubbed code callback yields an access token, an ID token, and a refresh token only when the token response includes one.

---

## Phase 4: User Story 2 - Refuse a secret and a tampered return (Priority: P1)

**Goal**: A client secret never starts sign-in. A mismatched state, a provider error, or a failed exchange yields an authentication error and no tokens.

**Independent Test**: Pass a client secret and assert no request. Deliver a foreign state, `access_denied`, and `invalid_grant`.

### Tests for User Story 2

- [x] T012 [P] [US2] Cover the client secret, state mismatch, provider `error`, and `invalid_grant` exchange in `expo/tests/signIn.test.ts`
- [x] T013 [P] [US2] Cover those same refusal cases in `ios/Tests/AuthdogSelfTest/SignInTests.swift`
- [x] T014 [P] [US2] Cover those same refusal cases in `android/src/test/kotlin/com/authdog/sdk/SignInTest.kt`

### Implementation for User Story 2

- [x] T015 [P] [US2] Refuse data-model.md `Sign-in configuration.client secret` before any request, and map data-model.md `Callback.state`, `Callback.error`, and `Result.error` to an authentication error with no tokens in `expo/src/signIn.ts`
- [x] T016 [P] [US2] Apply that same refusal in `ios/Sources/Authdog/SignIn.swift` as `invalidConfiguration` or `authenticationFailed`
- [x] T017 [P] [US2] Apply that same refusal in `android/src/main/kotlin/com/authdog/sdk/SignIn.kt` as `InvalidConfigurationError` or `AuthenticationError`

**Checkpoint**: A secret, a bad state, a provider error, and a failed exchange produce no session on all three clients.

---

## Phase 5: User Story 3 - Cancel and resume (Priority: P2)

**Goal**: Closing the browser leaves no session. The next attempt uses a new state.

**Independent Test**: Return null from the browser twice and compare the state values. No token request is made.

### Tests for User Story 3

- [x] T018 [P] [US3] Cover cancel and a new state on the next attempt in `expo/tests/signIn.test.ts`
- [x] T019 [P] [US3] Cover cancel and a new state on the next attempt in `ios/Tests/AuthdogSelfTest/SignInTests.swift`
- [x] T020 [P] [US3] Cover cancel and a new state on the next attempt in `android/src/test/kotlin/com/authdog/sdk/SignInTest.kt`

### Implementation for User Story 3

- [x] T021 [P] [US3] Return a cancelled result, keep data-model.md `Attempt.state` in memory, and mint a new state on the next call in `expo/src/signIn.ts`
- [x] T022 [P] [US3] Return `SignInResult.cancelled` and mint a new state on the next call in `ios/Sources/Authdog/SignIn.swift`
- [x] T023 [P] [US3] Return `SignInResult.Cancelled` and mint a new state on the next call in `android/src/main/kotlin/com/authdog/sdk/SignIn.kt`

**Checkpoint**: Two cancels produce no token request and two different state values.

---

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Document sign-in and run the quickstart

- [x] T024 [P] Mention hosted sign-in in `README.md`
- [x] T025 [P] Mark wave 003 done in `specs/ROADMAP.md` and set the spec status in `specs/003-hosted-sign-in/spec.md`
- [x] T026 Run `moon run expo:test`, `moon run expo:typecheck`, `moon run ios:test`, and `moon run android:test` from `specs/003-hosted-sign-in/quickstart.md`

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies
- **Foundational (Phase 2)**: Depends on Setup. Blocks all user stories
- **User Story 1 (Phase 3)**: Depends on Foundational. MVP
- **User Story 2 (Phase 4)**: Depends on User Story 1 because it extends the same `signIn` function and test files
- **User Story 3 (Phase 5)**: Depends on User Story 1 for the same reason. Independent of the refusal mapping
- **Polish (Phase 6)**: Depends on the stories being implemented

### User Story Dependencies

- **User Story 1 (P1)**: First browser flow. No dependency on US2 or US3
- **User Story 2 (P1)**: Same method as US1. Testable with a secret and bad callbacks once the method exists
- **User Story 3 (P2)**: Same method as US1. Testable by a browser callback that returns null

### Within Each User Story

- Tests are written for that story's cases before the story is called done
- PKCE and discovery before the token exchange
- The success path before the refusal and cancel paths that live in the same function

### Parallel Opportunities

- T003, T004, and T005 touch different clients
- T006, T007, and T008 touch different test files
- T009, T010, and T011 touch different source files
- T012–T023 are sequential per file and parallel across the three clients

---

## Parallel Example: User Story 1

```bash
# Three contract tests, one per client:
expo/tests/signIn.test.ts
ios/Tests/AuthdogSelfTest/SignInTests.swift
android/src/test/kotlin/com/authdog/sdk/SignInTest.kt

# Three sign-in flows, one per client:
expo/src/signIn.ts
ios/Sources/Authdog/SignIn.swift
android/src/main/kotlin/com/authdog/sdk/SignIn.kt
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1 and Phase 2
2. Complete Phase 3
3. Stop and read an access token whose audience is the client id from a local stub

### Incremental Delivery

1. Setup + browser port, PKCE, and discovery cache
2. User Story 1: successful code exchange
3. User Story 2: secret, state, provider error, failed exchange
4. User Story 3: cancel and a new state
5. Quickstart commands

### Parallel Team Strategy

After Phase 2, one person can take each client through US1, US2, and US3. Do not split a single client's tasks across people: each story edits that client's `signIn`.

---

## Notes

- [P] tasks = different files, no dependencies
- [Story] label maps the task to spec.md
- Do not log the code, the verifier, or the tokens
- No Alamofire, Axios, OkHttp, or other new HTTP package
- Do not add an Android library module; the browser stays a callback
