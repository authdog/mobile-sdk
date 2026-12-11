# Data Model: Client Scaffold

## Client

| Field | Required | Notes |
| --- | --- | --- |
| base URL | yes | Trimmed. Trailing slashes removed. `http` or `https` with a host. |
| API key | no | Retained for later management calls. Not part of the identity string. |
| timeout | no | Default 10 seconds. Milliseconds on Expo, seconds on iOS and Android. |
| identity string | derived | `authdog-<platform>-sdk/0.1.0`. |

## Errors

| Type | When |
| --- | --- |
| Configuration | Blank URL, or a URL that is not http(s). Messages are fixed. |
| Authentication | Reserved for HTTP 401. No constructor throws it. |
| API | Reserved for other HTTP and transport failures. |

No persisted state. No relationship to a user record yet.
