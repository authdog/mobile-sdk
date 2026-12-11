# Research: Hosted Sign-In

## Decision: Environment issuer and discovery

**Rationale**: Authdog documents the issuer as
`https://id.authdog.com/oidc/{environmentId}`, with
`authorization_endpoint`, `token_endpoint`, `userinfo_endpoint`, and
`jwks_uri` in the discovery document. A vanity domain replaces that
host only when discovery says so. The client takes an issuer string
and fetches `{issuer}/.well-known/openid-configuration`.

**Alternatives considered**: Hardcoding `/authorize` under
`id.authdog.com`. Rejected. Vanity issuers and future path changes
would all need a release.

## Decision: Public client, PKCE S256, no secret

**Rationale**: The OIDC quickstart tells browser and mobile apps to
set token endpoint auth to none and require PKCE S256. Sending a
secret makes the token request fail, and a secret in a mobile binary
is not secret. The client refuses to start when a secret is supplied.

**Alternatives considered**: The agent sign-in open client, whose
client id is an https origin and which issues no refresh token.
Rejected as the default. That flow is for agents. A mobile app uses
the public OIDC client created under Security. Refresh handling stays
in wave 004 and only runs when a refresh token is present.

## Decision: System browser per platform

**Rationale**: iOS `ASWebAuthenticationSession`, Android Custom Tabs,
Expo web browser. These share cookies with the system browser and do
not give the app the page contents. The constitution forbids an
embedded web view.

**Alternatives considered**: `WKWebView` or a React Native web view.
Rejected. They collect credentials inside the app.

## Decision: Script the browser in tests

**Rationale**: CI cannot complete a hosted login. The browser function
returns a scripted redirect URI. Tests assert the authorize URL
contains `response_type=code`, `code_challenge_method=S256`, the
state, and no `client_secret`, then assert the token POST body.

**Alternatives considered**: A manual-only test plan. Rejected.
Principle IV requires the cases to execute.
