# Data Model: User Info

## Profile response

| Field | Contains |
| --- | --- |
| meta | Numeric code and a message. |
| session | Remaining time, in seconds. |
| user | The person below. |

## User

| Field | Required |
| --- | --- |
| id, externalId, userName, displayName | yes |
| nickName, profileUrl, title, userType, preferredLanguage, timezone | no |
| locale, active, provider, createdAt, updatedAt, environmentId | yes |
| names | yes. given and family required; the other name parts optional |
| photos | list of id, value, type |
| emails | list of id, value, optional type |
| phoneNumbers, addresses | lists, item shape left open as in the core payload |
| verifications | list of id, email, verified, createdAt, updatedAt |

## Call

| Input | Rule |
| --- | --- |
| access token | Sent as the bearer credential. Empty is not replaced with the API key. |
| API key | Ignored for this call. |

## Errors

Authentication for unauthorized. API for every other failure, including
a body that is not this shape. Messages for the known cases are in
[contracts/userinfo.md](./contracts/userinfo.md).
