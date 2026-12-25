/** Every endpoint once, shared by the Worker (body limits, finding the couple) and the Durable Object (dispatch). */

import { LIMITS } from "./protocol";

const SMALL = 8 * 1024;
/** A full box in base64url plus the fields around it. */
const BOXED = 96 * 1024;

/**
 * How the Worker finds the couple a request belongs to:
 * `token` from the bearer token, `invite` from the inviteId in the body, `couple` from the coupleId in the body.
 */
type Locate = "none" | "new" | "token" | "invite" | "couple";

interface Endpoint {
  method: "GET" | "POST" | "PUT" | "DELETE";
  /** `*` stands for one path segment, handed to the handler. */
  path: string;
  locate: Locate;
  maxBody: number;
}

const ENDPOINTS = {
  health: { method: "GET", path: "/healthz", locate: "none", maxBody: 0 },
  apnsCheck: { method: "POST", path: "/admin/apns-check", locate: "none", maxBody: SMALL },

  createCouple: { method: "POST", path: "/v1/couples", locate: "new", maxBody: SMALL },
  createInvite: { method: "POST", path: "/v1/invites", locate: "token", maxBody: SMALL },
  claimInvite: { method: "POST", path: "/v1/invites/claim", locate: "invite", maxBody: SMALL },
  confirmInvite: { method: "POST", path: "/v1/invites/confirm", locate: "token", maxBody: SMALL },
  cancelInvite: { method: "POST", path: "/v1/invites/cancel", locate: "token", maxBody: SMALL },
  getInvite: { method: "GET", path: "/v1/invites/*", locate: "token", maxBody: 0 },
  createDevice: { method: "POST", path: "/v1/devices", locate: "token", maxBody: SMALL },
  recover: { method: "POST", path: "/v1/recover", locate: "couple", maxBody: SMALL },
  putPushTokens: { method: "PUT", path: "/v1/devices/me/push", locate: "token", maxBody: SMALL },
  getCouple: { method: "GET", path: "/v1/couple", locate: "token", maxBody: 0 },
  deleteCouple: { method: "DELETE", path: "/v1/couple", locate: "token", maxBody: SMALL },

  postEvent: { method: "POST", path: "/v1/events", locate: "token", maxBody: BOXED },
  getEvents: { method: "GET", path: "/v1/events", locate: "token", maxBody: 0 },
  postReceipts: { method: "POST", path: "/v1/receipts", locate: "token", maxBody: BOXED },

  putState: { method: "PUT", path: "/v1/state/*", locate: "token", maxBody: BOXED },
  getState: { method: "GET", path: "/v1/state", locate: "token", maxBody: 0 },
  deleteState: { method: "DELETE", path: "/v1/state/*", locate: "token", maxBody: SMALL },

  putBlob: { method: "PUT", path: "/v1/blobs/*", locate: "token", maxBody: LIMITS.blobBytes },
  getBlob: { method: "GET", path: "/v1/blobs/*", locate: "token", maxBody: 0 },

  postLive: { method: "POST", path: "/v1/live/*", locate: "token", maxBody: SMALL },
  getLive: { method: "GET", path: "/v1/live/*", locate: "token", maxBody: 0 },

  requestLocation: { method: "POST", path: "/v1/location/request", locate: "token", maxBody: SMALL },
} as const satisfies Record<string, Endpoint>;

export type RouteName = keyof typeof ENDPOINTS;

export interface Route extends Endpoint {
  name: RouteName;
  /** The segment that matched `*`, or an empty string. */
  param: string;
}

const EXACT = new Map<string, RouteName>();
const WITH_PARAM = new Map<string, RouteName>();
for (const [name, { method, path }] of Object.entries(ENDPOINTS) as [RouteName, Endpoint][]) {
  if (path.endsWith("/*")) WITH_PARAM.set(`${method} ${path.slice(0, -1)}`, name);
  else EXACT.set(`${method} ${path}`, name);
}

export function matchRoute(method: string, pathname: string): Route | undefined {
  const exact = EXACT.get(`${method} ${pathname}`);
  if (exact) return { ...ENDPOINTS[exact], name: exact, param: "" };
  const cut = pathname.lastIndexOf("/") + 1;
  const param = pathname.slice(cut);
  const name = WITH_PARAM.get(`${method} ${pathname.slice(0, cut)}`);
  return name && param ? { ...ENDPOINTS[name], name, param } : undefined;
}
