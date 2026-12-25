import { checkConnection } from "./apns";
import { ApnsTokenCache } from "./apns-token";
import { codesMatch, parseBearer, randomId } from "./auth";
import { Couple } from "./couple";
import { utf8 } from "./encoding";
import type { Env } from "./env";
import { ApiError, errorResponse, json, readBody } from "./http";
import { PROTOCOL_VERSION } from "./protocol";
import { matchRoute, type Route } from "./routes";
import { bytes, parseObject, text } from "./validate";

export { ApnsTokenCache, Couple };

export default {
  async fetch(request, env): Promise<Response> {
    const url = new URL(request.url);
    const route = matchRoute(request.method, url.pathname);
    try {
      if (!route) throw new ApiError("not_found", "there is no such endpoint");
      return await handle(request, url, route, env);
    } catch (error) {
      if (request.signal.aborted) return new Response(null, { status: 499 }); // The client hung up, which is no error.
      return errorResponse(error, route?.name ?? "unknown");
    }
  },
} satisfies ExportedHandler<Env>;

async function handle(request: Request, url: URL, route: Route, env: Env): Promise<Response> {
  switch (route.name) {
    case "health":
      return json({ ok: true, protocol: PROTOCOL_VERSION });
    case "apnsCheck":
      await requireCode(request.headers.get("authorization")?.replace(/^bearer +/i, ""), env.ADMIN_CODE, "admin");
      return json(
        await checkConnection().catch((error: unknown) => {
          const name = error instanceof Error ? error.name : "unknown";
          throw new ApiError("server_error", `Apple could not be reached (${name})`, { status: 502 });
        }),
      );
  }
  const body = route.maxBody > 0 ? await readBody(request, route.maxBody) : new ArrayBuffer(0);
  const { coupleId, forwarded } = await findCouple(request, route, body, env);
  return askCouple(env, coupleId, request, url, forwarded ?? body);
}

/** Every couple has its own Durable Object, named by its coupleId. */
async function findCouple(
  request: Request,
  route: Route,
  body: ArrayBuffer,
  env: Env,
): Promise<{ coupleId: string; forwarded?: Uint8Array<ArrayBuffer> }> {
  switch (route.locate) {
    case "new": {
      const input = parseObject(body);
      await requireCode(input.signupCode, env.SIGNUP_CODE, "sign-up");
      const coupleId = randomId();
      return { coupleId, forwarded: utf8(JSON.stringify({ coupleId, recoveryHash: input.recoveryHash, device: input.device })) };
    }
    case "invite": {
      const [coupleId = "", id = ""] = text(parseObject(body), "inviteId").split(".");
      if (!/^[\w-]{22}$/.test(coupleId) || !/^[\w-]{22}$/.test(id)) throw new ApiError("not_found", "there is no such invite");
      return { coupleId };
    }
    case "couple":
      return { coupleId: bytes(parseObject(body), "coupleId", 16) };
    default: {
      const token = parseBearer(request.headers.get("authorization"));
      if (!token) throw new ApiError("unauthorized", "a bearer token is required");
      return { coupleId: token.coupleId };
    }
  }
}

async function askCouple(env: Env, coupleId: string, request: Request, url: URL, body: ArrayBuffer | Uint8Array<ArrayBuffer>): Promise<Response> {
  const couple = env.COUPLE.get(env.COUPLE.idFromName(coupleId));
  // Only what the object needs: no addresses, no other headers. The signal tells it when the client hangs up.
  const headers = new Headers();
  const authorization = request.headers.get("authorization");
  if (authorization) headers.set("authorization", authorization);
  const init: RequestInit = { method: request.method, headers, signal: request.signal };
  if (request.method !== "GET") init.body = body;
  return couple.fetch(new Request(url, init));
}

/** A code that is not configured can never match, so a server without secrets lets nobody in. */
async function requireCode(given: unknown, expected: string | undefined, what: string): Promise<void> {
  if (typeof given !== "string" || !expected || !(await codesMatch(given, expected))) {
    throw new ApiError("forbidden", `the ${what} code is not valid`);
  }
}
