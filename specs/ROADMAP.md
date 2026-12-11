# Roadmap

Four opening waves. Wave 001 is the scaffold. Wave 002 reads the signed-in
person's profile. Wave 003 signs in through the system browser. Wave 004
does not have `tasks.md` yet.

| Wave | Directory | What the app developer gets | Next command |
| --- | --- | --- | --- |
| 001 | [001-client-scaffold](./001-client-scaffold/) | A client they can construct on Expo, iOS, and Android | Done as the scaffold. No `tasks.md`. |
| 002 | [002-userinfo](./002-userinfo/) | The signed-in person's profile | Done |
| 003 | [003-hosted-sign-in](./003-hosted-sign-in/) | Sign-in through the system browser | Done |
| 004 | [004-secure-session](./004-secure-session/) | Tokens kept in the platform secret store | `/speckit-tasks` |

The active feature pointer is `specs/004-secure-session`.

Management endpoints (organizations, tenants, SCIM, and the rest) stay
in the `authdog/sdk` monorepo. They are not a mobile wave.
