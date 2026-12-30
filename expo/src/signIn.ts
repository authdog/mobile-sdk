import { AuthdogError, AuthenticationError } from "./errors.js";

export interface SignInConfig {
  issuer: string;
  clientId: string;
  redirectUri: string;
  scopes?: string;
  clientSecret?: string;
}

export interface SignInSession {
  accessToken: string;
  idToken: string;
  refreshToken: string | null;
  expiresIn: number | null;
}

export type SignInResult =
  | { status: "success"; session: SignInSession }
  | { status: "cancelled" };

/** Opens the system browser and resolves with the redirect URL, or null when the person cancels. */
export type Browser = (authorizeUrl: string, redirectUri: string) => Promise<string | null>;

interface Discovery {
  issuer: string;
  authorizationEndpoint: string;
  tokenEndpoint: string;
  jwksUri: string;
}

interface Jwk {
  kty?: string;
  kid?: string;
  alg?: string;
  n?: string;
  e?: string;
  use?: string;
}

const discoveryCache = new Map<string, Discovery>();
const jwksCache = new Map<string, Jwk[]>();
const DEFAULT_SCOPES = "openid email profile";

export async function performSignIn(input: {
  issuer: string;
  clientId: string;
  redirectUri: string;
  scopes?: string;
  clientSecret?: string;
  timeoutMs: number;
  userAgent: string;
  browser?: Browser;
}): Promise<SignInResult> {
  if (input.clientSecret != null) {
    throw new AuthdogError("client secret is not allowed");
  }
  const clientId = requireValue(input.clientId, "client id is required");
  const redirectUri = requireValue(input.redirectUri, "redirect URI is required");
  const issuer = normalizeIssuer(input.issuer);
  const scopes = input.scopes?.trim() || DEFAULT_SCOPES;

  const verifier = randomUrlSafe(32);
  const challenge = await sha256Base64Url(verifier);
  const state = randomUrlSafe(32);
  const nonce = randomUrlSafe(32);
  const discovery = await loadDiscovery(issuer, input.timeoutMs, input.userAgent);
  const authorizeUrl = buildAuthorizeUrl(discovery.authorizationEndpoint, {
    clientId,
    redirectUri,
    scopes,
    state,
    nonce,
    challenge,
  });

  const browser = input.browser ?? openSystemBrowser;
  const callback = await browser(authorizeUrl, redirectUri);
  if (callback == null) {
    return { status: "cancelled" };
  }

  const params = readCallback(callback, redirectUri);
  if (params.get("state") !== state) {
    throw new AuthenticationError("state mismatch");
  }
  const providerError = params.get("error");
  if (providerError) {
    throw new AuthenticationError(providerMessage(providerError, params.get("error_description")));
  }
  const code = params.get("code");
  if (!code) {
    throw new AuthenticationError("invalid callback");
  }

  const token = await exchangeCode({
    tokenEndpoint: discovery.tokenEndpoint,
    clientId,
    code,
    redirectUri,
    verifier,
    timeoutMs: input.timeoutMs,
    userAgent: input.userAgent,
  });
  const keys = await loadJwks(discovery.jwksUri, input.timeoutMs, input.userAgent);
  await verifyIdToken(token.idToken, {
    issuer,
    clientId,
    nonce,
    keys,
  });
  if (!accessTokenAudience(token.accessToken, clientId)) {
    throw new AuthenticationError("invalid access token");
  }

  return {
    status: "success",
    session: {
      accessToken: token.accessToken,
      idToken: token.idToken,
      refreshToken: token.refreshToken,
      expiresIn: token.expiresIn,
    },
  };
}

function requireValue(value: string, message: string): string {
  const trimmed = value.trim();
  if (!trimmed) {
    throw new AuthdogError(message);
  }
  return trimmed;
}

function normalizeIssuer(issuer: string): string {
  const trimmed = issuer.trim().replace(/\/+$/, "");
  if (!trimmed) {
    throw new AuthdogError("issuer is required");
  }
  let url: URL;
  try {
    url = new URL(trimmed);
  } catch {
    throw new AuthdogError("issuer must be http or https");
  }
  if ((url.protocol !== "http:" && url.protocol !== "https:") || !url.hostname) {
    throw new AuthdogError("issuer must be http or https");
  }
  return trimmed;
}

function buildAuthorizeUrl(
  authorizationEndpoint: string,
  input: {
    clientId: string;
    redirectUri: string;
    scopes: string;
    state: string;
    nonce: string;
    challenge: string;
  },
): string {
  const url = new URL(authorizationEndpoint);
  url.searchParams.set("client_id", input.clientId);
  url.searchParams.set("redirect_uri", input.redirectUri);
  url.searchParams.set("response_type", "code");
  url.searchParams.set("scope", input.scopes);
  url.searchParams.set("state", input.state);
  url.searchParams.set("nonce", input.nonce);
  url.searchParams.set("code_challenge", input.challenge);
  url.searchParams.set("code_challenge_method", "S256");
  return url.toString();
}

function readCallback(callback: string, redirectUri: string): URLSearchParams {
  let returned: URL;
  let expected: URL;
  try {
    returned = new URL(callback);
    expected = new URL(redirectUri);
  } catch {
    throw new AuthenticationError("redirect URI mismatch");
  }
  if (
    returned.protocol !== expected.protocol ||
    returned.host !== expected.host ||
    returned.pathname !== expected.pathname
  ) {
    throw new AuthenticationError("redirect URI mismatch");
  }
  return returned.searchParams;
}

function providerMessage(code: string, description: string | null): string {
  if (!/^[A-Za-z0-9_]+$/.test(code)) {
    throw new AuthenticationError("invalid callback");
  }
  if (description && description.length <= 200 && !description.includes("\n")) {
    return `${code}: ${description}`;
  }
  return code;
}

export async function discoverTokenEndpoint(
  issuer: string,
  timeoutMs: number,
  userAgent: string,
): Promise<string> {
  const discovery = await loadDiscovery(normalizeIssuer(issuer), timeoutMs, userAgent);
  return discovery.tokenEndpoint;
}

async function loadDiscovery(issuer: string, timeoutMs: number, userAgent: string): Promise<Discovery> {
  const cached = discoveryCache.get(issuer);
  if (cached) {
    return cached;
  }
  const { status, text } = await requestText({
    url: `${issuer}/.well-known/openid-configuration`,
    method: "GET",
    timeoutMs,
    userAgent,
    failure: "discovery failed",
  });
  if (status !== 200) {
    throw new AuthenticationError("discovery failed");
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new AuthenticationError("discovery failed");
  }
  if (!isRecord(parsed)) {
    throw new AuthenticationError("discovery failed");
  }
  const documentIssuer = parsed.issuer;
  const authorizationEndpoint = parsed.authorization_endpoint;
  const tokenEndpoint = parsed.token_endpoint;
  const jwksUri = parsed.jwks_uri;
  if (
    documentIssuer !== issuer ||
    !isHttpUrl(authorizationEndpoint) ||
    !isHttpUrl(tokenEndpoint) ||
    !isHttpUrl(jwksUri)
  ) {
    throw new AuthenticationError("discovery failed");
  }
  const discovery = {
    issuer,
    authorizationEndpoint,
    tokenEndpoint,
    jwksUri,
  };
  discoveryCache.set(issuer, discovery);
  return discovery;
}

async function loadJwks(jwksUri: string, timeoutMs: number, userAgent: string): Promise<Jwk[]> {
  const cached = jwksCache.get(jwksUri);
  if (cached) {
    return cached;
  }
  const { status, text } = await requestText({
    url: jwksUri,
    method: "GET",
    timeoutMs,
    userAgent,
    failure: "invalid ID token",
  });
  if (status !== 200) {
    throw new AuthenticationError("invalid ID token");
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(text);
  } catch {
    throw new AuthenticationError("invalid ID token");
  }
  if (!isRecord(parsed) || !Array.isArray(parsed.keys)) {
    throw new AuthenticationError("invalid ID token");
  }
  const keys = parsed.keys.filter(isRecord) as Jwk[];
  jwksCache.set(jwksUri, keys);
  return keys;
}

async function exchangeCode(input: {
  tokenEndpoint: string;
  clientId: string;
  code: string;
  redirectUri: string;
  verifier: string;
  timeoutMs: number;
  userAgent: string;
}): Promise<{
  accessToken: string;
  idToken: string;
  refreshToken: string | null;
  expiresIn: number | null;
}> {
  const body = new URLSearchParams({
    grant_type: "authorization_code",
    client_id: input.clientId,
    code: input.code,
    redirect_uri: input.redirectUri,
    code_verifier: input.verifier,
  });
  const { status, text } = await requestText({
    url: input.tokenEndpoint,
    method: "POST",
    timeoutMs: input.timeoutMs,
    userAgent: input.userAgent,
    body: body.toString(),
    contentType: "application/x-www-form-urlencoded",
    failure: "token exchange failed",
  });
  let parsed: unknown = null;
  try {
    parsed = JSON.parse(text);
  } catch {
    parsed = null;
  }
  if (status !== 200) {
    const code = isRecord(parsed) && typeof parsed.error === "string" ? parsed.error : "";
    if (/^[A-Za-z0-9_]+$/.test(code)) {
      throw new AuthenticationError(code);
    }
    throw new AuthenticationError("token exchange failed");
  }
  if (!isRecord(parsed) || typeof parsed.access_token !== "string" || typeof parsed.id_token !== "string") {
    throw new AuthenticationError("token exchange failed");
  }
  const refreshToken = typeof parsed.refresh_token === "string" ? parsed.refresh_token : null;
  const expiresIn = typeof parsed.expires_in === "number" ? parsed.expires_in : null;
  return {
    accessToken: parsed.access_token,
    idToken: parsed.id_token,
    refreshToken,
    expiresIn,
  };
}

async function verifyIdToken(
  token: string,
  expected: { issuer: string; clientId: string; nonce: string; keys: Jwk[] },
): Promise<void> {
  const parts = token.split(".");
  if (parts.length !== 3 || !parts[0] || !parts[1] || !parts[2]) {
    throw new AuthenticationError("invalid ID token");
  }
  const header = decodeJsonPart(parts[0]);
  const payload = decodeJsonPart(parts[1]);
  if (header.alg !== "RS256") {
    throw new AuthenticationError("invalid ID token");
  }
  const jwk = selectKey(expected.keys, header.kid);
  const signature = base64UrlDecode(parts[2]);
  const key = await crypto.subtle.importKey(
    "jwk",
    { kty: "RSA", n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["verify"],
  );
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5",
    key,
    bytesBuffer(signature),
    bytesBuffer(new TextEncoder().encode(`${parts[0]}.${parts[1]}`)),
  );
  if (!valid) {
    throw new AuthenticationError("invalid ID token");
  }
  const now = Math.floor(Date.now() / 1000);
  if (
    payload.iss !== expected.issuer ||
    !audienceMatches(payload.aud, expected.clientId) ||
    payload.nonce !== expected.nonce ||
    typeof payload.exp !== "number" ||
    payload.exp < now - 60
  ) {
    throw new AuthenticationError("invalid ID token");
  }
}

function accessTokenAudience(token: string, clientId: string): boolean {
  const parts = token.split(".");
  if (parts.length !== 3 || !parts[1]) {
    return false;
  }
  try {
    return audienceMatches(decodeJsonPart(parts[1]).aud, clientId);
  } catch {
    return false;
  }
}

function selectKey(keys: Jwk[], kid: unknown): Jwk {
  const rsa = keys.filter((key) => key.kty === "RSA" && key.n && key.e && (key.alg == null || key.alg === "RS256"));
  const match = typeof kid === "string" ? rsa.find((key) => key.kid === kid) : rsa.length === 1 ? rsa[0] : undefined;
  if (!match?.n || !match.e) {
    throw new AuthenticationError("invalid ID token");
  }
  return match;
}

function audienceMatches(audience: unknown, clientId: string): boolean {
  if (typeof audience === "string") {
    return audience === clientId;
  }
  return Array.isArray(audience) && audience.some((item) => item === clientId);
}

function decodeJsonPart(part: string): Record<string, unknown> {
  try {
    const parsed: unknown = JSON.parse(new TextDecoder().decode(base64UrlDecode(part)));
    if (!isRecord(parsed)) {
      throw new AuthenticationError("invalid ID token");
    }
    return parsed;
  } catch (error) {
    if (error instanceof AuthenticationError) {
      throw error;
    }
    throw new AuthenticationError("invalid ID token");
  }
}

function isHttpUrl(value: unknown): value is string {
  if (typeof value !== "string") {
    return false;
  }
  try {
    const url = new URL(value);
    return url.protocol === "http:" || url.protocol === "https:";
  } catch {
    return false;
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function randomUrlSafe(bytes: number): string {
  const buffer = new Uint8Array(bytes);
  crypto.getRandomValues(buffer);
  return base64UrlEncode(buffer);
}

async function sha256Base64Url(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return base64UrlEncode(new Uint8Array(digest));
}

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) {
    binary += String.fromCharCode(byte);
  }
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

function bytesBuffer(bytes: Uint8Array): ArrayBuffer {
  const copy = new ArrayBuffer(bytes.byteLength);
  new Uint8Array(copy).set(bytes);
  return copy;
}

function base64UrlDecode(value: string): Uint8Array {
  const padded = value.replaceAll("-", "+").replaceAll("_", "/") + "=".repeat((4 - (value.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) {
    bytes[index] = binary.charCodeAt(index);
  }
  return bytes;
}

async function requestText(input: {
  url: string;
  method: "GET" | "POST";
  timeoutMs: number;
  userAgent: string;
  body?: string;
  contentType?: string;
  failure: string;
}): Promise<{ status: number; text: string }> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), input.timeoutMs);
  try {
    const headers: Record<string, string> = {
      Accept: "application/json",
      "User-Agent": input.userAgent,
    };
    if (input.contentType) {
      headers["Content-Type"] = input.contentType;
    }
    const response = await fetch(input.url, {
      method: input.method,
      headers,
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
    throw new AuthenticationError(input.failure);
  } finally {
    clearTimeout(timer);
  }
}

async function openSystemBrowser(authorizeUrl: string, redirectUri: string): Promise<string | null> {
  try {
    const browser = (await import("expo-web-browser")) as ExpoWebBrowser;
    const result = await browser.openAuthSessionAsync(authorizeUrl, redirectUri);
    if (result.type === "success" && result.url) {
      return result.url;
    }
    if (result.type === "cancel" || result.type === "dismiss") {
      return null;
    }
    throw new AuthenticationError("browser failed");
  } catch (error) {
    if (error instanceof AuthdogError) {
      throw error;
    }
    throw new AuthenticationError("browser failed");
  }
}

interface ExpoWebBrowser {
  openAuthSessionAsync(
    url: string,
    redirectUrl?: string,
  ): Promise<{ type: string; url?: string }>;
}
