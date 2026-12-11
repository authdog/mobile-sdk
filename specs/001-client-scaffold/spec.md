# Feature Specification: Client Scaffold

**Feature Branch**: `001-client-scaffold`

**Created**: 2026-12-10

**Status**: Implemented

**Input**: User description: "Plan initial waves, set up moonrepo, and scaffold Expo, iOS, and Android SDKs."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Add the client (Priority: P1)

An app developer working on Expo, iOS, or Android adds the Authdog
client for that platform and constructs it with the service address.

**Why this priority**: Nothing else can be tried until the package
exists and a client can be constructed.

**Independent Test**: Construct a client with a service address that
ends in a slash and read back the address without the slash, on each
of the three platforms.

**Acceptance Scenarios**:

1. **Given** a service address of `https://api.authdog.com/`, **When**
   the developer constructs the client, **Then** the stored address is
   `https://api.authdog.com` and the timeout is 10 seconds.
2. **Given** an optional API key, **When** the client is constructed,
   **Then** the key is retained and does not appear in the client
   identity string sent as a user-agent.

---

### User Story 2 - Reject a bad address (Priority: P1)

The same developer gets a specific error when the address is blank or
is not an http(s) URL, instead of a later network failure.

**Why this priority**: A bad address is the first mistake a sample makes.

**Independent Test**: Construct with a blank address and with
`api.authdog.com`, and assert the two distinct messages.

**Acceptance Scenarios**:

1. **Given** a blank address, **When** the client is constructed,
   **Then** configuration fails with `base URL is required`.
2. **Given** an address without an http or https scheme, **When** the
   client is constructed, **Then** configuration fails with
   `base URL must be http or https`.

---

### User Story 3 - Run the package tests (Priority: P2)

A maintainer runs one test command per client and sees the constructor
tests pass.

**Why this priority**: The scaffold is only real if each package builds
and tests on its own.

**Independent Test**: Run each client's tests and confirm the
constructor cases pass.

**Acceptance Scenarios**:

1. **Given** the Expo client and the Android client, **When** the
   maintainer runs their test commands, **Then** both pass without a
   phone or a simulator.
2. **Given** the iOS client on a Mac, **When** the maintainer runs its
   test command, **Then** it passes.

### Edge Cases

- An address of only spaces is treated as blank.
- More than one trailing slash is removed.
- A path prefix on the address is preserved (`https://api.authdog.com/edge`
  stays that path, without a trailing slash).

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The workspace MUST offer three clients: one for Expo, one
  for iOS, and one for Android.
- **FR-002**: Each client MUST be constructed with a service address,
  an optional API key, and a timeout that defaults to 10 seconds.
- **FR-003**: Construction MUST remove trailing slashes from the
  service address.
- **FR-004**: Construction MUST fail with `base URL is required` when
  the address is blank, and `base URL must be http or https` otherwise
  when the address is not an http(s) URL.
- **FR-005**: Each client MUST expose an identity string that names
  that client and its version, and that string MUST NOT contain the
  API key.
- **FR-006**: Each client MUST expose a base error, an authentication
  error, and an API error as distinct types.
- **FR-007**: Expo and Android constructor tests MUST pass without a
  device. iOS constructor tests MUST pass on a Mac.

### Key Entities

- **Client**: The object an app holds. Address, optional API key,
  timeout, user-agent.
- **Configuration error**: Failure to construct a client, with one of
  the two required messages.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: On each of the three platforms, a developer constructs a
  valid client in one call.
- **SC-002**: The two invalid-address cases fail with the specified
  messages on all three platforms.
- **SC-003**: Expo tests and Android tests pass without a device. iOS
  tests pass on a Mac. A maintainer reaches that result with one
  command per platform.

## Assumptions

- The first published version of each client is 0.1.0.
- Profile fetch, browser sign-in, and secret storage are later waves.
- Android constructor tests do not need a device. iOS constructor
  tests run on a Mac.
- Android framework APIs wait for the wave that stores session secrets.
