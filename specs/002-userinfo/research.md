# Research: User Info

## Decision: `GET /v1/userinfo` with the access token only

**Rationale**: This is the operation the core SDKs already ship. The
mobile clients join that contract instead of defining a mobile-only
profile route.

**Alternatives considered**: Calling the OIDC userinfo endpoint from
discovery. Rejected for this wave. That endpoint is a different payload
and belongs next to sign-in if a later spec asks for it. The management
`/v1/userinfo` path is what `apiKey` apps and the core SDKs use today.

## Decision: Platform HTTP, injected only in tests

**Rationale**: Expo `fetch`, iOS `URLSession`, Android
`java.net.http.HttpClient`. Tests pass a base URL on localhost. No
extra HTTP library.

**Alternatives considered**: A shared fixture server checked into the
repo and run as a moon task. Rejected; each language already has a way
to stub one response. OkHttp, because it is common on Android.
Rejected by the constitution.

## Decision: Decode the core profile, do not subset it

**Rationale**: Display name and email are the fields apps read first,
but dropping photos, verifications, or names would make the mobile
payload a dialect. Optional JSON fields stay optional in the types.

**Alternatives considered**: A `User` with only `id` and `displayName`.
Rejected. Apps that already use the core SDK types would not line up.

## Decision: Android `HttpClient` from the JDK

**Rationale**: The current Android artifact is a JVM library, and JDK 21
has `java.net.http.HttpClient`. Wave 004's Android module can depend on
this same code. If the chosen `minSdk` cannot see `HttpClient`, that
wave adds a thin engine behind the same client function rather than
rewriting the mapping.

**Alternatives considered**: Implementing HTTP only in an Android
module now. Rejected; it would skip the CI tests this repo can run.
