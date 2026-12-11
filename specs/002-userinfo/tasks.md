---

description: "Task list for reading the signed-in person's profile"
---

# Tasks: User Info

**Input**: Design documents from `/specs/002-userinfo/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/userinfo.md, quickstart.md

**Tests**: Required by constitution Principle IV, spec FR-006, and plan.md. Each client covers a 200 profile, HTTP 401, both known HTTP 500 bodies, another HTTP status, a transport failure, a body that is not the profile, and an API key that does not replace the access token. iOS runs in `ios/Tests/AuthdogSelfTest/` because that is the executable `moon run ios:test` builds. The plan's `AuthdogTests` directory is not a target.

**Organization**: One phase per user story. US2 and US3 extend the same `getUserInfo` function as US1, so they are implemented after US1. Each story stays independently testable against a local stub.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (e.g., US1, US2, US3)
- Include exact file paths in descriptions

## Path Conventions

- Expo: `expo/src/`, `expo/tests/`
- iOS: `ios/Sources/Authdog/`, `ios/Tests/AuthdogSelfTest/`
- Android: `android/src/main/kotlin/com/authdog/sdk/`, `android/src/test/kotlin/com/authdog/sdk/`

## Phase 1: Setup

**Purpose**: Keep generated output and local secrets out of git

- [x] T001 Add `*.log`, `.env*`, `dist/`, and `DerivedData/` to `.gitignore`

---

## Phase 2: Foundational

**Purpose**: Platform HTTP callers on the existing clients. No new packages.

**⚠️ CRITICAL**: No user story work can begin until this phase is complete

- [x] T002 [P] Store a `URLSession` on the client in `ios/Sources/Authdog/AuthdogClient.swift`, defaulting to an ephemeral session that does not follow redirects
- [x] T003 [P] Store a JDK `HttpClient` on the client in `android/src/main/kotlin/com/authdog/sdk/AuthdogClient.kt`, using the existing timeout and not following redirects

**Checkpoint**: Expo keeps using global `fetch`. iOS and Android own their platform HTTP clients.

---

## Phase 3: User Story 1 - Read the signed-in person (Priority: P1) 🎯 MVP

**Goal**: `getUserInfo(accessToken)` returns the profile and remaining session time from `GET /v1/userinfo`.

**Independent Test**: Point the client at a stub that returns a full success payload and read the display name and the first email.

### Tests for User Story 1

- [x] T004 [P] [US1] Cover the 200 profile, bearer credential, single-slash `/v1/userinfo`, Accept, and user-agent in `expo/tests/userinfo.test.ts`
- [x] T005 [P] [US1] Cover the 200 profile, bearer credential, single-slash `/v1/userinfo`, Accept, and user-agent in `ios/Tests/AuthdogSelfTest/UserInfoTests.swift`
- [x] T006 [P] [US1] Cover the 200 profile, bearer credential, single-slash `/v1/userinfo`, Accept, and user-agent in `android/src/test/kotlin/com/authdog/sdk/UserInfoTest.kt`

### Implementation for User Story 1

- [x] T007 [P] [US1] Decode data-model.md `Profile.meta`, `Profile.session`, `Profile.user`, `User.id`, `User.externalId`, `User.userName`, `User.displayName`, `User.nickName`, `User.profileUrl`, `User.title`, `User.userType`, `User.preferredLanguage`, `User.timezone`, `User.locale`, `User.active`, `User.names`, `User.photos`, `User.emails`, `User.phoneNumbers`, `User.addresses`, `User.verifications`, `User.provider`, `User.createdAt`, `User.updatedAt`, and `User.environmentId` in `expo/src/userinfo.ts`
- [x] T008 [P] [US1] Decode those same data-model.md `Profile` and `User` fields in `ios/Sources/Authdog/UserInfo.swift`
- [x] T009 [P] [US1] Decode those same data-model.md `Profile` and `User` fields in `android/src/main/kotlin/com/authdog/sdk/UserInfo.kt`
- [x] T010 [US1] Send data-model.md `Call.access token` as the bearer on `GET /v1/userinfo` from `AuthdogClient.getUserInfo` in `expo/src/client.ts`, and export the profile types from `expo/src/index.ts`
- [x] T011 [US1] Send data-model.md `Call.access token` as the bearer on `GET /v1/userinfo` from `AuthdogClient.getUserInfo` in `ios/Sources/Authdog/UserInfo.swift`
- [x] T012 [US1] Send data-model.md `Call.access token` as the bearer on `GET /v1/userinfo` from `AuthdogClient.getUserInfo` in `android/src/main/kotlin/com/authdog/sdk/UserInfo.kt`

**Checkpoint**: A stubbed 200 response yields the display name, the first email, and the remaining session time on all three clients.

---

## Phase 4: User Story 2 - Tell auth failures from platform failures (Priority: P1)

**Goal**: Callers branch on error class. Known messages match the core SDKs.

**Independent Test**: Drive an unauthorized response, the two known server failures, another HTTP failure, a dropped connection, and a success body that is not the profile.

### Tests for User Story 2

- [x] T013 [US2] Add the 401, both known 500 bodies, another HTTP status, transport failure, and invalid profile cases to `expo/tests/userinfo.test.ts`
- [x] T014 [US2] Add those same failure cases to `ios/Tests/AuthdogSelfTest/UserInfoTests.swift`
- [x] T015 [US2] Add those same failure cases to `android/src/test/kotlin/com/authdog/sdk/UserInfoTest.kt`

### Implementation for User Story 2

- [x] T016 [US2] Map 401 to `Unauthorized - invalid or expired token`, the two known server bodies to those messages, any other HTTP status to an API error that includes the status code, and transport or invalid JSON to an API error in `expo/src/userinfo.ts`
- [x] T017 [US2] Map those same failures onto `AuthdogError.authenticationFailed` and `AuthdogError.apiError` in `ios/Sources/Authdog/UserInfo.swift`
- [x] T018 [US2] Map those same failures onto `AuthenticationError` and `APIError` in `android/src/main/kotlin/com/authdog/sdk/UserInfo.kt`

**Checkpoint**: The five failure cases and a malformed success body produce the specified error class on all three clients, with no untyped crash.

---

## Phase 5: User Story 3 - Keep the API key off this call (Priority: P2)

**Goal**: A constructor API key never replaces the access token, including when the token is empty.

**Independent Test**: Construct with an API key, request the profile with a different access token, and inspect the bearer credential.

### Tests for User Story 3

- [x] T019 [US3] Assert the bearer is the access token, and that an empty token is still sent, in `expo/tests/userinfo.test.ts`
- [x] T020 [US3] Assert the bearer is the access token, and that an empty token is still sent, in `ios/Tests/AuthdogSelfTest/UserInfoTests.swift`
- [x] T021 [US3] Assert the bearer is the access token, and that an empty token is still sent, in `android/src/test/kotlin/com/authdog/sdk/UserInfoTest.kt`

### Implementation for User Story 3

- [x] T022 [US3] Ignore data-model.md `Call.API key` when building Authorization in `expo/src/userinfo.ts` and `expo/src/client.ts`
- [x] T023 [US3] Ignore data-model.md `Call.API key` when building Authorization in `ios/Sources/Authdog/UserInfo.swift`
- [x] T024 [US3] Ignore data-model.md `Call.API key` when building Authorization in `android/src/main/kotlin/com/authdog/sdk/UserInfo.kt`

**Checkpoint**: The recorded credential is the access token on all three clients. The user-agent contains neither the token nor the API key.

---

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Document the call and run the quickstart

- [x] T025 [P] Mention `getUserInfo` in `README.md`
- [x] T026 [P] Mark wave 002 done in `specs/ROADMAP.md`
- [x] T027 Run `moon run expo:test`, `moon run expo:typecheck`, `moon run ios:test`, and `moon run android:test` from `specs/002-userinfo/quickstart.md`

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: No dependencies
- **Foundational (Phase 2)**: Depends on Setup. Blocks all user stories
- **User Story 1 (Phase 3)**: Depends on Foundational. MVP
- **User Story 2 (Phase 4)**: Depends on User Story 1 because it extends the same `getUserInfo` function and test files
- **User Story 3 (Phase 5)**: Depends on User Story 1 for the same reason. Independent of the failure mapping
- **Polish (Phase 6)**: Depends on the stories being implemented

### User Story Dependencies

- **User Story 1 (P1)**: First network call. No dependency on US2 or US3
- **User Story 2 (P1)**: Same method as US1. Testable with failure stubs once the method exists
- **User Story 3 (P2)**: Same method as US1. Testable by inspecting the bearer header

### Within Each User Story

- Tests are written for that story's cases before the story is called done
- Profile types before the request method
- The request method before the failure mapping that lives in it

### Parallel Opportunities

- T002 and T003 touch different clients
- T004, T005, and T006 touch different test files
- T007, T008, and T009 touch different source files
- T013–T015, T016–T018, and T019–T024 are sequential per file and parallel across the three clients

---

## Parallel Example: User Story 1

```bash
# Three contract tests, one per client:
expo/tests/userinfo.test.ts
ios/Tests/AuthdogSelfTest/UserInfoTests.swift
android/src/test/kotlin/com/authdog/sdk/UserInfoTest.kt

# Three decoders, one per client:
expo/src/userinfo.ts
ios/Sources/Authdog/UserInfo.swift
android/src/main/kotlin/com/authdog/sdk/UserInfo.kt
```

---

## Implementation Strategy

### MVP First (User Story 1 Only)

1. Complete Phase 1 and Phase 2
2. Complete Phase 3
3. Stop and read a display name and email from a local 200 stub

### Incremental Delivery

1. Setup + foundational HTTP clients
2. User Story 1: successful profile read
3. User Story 2: error classes
4. User Story 3: access token wins over the API key
5. Quickstart commands

### Parallel Team Strategy

After Phase 2, one person can take each client through US1, US2, and US3. Do not split a single client's tasks across people: each story edits that client's `getUserInfo`.

---

## Notes

- [P] tasks = different files, no dependencies
- [Story] label maps the task to spec.md
- Do not log the access token or the API key
- No Alamofire, Axios, OkHttp, or other new HTTP package
