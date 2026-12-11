import { createServer } from "node:http";
import { describe, expect, it } from "vitest";
import {
  APIError,
  AuthdogClient,
  AuthenticationError,
  USER_AGENT,
} from "../src/index.js";

const PROFILE = JSON.stringify({
  meta: { code: 200, message: "Success" },
  session: { remainingSeconds: 3600 },
  user: {
    id: "user-1",
    externalId: "google-oauth20:1",
    userName: "ada",
    displayName: "Ada Lovelace",
    nickName: null,
    profileUrl: null,
    title: null,
    userType: null,
    preferredLanguage: null,
    locale: "en",
    timezone: null,
    active: true,
    names: {
      id: "name-1",
      formatted: null,
      familyName: "Lovelace",
      givenName: "Ada",
      middleName: null,
      honorificPrefix: null,
      honorificSuffix: null,
    },
    photos: [{ id: "photo-1", value: "https://example.com/a.jpg", type: "photo" }],
    phoneNumbers: [{ id: "phone-1", value: "+15555550100", type: "mobile" }],
    addresses: [{ locality: "London" }],
    emails: [{ id: "email-1", value: "ada@example.com", type: "work" }],
    verifications: [
      {
        id: "ver-1",
        email: "ada@example.com",
        verified: true,
        createdAt: "2024-01-01T00:00:00.000Z",
        updatedAt: "2024-01-02T00:00:00.000Z",
      },
    ],
    provider: "google-oauth20",
    createdAt: "2023-04-01T20:27:30.924Z",
    updatedAt: "2025-10-05T10:12:33.000Z",
    environmentId: "env-1",
  },
});

interface CapturedRequest {
  url: string;
  authorization?: string;
  accept?: string;
  userAgent?: string;
}

function header(value: string | string[] | undefined): string | undefined {
  return Array.isArray(value) ? value[0] : value;
}

function listen(status: number, body: string): Promise<{
  baseUrl: string;
  requests: CapturedRequest[];
  close: () => Promise<void>;
}> {
  const requests: CapturedRequest[] = [];
  const server = createServer((request, response) => {
    requests.push({
      url: request.url ?? "",
      authorization: header(request.headers.authorization),
      accept: header(request.headers.accept),
      userAgent: header(request.headers["user-agent"]),
    });
    response.statusCode = status;
    response.setHeader("content-type", "application/json");
    response.end(body);
  });

  return new Promise((resolve, reject) => {
    server.once("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      if (!address || typeof address === "string") {
        reject(new Error("stub did not bind a port"));
        return;
      }
      resolve({
        baseUrl: `http://127.0.0.1:${address.port}`,
        requests,
        close: () =>
          new Promise((done, fail) => {
            server.close((error) => (error ? fail(error) : done()));
          }),
      });
    });
  });
}

async function withStub(
  status: number,
  body: string,
  run: (baseUrl: string, requests: CapturedRequest[]) => Promise<void>,
) {
  const stub = await listen(status, body);
  try {
    await run(stub.baseUrl, stub.requests);
  } finally {
    await stub.close();
  }
}

function client(baseUrl: string, timeout = 3_000) {
  return new AuthdogClient({
    baseUrl: `${baseUrl}/`,
    apiKey: "api-key-value",
    timeout,
  });
}

async function capture(run: () => Promise<unknown>): Promise<unknown> {
  try {
    await run();
    return undefined;
  } catch (error) {
    return error;
  }
}

describe("getUserInfo", () => {
  it("reads the profile and sends the access token once", async () => {
    await withStub(200, PROFILE, async (baseUrl, requests) => {
      const authdog = client(baseUrl);
      const profile = await authdog.getUserInfo("access-token-value");

      expect(profile.user.displayName).toBe("Ada Lovelace");
      expect(profile.user.emails[0]?.value).toBe("ada@example.com");
      expect(profile.session.remainingSeconds).toBe(3600);
      expect(profile.user.names.givenName).toBe("Ada");
      expect(profile.user.names.familyName).toBe("Lovelace");
      expect(profile.user.nickName).toBeNull();
      expect(profile.user.phoneNumbers[0]?.value).toBe("+15555550100");
      expect(profile.meta).toEqual({ code: 200, message: "Success" });

      expect(requests).toHaveLength(1);
      expect(requests[0]?.url).toBe("/v1/userinfo");
      expect(requests[0]?.authorization).toBe("Bearer access-token-value");
      expect(requests[0]?.authorization).not.toContain("api-key-value");
      expect(requests[0]?.accept).toBe("application/json");
      expect(requests[0]?.userAgent).toBe(USER_AGENT);
      expect(requests[0]?.userAgent).toBe("authdog-expo-sdk/0.1.0");
      expect(requests[0]?.userAgent).not.toContain("api-key-value");
      expect(requests[0]?.userAgent).not.toContain("access-token-value");
    });
  });

  it("maps 401 to the authentication error", async () => {
    await withStub(401, JSON.stringify({ error: "GraphQL query failed" }), async (baseUrl) => {
      const error = await capture(() => client(baseUrl).getUserInfo("access-token-value"));
      expect(error).toBeInstanceOf(AuthenticationError);
      expect((error as Error).message).toBe("Unauthorized - invalid or expired token");
    });
  });

  it("maps the GraphQL server failure", async () => {
    await withStub(500, JSON.stringify({ error: "GraphQL query failed" }), async (baseUrl) => {
      const error = await capture(() => client(baseUrl).getUserInfo("access-token-value"));
      expect(error).toBeInstanceOf(APIError);
      expect(error).not.toBeInstanceOf(AuthenticationError);
      expect((error as Error).message).toBe("GraphQL query failed");
    });
  });

  it("maps the fetch-user-info server failure", async () => {
    await withStub(
      500,
      JSON.stringify({ error: "Failed to fetch user info" }),
      async (baseUrl) => {
        const error = await capture(() => client(baseUrl).getUserInfo("access-token-value"));
        expect(error).toBeInstanceOf(APIError);
        expect((error as Error).message).toBe("Failed to fetch user info");
      },
    );
  });

  it("includes the status code for another HTTP failure", async () => {
    await withStub(404, JSON.stringify({ error: "missing" }), async (baseUrl) => {
      const error = await capture(() => client(baseUrl).getUserInfo("access-token-value"));
      expect(error).toBeInstanceOf(APIError);
      expect((error as APIError).message).toBe("HTTP error 404");
      expect((error as APIError).statusCode).toBe(404);
    });
  });

  it("reports a dropped connection as an API error", async () => {
    const stub = await listen(200, PROFILE);
    const baseUrl = stub.baseUrl;
    await stub.close();
    const error = await capture(() =>
      new AuthdogClient({ baseUrl, timeout: 2_000 }).getUserInfo("access-token-value"),
    );
    expect(error).toBeInstanceOf(APIError);
    expect((error as Error).message.startsWith("Request failed:")).toBe(true);
  });

  it("rejects a success body that is not the profile", async () => {
    await withStub(200, "not-json", async (baseUrl) => {
      const error = await capture(() => client(baseUrl).getUserInfo("access-token-value"));
      expect(error).toBeInstanceOf(APIError);
      expect((error as Error).message).toBe("Failed to parse response: invalid profile");
    });
    await withStub(200, JSON.stringify({ ok: true }), async (baseUrl) => {
      const error = await capture(() => client(baseUrl).getUserInfo("access-token-value"));
      expect(error).toBeInstanceOf(APIError);
      expect((error as Error).message).toBe("Failed to parse response: invalid profile");
    });
  });

  it("keeps an empty access token ahead of the API key", async () => {
    await withStub(401, "{}", async (baseUrl, requests) => {
      const error = await capture(() => client(baseUrl).getUserInfo(""));
      expect(error).toBeInstanceOf(AuthenticationError);
      expect(["Bearer", "Bearer "]).toContain(requests[0]?.authorization);
      expect(requests[0]?.authorization).not.toContain("api-key-value");
    });
  });
});
