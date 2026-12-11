declare module "expo-web-browser" {
  export function openAuthSessionAsync(
    url: string,
    redirectUrl?: string,
  ): Promise<{ type: string; url?: string }>;
}
