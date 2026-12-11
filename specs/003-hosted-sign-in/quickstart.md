# Quickstart: Hosted Sign-In

## Prerequisites

Waves 001 and 002 are in place. A public OIDC client exists for the
environment, with PKCE S256 and the app's redirect URI. No client secret.

## Validate

Tests do not open a browser. They script the callback.

```bash
moon run expo:test
moon run ios:test
moon run android:test
```

Expected, on top of the earlier waves: a stubbed success stores an
access token, a secret in the config refuses to start, a bad state
and a provider `error` produce an authentication error and no tokens,
and cancel leaves no token. The authorize URL and the token body match
[contracts/sign-in.md](./contracts/sign-in.md).
