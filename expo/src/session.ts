import { AuthdogError, AuthenticationError } from "./errors.js";
import { discoverTokenEndpoint, type SignInSession } from "./signIn.js";

export const SESSION_RECORD = "authdog.session";
export const SECURE_STORE_MODULE = "expo-secure-store";

export interface StoredSession {
  accessToken: string;
  refreshToken: string | null;
  idToken: string | null;
  expiresAt: number | null;
}

export interface SessionStore {
  load(): Promise<StoredSession | null>;
  save(session: StoredSession): Promise<void>;
  clear(): Promise<void>;
}

export interface SecureStoreApi {
  getItemAsync(key: string): Promise<string | null>;
  setItemAsync(key: string, value: string): Promise<void>;
  deleteItemAsync(key: string): Promise<void>;
}

export class MemorySessionStore implements SessionStore {
  private record: string | null = null;

  raw(): string | null {
    return this.record;
  }

  async load(): Promise<StoredSession | null> {
    if (this.record == null) {
      return null;
    }
    return decodeSession(this.record);
  }

  async save(session: StoredSession): Promise<void> {
    this.record = encodeSession(session);
  }

  async clear(): Promise<void> {
    this.record = null;
  }
}

export function secureSessionStore(api: SecureStoreApi): SessionStore {
  return {
    async load() {
      const raw = await api.getItemAsync(SESSION_RECORD);
      return raw == null ? null : decodeSession(raw);
    },
    async save(session) {
      await api.setItemAsync(SESSION_RECORD, encodeSession(session));
    },
    async clear() {
      await api.deleteItemAsync(SESSION_RECORD);
    },
  };
}

export async function openSecureSessionStore(): Promise<SessionStore> {
  try {
    const api = (await import("expo-secure-store")) as SecureStoreApi;
    return secureSessionStore(api);
  } catch (error) {
    if (error instanceof AuthdogError) {
      throw error;
    }
    throw new AuthdogError("secure store is unavailable");
  }
}

export function sessionFromSignIn(session: SignInSession, nowMs = Date.now()): StoredSession {
  return {
    accessToken: session.accessToken,
    refreshToken: session.refreshToken,
    idToken: session.idToken,
    expiresAt: session.expiresIn == null ? null : Math.floor(nowMs / 1000) + session.expiresIn,
  };
}

export async function saveStoredSession(store: SessionStore, session: StoredSession): Promise<void> {
  if (!session.accessToken.trim()) {
    throw new AuthdogError("access token is required");
  }
  await store.save({
    accessToken: session.accessToken,
    refreshToken: blankToNull(session.refreshToken),
    idToken: blankToNull(session.idToken),
    expiresAt: session.expiresAt,
  });
}

export async function refreshStoredSession(input: {
  store: SessionStore;
  issuer: string;
  clientId: string;
  timeoutMs: number;
  userAgent: string;
  nowMs?: number;
}): Promise<StoredSession> {
  const clientId = input.clientId.trim();
  if (!clientId) {
    throw new AuthdogError("client id is required");
  }
  const current = await input.store.load();
  const refreshToken = current?.refreshToken ?? null;
  if (!refreshToken) {
    throw new AuthenticationError("refresh token is required");
  }
  const tokenEndpoint = await discoverTokenEndpoint(input.issuer, input.timeoutMs, input.userAgent);
  const body = new URLSearchParams({
    grant_type: "refresh_token",
    client_id: clientId,
    refresh_token: refreshToken,
  });
  const { status, text } = await requestText({
    url: tokenEndpoint,
    timeoutMs: input.timeoutMs,
    userAgent: input.userAgent,
    body: body.toString(),
  });
  let parsed: unknown = null;
  try {
    parsed = JSON.parse(text);
  } catch {
    parsed = null;
  }
  if (status !== 200) {
    const code = isRecord(parsed) && typeof parsed.error === "string" ? parsed.error : "";
    if (code === "invalid_grant") {
      await input.store.clear();
      throw new AuthenticationError("invalid_grant");
    }
    if (/^[A-Za-z0-9_]+$/.test(code)) {
      throw new AuthenticationError(code);
    }
    throw new AuthenticationError("token exchange failed");
  }
  if (!isRecord(parsed) || typeof parsed.access_token !== "string" || !parsed.access_token) {
    throw new AuthenticationError("token exchange failed");
  }
  const nowMs = input.nowMs ?? Date.now();
  const next: StoredSession = {
    accessToken: parsed.access_token,
    refreshToken: typeof parsed.refresh_token === "string" && parsed.refresh_token ? parsed.refresh_token : refreshToken,
    idToken:
      typeof parsed.id_token === "string" && parsed.id_token ? parsed.id_token : (current?.idToken ?? null),
    expiresAt: typeof parsed.expires_in === "number" ? Math.floor(nowMs / 1000) + parsed.expires_in : null,
  };
  await input.store.save(next);
  return next;
}

function blankToNull(value: string | null): string | null {
  const trimmed = value?.trim() ?? "";
  return trimmed ? trimmed : null;
}

function encodeSession(session: StoredSession): string {
  const record: Record<string, string | number> = { accessToken: session.accessToken };
  if (session.refreshToken) {
    record.refreshToken = session.refreshToken;
  }
  if (session.idToken) {
    record.idToken = session.idToken;
  }
  if (session.expiresAt != null) {
    record.expiresAt = session.expiresAt;
  }
  return JSON.stringify(record);
}

function decodeSession(raw: string): StoredSession {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch {
    throw new AuthenticationError("invalid session");
  }
  if (!isRecord(parsed) || typeof parsed.accessToken !== "string" || !parsed.accessToken) {
    throw new AuthenticationError("invalid session");
  }
  return {
    accessToken: parsed.accessToken,
    refreshToken: typeof parsed.refreshToken === "string" && parsed.refreshToken ? parsed.refreshToken : null,
    idToken: typeof parsed.idToken === "string" && parsed.idToken ? parsed.idToken : null,
    expiresAt: typeof parsed.expiresAt === "number" ? parsed.expiresAt : null,
  };
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

async function requestText(input: {
  url: string;
  timeoutMs: number;
  userAgent: string;
  body: string;
}): Promise<{ status: number; text: string }> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), input.timeoutMs);
  try {
    const response = await fetch(input.url, {
      method: "POST",
      headers: {
        Accept: "application/json",
        "Content-Type": "application/x-www-form-urlencoded",
        "User-Agent": input.userAgent,
      },
      body: input.body,
      redirect: "manual",
      cache: "no-store",
      credentials: "omit",
      signal: controller.signal,
    });
    return { status: response.status, text: await response.text() };
  } catch (error) {
    if (error instanceof AuthdogError) {
      throw error;
    }
    throw new AuthenticationError("token exchange failed");
  } finally {
    clearTimeout(timer);
  }
}
