import { createServer } from "node:http";
import { describe, expect, it } from "vitest";
import { AuthdogClient, AuthdogError, AuthenticationError, USER_AGENT } from "../src/index.js";

let signingKey: CryptoKey | undefined;
let jwk: JsonWebKey | undefined;

async function signer(): Promise<{ key: CryptoKey; jwk: JsonWebKey }> {
  if (!signingKey || !jwk) {
    const pair = await crypto.subtle.generateKey(
      {
        name: "RSASSA-PKCS1-v1_5",
        modulusLength: 2048,
        publicExponent: new Uint8Array([1, 0, 1]),
        hash: "SHA-256",
      },
      true,
      ["sign"],
    );
    signingKey = pair.privateKey;
    jwk = await crypto.subtle.exportKey("jwk", pair.publicKey);
  }
  return { key: signingKey, jwk };
}

interface Captured {
  method: string;
  path: string;
  body: string;
  authorization?: string;
  userAgent?: string;
}

function header(value: string | string[] | undefined): string | undefined {
  return Array.isArray(value) ? value[0] : value;
}

function base64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

async function signJwt(payload: Record<string, unknown>): Promise<string> {
  const { key } = await signer();
  const header = base64url(new TextEncoder().encode(JSON.stringify({ alg: "RS256", kid: "test", typ: "JWT" })));
  const body = base64url(new TextEncoder().encode(JSON.stringify(payload)));
  const data = `${header}.${body}`;
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(data),
  );
  return `${data}.${base64url(new Uint8Array(signature))}`;
}

async function readBody(request: AsyncIterable<Uint8Array>): Promise<string> {
  const chunks: Uint8Array[] = [];
  for await (const chunk of request) chunks.push(chunk);
  const length = chunks.reduce((sum, chunk) => sum + chunk.length, 0);
  const out = new Uint8Array(length);
  let offset = 0;
  for (const chunk of chunks) {
    out.set(chunk, offset);
    offset += chunk.length;
  }
  return new TextDecoder().decode(out);
}

function listen(): Promise<{
  issuer: string;
  requests: Captured[];
  setNonce: (value: string) => void;
  setRefresh: (value: boolean) => void;
  close: () => Promise<void>;
}> {
  const requests: Captured[] = [];
  let nonce = "unset";
  let includeRefresh = true;
  const server = createServer(async (request, response) => {
    const url = new URL(request.url ?? "/", "http://127.0.0.1");
    const body = await readBody(request);
    requests.push({
      method: request.method ?? "",
      path: url.pathname,
      body,
      authorization: header(request.headers.authorization),
      userAgent: header(request.headers["user-agent"]),
    });
    const address = server.address();
    const port = address && typeof address !== "string" ? address.port : 0;
    const issuer = `http://127.0.0.1:${port}/env`;
    if (url.pathname === "/env/.well-known/openid-configuration") {
      response.end(
        JSON.stringify({
          issuer,
          authorization_endpoint: `${issuer}/authorize`,
          token_endpoint: `${issuer}/token`,
          jwks_uri: `${issuer}/jwks`,
        }),
      );
      return;
    }
    if (url.pathname === "/env/jwks") {
      const exported = (await signer()).jwk;
      response.end(
        JSON.stringify({
          keys: [{ kty: "RSA", use: "sig", alg: "RS256", kid: "test", n: exported.n, e: exported.e }],
        }),
      );
      return;
    }
    if (url.pathname === "/env/token") {
      const params = new URLSearchParams(body);
      if (params.get("code") === "again") {
        response.statusCode = 400;
        response.end(JSON.stringify({ error: "invalid_grant" }));
        return;
      }
      const token = await signJwt({
        iss: issuer,
        aud: "mobile-client",
        nonce,
        exp: Math.floor(Date.now() / 1000) + 3600,
        sub: "user-1",
      });
      response.end(
        JSON.stringify({
          access_token: token,
          id_token: token,
          ...(includeRefresh ? { refresh_token: "refresh-token-value", expires_in: 3600 } : {}),
        }),
      );
      return;
    }
    response.statusCode = 404;
    response.end("{}");
  });

  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      if (!address || typeof address === "string") {
        reject(new Error("stub did not bind"));
        return;
      }
      resolve({
        issuer: `http://127.0.0.1:${address.port}/env`,
        requests,
        setNonce(value: string) {
          nonce = value;
        },
        setRefresh(value: boolean) {
          includeRefresh = value;
        },
        close: () =>
          new Promise<void>((done, fail) => {
            server.close((error) => (error ? fail(error) : done()));
          }),
      });
    });
  });
}

type Stub = Awaited<ReturnType<typeof listen>>;

function client(issuer: string) {
  return new AuthdogClient({
    baseUrl: "https://api.authdog.com",
    apiKey: "api-key-value",
    timeout: 3_000,
  });
}

const redirectUri = "myapp://callback";

describe("signIn", () => {
  it("completes authorization code with PKCE and no client secret", async () => {
    const stub = await listen();
    try {
      let authorize = "";
      const result = await client(stub.issuer).signIn(
        { issuer: `${stub.issuer}/`, clientId: "mobile-client", redirectUri },
        async (authorizeUrl) => {
          authorize = authorizeUrl;
          const url = new URL(authorizeUrl);
          stub.setNonce(url.searchParams.get("nonce") ?? "");
          const state = url.searchParams.get("state");
          return `${redirectUri}?code=auth-code&state=${state}`;
        },
      );

      expect(result.status).toBe("success");
      if (result.status !== "success") return;
      const access = JSON.parse(
        new TextDecoder().decode(base64UrlDecode(result.session.accessToken.split(".")[1] ?? "")),
      ) as { aud: string };
      expect(access.aud).toBe("mobile-client");
      expect(result.session.refreshToken).toBe("refresh-token-value");
      expect(result.session.expiresIn).toBe(3600);
      expect(result.session.idToken.split(".").length).toBe(3);

      const url = new URL(authorize);
      expect(url.searchParams.get("response_type")).toBe("code");
      expect(url.searchParams.get("code_challenge_method")).toBe("S256");
      expect(url.searchParams.get("client_id")).toBe("mobile-client");
      expect(url.searchParams.get("redirect_uri")).toBe(redirectUri);
      expect(url.searchParams.get("scope")).toBe("openid email profile");
      expect(url.searchParams.get("nonce")).toBeTruthy();
      expect(authorize).not.toContain("client_secret");
      expect(authorize).not.toContain("code_verifier");
      expect(url.hostname).toBe("127.0.0.1");

      const token = stub.requests.find((request) => request.path === "/env/token");
      const form = new URLSearchParams(token?.body ?? "");
      expect(form.get("grant_type")).toBe("authorization_code");
      expect(form.get("code")).toBe("auth-code");
      expect(form.get("redirect_uri")).toBe(redirectUri);
      expect(form.get("client_id")).toBe("mobile-client");
      expect(form.has("client_secret")).toBe(false);
      expect(token?.body).not.toContain("api-key-value");
      expect(token?.authorization).toBeUndefined();
      expect(token?.userAgent).toBe(USER_AGENT);
      const verifier = form.get("code_verifier") ?? "";
      expect(verifier.length).toBeGreaterThanOrEqual(43);
      expect(verifier.length).toBeLessThanOrEqual(128);
      const digest = new Uint8Array(
        await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)),
      );
      expect(url.searchParams.get("code_challenge")).toBe(base64url(digest));

      const discovery = stub.requests.filter((request) =>
        request.path.endsWith("/.well-known/openid-configuration"),
      );
      stub.setNonce(url.searchParams.get("nonce") ?? "");
      await client(stub.issuer).signIn(
        { issuer: stub.issuer, clientId: "mobile-client", redirectUri },
        async (authorizeUrl) => {
          const next = new URL(authorizeUrl);
          stub.setNonce(next.searchParams.get("nonce") ?? "");
          return `${redirectUri}?code=auth-code&state=${next.searchParams.get("state")}`;
        },
      );
      const discoveryAfter = stub.requests.filter((request) =>
        request.path.endsWith("/.well-known/openid-configuration"),
      );
      expect(discoveryAfter).toHaveLength(discovery.length);
      expect(discovery).toHaveLength(1);
    } finally {
      await stub.close();
    }
  });

  it("returns a session when the token response has no refresh token", async () => {
    const stub = await listen();
    stub.setRefresh(false);
    try {
      const result = await client(stub.issuer).signIn(
        { issuer: stub.issuer, clientId: "mobile-client", redirectUri },
        async (authorizeUrl) => {
          const url = new URL(authorizeUrl);
          stub.setNonce(url.searchParams.get("nonce") ?? "");
          return `${redirectUri}?code=auth-code&state=${url.searchParams.get("state")}`;
        },
      );
      expect(result.status).toBe("success");
      if (result.status === "success") {
        expect(result.session.refreshToken).toBeNull();
        expect(result.session.expiresIn).toBeNull();
      }
    } finally {
      await stub.close();
    }
  });

  it("refuses a client secret before any request", async () => {
    const stub = await listen();
    try {
      const error = await capture(() =>
        client(stub.issuer).signIn(
          {
            issuer: stub.issuer,
            clientId: "mobile-client",
            redirectUri,
            clientSecret: "super-secret",
          },
          async () => null,
        ),
      );
      expect(error).toBeInstanceOf(AuthdogError);
      expect(error).not.toBeInstanceOf(AuthenticationError);
      expect((error as Error).message).toBe("client secret is not allowed");
      expect(stub.requests).toHaveLength(0);
    } finally {
      await stub.close();
    }
  });

  it("rejects a callback state that does not match", async () => {
    const stub = await listen();
    try {
      const error = await capture(() =>
        client(stub.issuer).signIn(
          { issuer: stub.issuer, clientId: "mobile-client", redirectUri },
          async () => `${redirectUri}?code=auth-code&state=other-state`,
        ),
      );
      expect(error).toBeInstanceOf(AuthenticationError);
      expect((error as Error).message).toBe("state mismatch");
      expect(stub.requests.some((request) => request.path === "/env/token")).toBe(false);
    } finally {
      await stub.close();
    }
  });

  it("returns the provider error code and keeps no tokens", async () => {
    const stub = await listen();
    try {
      const error = await capture(() =>
        client(stub.issuer).signIn(
          { issuer: stub.issuer, clientId: "mobile-client", redirectUri },
          async (authorizeUrl) => {
            const state = new URL(authorizeUrl).searchParams.get("state");
            return `${redirectUri}?error=access_denied&state=${state}`;
          },
        ),
      );
      expect(error).toBeInstanceOf(AuthenticationError);
      expect((error as Error).message).toContain("access_denied");
      expect(stub.requests.some((request) => request.path === "/env/token")).toBe(false);
    } finally {
      await stub.close();
    }
  });

  it("treats a failed code exchange as an authentication error", async () => {
    const stub = await listen();
    try {
      const error = await capture(() =>
        client(stub.issuer).signIn(
          { issuer: stub.issuer, clientId: "mobile-client", redirectUri },
          async (authorizeUrl) => {
            const state = new URL(authorizeUrl).searchParams.get("state");
            return `${redirectUri}?code=again&state=${state}`;
          },
        ),
      );
      expect(error).toBeInstanceOf(AuthenticationError);
      expect((error as Error).message).toBe("invalid_grant");
    } finally {
      await stub.close();
    }
  });

  it("cancel leaves no token and the next attempt uses a new state", async () => {
    const stub = await listen();
    try {
      const states: string[] = [];
      const browser = async (authorizeUrl: string) => {
        states.push(new URL(authorizeUrl).searchParams.get("state") ?? "");
        return null;
      };
      const first = await client(stub.issuer).signIn(
        { issuer: stub.issuer, clientId: "mobile-client", redirectUri },
        browser,
      );
      const second = await client(stub.issuer).signIn(
        { issuer: stub.issuer, clientId: "mobile-client", redirectUri },
        browser,
      );
      expect(first).toEqual({ status: "cancelled" });
      expect(second).toEqual({ status: "cancelled" });
      expect(states).toHaveLength(2);
      expect(states[0]).not.toBe(states[1]);
      expect(stub.requests.some((request) => request.path === "/env/token")).toBe(false);
    } finally {
      await stub.close();
    }
  });
});

function base64UrlDecode(value: string): Uint8Array {
  const padded = value.replaceAll("-", "+").replaceAll("_", "/") + "=".repeat((4 - (value.length % 4)) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
  return bytes;
}

async function capture(run: () => Promise<unknown>): Promise<unknown> {
  try {
    await run();
    return undefined;
  } catch (error) {
    return error;
  }
}
