# Feature Specification: Hosted Sign-In

**Feature Branch**: `003-hosted-sign-in`

**Created**: 2026-12-10

**Status**: Implemented

**Input**: User description: "Sign a person in on Expo, iOS, and Android through the system browser, using the environment's hosted Authdog sign-in."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sign in through the system browser (Priority: P1)

A person taps sign-in in the app. The system browser opens the hosted
Authdog page. After they approve, the app receives a session and can
read who they are.

**Why this priority**: Without this, the app can only call the profile
endpoint when some other component already has a token.

**Independent Test**: Run the flow against a stub issuer that redirects
back to the app with a code, and assert the app holds an access token
whose audience is the app's client id.

**Acceptance Scenarios**:

1. **Given** an environment, a public client id, and a redirect the
   client was registered with, **When** the person finishes the hosted
   page, **Then** the app holds an access token and an ID token from
   that environment.
2. **Given** the same start, **When** the browser opens, **Then** it is
   the system browser, not a page embedded in the app.

---

### User Story 2 - Refuse a secret and a tampered return (Priority: P1)

A public mobile client has no secret. A return that does not match the
sign-in the app started is discarded.

**Why this priority**: A secret in the app is extractable, and a
mismatched return is how a forged callback lands in the app.

**Independent Test**: Start a sign-in, then deliver a callback whose
state does not match, and deliver a configuration that includes a
client secret.

**Acceptance Scenarios**:

1. **Given** a client secret in the configuration, **When** sign-in
   starts, **Then** the client refuses to start.
2. **Given** a callback whose state does not match the sign-in that
   was started, **When** the app receives it, **Then** no tokens are
   stored and the result is an authentication error.
3. **Given** the hosted page redirects with an error, **When** the app
   receives it, **Then** the result is an authentication error that
   includes the error code and no tokens are kept.

---

### User Story 3 - Cancel and resume (Priority: P2)

The person can close the browser without a session, and a second
attempt starts a new sign-in rather than reusing the old one.

**Why this priority**: Cancel is the common path in a real app.

**Independent Test**: Cancel the browser and assert there is no
session. Start again and assert the new attempt uses a new state value.

**Acceptance Scenarios**:

1. **Given** an open browser, **When** the person cancels, **Then** the
   app has no access token from that attempt.
2. **Given** a cancelled or finished attempt, **When** sign-in starts
   again, **Then** the new attempt carries a new state value.

### Edge Cases

- The code is single-use and short-lived. A second exchange fails as
  an authentication error.
- Discovery is fetched from the environment's issuer. A vanity issuer
  is used as given and is not rewritten to `id.authdog.com`.
- The redirect URI matches the registered value, including scheme and
  path.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Sign-in MUST open the system browser to the environment's
  hosted authorization endpoint.
- **FR-002**: The request MUST be an authorization-code sign-in with
  PKCE S256, a random state, and no client secret.
- **FR-003**: Endpoints MUST come from the environment's discovery
  document. A vanity issuer MUST be used unchanged.
- **FR-004**: The code exchange MUST send the verifier and the same
  redirect URI, and MUST NOT send a client secret.
- **FR-005**: A state mismatch, a provider error, or a failed exchange
  MUST yield an authentication error and MUST NOT leave tokens from
  that attempt.
- **FR-006**: Cancel MUST leave the app unsigned-in for that attempt.
- **FR-007**: All three clients MUST pass the same cases.

### Key Entities

- **Sign-in attempt**: Issuer, client id, redirect URI, state, nonce,
  and the PKCE verifier. The verifier never leaves the app.
- **Session tokens**: Access token and ID token returned by the token
  endpoint. Refresh token only when the response includes one.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A person completes sign-in and the app holds an access
  token without a client secret on all three platforms.
- **SC-002**: A mismatched state and a provider error produce an
  authentication error and zero tokens on all three platforms.
- **SC-003**: Cancel leaves no token, and the next attempt uses a
  different state, on all three platforms.

## Assumptions

- The app registers a public client with token auth none, PKCE S256,
  and the redirect URI the SDK will use.
- Scopes start at `openid email profile`.
- ID token signature checks use the keys from discovery. Keys are not
  pinned from the console.
- This wave does not choose the permanent storage. Wave 004 does. The
  attempt's verifier lives in memory for the length of the attempt.
