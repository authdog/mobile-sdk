declare module "node:http" {
  export interface IncomingMessage extends AsyncIterable<Uint8Array> {
    method?: string;
    url?: string;
    headers: Record<string, string | string[] | undefined>;
  }

  export interface ServerResponse {
    statusCode: number;
    setHeader(name: string, value: string): void;
    end(body: string): void;
  }

  export interface Server {
    listen(port: number, hostname: string, listeningListener: () => void): void;
    once(event: "error", listener: (error: Error) => void): void;
    address(): { port: number } | string | null;
    close(callback: (error?: Error) => void): void;
  }

  export function createServer(
    requestListener: (request: IncomingMessage, response: ServerResponse) => void,
  ): Server;
}
