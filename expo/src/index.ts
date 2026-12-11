export { APIError, AuthdogError, AuthenticationError } from "./errors.js";
export {
  AuthdogClient,
  SDK_VERSION,
  USER_AGENT,
  type AuthdogClientConfig,
} from "./client.js";
export type {
  UserEmail,
  UserInfo,
  UserInfoMeta,
  UserInfoSession,
  UserInfoUser,
  UserName,
  UserPhoto,
  UserVerification,
} from "./userinfo.js";
export type {
  Browser,
  SignInConfig,
  SignInResult,
  SignInSession,
} from "./signIn.js";
