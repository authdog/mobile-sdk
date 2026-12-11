# Data Model: Hosted Sign-In

## Sign-in configuration

| Field | Rule |
| --- | --- |
| issuer | Absolute http(s) URL. Not rewritten. |
| client id | Required. Not a client secret. |
| redirect URI | Required. Sent on authorize and on the token POST, unchanged. |
| scopes | Default `openid email profile`. |
| client secret | Forbidden. Presence is a configuration error. |

## Attempt

| Field | Lifetime |
| --- | --- |
| state | Random. Compared to the callback. Memory only. |
| nonce | Random. Checked in the ID token when the token is verified. |
| code verifier | 43–128 characters. Memory only. Never logged. |
| code challenge | `base64url(SHA256(verifier))`, method `S256`. |

## Result

| Field | When |
| --- | --- |
| access token | Token response succeeded. |
| ID token | Token response succeeded. |
| refresh token | Only if the response includes one. Absence is not an error. |
| expires in | From the response, when present. |
| error | Authentication error. No tokens from this attempt. |

## Callback

Success carries `code` and `state`. Failure carries `error` and
optional `error_description`. A missing or different `state` is an
authentication error.
