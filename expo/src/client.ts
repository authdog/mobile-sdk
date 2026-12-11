import { AuthdogError } from "./errors.js";
import { performSignIn, type Browser, type SignInConfig, type SignInResult } from "./signIn.js";
import { requestUserInfo, type UserInfo } from "./userinfo.js";

export const SDK_VERSION = "0.1.0";
export const USER_AGENT = `authdog-expo-sdk/${SDK_VERSION}`;

const DEFAULT_TIMEOUT_MS = 10_000;

export interface AuthdogClientConfig {
  baseUrl: string;
  apiKey?: string;
  timeout?: number;
}

export class AuthdogClient {
  readonly baseUrl: string;
  readonly apiKey?: string;
  readonly timeout: number;
  readonly userAgent = USER_AGENT;

  constructor(config: AuthdogClientConfig) {
    this.baseUrl = normalizeBaseUrl(config.baseUrl);
    this.apiKey = config.apiKey;
    this.timeout = config.timeout ?? DEFAULT_TIMEOUT_MS;
  }

  async getUserInfo(accessToken: string): Promise<UserInfo> {
    return requestUserInfo({
      baseUrl: this.baseUrl,
      accessToken,
      timeoutMs: this.timeout,
      userAgent: this.userAgent,
      secrets: [accessToken, this.apiKey ?? ""],
    });
  }

  async signIn(config: SignInConfig, browser?: Browser): Promise<SignInResult> {
    return performSignIn({
      ...config,
      timeoutMs: this.timeout,
      userAgent: this.userAgent,
      browser,
    });
  }
}

export function normalizeBaseUrl(baseUrl: string): string {
  const trimmed = baseUrl.trim().replace(/\/+$/, "");
  if (!trimmed) {
    throw new AuthdogError("base URL is required");
  }

  let url: URL;
  try {
    url = new URL(trimmed);
  } catch {
    throw new AuthdogError("base URL must be http or https");
  }

  if ((url.protocol !== "http:" && url.protocol !== "https:") || !url.hostname) {
    throw new AuthdogError("base URL must be http or https");
  }

  return trimmed;
}
