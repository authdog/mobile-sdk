# Data Model: Secure Session

## Stored session

| Field | Required | Notes |
| --- | --- | --- |
| access token | yes | Replaced on a successful refresh. |
| refresh token | no | Absence means refresh is not attempted. |
| ID token | no | Kept so the app can show claims without another call. |
| expires at | no | Client clock, from `expires_in` when the token was issued. |

Not stored: API key, PKCE verifier, state, nonce, client secret.

## Store

| Operation | Result |
| --- | --- |
| load | the session, or empty |
| save | replaces the previous record |
| clear | a later load is empty |

## Refresh

| Stored refresh token | Service result | Stored access token after |
| --- | --- | --- |
| absent | not called | unchanged |
| present | new access token | replaced |
| present | `invalid_grant` | record cleared |
| present | timeout or other HTTP error | unchanged |
