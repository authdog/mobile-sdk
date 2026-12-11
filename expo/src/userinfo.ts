import { APIError, AuthenticationError, AuthdogError } from "./errors.js";

export interface UserInfoMeta {
  code: number;
  message: string;
}

export interface UserInfoSession {
  remainingSeconds: number;
}

export interface UserName {
  id: string;
  formatted: string | null;
  familyName: string;
  givenName: string;
  middleName: string | null;
  honorificPrefix: string | null;
  honorificSuffix: string | null;
}

export interface UserPhoto {
  id: string;
  value: string;
  type: string | null;
}

export interface UserEmail {
  id: string;
  value: string;
  type: string | null;
}

export interface UserVerification {
  id: string;
  email: string;
  verified: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface UserInfoUser {
  id: string;
  externalId: string;
  userName: string;
  displayName: string;
  nickName: string | null;
  profileUrl: string | null;
  title: string | null;
  userType: string | null;
  preferredLanguage: string | null;
  locale: string;
  timezone: string | null;
  active: boolean;
  names: UserName;
  photos: UserPhoto[];
  phoneNumbers: Record<string, unknown>[];
  addresses: Record<string, unknown>[];
  emails: UserEmail[];
  verifications: UserVerification[];
  provider: string;
  createdAt: string;
  updatedAt: string;
  environmentId: string;
}

export interface UserInfo {
  meta: UserInfoMeta;
  session: UserInfoSession;
  user: UserInfoUser;
}

const INVALID_PROFILE = "Failed to parse response: invalid profile";

export async function requestUserInfo(input: {
  baseUrl: string;
  accessToken: string;
  timeoutMs: number;
  userAgent: string;
  secrets: string[];
}): Promise<UserInfo> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), input.timeoutMs);
  try {
    let response: Response;
    let text: string;
    try {
      response = await fetch(`${input.baseUrl}/v1/userinfo`, {
        method: "GET",
        headers: {
          Authorization: `Bearer ${input.accessToken}`,
          Accept: "application/json",
          "User-Agent": input.userAgent,
        },
        redirect: "manual",
        cache: "no-store",
        credentials: "omit",
        signal: controller.signal,
      });
      text = await response.text();
    } catch (error) {
      if (error instanceof AuthdogError) {
        throw error;
      }
      const reason = error instanceof Error ? error.message : "Unknown error";
      throw new APIError(`Request failed: ${redact(reason, input.secrets)}`);
    }
    return interpretUserInfo(response.status, text);
  } finally {
    clearTimeout(timer);
  }
}

function interpretUserInfo(status: number, text: string): UserInfo {
  if (status === 401) {
    throw new AuthenticationError("Unauthorized - invalid or expired token");
  }
  if (status !== 200) {
    const known = knownServerError(text);
    if (known) {
      throw new APIError(known);
    }
    throw new APIError(`HTTP error ${status}`, status);
  }

  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new APIError(INVALID_PROFILE);
  }
  return decodeUserInfo(parsed);
}

function knownServerError(text: string): string | null {
  try {
    const parsed: unknown = JSON.parse(text);
    if (!isRecord(parsed)) {
      return null;
    }
    const message = parsed.error;
    if (message === "GraphQL query failed" || message === "Failed to fetch user info") {
      return message;
    }
    return null;
  } catch {
    return null;
  }
}

function redact(message: string, secrets: string[]): string {
  return secrets.reduce((result, secret) => {
    if (!secret) {
      return result;
    }
    return result.split(secret).join("[redacted]");
  }, message);
}

function decodeUserInfo(value: unknown): UserInfo {
  const root = requireRecord(value);
  return {
    meta: decodeMeta(requireRecord(root.meta)),
    session: decodeSession(requireRecord(root.session)),
    user: decodeUser(requireRecord(root.user)),
  };
}

function decodeMeta(record: Record<string, unknown>): UserInfoMeta {
  return {
    code: requireInt(record, "code"),
    message: requireString(record, "message"),
  };
}

function decodeSession(record: Record<string, unknown>): UserInfoSession {
  return {
    remainingSeconds: requireInt(record, "remainingSeconds"),
  };
}

function decodeUser(record: Record<string, unknown>): UserInfoUser {
  return {
    id: requireString(record, "id"),
    externalId: requireString(record, "externalId"),
    userName: requireString(record, "userName"),
    displayName: requireString(record, "displayName"),
    nickName: optionalString(record, "nickName"),
    profileUrl: optionalString(record, "profileUrl"),
    title: optionalString(record, "title"),
    userType: optionalString(record, "userType"),
    preferredLanguage: optionalString(record, "preferredLanguage"),
    locale: requireString(record, "locale"),
    timezone: optionalString(record, "timezone"),
    active: requireBoolean(record, "active"),
    names: decodeName(requireRecord(record.names)),
    photos: requireArray(record, "photos").map((item) => decodePhoto(requireRecord(item))),
    phoneNumbers: requireOpenObjects(record, "phoneNumbers"),
    addresses: requireOpenObjects(record, "addresses"),
    emails: requireArray(record, "emails").map((item) => decodeEmail(requireRecord(item))),
    verifications: requireArray(record, "verifications").map((item) =>
      decodeVerification(requireRecord(item)),
    ),
    provider: requireString(record, "provider"),
    createdAt: requireString(record, "createdAt"),
    updatedAt: requireString(record, "updatedAt"),
    environmentId: requireString(record, "environmentId"),
  };
}

function decodeName(record: Record<string, unknown>): UserName {
  return {
    id: requireString(record, "id"),
    formatted: optionalString(record, "formatted"),
    familyName: requireString(record, "familyName"),
    givenName: requireString(record, "givenName"),
    middleName: optionalString(record, "middleName"),
    honorificPrefix: optionalString(record, "honorificPrefix"),
    honorificSuffix: optionalString(record, "honorificSuffix"),
  };
}

function decodePhoto(record: Record<string, unknown>): UserPhoto {
  return {
    id: requireString(record, "id"),
    value: requireString(record, "value"),
    type: optionalString(record, "type"),
  };
}

function decodeEmail(record: Record<string, unknown>): UserEmail {
  return {
    id: requireString(record, "id"),
    value: requireString(record, "value"),
    type: optionalString(record, "type"),
  };
}

function decodeVerification(record: Record<string, unknown>): UserVerification {
  return {
    id: requireString(record, "id"),
    email: requireString(record, "email"),
    verified: requireBoolean(record, "verified"),
    createdAt: requireString(record, "createdAt"),
    updatedAt: requireString(record, "updatedAt"),
  };
}

function requireRecord(value: unknown): Record<string, unknown> {
  if (!isRecord(value)) {
    throw new APIError(INVALID_PROFILE);
  }
  return value;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function requireString(record: Record<string, unknown>, key: string): string {
  const value = record[key];
  if (typeof value !== "string") {
    throw new APIError(INVALID_PROFILE);
  }
  return value;
}

function optionalString(record: Record<string, unknown>, key: string): string | null {
  const value = record[key];
  if (!(key in record) || value === null) {
    return null;
  }
  if (typeof value !== "string") {
    throw new APIError(INVALID_PROFILE);
  }
  return value;
}

function requireBoolean(record: Record<string, unknown>, key: string): boolean {
  const value = record[key];
  if (typeof value !== "boolean") {
    throw new APIError(INVALID_PROFILE);
  }
  return value;
}

function requireInt(record: Record<string, unknown>, key: string): number {
  const value = record[key];
  if (typeof value !== "number" || !Number.isInteger(value)) {
    throw new APIError(INVALID_PROFILE);
  }
  return value;
}

function requireArray(record: Record<string, unknown>, key: string): unknown[] {
  const value = record[key];
  if (!Array.isArray(value)) {
    throw new APIError(INVALID_PROFILE);
  }
  return value;
}

function requireOpenObjects(
  record: Record<string, unknown>,
  key: string,
): Record<string, unknown>[] {
  return requireArray(record, key).map((item) => requireRecord(item));
}
