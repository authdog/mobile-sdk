# Quickstart: Secure Session

## Prerequisites

Waves 001–003 are in place. Tests use an in-memory store. The
production adapters are Keychain, Android encrypted preferences, and
Expo SecureStore.

## Validate

```bash
moon run expo:test
moon run ios:test
moon run android:test
```

Expected, on top of the earlier waves: save then load returns the
same access token, sign-out then load returns nothing, refresh with a
refresh token replaces it, refresh without one leaves it, and
`invalid_grant` clears it. The refresh body matches
[contracts/session.md](./contracts/session.md).
