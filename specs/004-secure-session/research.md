# Research: Secure Session

## Decision: One session record, platform secret store

**Rationale**: iOS Keychain, Android EncryptedSharedPreferences backed
by the Keystore, and Expo SecureStore are the stores the constitution
names. The session logic talks to a small store interface so tests do
not need a device. The production adapter is what the app constructs.

**Alternatives considered**: AsyncStorage, UserDefaults, and plain
SharedPreferences. Rejected. They are readable backups and logs.
A third-party Keychain wrapper. Rejected; `Security` is enough.

## Decision: Refresh is optional

**Rationale**: The public OIDC client may return a refresh token.
Agent sign-in does not, on purpose. The client refreshes only when
the stored session has a refresh token. Otherwise the caller signs in
again. The refresh request is
`grant_type=refresh_token` at the token endpoint from discovery, with
the client id and no client secret.

**Alternatives considered**: Always expecting a refresh token.
Rejected. It would make agent-style and short-lived sessions look
broken. Always forcing a new browser sign-in. Rejected when the
service did issue a refresh token.

## Decision: Invalid grant clears, other refresh errors do not

**Rationale**: `invalid_grant` means the refresh token will not work
again. Leaving it stored causes a loop. A timeout or a 500 can be
retried by the app, so the stored access token stays until it expires
on its own.

**Alternatives considered**: Clearing on any refresh failure.
Rejected. A blip would sign the person out.

## Decision: Android module split

**Rationale**: Wave 001 tests the client on the JVM. This wave adds
an Android library module for the store adapter and leaves session
decisions in the JVM sources, which the unit tests cover with an
in-memory store.

**Alternatives considered**: Robolectric so the Keystore runs inside
the JVM tests. Rejected for the first cut. It pulls an Android SDK
into CI for a store the interface already lets us test. A later task
can add one instrumented test if the adapter needs it.
