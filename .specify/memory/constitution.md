# Authdog Mobile SDK Constitution

## Core Principles

### I. Three Clients, One Contract

Expo, iOS, and Android MUST expose the same product behavior for the
same operation: same HTTP method and path, same request headers for
that operation, same success payload shape, and the same error classes
for 401, 5xx, and transport failures. Language-idiomatic names are
allowed. Semantic differences are not. A behavior change in one client
MUST land in the other two in the same change, or be recorded as a
temporary exception in `specs/`.

Rationale: an app team that ships on more than one platform debugs one
Authdog behavior, not three.

### II. Single Shared API Surface

These clients wrap Authdog HTTP APIs. They MUST NOT invent resource
models or extra network hops. New endpoints land in `specs/*/contracts/`
before code. The management catalog stays in the `authdog/sdk`
monorepo. This repo's required HTTP read is `GET /v1/userinfo` with
`Authorization: Bearer <access-token>`. Interactive sign-in uses the
environment's OpenID Connect discovery document, not a copied URL.

Rationale: mobile apps sign a person in and read that person. They do
not grow a second management API.

### III. Structured, Catchable Errors

Public errors MUST form a hierarchy: a base Authdog error, an
authentication error for HTTP 401, and an API error for other HTTP and
transport failures. Callers MUST distinguish those cases without parsing
message strings. Message text for the known user-info failures MUST
match the core SDKs:

- 401: `Unauthorized - invalid or expired token`
- 500 `{"error":"GraphQL query failed"}`: `GraphQL query failed`
- 500 `{"error":"Failed to fetch user info"}`: `Failed to fetch user info`

Configuration failures MUST use `base URL is required` or
`base URL must be http or https`.

Rationale: application code branches on error class. The wording is
already a public contract in the core SDKs.

### IV. Test-First Contract Coverage (NON-NEGOTIABLE)

Every public operation MUST have tests for success, HTTP 401, the two
known HTTP 500 bodies, another HTTP failure, and a transport failure,
before or with the implementation. Constructor behavior MUST have tests
for a trailing slash on the base URL, the default timeout, a rejected
base URL, and a user-agent that does not contain the API key. Expo and
Android tests MUST run in CI. iOS tests MUST run on macOS with the
system Swift toolchain.

Rationale: parity only holds if the contract is executable.

### V. Idiomatic Packaging, Common Shape

Expo publishes `@authdog/expo` from `expo/`. iOS is a Swift package
named `Authdog` whose manifest stays at the repository root so Swift
Package Manager can resolve this git URL. Android publishes the Gradle
project in `android/` as `com.authdog:authdog-android`. The shape stays
common: a client constructed with a base URL, an optional API key, and
a timeout, plus a close or dispose path when the client owns a
connection.

Rationale: feel native, behave identically.

### VI. Backward Compatibility & SemVer

Public package versions follow SemVer. The first published version is
`0.1.0`. While on 0.x, a MINOR MAY include breaks if the spec and
changelog say so. From 1.0.0, breaking changes require a MAJOR bump
coordinated across the three published clients. Optional fields and new
operations are MINOR. Fixes that restore documented behavior without
changing the public type surface are PATCH.

Rationale: the three packages are one release train.

### VII. Thin Clients

Clients MUST stay thin. Do not add retry frameworks, telemetry
pipelines, or dependency-injection containers unless a spec requires
them. HTTP uses the platform stack: `fetch` on Expo, `URLSession` on
iOS, and `java.net.http.HttpClient` on Android. Do not take Alamofire,
Axios, or OkHttp for the core call.

Rationale: the value is a correct call, not a second platform inside
the client.

## Platform Boundaries

- Interactive sign-in MUST open the system browser (an authentication
  session, a custom tab, or the Expo web browser). An embedded web view
  MUST NOT collect credentials.
- Sign-in for a public client MUST use authorization code with PKCE
  S256, MUST omit a client secret, and MUST take endpoints from
  `https://id.authdog.com/oidc/{environmentId}/.well-known/openid-configuration`
  unless a vanity issuer says otherwise.
- The access token argument wins on `GET /v1/userinfo`. A constructor
  API key MUST NOT replace that header.
- Access tokens, refresh tokens, ID tokens, and API keys MUST NOT be
  logged, placed in a user-agent, or written to fixtures.
- Default timeout is 10 seconds. Expo stores that duration in
  milliseconds. iOS and Android store it in seconds.
- User-Agent values are `authdog-expo-sdk/<version>`,
  `authdog-ios-sdk/<version>`, and `authdog-android-sdk/<version>`.
- Session secrets MUST live in the platform secret store: the Keychain,
  Android Keystore-backed storage, and Expo SecureStore. AsyncStorage,
  UserDefaults, and plain SharedPreferences MUST NOT hold tokens.
- Android framework types stay out of the JVM client until the wave
  that needs them. That wave adds an Android library module. The JVM
  client remains what CI tests without an Android SDK.

## Development Workflow

- Task orchestration: moon. Toolchains: proto, via `.prototools`.
- Commands: `moon run expo:test`, `moon run expo:typecheck`,
  `moon run ios:test`, `moon run android:test`.
- CI on Ubuntu runs Expo and Android. iOS runs locally and on a macOS
  runner when one is added.
- Commits use Conventional Commits (`feat:`, `fix:`, `docs:`, `test:`,
  `refactor:`).
- A pull request that changes an HTTP path, an auth header, or an error
  mapping MUST cite the spec requirement it implements.

## Governance

This constitution supersedes ad-hoc README guidance when they conflict.
Amendments:

1. Update this file and bump **Version** (MAJOR for a removed or
   redefined principle, MINOR for a new principle or a material
   expansion, PATCH for a clarification).
2. Set **Last Amended** to the change date.
3. If a principle change invalidates a spec, update that spec in the
   same change.
4. Reviews MUST check that contract tests exist, user-agent strings
   match the package version, and no client is left on old behavior
   without an explicit exception.

Runtime guidance for agents lives in `.specify/` templates and
`specs/`.

**Version**: 1.0.0 | **Ratified**: 2026-12-10 | **Last Amended**: 2026-12-10
