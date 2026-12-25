import { runDurableObjectAlarm } from "cloudflare:test";
import { describe, expect, it } from "vitest";
import { LIMITS } from "../src/protocol";
import {
  Device,
  SIGNUP_CODE,
  addWatch,
  call,
  claim,
  createCouple,
  expectError,
  join,
  newRecovery,
  randomText,
  setClock,
  sleep,
  sql,
  stubOf,
  useFakeApns,
} from "./helpers";

useFakeApns();

const ID = /^[A-Za-z0-9_-]{22}$/;

async function invited() {
  const a = await createCouple();
  const { inviteId, expiresAt } = (await a.post("/v1/invites")).body as { inviteId: string; expiresAt: number };
  return { a, inviteId, expiresAt };
}

describe("creating a couple", () => {
  it("returns the ids and a token", async () => {
    const { recoveryHash } = await newRecovery();
    const answer = await call("POST", "/v1/couples", { body: { signupCode: SIGNUP_CODE, recoveryHash, device: { kind: "phone" } } });
    expect(answer.status).toBe(201);
    expect(answer.body).toEqual({
      coupleId: expect.stringMatching(ID),
      member: "a",
      deviceId: expect.stringMatching(ID),
      token: expect.stringMatching(new RegExp(`^${answer.body.coupleId}\\.${answer.body.deviceId}\\.[A-Za-z0-9_-]{43}$`)),
      epoch: 1,
    });
  });

  it("needs the sign-up code", async () => {
    const { recoveryHash } = await newRecovery();
    for (const signupCode of ["wrong", "", undefined, 5]) {
      const answer = await call("POST", "/v1/couples", { body: { signupCode, recoveryHash, device: { kind: "phone" } } });
      expectError(answer, 403, "forbidden");
    }
  });

  it("stores hashes only", async () => {
    const a = await createCouple();
    const stored = JSON.stringify(await sql(a, "SELECT hex(secret_hash) AS hash FROM devices UNION SELECT hex(recovery_hash) FROM members"));
    const secretHex = (text: string) => [...atob(text.replaceAll("-", "+").replaceAll("_", "/"))].map((c) => c.charCodeAt(0).toString(16).padStart(2, "0")).join("").toUpperCase();
    expect(stored).toMatch(/[0-9A-F]{64}/);
    expect(stored).not.toContain(secretHex(a.token.split(".")[2]!));
    expect(stored).not.toContain(secretHex(a.recoverySecret));
  });
});

describe("pairing two people", () => {
  it("goes from invite to confirmation", async () => {
    const { a, inviteId, expiresAt } = await invited();
    expect(inviteId).toMatch(new RegExp(`^${a.coupleId}\\.[A-Za-z0-9_-]{22}$`));
    expect(expiresAt - Date.now()).toBeGreaterThan(14 * 60_000);
    expect(expiresAt - Date.now()).toBeLessThanOrEqual(15 * 60_000);
    expect(await a.inviteStatus(inviteId)).toEqual({ status: "open" });

    const sealed = randomText(80);
    const claimed = await claim(inviteId, sealed);
    expect(claimed.status).toBe(201);
    expect(claimed.body).toEqual({
      coupleId: a.coupleId,
      member: "b",
      deviceId: expect.stringMatching(ID),
      token: expect.stringContaining(`${a.coupleId}.${claimed.body.deviceId}.`),
      epoch: 1,
    });
    const b = new Device(claimed.body.token, "b", "phone");

    // Only the inviter gets the sealed key.
    expect(await a.inviteStatus(inviteId)).toEqual({ status: "claimed", sealed });
    expect(await b.inviteStatus(inviteId)).toEqual({ status: "claimed" });
    expect((await a.get("/v1/couple")).body.paired).toBe(false);

    const confirmed = await a.post("/v1/invites/confirm", { inviteId });
    expect(confirmed).toMatchObject({ status: 200, body: { status: "confirmed", epoch: 1 } });
    expect(await b.inviteStatus(inviteId)).toEqual({ status: "confirmed" });

    const seenByB = await b.get("/v1/couple");
    expect(seenByB.body).toEqual({
      member: "b",
      epoch: 1,
      paired: true,
      partner: { devices: [{ kind: "phone", lastSeenAt: expect.any(Number) }] },
      now: expect.any(Number),
    });
    expect((await a.get("/v1/couple")).body).toMatchObject({ member: "a", paired: true, partner: { devices: [{ kind: "phone" }] } });
  });

  it("wakes both sides while they wait", async () => {
    const { a, inviteId } = await invited();
    const inviterWaits = a.inviteStatus(inviteId, 20);
    await sleep(50);
    const started = performance.now();
    const claimed = await claim(inviteId);
    expect((await inviterWaits).status).toBe("claimed");

    const b = new Device(claimed.body.token, "b", "phone");
    const claimantWaits = b.inviteStatus(inviteId, 20);
    await sleep(50);
    await a.post("/v1/invites/confirm", { inviteId });
    expect(await claimantWaits).toEqual({ status: "confirmed" });
    expect(performance.now() - started).toBeLessThan(3000);
  });

  it("limits the claimant to the invite until the inviter confirms", async () => {
    const { a, inviteId } = await invited();
    const claimed = await claim(inviteId);
    const b = new Device(claimed.body.token, "b", "phone");
    const event = { id: crypto.randomUUID(), epoch: 1, notify: "touch", box: randomText(40) };

    const refused = [
      await b.get("/v1/couple"),
      await b.get("/v1/events?after=0"),
      await b.get("/v1/state"),
      await b.get(`/v1/blobs/${crypto.randomUUID()}`),
      await b.get("/v1/live/session"),
      await b.post("/v1/events", event),
      await b.post("/v1/receipts", { ids: [] }),
      await b.put("/v1/state/mood", { epoch: 1, at: 1, box: randomText(40) }),
      await b.put("/v1/devices/me/push", { alert: "ab".repeat(32), environment: "production" }),
      await b.post("/v1/devices", { kind: "watch" }),
      await b.post("/v1/location/request"),
      await b.post("/v1/invites"),
      await b.post("/v1/invites/confirm", { inviteId }),
      await b.post("/v1/invites/cancel", { inviteId }),
      await b.delete("/v1/couple"),
    ];
    for (const answer of refused) expectError(answer, 403, "forbidden");
    expect(await b.inviteStatus(inviteId)).toEqual({ status: "claimed" });

    await a.post("/v1/invites/confirm", { inviteId });
    expect((await b.post("/v1/events", event)).status).toBe(200);
  });

  it("forgets the sealed key after the confirmation", async () => {
    const { a, inviteId } = await invited();
    await claim(inviteId);
    await a.post("/v1/invites/confirm", { inviteId });
    expect(await a.inviteStatus(inviteId)).toEqual({ status: "confirmed" });
    expect(await sql(a, "SELECT sealed, recovery_hash FROM invites")).toEqual([{ sealed: null, recovery_hash: null }]);
  });
});

describe("invites that cannot be used", () => {
  it("refuses a second claim", async () => {
    const { a, inviteId } = await invited();
    expect((await claim(inviteId)).status).toBe(201);
    expectError(await claim(inviteId), 409, "conflict");
    await a.post("/v1/invites/confirm", { inviteId });
    expectError(await claim(inviteId), 409, "conflict");
  });

  it("accepts the same claim again when its answer got lost", async () => {
    const { a, inviteId } = await invited();
    const { recoveryHash } = await newRecovery();
    const body = { inviteId, sealed: randomText(80), recoveryHash, device: { kind: "phone" } };
    const first = await call("POST", "/v1/invites/claim", { body });
    const second = await call("POST", "/v1/invites/claim", { body });
    expect(second.status).toBe(201);
    expect(second.body.deviceId).toBe(first.body.deviceId);
    expectError(await call("GET", `/v1/invites/${inviteId}`, { token: first.body.token }), 401, "unauthorized");

    // Even after the inviter was quick to confirm.
    await a.post("/v1/invites/confirm", { inviteId });
    const third = await call("POST", "/v1/invites/claim", { body });
    expect(third.status).toBe(201);
    const b = new Device(third.body.token, "b", "phone");
    expect((await b.get("/v1/couple")).body.paired).toBe(true);
  });

  it("refuses an expired invite", async () => {
    const { a, inviteId, expiresAt } = await invited();
    setClock(expiresAt);
    expect(await a.inviteStatus(inviteId)).toEqual({ status: "expired" });
    expectError(await claim(inviteId), 404, "not_found");
    expectError(await a.post("/v1/invites/confirm", { inviteId }), 409, "conflict");
  });

  it("lets a claimed invite expire when nobody confirms it", async () => {
    const { a, inviteId, expiresAt } = await invited();
    const b = new Device((await claim(inviteId)).body.token, "b", "phone");
    setClock(expiresAt);
    expect(await b.inviteStatus(inviteId)).toEqual({ status: "expired" });
    expectError(await a.post("/v1/invites/confirm", { inviteId }), 409, "conflict");
  });

  it("leaves time to confirm a claim that came in the last moment", async () => {
    const { a, inviteId, expiresAt } = await invited();
    setClock(expiresAt - 1000);
    expect((await claim(inviteId)).status).toBe(201);
    setClock(expiresAt + 60_000);
    expect((await a.post("/v1/invites/confirm", { inviteId })).status).toBe(200);
  });

  it("tells a waiting inviter the moment the invite expires", async () => {
    const { a, inviteId, expiresAt } = await invited();
    setClock(expiresAt - 200);
    const waits = a.inviteStatus(inviteId, 20);
    await sleep(100);
    setClock(expiresAt);
    expect(await waits).toEqual({ status: "expired" });
  });

  it("refuses a cancelled invite and tells the claimant", async () => {
    const { a, inviteId } = await invited();
    const b = new Device((await claim(inviteId)).body.token, "b", "phone");
    const waits = b.inviteStatus(inviteId, 20);
    await sleep(50);
    expect(await a.post("/v1/invites/cancel", { inviteId })).toMatchObject({ status: 200, body: { status: "cancelled" } });
    expect(await waits).toEqual({ status: "cancelled" });
    expect((await a.post("/v1/invites/cancel", { inviteId })).status).toBe(200);
    expectError(await claim(inviteId), 404, "not_found");
    expectError(await a.post("/v1/invites/confirm", { inviteId }), 409, "conflict");
    expectError(await b.get("/v1/couple"), 403, "forbidden");
  });

  it("only keeps the newest invite", async () => {
    const { a, inviteId } = await invited();
    const second = (await a.post("/v1/invites")).body.inviteId;
    expect(await a.inviteStatus(inviteId)).toEqual({ status: "cancelled" });
    expectError(await claim(inviteId), 404, "not_found");
    expect((await claim(second)).status).toBe(201);
  });

  it("does not know invites it never issued", async () => {
    const { a } = await invited();
    expectError(await claim(`${a.coupleId}.${randomText(16)}`), 404, "not_found");
    expectError(await claim(`${randomText(16)}.${randomText(16)}`), 404, "not_found");
    for (const inviteId of ["", ".", a.coupleId, `${a.coupleId}.${randomText(16)}.x`, "nonsense"]) {
      expectError(await claim(inviteId), 404, "not_found");
    }
    expectError(await a.get(`/v1/invites/${a.coupleId}.${randomText(16)}`), 404, "not_found");
  });

  it("cannot confirm before somebody has claimed, nor cancel after confirming", async () => {
    const { a, inviteId } = await invited();
    expectError(await a.post("/v1/invites/confirm", { inviteId }), 409, "conflict");
    await claim(inviteId);
    expect((await a.post("/v1/invites/confirm", { inviteId })).status).toBe(200);
    expect((await a.post("/v1/invites/confirm", { inviteId })).body).toEqual({ status: "confirmed", epoch: 1 });
    expectError(await a.post("/v1/invites/cancel", { inviteId }), 409, "conflict");
  });

  it("cleans up a day later, together with the device that was never confirmed", async () => {
    const { a, inviteId, expiresAt } = await invited();
    const b = new Device((await claim(inviteId)).body.token, "b", "phone");
    setClock(expiresAt + LIMITS.housekeepingMs + 1);
    expect(await runDurableObjectAlarm(stubOf(a))).toBe(true);
    expectError(await a.get(`/v1/invites/${inviteId}`), 404, "not_found");
    expectError(await b.get(`/v1/invites/${inviteId}`), 401, "unauthorized");
    expect(await sql(a, "SELECT member FROM devices")).toEqual([{ member: "a" }]);
  });
});

describe("a third person", () => {
  it("cannot be invited", async () => {
    const a = await createCouple();
    const b = await join(a);
    expectError(await a.post("/v1/invites"), 409, "conflict");
    expectError(await b.post("/v1/invites"), 409, "conflict");
  });

  it("cannot read or decide somebody else's invite", async () => {
    const { a, inviteId } = await invited();
    const stranger = await createCouple();
    for (const answer of [
      await stranger.get(`/v1/invites/${inviteId}`),
      await stranger.post("/v1/invites/confirm", { inviteId }),
      await stranger.post("/v1/invites/cancel", { inviteId }),
    ]) {
      expectError(answer, 404, "not_found");
    }
    expect(await a.inviteStatus(inviteId)).toEqual({ status: "open" });
  });
});

describe("replacing a phone without the keychain", () => {
  it("moves the seat to the new phone and starts a new epoch", async () => {
    const a = await createCouple();
    const b = await join(a);
    const bWatch = await addWatch(b);
    await b.send("touch");
    const oldPhonePolls = b.get("/v1/events?after=1&wait=20");
    await sleep(50);

    expectError(await a.post("/v1/invites", { replace: "a" }), 403, "forbidden");
    expectError(await a.post("/v1/invites", { replace: "c" }), 400, "bad_request");
    const { inviteId } = (await a.post("/v1/invites", { replace: "b" })).body;
    const claimed = await claim(inviteId);
    // The key the new phone made up belongs to the epoch that starts with the confirmation.
    expect(claimed.body).toMatchObject({ member: "b", epoch: 2 });
    const newB = new Device(claimed.body.token, "b", "phone", claimed.recoverySecret);

    // Until then the old phone keeps working, but it has no say in the invite.
    expect((await b.get("/v1/couple")).body).toMatchObject({ epoch: 1 });
    expectError(await b.get(`/v1/invites/${inviteId}`), 403, "forbidden");
    expectError(await b.post("/v1/invites/confirm", { inviteId }), 403, "forbidden");

    expect((await a.post("/v1/invites/confirm", { inviteId })).body).toEqual({ status: "confirmed", epoch: 2 });
    expectError(await oldPhonePolls, 401, "unauthorized");
    expectError(await b.get("/v1/couple"), 401, "unauthorized");
    expectError(await bWatch.get("/v1/couple"), 401, "unauthorized");
    expect((await newB.get("/v1/couple")).body).toMatchObject({ member: "b", epoch: 2, paired: true });
    expect((await a.get("/v1/couple")).body).toMatchObject({ epoch: 2, partner: { devices: [{ kind: "phone" }] } });
    await newB.send("touch", { epoch: 2 });

    // The old recovery secret went with the old phone.
    const recover = (recoverySecret: string) =>
      call("POST", "/v1/recover", { body: { coupleId: a.coupleId, member: "b", recoverySecret, device: { kind: "phone" } } });
    expectError(await recover(b.recoverySecret), 401, "unauthorized");
    expect((await recover(newB.recoverySecret)).status).toBe(201);
  });

  it("works the other way round", async () => {
    const a = await createCouple();
    const b = await join(a);
    const newA = await join(b, "a");
    expect(newA.member).toBe("a");
    expectError(await a.get("/v1/couple"), 401, "unauthorized");
    expect((await newA.get("/v1/couple")).body).toMatchObject({ member: "a", epoch: 2 });
  });

  it("has nobody to replace before both are there", async () => {
    const a = await createCouple();
    expectError(await a.post("/v1/invites", { replace: "b" }), 409, "conflict");
  });
});
