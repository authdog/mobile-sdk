# Feature Specification: Secure Session

**Feature Branch**: `004-secure-session`

**Created**: 2026-12-10

**Status**: Draft

**Input**: User description: "Keep the mobile session in the platform secret store, restore it when the app opens, refresh it when a refresh token exists, and remove it on sign-out."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Stay signed in (Priority: P1)

A person who signed in opens the app later and is still signed in,
without another visit to the browser, for as long as the stored
session is valid.

**Why this priority**: A sign-in that disappears when the app closes
is not a mobile session.

**Independent Test**: Save a session, create a new client with the
same store, and read the access token back.

**Acceptance Scenarios**:

1. **Given** a successful sign-in, **When** the app writes the session
   and a new client reads it, **Then** the access token matches and
   the value is not in a plain-text preferences store.
2. **Given** no stored session, **When** the app asks who is signed
   in, **Then** the answer is that nobody is.

---

### User Story 2 - Sign out (Priority: P1)

The person signs out and a later read finds no session. A copy of the
token is not left behind.

**Why this priority**: Sign-out that leaves a token in storage is still
signed in.

**Independent Test**: Save a session, sign out, read again.

**Acceptance Scenarios**:

1. **Given** a stored session, **When** the person signs out, **Then**
   a following read returns no session.

---

### User Story 3 - Refresh only when a refresh token exists (Priority: P2)

When the service issued a refresh token, the app can ask for a new
access token without the browser. When it did not, the app does not
invent one and the person signs in again.

**Why this priority**: Some Authdog flows issue no refresh token. The
client must not assume one.

**Independent Test**: One session with a refresh token and one without.
Refresh the first and assert a new access token. Refresh the second and
assert an authentication error that leaves the stored access token
unchanged.

**Acceptance Scenarios**:

1. **Given** a stored refresh token and a stub that returns a new
   access token, **When** the app refreshes, **Then** the stored
   access token is the new one.
2. **Given** no refresh token, **When** the app refreshes, **Then**
   the result is an authentication error and the stored access token
   is unchanged.

### Edge Cases

- A failed refresh because the refresh token was revoked clears nothing
  unless the service says the grant is invalid. An invalid grant clears
  the session.
- Two clients must not write the session to two different stores for
  the same app installation.
- Tokens do not appear in logs while they are saved or read.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The session MUST be stored in the platform secret store.
- **FR-002**: A new client MUST be able to read the session the
  previous one stored.
- **FR-003**: Sign-out MUST remove the session so a later read finds
  nothing.
- **FR-004**: Refresh MUST run only when a refresh token is stored,
  and MUST replace the stored access token on success.
- **FR-005**: Refresh without a refresh token MUST fail as an
  authentication error and MUST leave the stored access token in place.
- **FR-006**: An invalid grant on refresh MUST clear the session.
- **FR-007**: The three clients MUST pass the same cases, each against
  its own secret store.

### Key Entities

- **Stored session**: Access token, optional refresh token, optional
  ID token, optional expiry. No API key. No PKCE verifier.
- **Secret store**: The platform facility that keeps those values out
  of plain-text preferences.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: After a save and a new client, the access token matches
  on all three platforms, and the backing store is the platform secret
  store.
- **SC-002**: After sign-out, a read returns no session on all three
  platforms.
- **SC-003**: Refresh with a refresh token updates the stored access
  token, and refresh without one leaves it unchanged, on all three
  platforms.

## Assumptions

- Wave 003 returns the tokens this wave stores.
- The secret store is the Keychain on iOS, Keystore-backed storage on
  Android, and the Expo secure store. Plain preferences are not used.
- A refresh token is optional in the token response. Absence means the
  person signs in again when the access token expires.
