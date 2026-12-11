export class AuthdogError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "AuthdogError";
  }
}

export class AuthenticationError extends AuthdogError {
  constructor(message: string) {
    super(message);
    this.name = "AuthenticationError";
  }
}

export class APIError extends AuthdogError {
  readonly statusCode?: number;

  constructor(message: string, statusCode?: number) {
    super(message);
    this.name = "APIError";
    this.statusCode = statusCode;
  }
}
