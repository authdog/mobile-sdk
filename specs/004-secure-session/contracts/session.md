# Contract: Secure session

Store key: one record named `authdog.session` for the app.

Refresh, only when a refresh token is stored:

```
POST {token_endpoint}
Content-Type: application/x-www-form-urlencoded

grant_type=refresh_token
&client_id=...
&refresh_token=...
```

No `client_secret`.

| Response | Client result |
| --- | --- |
| 200 with `access_token` | save the new access token and any new refresh token |
| 400 `invalid_grant` | clear the record, authentication error |
| anything else | authentication or API error, record unchanged |

Sign-out is `clear` on the store. It does not call the network in
this wave. A revocation request can be a later spec.
