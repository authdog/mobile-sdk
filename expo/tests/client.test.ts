import { describe, expect, it } from "vitest";
import { AuthdogClient, AuthdogError, USER_AGENT } from "../src/index.js";

describe("AuthdogClient", () => {
  it("strips a trailing slash and defaults the timeout to 10 seconds", () => {
    const client = new AuthdogClient({
      baseUrl: "https://api.authdog.com/",
      apiKey: "super-secret-key",
    });

    expect(client.baseUrl).toBe("https://api.authdog.com");
    expect(client.timeout).toBe(10_000);
    expect(client.apiKey).toBe("super-secret-key");
    expect(client.userAgent).toBe(USER_AGENT);
    expect(client.userAgent).not.toContain("super-secret-key");
  });

  it("rejects an empty base URL", () => {
    expect(() => new AuthdogClient({ baseUrl: "  " })).toThrow(AuthdogError);
    expect(() => new AuthdogClient({ baseUrl: "  " })).toThrow(
      "base URL is required",
    );
  });

  it("rejects a base URL that is not http or https", () => {
    expect(() => new AuthdogClient({ baseUrl: "api.authdog.com" })).toThrow(
      "base URL must be http or https",
    );
  });
});
