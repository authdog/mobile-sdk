# Contract: Hosted sign-in

Discovery:

```
GET {issuer}/.well-known/openid-configuration
```

Authorize (browser):

```
GET {authorization_endpoint}?
  client_id=...
  &redirect_uri=...
  &response_type=code
  &scope=openid%20email%20profile
  &state=...
  &nonce=...
  &code_challenge=...
  &code_challenge_method=S256
```

Token (app):

```
POST {token_endpoint}
Content-Type: application/x-www-form-urlencoded

grant_type=authorization_code
&client_id=...
&code=...
&redirect_uri=...
&code_verifier=...
```

No `client_secret` field on either request.

| Outcome | Result |
| --- | --- |
| Token JSON with `access_token` | success result |
| Callback `error` | authentication error, no tokens |
| State mismatch | authentication error, no tokens |
| Token HTTP error | authentication error, no tokens |
| Person cancels the browser | cancellation, no tokens |
