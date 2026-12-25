/** The error format and body limits every endpoint shares (docs/protocol.md, section 5). */

const STATUS = {
  bad_request: 400,
  unauthorized: 401,
  forbidden: 403,
  not_found: 404,
  conflict: 409,
  stale_epoch: 409,
  stale_settings: 409,
  unpaired: 410,
  too_large: 413,
  rate_limited: 429,
  server_error: 500,
} as const;

export type ErrorCode = keyof typeof STATUS;

/** An error the client is meant to see. The message must never quote anything the client sent. */
export class ApiError extends Error {
  override readonly name = "ApiError";
  readonly status: number;

  constructor(
    readonly code: ErrorCode,
    message: string,
    readonly options: { status?: number; retryAfter?: number } = {},
  ) {
    super(message);
    this.status = options.status ?? STATUS[code];
  }
}

// Responses hold private data and URLSession caches GET requests on its own.
const NO_STORE = { "cache-control": "no-store" };

export function json(data: unknown, status = 200): Response {
  return Response.json(data, { status, headers: NO_STORE });
}

export function noContent(): Response {
  return new Response(null, { status: 204, headers: NO_STORE });
}

export function binary(data: ArrayBuffer): Response {
  return new Response(data, { headers: { ...NO_STORE, "content-type": "application/octet-stream" } });
}

/** Of all kinds of text this is the one that is passed on piece by piece: nothing on the way compresses or collects it. */
export function eventStream(body: ReadableStream<Uint8Array>): Response {
  return new Response(body, { headers: { ...NO_STORE, "content-type": "text/event-stream" } });
}

/** Turns anything thrown into a response. Unexpected errors are logged without their message, which may quote data. */
export function errorResponse(error: unknown, where: string): Response {
  let known: ApiError;
  if (error instanceof ApiError) {
    known = error;
  } else {
    known = new ApiError("server_error", "something went wrong");
    const frames = error instanceof Error ? (error.stack ?? "").split("\n").filter((line) => /^\s+at /.test(line)) : [];
    log("unexpected error", {
      where,
      name: error instanceof Error ? error.name : typeof error,
      stack: frames.slice(0, 8).map((line) => line.trim()).join(" | "),
    });
  }
  const response = json({ error: { code: known.code, message: known.message } }, known.status);
  if (known.options.retryAfter !== undefined) response.headers.set("retry-after", String(known.options.retryAfter));
  return response;
}

/** Reads a body of at most `limit` bytes; anything longer is refused without being kept in memory. */
export async function readBody(request: Request, limit: number): Promise<ArrayBuffer> {
  const tooLarge = () => new ApiError("too_large", `the request body may have at most ${limit} bytes`);
  if (Number(request.headers.get("content-length") ?? 0) > limit) throw tooLarge();
  if (!request.body) return new ArrayBuffer(0);

  const chunks: Uint8Array[] = [];
  let size = 0;
  const reader = request.body.getReader();
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > limit) {
      await reader.cancel();
      throw tooLarge();
    }
    chunks.push(value);
  }

  const body = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    body.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return body.buffer;
}

/** One JSON line per entry. Callers pass kinds, counts and statuses only: never bodies, tokens, IDs or addresses. */
export function log(event: string, fields: Record<string, string | number | boolean> = {}): void {
  console.log(JSON.stringify({ event, ...fields }));
}
