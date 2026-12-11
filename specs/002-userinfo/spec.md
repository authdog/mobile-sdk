# Feature Specification: User Info

**Feature Branch**: `002-userinfo`

**Created**: 2026-12-10

**Status**: Implemented

**Input**: User description: "Read the signed-in person's Authdog profile from the mobile clients, with the same success and failure behavior as the core SDKs."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Read the signed-in person (Priority: P1)

An app developer who already holds an access token asks the client for
the current person and receives their name, emails, photos, verification
state, provider, and how long the session has left.

**Why this priority**: This is the first network call the mobile clients
share with the rest of Authdog.

**Independent Test**: Point the client at a stub that returns a full
success payload and read the display name and the first email.

**Acceptance Scenarios**:

1. **Given** a client and a stub that returns success with a full
   profile, **When** the developer asks for the person with an access
   token, **Then** the profile and the remaining session time are
   returned and the call carried that token as the bearer credential.
2. **Given** a base address that was stored without a trailing slash,
   **When** the call is made, **Then** the path is `/v1/userinfo` with
   a single slash before `v1`.

---

### User Story 2 - Tell auth failures from platform failures (Priority: P1)

The developer can tell a rejected token from a platform failure and
from a network failure, and can branch without reading the message text.

**Why this priority**: Apps refresh a session, retry, or show an error
based on that distinction.

**Independent Test**: Drive an unauthorized response, the two known
server failures, another HTTP failure, and a dropped connection.

**Acceptance Scenarios**:

1. **Given** an unauthorized response, **When** the profile is
   requested, **Then** the result is an authentication error whose
   message is `Unauthorized - invalid or expired token`.
2. **Given** a server failure whose body says `GraphQL query failed`,
   **When** the profile is requested, **Then** the result is an API
   error with that same message.
3. **Given** a server failure whose body says `Failed to fetch user info`,
   **When** the profile is requested, **Then** the result is an API
   error with that same message.
4. **Given** any other non-success response, **When** the profile is
   requested, **Then** the result is an API error that includes the
   status code.
5. **Given** the connection times out or fails, **When** the profile is
   requested, **Then** the result is an API error, not an untyped crash.

---

### User Story 3 - Keep the API key off this call (Priority: P2)

A client constructed with an API key still sends the access token on
this call.

**Why this priority**: The core SDKs already promise that the access
token wins. A mobile client that shadows it will load the wrong person.

**Independent Test**: Construct with an API key, request the profile
with a different access token, and inspect the credential that was sent.

**Acceptance Scenarios**:

1. **Given** an API key on the client and a different access token on
   the call, **When** the profile is requested, **Then** the bearer
   credential is the access token.

### Edge Cases

- A success body that is not the profile shape fails as an API error,
  not a crash.
- An empty access token is still sent as the bearer credential and
  surfaces as an authentication or API error from the service, not a
  client-side substitution of the API key.
- The identity string on the request matches the client version.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Each client MUST request the current profile with the
  access token as the bearer credential.
- **FR-002**: A success response MUST expose the profile, including
  name, emails, photos, verifications, provider, and environment, plus
  the remaining session time.
- **FR-003**: Unauthorized, the two known server failures, any other
  HTTP failure, and a transport failure MUST map to the error classes
  and messages in the acceptance scenarios.
- **FR-004**: A constructor API key MUST NOT replace the access token
  on this call.
- **FR-005**: The request MUST identify the client with that client's
  identity string and MUST NOT include the token or the API key in
  that string.
- **FR-006**: The three clients MUST pass the same cases in their tests.

### Key Entities

- **Profile**: The signed-in person and the session time remaining.
- **Access token**: The credential for this call. It is an argument,
  not a constructor field.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A developer reads a display name and an email from a
  successful response on all three clients.
- **SC-002**: The five failure cases each produce the specified error
  class on all three clients.
- **SC-003**: In a test that supplies both an API key and an access
  token, the recorded credential is the access token on all three
  clients.

## Assumptions

- The profile shape matches the core Authdog user-info payload.
- No retry loop is added. One attempt, then the error.
- The call does not open a browser and does not store the token.
