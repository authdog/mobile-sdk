# Quickstart: Client Scaffold

## Prerequisites

- proto, so `proto use` installs moon 2.6.8, Node 24.19.0, npm 11.17.0, and Java 21.0.2+13
- Xcode Swift, for the iOS tests only

## Validate

From the repository root:

```bash
proto use
moon run expo:test
moon run expo:typecheck
moon run ios:test
moon run android:test
```

Expo and Android are the checks CI runs. iOS runs on a Mac.

Expected: each command exits 0. The tests cover a trailing slash, the
10 second timeout, a blank address, a non-http address, and an identity
string that does not contain the API key. See
[contracts/client.md](./contracts/client.md).

`git diff` on `expo/package.json` and `expo/package-lock.json` after
`moon run expo:test` is empty.
