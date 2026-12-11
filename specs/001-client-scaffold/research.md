# Research: Client Scaffold

## Decision: Moon workspace with three projects, no root package

**Rationale**: Expo, iOS, and Android are each published from their own
directory. A root `package.json` would pretend one of them is the
library. The Swift manifest is the only file that must sit at the root,
because Swift Package Manager resolves the git URL from there.

**Alternatives considered**: One root TypeScript package with native
folders underneath. Rejected because iOS and Android would not be
installable on their own. An `apps/` sample. Rejected for this wave;
there is no UI yet.

## Decision: npm, Node 24.19.0, moon 2.6.8

**Rationale**: Same pins as the other moon workspaces. The four
JavaScript toolchain flags that rewrite manifests stay off, so moon
leaves `expo/package.json` and the lockfile alone.

**Alternatives considered**: pnpm, which the server SDK uses. Rejected
so this repo matches the moon setup used for the other libraries.

## Decision: Expo package does not depend on Expo yet

**Rationale**: The scaffold does not import `expo`, `react`, or
`react-native`, so the tests run on Node. Peers get added in the wave
that opens the browser.

**Alternatives considered**: Optional peer dependencies now. Rejected
because they warn on install without giving the app anything.

## Decision: Swift package, no Alamofire, macOS test host

**Rationale**: The constitution forbids a third-party HTTP stack, and
this wave does not call HTTP. Declaring macOS 12 next to iOS 15 lets
the self-test executable run on the development Mac. `ios:test` sets
`runInCI` to false because Ubuntu CI has no Swift toolchain.

**Alternatives considered**: A second Swift installed by proto. Rejected
so the package builds with the Swift toolchain already on the machine.
The Command Line Tools do not ship XCTest or Swift Testing, so the
checks are an executable target, `AuthdogSelfTest`. `.prototools`
sets `detect-strategy` to `only-prototools` so Package.swift does not
make proto install Swift 5.10, which cannot compile against the
current macOS SDK. The moon task calls `/usr/bin/swift` for the same
reason.

## Decision: Android JVM library, Gradle 8.12.1, JDK 21

**Rationale**: Constructor tests need a JDK, not an Android SDK. The
foojay toolchain resolver lets Gradle use JDK 21. Proto pins Java
21.0.2+13, the 21 release that plugin can install, so `gradlew` can
start. The Android Gradle Plugin and Keystore types arrive with
secure session storage.

**Alternatives considered**: `com.android.library` now. Rejected because
it cannot be compiled in this environment. OkHttp. Rejected; wave 002
uses `java.net.http.HttpClient`.

## Decision: Identity strings

**Rationale**: `authdog-expo-sdk/0.1.0`, `authdog-ios-sdk/0.1.0`, and
`authdog-android-sdk/0.1.0` match the core SDK user-agent pattern.
Expo records the 10 second timeout as `10000` milliseconds. iOS and
Android record `10` seconds.

**Alternatives considered**: One shared `authdog-mobile-sdk` token.
Rejected because logs need to say which client sent the call.
