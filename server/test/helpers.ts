import { env, exports } from "cloudflare:workers";
import { reset, runInDurableObject } from "cloudflare:test";
import { afterEach, beforeEach, expect, vi } from "vitest";
import { sha256 } from "../src/auth";
import type { Couple } from "../src/couple";
import { fromBase64url, toBase64url } from "../src/encoding";
import type { DeviceKind, InviteStatus, Member, Notify } from "../src/protocol";

export const SIGNUP_CODE = "test-signup-code";
export const ADMIN_CODE = "test-admin-code";
const ORIGIN = "https://couple.example";

export const sleep = (ms: number) => new Promise<void>((resolve) => setTimeout(resolve, ms));

export function randomBytes(length: number): Uint8Array<ArrayBuffer> {
  const bytes = new Uint8Array(length);
  // One call fills at most 64 KB.
  for (let start = 0; start < length; start += 65_536) crypto.getRandomValues(bytes.subarray(start, start + 65_536));
  return bytes;
}

export function randomText(length: number): string {
  return toBase64url(randomBytes(length));
}

export async function newRecovery(): Promise<{ recoverySecret: string; recoveryHash: string }> {
  const recoverySecret = randomText(32);
  return { recoverySecret, recoveryHash: toBase64url(await sha256(fromBase64url(recoverySecret))) };
}

export interface Answer<T = any> {
  status: number;
  body: T;
  headers: Headers;
}

interface Options {
  token?: string;
  body?: unknown;
  signal?: AbortSignal;
}

/** Calls the Worker the way a client does. JSON goes in and out; binary bodies stay binary. */
export async function call<T = any>(method: string, path: string, { token, body, signal }: Options = {}): Promise<Answer<T>> {
  const init: RequestInit = { method, headers: token ? { authorization: `Bearer ${token}` } : {} };
  if (body !== undefined) init.body = body instanceof Uint8Array || typeof body === "string" ? body : JSON.stringify(body);
  if (signal) init.signal = signal;
  const response = await exports.default.fetch(new Request(ORIGIN + path, init));
  const isJson = response.headers.get("content-type")?.startsWith("application/json");
  const content = isJson ? await response.json() : new Uint8Array(await response.arrayBuffer());
  return { status: response.status, body: content as T, headers: response.headers };
}

export function expectError(answer: Answer, status: number, code: string): void {
  expect({ status: answer.status, code: answer.body?.error?.code }).toEqual({ status, code });
  expect(answer.body.error.message).toEqual(expect.any(String));
}

export interface EventItem {
  seq: number;
  kind: "event";
  id: string;
  sender: Member;
  epoch: number;
  notify: Notify;
  box: string;
  at: number;
}
export interface ReceiptItem {
  seq: number;
  kind: "receipt";
  eventId: string;
  device: DeviceKind;
  at: number;
}
export interface EventPage {
  items: (EventItem | ReceiptItem)[];
  latest: number;
  stateRev: number;
  now: number;
}

/** One device with its token. */
export class Device {
  constructor(
    readonly token: string,
    readonly member: Member,
    readonly kind: DeviceKind,
    readonly recoverySecret = "",
  ) {}

  get coupleId(): string {
    return this.token.split(".")[0]!;
  }

  get(path: string, signal?: AbortSignal) {
    return call("GET", path, { token: this.token, signal });
  }
  post(path: string, body: unknown = {}) {
    return call("POST", path, { token: this.token, body });
  }
  put(path: string, body: unknown) {
    return call("PUT", path, { token: this.token, body });
  }
  delete(path: string) {
    return call("DELETE", path, { token: this.token });
  }

  async send(
    notify: Notify = "touch",
    options: { id?: string; box?: string; epoch?: number; later?: number } = {},
  ): Promise<{ id: string; seq: number }> {
    const id = options.id ?? crypto.randomUUID();
    const answer = await this.post("/v1/events", { id, epoch: 1, notify, box: randomText(60), ...options });
    expect(answer.status).toBe(200);
    return { id, seq: answer.body.seq };
  }

  async events(after = 0, query = ""): Promise<EventPage> {
    const answer = await this.get(`/v1/events?after=${after}${query}`);
    expect(answer.status).toBe(200);
    return answer.body;
  }

  /** Stores sharing settings, without which most health data is refused. */
  async putSettings(at: number, epoch = 1): Promise<void> {
    expect((await this.put("/v1/state/settings", { epoch, at, box: randomText(40) })).status).toBe(200);
  }

  async setPush(tokens: Record<string, unknown>, environment = "production"): Promise<void> {
    expect((await this.put("/v1/devices/me/push", { ...tokens, environment })).status).toBe(204);
  }

  async inviteStatus(inviteId: string, wait = 0): Promise<{ status: InviteStatus; sealed?: string }> {
    const answer = await this.get(`/v1/invites/${inviteId}?wait=${wait}`);
    expect(answer.status).toBe(200);
    return answer.body;
  }
}

export async function createCouple(): Promise<Device> {
  const { recoverySecret, recoveryHash } = await newRecovery();
  const answer = await call("POST", "/v1/couples", { body: { signupCode: SIGNUP_CODE, recoveryHash, device: { kind: "phone" } } });
  expect(answer.status).toBe(201);
  return new Device(answer.body.token, "a", "phone", recoverySecret);
}

export async function claim(inviteId: string, sealed = randomText(80)): Promise<Answer & { recoverySecret: string }> {
  const { recoverySecret, recoveryHash } = await newRecovery();
  const answer = await call("POST", "/v1/invites/claim", { body: { inviteId, sealed, recoveryHash, device: { kind: "phone" } } });
  return { ...answer, recoverySecret };
}

/** Runs the whole pairing between the inviter and a new phone. */
export async function join(inviter: Device, replace?: Member): Promise<Device> {
  const invite = await inviter.post("/v1/invites", replace ? { replace } : {});
  expect(invite.status).toBe(201);
  const claimed = await claim(invite.body.inviteId);
  expect(claimed.status).toBe(201);
  expect((await inviter.post("/v1/invites/confirm", { inviteId: invite.body.inviteId })).status).toBe(200);
  return new Device(claimed.body.token, claimed.body.member, "phone", claimed.recoverySecret);
}

export async function addWatch(phone: Device): Promise<Device> {
  const answer = await phone.post("/v1/devices", { kind: "watch" });
  expect(answer.status).toBe(201);
  return new Device(answer.body.token, phone.member, "watch");
}

export interface Pair {
  a: Device;
  b: Device;
  aWatch: Device;
  bWatch: Device;
}

/** Two paired people with a phone and a watch each. */
export async function pair(): Promise<Pair> {
  const a = await createCouple();
  const b = await join(a);
  return { a, b, aWatch: await addWatch(a), bWatch: await addWatch(b) };
}

export function stubOf(device: Device): DurableObjectStub<Couple> {
  return env.COUPLE.get(env.COUPLE.idFromName(device.coupleId));
}

/** Runs SQL inside the couple's object. */
export function sql<T extends Record<string, SqlStorageValue>>(device: Device, query: string, ...values: SqlStorageValue[]): Promise<T[]> {
  return runInDurableObject(stubOf(device), (_, state) => state.storage.sql.exec<T>(query, ...values).toArray());
}

export interface ReceivedPush {
  url: string;
  token: string;
  headers: Record<string, string>;
  raw: string;
  payload: any;
  at: number;
}

/** Stands in for Apple: records every request and answers 200 unless told otherwise. */
export class FakeApns {
  received: ReceivedPush[] = [];
  answer: (push: ReceivedPush) => Response | Promise<Response> = () => new Response(null, { status: 200 });

  readonly fetch = async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
    const url = input instanceof Request ? input.url : String(input);
    const raw = String(init?.body ?? "");
    const push = {
      url,
      token: url.split("/").at(-1)!,
      headers: Object.fromEntries(new Headers(init?.headers)),
      raw,
      payload: JSON.parse(raw),
      at: performance.now(),
    };
    this.received.push(push);
    return this.answer(push);
  };

  of(type: string): ReceivedPush[] {
    return this.received.filter((push) => push.headers["apns-push-type"] === type);
  }

  /** Which device tokens got an alert, in order. */
  get alerted(): string[] {
    return this.of("alert").map((push) => push.token);
  }

  async waitFor(count: number, type = "alert", timeout = 2000): Promise<ReceivedPush[]> {
    await vi.waitFor(() => expect(this.of(type).length).toBeGreaterThanOrEqual(count), { timeout, interval: 10 });
    return this.of(type);
  }

  static reject(status: number, reason: string): Response {
    return Response.json({ reason }, { status });
  }
}

/** Replaces the network for every test in the file: nothing may ever reach the real Apple servers. */
export function useFakeApns(): FakeApns {
  const apns = new FakeApns();
  beforeEach(() => {
    apns.received = [];
    apns.answer = () => new Response(null, { status: 200 });
    vi.spyOn(globalThis, "fetch").mockImplementation(apns.fetch as typeof fetch);
  });
  afterEach(async () => {
    vi.restoreAllMocks();
    vi.useRealTimers();
    // Otherwise an alarm of this test's couple could still push something during the next one.
    await reset();
  });
  return apns;
}

/** Moves the clock without touching timers. Storage alarms ignore this; run them with `runDurableObjectAlarm`. */
export function setClock(time: number): void {
  vi.useFakeTimers({ toFake: ["Date"], now: time });
}

export const PUSH_TOKENS = {
  phone: { alert: "a1".repeat(32), widgets: "a2".repeat(32), location: "a3".repeat(32) },
  watch: { alert: "b1".repeat(32), widgets: "b2".repeat(32) },
};
