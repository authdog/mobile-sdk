# Roadmap

Four opening waves. Wave 001 is the scaffold in this repo. Waves 002–004
are specified and planned, and they do not have `tasks.md` yet.

| Wave | Directory | What the app developer gets | Next command |
| --- | --- | --- | --- |
| 001 | [001-client-scaffold](./001-client-scaffold/) | A client they can construct on Expo, iOS, and Android | Done as the scaffold. No `tasks.md`. |
| 002 | [002-userinfo](./002-userinfo/) | The signed-in person's profile | `/speckit-tasks` |
| 003 | [003-hosted-sign-in](./003-hosted-sign-in/) | Sign-in through the system browser | `/speckit-tasks` after 002 |
| 004 | [004-secure-session](./004-secure-session/) | Tokens kept in the platform secret store | `/speckit-tasks` after 003 |

The active feature pointer is `specs/002-userinfo`.

Management endpoints (organizations, tenants, SCIM, and the rest) stay
in the `authdog/sdk` monorepo. They are not a mobile wave.
