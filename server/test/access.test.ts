import { env } from "cloudflare:workers";
import { evictDurableObject, runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { describe, expect, it, vi } from "vitest";
import vectors from "../../docs/test-vectors/v1.json";
import { constantTimeEqual, hashSecret, parseBearer } from "../src/auth";
import { fromBase64url, toBase64url } from "../src/encoding";
import { LIMITS } from "../src/protocol";
import { RateLimiter } from "../src/rate-limit";
import {
  ADMIN_CODE,
  Device,
  FakeApns,
  addWatch,
  call,
  claim,
  createCouple,
  expectError,
  pair,
  randomBytes,
  randomText,
  setClock,
  sleep,
  sql,
  stubOf,
  useFakeApns,
} from "./helpers";

const apns = useFakeApns();

describe("tokens", () => {
  it("match the shared test vectors", async () => {
    const { token, deviceId, secret, secretHash } = vectors.auth;
    expect(parseBearer(`Bearer ${token}`)).toEqual({ coupleId: vectors.coupleId, deviceId, secret });
    expect(toBase64url(await hashSecret(secret))).toBe(secretHash);
    expect(constantTimeEqual(await hashSecret(secret), fromBase64url(secretHash))).toBe(true);
  });

  it("are refused when anything about them is wrong", async () => {
    const { a, b } = await pair();
    const stranger = await createCouple();
    const [couple, device, secret] = a.token.split(".") as [string, string, string];
    const wrong = [
      `${couple}.${device}.${randomText(32)}`,
      `${couple}.${randomText(16)}.${secret}`,
      `${couple}.${b.token.split(".")[1]}.${secret}`,
      `${randomText(16)}.${device}.${secret}`,
      `${stranger.coupleId}.${device}.${secret}`,
      `${couple}.${device}`,
      `${a.token}x`,
      `${a.token}.x`,
      couple,
      "",
    ];
    for (const token of wrong) {
      expectError(await call("GET", "/v1/couple", { token }), 401, "unauthorized");
      expectError(await call("GET", "/v1/events?after=0&wait=20", { token }), 401, "unauthorized");
      expectError(await call("POST", "/v1/events", { token, body: {} }), 401, "unauthorized");
    }
    expectError(await call("GET", "/v1/couple"), 401, "unauthorized");
    expect((await a.get("/v1/couple")).status).toBe(200);
  });

  it("cost nothing for couples that do not exist", async () => {
    const made_up = new Device(`${randomText(16)}.${randomText(16)}.${randomText(32)}`, "a", "phone");
    expectError(await made_up.get("/v1/couple"), 401, "unauthorized");
    expectError(await claim(`${made_up.coupleId}.${randomText(16)}`), 404, "not_found");
    expectError(await recover(made_up.coupleId, "a", randomText(32)), 401, "unauthorized");
    const { tables, alarm } = await runInDurableObject(stubOf(made_up), async (_, { storage }) => ({
      tables: storage.sql.exec<{ name: string }>("SELECT name FROM sqlite_master").toArray().map(({ name }) => name),
      alarm: await storage.getAlarm(),
    }));
    // Only what the runtime itself creates.
    expect(tables.filter((name) => !name.startsWith("_"))).toEqual([]);
    expect(alarm).toBeNull();
  });
});

const recover = (coupleId: string, member: string, recoverySecret: string, device: unknown = { kind: "phone" }) =>
  call("POST", "/v1/recover", { body: { coupleId, member, recoverySecret, device } });

describe("replacing a device", () => {
  it("gives a new watch its own token and ends the old one", async () => {
    const { b, bWatch } = await pair();
    await bWatch.setPush({ alert: "ab".repeat(32) });
    const oldPoll = bWatch.get("/v1/events?after=0&wait=20");
    await sleep(100);
    const newWatch = await addWatch(b);
    expectError(await oldPoll, 401, "unauthorized");
    expectError(await bWatch.get("/v1/couple"), 401, "unauthorized");
    expect((await newWatch.get("/v1/couple")).body).toMatchObject({ member: "b", paired: true });
    expect((await b.get("/v1/couple")).status).toBe(200);
    // The old push token went with the old watch.
    expect(await sql(b, "SELECT kind, alert_token FROM devices WHERE member = 'b' ORDER BY kind")).toEqual([
      { kind: "phone", alert_token: null },
      { kind: "watch", alert_token: null },
    ]);
    expectError(await b.post("/v1/devices", { kind: "phone" }), 400, "bad_request");
    expectError(await b.post("/v1/devices", {}), 400, "bad_request");
  });

  it("moves to a new phone with the recovery secret and keeps the watch", async () => {
    const { a, b, bWatch } = await pair();
    const oldPoll = b.get("/v1/events?after=0&wait=20");
    await sleep(100);
    const answer = await recover(b.coupleId, "b", b.recoverySecret);
    expect(answer.status).toBe(201);
    expect(answer.body).toEqual({ deviceId: expect.any(String), token: expect.any(String), epoch: 1 });
    expectError(await oldPoll, 401, "unauthorized");
    expectError(await b.get("/v1/couple"), 401, "unauthorized");
    const newPhone = new Device(answer.body.token, "b", "phone");
    expect((await newPhone.get("/v1/couple")).body).toMatchObject({ member: "b", epoch: 1 });
    expect((await bWatch.get("/v1/couple")).status).toBe(200);
    expect((await a.get("/v1/couple")).body.partner.devices.map((device: any) => device.kind)).toEqual(["phone", "watch"]);
    // It keeps working for the next phone.
    expect((await recover(b.coupleId, "b", b.recoverySecret)).status).toBe(201);
  });

  it("needs the right recovery secret", async () => {
    const { a, b } = await pair();
    expectError(await recover(a.coupleId, "a", b.recoverySecret), 401, "unauthorized");
    expectError(await recover(a.coupleId, "b", randomText(32)), 401, "unauthorized");
    expectError(await recover(randomText(16), "a", a.recoverySecret), 401, "unauthorized");
    expectError(await recover(a.coupleId, "c", a.recoverySecret), 400, "bad_request");
    expectError(await recover(a.coupleId, "a", "short"), 400, "bad_request");
    expectError(await recover(a.coupleId, "a", a.recoverySecret, { kind: "watch" }), 400, "bad_request");
    expectError(await recover("nonsense", "a", a.recoverySecret), 400, "bad_request");
    // Nobody who has not been paired can recover.
    const alone = await createCouple();
    expectError(await recover(alone.coupleId, "b", alone.recoverySecret), 401, "unauthorized");
    for (const device of [a, b]) expect((await device.get("/v1/couple")).status).toBe(200);
  });
});

describe("last seen", () => {
  const lastSeen = async (observer: Device, kind = "watch") =>
    (await observer.get("/v1/couple")).body.partner.devices.find((device: any) => device.kind === kind).lastSeenAt;

  it("shows when the partner's app was open", async () => {
    const { a, bWatch } = await pair();
    const start = Date.now();
    setClock(start + 10 * 60_000);
    await bWatch.events(0);
    setClock(start + 10 * 60_000 + 30_000);
    await bWatch.events(0);
    expect(await lastSeen(a)).toBe(start + 10 * 60_000 + 30_000);
    // The database only follows once a minute, which is enough after an eviction.
    await evictDurableObject(stubOf(a));
    expect(await lastSeen(a)).toBe(start + 10 * 60_000);
    for (const [minute, use] of [
      [20, () => bWatch.get("/v1/live/s")],
      [30, () => bWatch.post("/v1/live/s", { n: 1, epoch: 1, box: "AAAA" })],
    ] as const) {
      setClock(start + minute * 60_000);
      await use();
      expect(await lastSeen(a)).toBe(start + minute * 60_000);
    }
  });

  it("does not count what happens while the app is closed", async () => {
    const { a, b } = await pair();
    const { id } = await a.send("touch");
    const start = Date.now();
    setClock(start);
    await b.events(0);
    setClock(start + 60 * 60_000);
    const at = Date.now();
    const background = [
      await b.get("/v1/events?after=0&peek=1"), // widgets and the notification extension
      await b.post("/v1/receipts", { ids: [id] }),
      await b.get("/v1/state"),
      await b.put("/v1/state/settings", { epoch: 1, at, box: "AAAA" }),
      await b.put("/v1/state/health", { epoch: 1, at, settings: at, box: "AAAA" }),
      await b.delete(`/v1/state/health?at=${at}`),
      await b.post("/v1/events", { id: crypto.randomUUID(), epoch: 1, notify: "silent", box: "AAAA" }),
      await b.put("/v1/devices/me/push", { environment: "sandbox" }),
      await b.get("/v1/couple"),
    ];
    for (const { status } of background) expect(status).toBeLessThan(300);
    expect(await lastSeen(a, "phone")).toBe(start);
  });
});

describe("the limits", () => {
  // Other tests use LIMITS to know how far to go, so a wrong number there would go unnoticed.
  it("are the numbers of docs/protocol.md", () => {
    const second = 1000;
    const minute = 60 * second;
    expect(LIMITS).toMatchObject({
      inviteMs: 15 * minute,
      longPollMs: 25 * second,
      boxBytes: 64 * 1024,
      liveBoxBytes: 4 * 1024,
      blobBytes: 512 * 1024,
      blobTotalBytes: 200 * 1024 * 1024,
      events: 5000,
      retentionMs: 180 * 24 * 60 * minute,
      liveItems: 60,
      liveIdleMs: 2 * minute,
      writesPerMinute: 60,
      livePerSecond: 5,
      locationGapMs: 45 * second,
      widgetsGapMs: 15 * minute,
      watchConfirmMs: 2.5 * second,
      phoneReceiptMs: 5 * second,
      laterMs: 24 * 60 * minute,
      clockAheadMs: minute,
      streamGapMs: 5 * second,
    });
  });
});

describe("rate limits", () => {
  it("allow 60 writes a minute and device", async () => {
    const { a, b } = await pair();
    const start = Date.now() + 120_000; // a fresh allowance, whatever pairing has used
    setClock(start);
    const box = randomText(40);
    const write = (device: Device) => device.post("/v1/events", { id: crypto.randomUUID(), epoch: 1, notify: "silent", box });
    for (let i = 0; i < LIMITS.writesPerMinute; i++) expect((await write(a)).status).toBe(200);
    const refused = await write(a);
    expectError(refused, 429, "rate_limited");
    expect(refused.headers.get("retry-after")).toBe("1");
    // Every kind of write counts, reading does not, and neither does the other person.
    expectError(await a.delete("/v1/state/mood"), 429, "rate_limited");
    expectError(await a.post("/v1/location/request"), 429, "rate_limited");
    expect((await a.events(0)).items.length).toBeGreaterThan(0);
    expect((await write(b)).status).toBe(200);
    // One is earned back every second.
    setClock(start + 1000);
    expect((await write(a)).status).toBe(200);
    expect((await write(a)).status).toBe(429);
    setClock(start + 61_000);
    expect((await write(a)).status).toBe(200);
  });

  it("say how long to wait", () => {
    const limiter = new RateLimiter();
    for (let i = 0; i < 60; i++) expect(limiter.take("x", 60, 60_000, 0)).toBe(0);
    expect(limiter.take("x", 60, 60_000, 0)).toBe(1);
    expect(limiter.take("x", 60, 60_000, 999)).toBe(1);
    expect(limiter.take("x", 60, 60_000, 1000)).toBe(0);
    expect(limiter.take("x", 60, 60_000, 500)).toBe(1); // a clock that goes back gives nothing away
    for (let i = 0; i < 60; i++) expect(limiter.take("x", 60, 60_000, 10_000_000)).toBe(0);
    expect(limiter.take("x", 60, 60_000, 10_000_000)).toBe(1);
  });
});

describe("unpairing", () => {
  it("deletes everything and answers 410 to both from then on", async () => {
    const { a, b, aWatch, bWatch } = await pair();
    await b.setPush({ alert: "ab".repeat(32), widgets: "cd".repeat(32), location: "ef".repeat(32) });
    const { seq } = await a.send("touch");
    await b.events(seq);
    await b.send("touch");
    await a.put("/v1/state/mood", { epoch: 1, at: Date.now(), box: randomText(40) });
    const blob = `/v1/blobs/${crypto.randomUUID()}`;
    await a.put(blob, randomBytes(100_000));
    await a.post("/v1/live/s", { n: 1, epoch: 1, box: "AAAA" });
    await settle();
    apns.received = [];

    const held = [
      bWatch.get("/v1/events?after=99&wait=20"),
      b.get("/v1/live/s?after=1&wait=20"),
      a.get("/v1/events?after=99&wait=20"),
    ];
    await sleep(100);
    const started = performance.now();
    expect((await b.delete("/v1/couple")).status).toBe(204);
    for (const answer of await Promise.all(held)) expectError(answer, 410, "unpaired");
    expect(performance.now() - started).toBeLessThan(2000);

    const everyoneGets410 = async () => {
      for (const device of [a, b, aWatch, bWatch]) {
        expectError(await device.get("/v1/couple"), 410, "unpaired");
        expectError(await device.get("/v1/events?after=0&wait=20"), 410, "unpaired");
        expectError(await device.get("/v1/state"), 410, "unpaired");
        expectError(await device.get(blob), 410, "unpaired");
        expectError(await device.get("/v1/live/s"), 410, "unpaired");
        expectError(await device.post("/v1/events", { id: crypto.randomUUID(), epoch: 1, notify: "touch", box: "AAAA" }), 410, "unpaired");
        expectError(await device.post("/v1/invites"), 410, "unpaired");
        expectError(await device.delete("/v1/couple"), 410, "unpaired");
      }
      expectError(await recover(a.coupleId, "a", a.recoverySecret), 410, "unpaired");
      expectError(await claim(`${a.coupleId}.${randomText(16)}`), 410, "unpaired");
    };
    await everyoneGets410();

    const remains = () =>
      runInDurableObject(stubOf(a), async (_, { storage }) => ({
        tables: storage.sql.exec<{ name: string }>("SELECT name FROM sqlite_master WHERE type = 'table'").toArray().map(({ name }) => name),
        keys: [...storage.kv.list()],
        alarm: await storage.getAlarm(),
      }));
    const first = await remains();
    // Nothing of ours is left except the time it happened.
    expect(first.tables.filter((name) => !name.startsWith("_"))).toEqual([]);
    expect(first.keys).toEqual([["unpairedAt", expect.any(Number)]]);
    expect(first.alarm).toBeNull();

    // The same after the object has been out of memory.
    await evictDurableObject(stubOf(a));
    await everyoneGets410();
    expect(await remains()).toEqual(first);
    expect(await runDurableObjectAlarm(stubOf(a))).toBe(false);
    await settle();
    expect(apns.received).toEqual([]);
  });

  it("is possible before anybody has joined", async () => {
    const a = await createCouple();
    const { inviteId } = (await a.post("/v1/invites")).body;
    expect((await a.delete("/v1/couple")).status).toBe(204);
    expectError(await a.get("/v1/couple"), 410, "unpaired");
    expectError(await claim(inviteId), 410, "unpaired");
  });

  it("copes with a push that is still on its way", async () => {
    const { a, b } = await pair();
    await b.setPush({ alert: "ab".repeat(32) });
    let released = false;
    apns.answer = async () => {
      while (!released) await sleep(10);
      return FakeApns.reject(410, "Unregistered");
    };
    await a.send("touch");
    await apns.waitFor(1);
    expect((await a.delete("/v1/couple")).status).toBe(204);
    released = true;
    await settle();
    expectError(await a.get("/v1/couple"), 410, "unpaired");
  });
});

const settle = () => sleep(150);

describe("the Worker", () => {
  it("reports its health", async () => {
    expect(await call("GET", "/healthz")).toMatchObject({ status: 200, body: { ok: true, protocol: 1 } });
  });

  it("knows no other endpoints", async () => {
    const { a } = await pair();
    for (const [method, path] of [
      ["GET", "/"],
      ["GET", "/v1"],
      ["GET", "/v2/couple"],
      ["PATCH", "/v1/couple"],
      ["PUT", "/v1/events"],
      ["GET", "/v1/couples"],
      ["GET", "/v1/live/"],
      ["GET", "/v1/live/a/b"],
      ["GET", "/admin/apns-check"],
      ["POST", "/healthz"],
    ] as const) {
      expectError(await call(method, path, { token: a.token }), 404, "not_found");
    }
  });

  it("limits every body, whether or not its length is announced", async () => {
    const { a } = await pair();
    expectError(await a.post("/v1/invites", { padding: "x".repeat(9000) }), 413, "too_large");
    const chunk = new Uint8Array(64 * 1024).fill(65);
    let sent = 0;
    const endless = new ReadableStream({
      pull(controller) {
        sent += chunk.byteLength;
        controller.enqueue(chunk);
      },
    });
    const { exports } = await import("cloudflare:workers");
    const response = await exports.default.fetch(
      new Request("https://couple.example/v1/events", { method: "POST", headers: { authorization: `Bearer ${a.token}` }, body: endless }),
    );
    expect(response.status).toBe(413);
    expect(sent).toBeLessThan(10 * 1024 * 1024);
  });

  it("tells nobody to keep a copy", async () => {
    const { a } = await pair();
    for (const path of ["/healthz", "/v1/couple", "/v1/events?after=0", "/v1/state", "/nothing"]) {
      expect((await a.get(path)).headers.get("cache-control")).toBe("no-store");
    }
  });

  it("hands no addresses to the couple's object and logs nothing private", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});
    const { a, b } = await pair();
    const seen: string[][] = [];
    const stub = stubOf(a);
    await runInDurableObject(stub, (couple) => {
      const original = couple.fetch.bind(couple);
      couple.fetch = (request: Request) => {
        seen.push([...request.headers.keys()]);
        return original(request);
      };
    });
    const { exports } = await import("cloudflare:workers");
    await exports.default.fetch(
      new Request("https://couple.example/v1/couple", {
        headers: { authorization: `Bearer ${a.token}`, "cf-connecting-ip": "192.0.2.7", "x-forwarded-for": "192.0.2.7", "user-agent": "x" },
      }),
    );
    expect(seen).toHaveLength(1);
    expect(seen[0]).toContain("authorization");
    for (const name of seen[0]!) expect(["authorization", "content-length", "content-type"]).toContain(name);

    // An error inside the object is reported without its message, which might quote data.
    await runInDurableObject(stub, (couple) => {
      (couple as unknown as { store: { couple: () => never } }).store.couple = () => {
        throw new TypeError(`quotes ${a.token} and 192.0.2.7`);
      };
    });
    const broken = await a.post("/v1/events", { id: crypto.randomUUID(), epoch: 1, notify: "touch", box: "c2VjcmV0" });
    expectError(broken, 500, "server_error");
    const lines = log.mock.calls.map(([line]) => String(line)).join("\n");
    expect(lines).toContain('"where":"postEvent"');
    expect(lines).toContain('"name":"TypeError"');
    for (const secret of [a.token, a.token.split(".")[2]!, b.token, a.coupleId, "192.0.2.7", "c2VjcmV0"]) {
      expect(lines).not.toContain(secret);
      expect(JSON.stringify(broken.body)).not.toContain(secret);
    }
  });
});

describe("the check of the way to Apple", () => {
  it("passes on what Apple says to a request without credentials", async () => {
    apns.answer = () => FakeApns.reject(403, "MissingProviderToken");
    const answer = await call("POST", "/admin/apns-check", { token: ADMIN_CODE });
    expect(answer).toMatchObject({ status: 200, body: { status: 403, reason: "MissingProviderToken" } });
    expect(apns.received).toHaveLength(1);
    expect(apns.received[0]!.url).toBe(`https://api.push.apple.com/3/device/${"0".repeat(64)}`);
    expect(apns.received[0]!.headers).not.toHaveProperty("authorization");
  });

  it("needs the admin code", async () => {
    for (const token of [undefined, "wrong", "", `${ADMIN_CODE}x`]) {
      expectError(await call("POST", "/admin/apns-check", { token }), 403, "forbidden");
    }
    expect(apns.received).toEqual([]);
  });

  it("says so when Apple cannot be reached", async () => {
    apns.answer = () => {
      throw new TypeError("network");
    };
    expectError(await call("POST", "/admin/apns-check", { token: ADMIN_CODE }), 502, "server_error");
  });
});

describe("a server without its codes", () => {
  it("lets nobody in", async () => {
    const { default: worker } = await import("../src/index");
    const bare = { ...env, SIGNUP_CODE: undefined, ADMIN_CODE: undefined };
    const request = (path: string, body: unknown, code: string) =>
      worker.fetch(
        new Request(`https://couple.example${path}`, { method: "POST", headers: { authorization: `Bearer ${code}` }, body: JSON.stringify(body) }) as Request<
          unknown,
          IncomingRequestCfProperties
        >,
        bare,
      );
    for (const code of ["", "undefined", "null"]) {
      const signup = await request("/v1/couples", { signupCode: code, recoveryHash: randomText(32), device: { kind: "phone" } }, "x");
      expect(signup.status).toBe(403);
      expect((await request("/admin/apns-check", {}, code)).status).toBe(403);
    }
    expect(apns.received).toEqual([]);
  });
});
