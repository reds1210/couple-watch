/** HTTP for docs/protocol.md, section 5, including what a client has to do about each error. */

const REFUSALS = [
  "bad_request",
  "unauthorized",
  "forbidden",
  "not_found",
  "conflict",
  "stale_epoch",
  "stale_settings",
  "unpaired",
  "too_large",
] as const;
export type Refusal = (typeof REFUSALS)[number];

export class ApiError extends Error {
  override readonly name = "ApiError";
  readonly status: number;
  /**
   * Set when it is really the server that refuses, so that the same request would get the same answer again. A 4xx
   * without one of these codes comes from something on the way, or from a wrong address, and counts as a bad connection.
   */
  readonly refusal: Refusal | undefined;

  constructor(status: number, code: string, message: string) {
    super(`${status} ${code}: ${message}`);
    this.status = status;
    this.refusal = status < 500 ? REFUSALS.find((known) => known === code) : undefined;
  }
}

export const isRefusal = (error: unknown, refusal?: Refusal): boolean =>
  error instanceof ApiError && error.refusal !== undefined && (refusal === undefined || error.refusal === refusal);

export interface RequestOptions {
  token?: string;
  /** An object is sent as JSON, bytes as they are. */
  body?: object | Uint8Array<ArrayBuffer>;
  signal?: AbortSignal;
  /** How long the server may hold the request, in seconds. */
  wait?: number;
  /** How often to try in total when the server or the network fails. */
  attempts?: number;
}

const sleep = (ms: number, signal?: AbortSignal) =>
  new Promise<void>((resolve, reject) => {
    signal?.throwIfAborted();
    const abort = () => {
      clearTimeout(timer);
      reject(signal!.reason);
    };
    const timer = setTimeout(() => {
      signal?.removeEventListener("abort", abort);
      resolve();
    }, ms);
    signal?.addEventListener("abort", abort, { once: true });
  });

export class Api {
  readonly server: string;

  constructor(server: string) {
    this.server = server.replace(/\/+$/, "");
  }

  /** Returns the parsed JSON, or bytes when the answer is binary. */
  async request<T>(method: string, path: string, options: RequestOptions = {}): Promise<T> {
    const { attempts = 5, signal } = options;
    for (let attempt = 1; ; attempt++) {
      let retryAfterMs = 500 * 2 ** (attempt - 1) * (0.75 + Math.random() / 2);
      try {
        const response = await this.send(method, path, options);
        if (response.ok) return (await read(response)) as T;
        if (response.status === 429) retryAfterMs = 1000 * Number(response.headers.get("retry-after") ?? 1);
        throw await toError(response);
      } catch (error) {
        if (isRefusal(error) || signal?.aborted || attempt >= attempts) throw error;
      }
      await sleep(retryAfterMs, signal);
    }
  }

  private send(method: string, path: string, { token, body, signal, wait = 0 }: RequestOptions): Promise<Response> {
    const headers = new Headers();
    if (token) headers.set("authorization", `Bearer ${token}`);
    const timeout = AbortSignal.timeout((wait + 30) * 1000);
    const init: RequestInit = { method, headers, signal: signal ? AbortSignal.any([signal, timeout]) : timeout };
    if (body !== undefined) {
      const binary = body instanceof Uint8Array;
      headers.set("content-type", binary ? "application/octet-stream" : "application/json");
      init.body = binary ? body : JSON.stringify(body);
    }
    return fetch(this.server + path, init);
  }
}

async function read(response: Response): Promise<unknown> {
  if (response.status === 204) return undefined;
  if (response.headers.get("content-type")?.startsWith("application/json")) return response.json();
  return new Uint8Array(await response.arrayBuffer());
}

async function toError(response: Response): Promise<ApiError> {
  const body = (await response.json().catch(() => undefined)) as { error?: { code?: string; message?: string } } | undefined;
  return new ApiError(response.status, body?.error?.code ?? "unknown", body?.error?.message ?? "no explanation");
}
