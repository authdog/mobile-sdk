# Contract: Get user info

```
GET {baseUrl}/v1/userinfo
Authorization: Bearer <access-token>
Accept: application/json
User-Agent: authdog-<platform>-sdk/<version>
```

`baseUrl` has no trailing slash. The access token is the only
credential on this request.

| Status | Body | Result |
| --- | --- | --- |
| 200 | profile JSON | decoded profile |
| 401 | any | authentication error, `Unauthorized - invalid or expired token` |
| 500 | `{"error":"GraphQL query failed"}` | API error, `GraphQL query failed` |
| 500 | `{"error":"Failed to fetch user info"}` | API error, `Failed to fetch user info` |
| other | any | API error that includes the status code |
| transport | none | API error, not an untyped failure |

Method names: `getUserInfo` on Expo and Android, `getUserInfo` on iOS.
All three are asynchronous.
