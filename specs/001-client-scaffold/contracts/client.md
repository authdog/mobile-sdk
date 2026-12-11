# Contract: Client construction

Version `0.1.0` on every package.

| Platform | Package | Construct | Timeout field | Identity |
| --- | --- | --- | --- | --- |
| Expo | `@authdog/expo` | `new AuthdogClient({ baseUrl, apiKey?, timeout? })` | `timeout` milliseconds, default `10000` | `authdog-expo-sdk/0.1.0` |
| iOS | Swift product `Authdog` | `AuthdogClient(baseURL:apiKey:timeout:)` | `timeout` seconds, default `10` | `authdog-ios-sdk/0.1.0` |
| Android | `com.authdog:authdog-android` | `AuthdogClient(AuthdogClientConfig(baseUrl, apiKey, timeoutSeconds))` | `timeoutSeconds`, default `10` | `authdog-android-sdk/0.1.0` |

Messages, identical on all three:

| Input | Result |
| --- | --- |
| blank or whitespace | configuration error, `base URL is required` |
| no http(s) scheme, or no host | configuration error, `base URL must be http or https` |
| trailing `/` | stored URL without those slashes |
| API key present | key retained; identity string does not contain it |

Error type names:

| Case | Expo | iOS | Android |
| --- | --- | --- | --- |
| Base | `AuthdogError` | `AuthdogError` | `AuthdogError` |
| Configuration | `AuthdogError` | `AuthdogError.invalidConfiguration` | `InvalidConfigurationError` |
| Authentication | `AuthenticationError` | `AuthdogError.authenticationFailed` | `AuthenticationError` |
| API | `APIError` | `AuthdogError.apiError` | `APIError` |
