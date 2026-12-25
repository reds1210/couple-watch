/**
 * Sending pushes to Apple (docs/protocol.md, section 6).
 *
 * Only `fetch` and WebCrypto are used, nothing specific to Cloudflare, because this file may move to Node later.
 * There, pass a `fetch` that speaks HTTP/2: Apple accepts nothing else.
 */

import { toBase64url, utf8 } from "./encoding";

export type ApnsEnvironment = "sandbox" | "production";

const HOSTS: Record<ApnsEnvironment, string> = {
  sandbox: "api.sandbox.push.apple.com",
  production: "api.push.apple.com",
};

/** Apple's limit for a whole payload, in bytes. */
export const MAX_PAYLOAD_BYTES = 4096;

const TIMEOUT_MS = 10_000;

export interface ApnsKey {
  /** Contents of the `.p8` file. */
  p8: string;
  keyId: string;
  teamId: string;
}

/** Creates a provider token (a JWT signed with ES256). Apple accepts it for an hour. */
export async function createProviderToken(key: ApnsKey, now: number): Promise<string> {
  const part = (value: object) => toBase64url(utf8(JSON.stringify(value)));
  const unsigned = `${part({ alg: "ES256", kid: key.keyId })}.${part({ iss: key.teamId, iat: Math.floor(now / 1000) })}`;
  const algorithm = { name: "ECDSA", namedCurve: "P-256" };
  const privateKey = await crypto.subtle.importKey("pkcs8", decodePem(key.p8), algorithm, false, ["sign"]);
  const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, privateKey, utf8(unsigned));
  return `${unsigned}.${toBase64url(new Uint8Array(signature))}`;
}

/** Also accepts a key whose line breaks were pasted as `\n`. */
function decodePem(pem: string): Uint8Array<ArrayBuffer> {
  const base64 = pem.replace(/-----[^-]+-----/g, "").replace(/\\n|\s/g, "");
  return Uint8Array.from(atob(base64), (char) => char.charCodeAt(0));
}

export type PushKind = "alert" | "widgets" | "location";
export type PushTarget = "phone" | "watch";

function topic(bundleId: string, kind: PushKind, target: PushTarget): string {
  const app = target === "watch" ? `${bundleId}.watchkitapp` : bundleId;
  switch (kind) {
    case "alert":
      return app;
    case "widgets":
      return `${app}.push-type.widgets`;
    case "location":
      return `${bundleId}.location-query`;
  }
}

export interface Push {
  kind: PushKind;
  target: PushTarget;
  environment: ApnsEnvironment;
  deviceToken: string;
  payload: string;
  /** Pushes with the same value replace each other, on the phone as well as on the watch it is mirrored to. */
  collapseId?: string;
}

export interface PushResult {
  /** `gone` means that Apple does not know the device token (any more), so it should be deleted. */
  outcome: "sent" | "gone" | "failed";
  /** 0 when there was no answer at all. */
  status: number;
  reason: string;
}

export async function sendPush(
  push: Push,
  credentials: { bundleId: string; providerToken: string },
  fetcher: typeof fetch = fetch,
): Promise<PushResult> {
  const headers: Record<string, string> = {
    authorization: `bearer ${credentials.providerToken}`,
    "apns-push-type": push.kind,
    "apns-topic": topic(credentials.bundleId, push.kind, push.target),
    "apns-priority": "10",
  };
  if (push.collapseId) headers["apns-collapse-id"] = push.collapseId;
  // Apple stores a single notification per app while a device is offline. A stale widget or location push must not take
  // the place of a touch, so those are delivered now or never.
  if (push.kind !== "alert") headers["apns-expiration"] = "0";

  const send = () =>
    fetcher(`https://${HOSTS[push.environment]}/3/device/${push.deviceToken}`, {
      method: "POST",
      headers,
      body: push.payload,
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });

  let response: Response;
  try {
    // A pooled connection may have been closed by the other side, which only shows when it is used.
    response = await send().catch(send);
  } catch (error) {
    return { outcome: "failed", status: 0, reason: error instanceof Error ? error.name : "unknown" };
  }
  const reason = await readReason(response);
  if (response.ok) return { outcome: "sent", status: response.status, reason };
  const gone = response.status === 410 || reason === "BadDeviceToken";
  return { outcome: gone ? "gone" : "failed", status: response.status, reason };
}

/** Apple's error code, e.g. `BadDeviceToken`; empty after a success. */
async function readReason(response: Response): Promise<string> {
  const body = await response.text().catch(() => "");
  try {
    return /^\w{1,64}$/.exec(String(JSON.parse(body).reason))?.[0] ?? "";
  } catch {
    return "";
  }
}

/**
 * Asks Apple for nothing, without credentials. The answer `403 MissingProviderToken` proves that pushes can get from here
 * to Apple, before there is an Apple account.
 */
export async function checkConnection(fetcher: typeof fetch = fetch): Promise<{ status: number; reason: string }> {
  const response = await fetcher(`https://${HOSTS.production}/3/device/${"0".repeat(64)}`, {
    method: "POST",
    body: "{}",
    signal: AbortSignal.timeout(TIMEOUT_MS),
  });
  return { status: response.status, reason: await readReason(response) };
}

export interface PushedEvent {
  seq: number;
  id: string;
  sender: string;
  epoch: number;
  notify: "touch" | "message" | "urgent";
  /** When the server got it, in Unix milliseconds. Shows how long the push took. */
  at: number;
  box: string;
  /** Set when this is the newest of so many events that waited for the end of the quiet hours. */
  count?: number;
}

/**
 * The payload for an event. Apple and the server only see general texts; the notification extension decrypts the box
 * and rewrites them. A box that does not fit is left out, and the extension fetches it instead.
 */
export function eventPayload(event: PushedEvent): string {
  const { count } = event;
  const text = count === undefined ? event.notify : "morning";
  const aps = {
    alert: {
      "title-loc-key": `push.${text}.title`,
      "loc-key": `push.${text}.body`,
      ...(count === undefined ? {} : { "loc-args": [String(count)] }),
    },
    "mutable-content": 1,
    category: text.toUpperCase(),
    "thread-id": "couple",
    sound: "default",
    ...(event.notify === "urgent" ? { "interruption-level": "time-sensitive" } : {}),
  };
  const { seq, id, sender: s, epoch: ep, at } = event;
  const reference = { seq, id, s, ep, at, ...(count === undefined ? {} : { c: count }) };
  const complete = JSON.stringify({ aps, e: { ...reference, b: event.box } });
  return utf8(complete).byteLength <= MAX_PAYLOAD_BYTES ? complete : JSON.stringify({ aps, e: reference });
}

/** Tells WidgetKit to reload; the widgets then fetch what changed. */
export const WIDGETS_PAYLOAD = JSON.stringify({ aps: { "content-changed": true } });

/** Wakes the Location Push Service Extension, which needs no further information. */
export const LOCATION_PAYLOAD = JSON.stringify({ aps: {} });
