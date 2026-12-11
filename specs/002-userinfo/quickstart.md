# Quickstart: User Info

Do not run this against production. The tests start a local stub.

## Prerequisites

Wave 001 commands still pass. See
[001 quickstart](../001-client-scaffold/quickstart.md).

## Validate

After `/speckit-tasks` and `/speckit-implement`:

```bash
moon run expo:test
moon run ios:test
moon run android:test
```

Expected: the wave 001 cases still pass, and each client covers a 200
profile, a 401, both known 500 bodies, another HTTP status, a transport
failure, and an API key that does not replace the access token.
Details are in [contracts/userinfo.md](./contracts/userinfo.md).
