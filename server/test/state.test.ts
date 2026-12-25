import { runInDurableObject } from "cloudflare:test";
import { describe, expect, it } from "vitest";
import { LIMITS, SLOTS } from "../src/protocol";
import { createCouple, expectError, join, pair, randomBytes, randomText, sleep, sql, stubOf, useFakeApns, type Device } from "./helpers";

useFakeApns();

const put = (device: Device, slot: string, at: number, box = randomText(40), more: object = {}) =>
  device.put(`/v1/state/${slot}`, { epoch: 1, at, box, ...more });

const state = async (device: Device, since = 0) => (await device.get(`/v1/state?since=${since}`)).body as { rev: number; slots: any[] };

describe("state", () => {
  it("holds the latest value of every slot for both people", async () => {
    const { a, b } = await pair();
    const at = Date.now();
    expect(await state(a)).toEqual({ rev: 0, slots: [] });
    const box = randomText(80);
    expect(await put(a, "mood", at, box)).toMatchObject({ status: 200, body: { rev: 1 } });
    expect((await put(b, "mood", at)).body).toEqual({ rev: 2 });
    expect((await put(b, "profile", at)).body).toEqual({ rev: 3 });

    const seen = await state(b);
    expect(seen.rev).toBe(3);
    expect(seen.slots.map(({ sender, slot, rev }) => [sender, slot, rev])).toEqual([
      ["a", "mood", 1],
      ["b", "mood", 2],
      ["b", "profile", 3],
    ]);
    expect(seen.slots[0]).toEqual({ sender: "a", slot: "mood", rev: 1, epoch: 1, at, box });
    expect(await state(a)).toEqual(seen);
    expect((await state(a, 2)).slots.map((slot) => slot.slot)).toEqual(["profile"]);
    expect(await state(a, 3)).toEqual({ rev: 3, slots: [] });
  });

  it("knows exactly the slots of the protocol", async () => {
    const { a } = await pair();
    expect([...SLOTS].sort()).toEqual(["cycle", "health", "location", "mood", "profile", "settings", "shared", "trend"]);
    const at = Date.now();
    await a.putSettings(at);
    for (const slot of SLOTS) expect((await put(a, slot, at, "AAAA", { settings: at })).status).toBe(200);
    for (const slot of ["other", "Mood", "health2"]) {
      expectError(await put(a, slot, at), 404, "not_found");
      expectError(await a.delete(`/v1/state/${slot}?at=${at}`), 404, "not_found");
    }
  });

  it("lets the newest value win, in whatever order they arrive", async () => {
    const { a, aWatch, b } = await pair();
    const at = Date.now() - 10_000;
    const newest = randomText(40);
    expect((await put(aWatch, "mood", at + 2, newest)).body).toEqual({ rev: 1 });
    // The phone was offline and only now uploads what was chosen before.
    expect(await put(a, "mood", at + 1)).toMatchObject({ status: 200, body: { rev: 1 } });
    expect((await state(b)).slots).toMatchObject([{ rev: 1, at: at + 2, box: newest }]);
    // Sending the same value again changes nothing either.
    expect((await put(aWatch, "mood", at + 2, newest)).body).toEqual({ rev: 1 });
    // Another value for the same moment replaces it, so that a correction is possible.
    expect((await put(a, "mood", at + 2)).body).toEqual({ rev: 2 });
    expect((await put(a, "mood", at + 3)).body).toEqual({ rev: 3 });
    expect((await state(b)).slots).toHaveLength(1);
  });

  it("does not let a clock that is far ahead block a slot", async () => {
    const { a, b } = await pair();
    await put(a, "mood", Date.now() + 365 * 86_400_000);
    const [{ at }] = (await state(b)).slots;
    expect(at - Date.now()).toBeLessThanOrEqual(LIMITS.clockAheadMs);
    expect(at - Date.now()).toBeGreaterThan(LIMITS.clockAheadMs - 10_000);
  });

  it("can be deleted, and stays deleted", async () => {
    const { a, b } = await pair();
    const at = Date.now();
    await put(a, "mood", at, "c2VjcmV0");
    await put(b, "mood", at);
    const deleted = await a.delete(`/v1/state/mood?at=${at + 10}`);
    expect(deleted).toMatchObject({ status: 200, body: { rev: 3 } });

    const after = await state(b, 2);
    expect(after.slots).toEqual([{ sender: "a", slot: "mood", rev: 3, epoch: 1, at: at + 10, box: "", deleted: true }]);
    expect(await sql(a, "SELECT 1 FROM state WHERE box = 'c2VjcmV0'")).toEqual([]);
    // The other person's own value is untouched.
    expect((await state(b)).slots.find((slot) => slot.sender === "b")).not.toHaveProperty("deleted");

    // An upload from before the deletion arrives late.
    expect((await put(a, "mood", at + 9)).body).toEqual({ rev: 3 });
    expect((await state(b, 2)).slots).toMatchObject([{ deleted: true }]);
    // Deleting twice is no news, but the later time counts from then on.
    expect((await a.delete(`/v1/state/mood?at=${at + 20}`)).body).toEqual({ rev: 3 });
    expect((await a.delete(`/v1/state/mood?at=${at + 15}`)).body).toEqual({ rev: 3 });
    expect((await put(a, "mood", at + 19)).body).toEqual({ rev: 3 });
    // Setting it again works.
    expect((await put(a, "mood", at + 21)).body).toEqual({ rev: 4 });
    expect((await state(b, 3)).slots[0]).not.toHaveProperty("deleted");
  });

  it("is only deleted by somebody who knows the newest value", async () => {
    const { a, b } = await pair();
    const at = Date.now();
    const box = randomText(40);
    await put(a, "mood", at, box);
    expect(await a.delete(`/v1/state/mood?at=${at - 1}`)).toMatchObject({ status: 200, body: { rev: 1 } });
    expect((await state(b)).slots).toMatchObject([{ rev: 1, box }]);
    // The time is not optional.
    for (const query of ["", "?at=", "?at=now", "?at=-1", "?at=1.5"]) {
      expectError(await a.delete(`/v1/state/mood${query}`), 400, "bad_request");
    }
    expect((await a.delete(`/v1/state/mood?at=${at}`)).body).toEqual({ rev: 2 });
  });

  it("pulls back the time of a deletion like any other", async () => {
    const { a, b } = await pair();
    await a.delete(`/v1/state/mood?at=${Date.now() + 365 * 86_400_000}`);
    const [{ at }] = (await state(b)).slots;
    expect(at - Date.now()).toBeLessThanOrEqual(LIMITS.clockAheadMs);
    expect(at - Date.now()).toBeGreaterThan(LIMITS.clockAheadMs - 10_000);
  });

  it("remembers a deletion even when nothing had arrived yet", async () => {
    const { a, b } = await pair();
    const at = Date.now();
    expect((await a.delete(`/v1/state/mood?at=${at}`)).body).toEqual({ rev: 1 });
    expect((await put(a, "mood", at - 1)).body).toEqual({ rev: 1 });
    expect((await state(b)).slots).toMatchObject([{ slot: "mood", deleted: true, box: "", at }]);
  });

  it("tells the waiting partner about a deletion", async () => {
    const { a, b } = await pair();
    await put(a, "mood", Date.now());
    const poll = b.events(0, "&wait=20&stateRev=1");
    await sleep(100);
    await a.delete(`/v1/state/mood?at=${Date.now()}`);
    expect(await poll).toMatchObject({ items: [], stateRev: 2 });
  });

  it("has one shared slot that both may write", async () => {
    const { a, b } = await pair();
    const at = Date.now();
    await put(a, "shared", at);
    await put(b, "shared", at + 1);
    expect((await state(a)).slots).toMatchObject([{ slot: "shared", sender: "b", rev: 2, at: at + 1 }]);
    expect((await put(a, "shared", at)).body).toEqual({ rev: 2 });
    await put(a, "shared", at + 2);
    expect((await state(b)).slots).toMatchObject([{ slot: "shared", sender: "a", rev: 3 }]);
  });

  it("refuses what cannot be right", async () => {
    const { a } = await pair();
    const good = { epoch: 1, at: 1, box: "AAAA" };
    for (const body of [
      { ...good, epoch: 2 },
      { ...good, epoch: 0 },
      { ...good, at: "1" },
      { ...good, at: 1.5 },
      { ...good, at: -1 },
      { ...good, at: undefined },
      { ...good, box: "?" },
      { ...good, box: undefined },
    ]) {
      expectError(await a.put("/v1/state/mood", body), 400, "bad_request");
    }
    expectError(await a.put("/v1/state/mood", { ...good, box: randomText(LIMITS.boxBytes + 1) }), 413, "too_large");
    expect((await a.put("/v1/state/mood", { ...good, box: randomText(LIMITS.boxBytes) })).status).toBe(200);
    expectError(await a.get("/v1/state?since=x"), 400, "bad_request");
  });
});

describe("sharing settings", () => {
  const GUARDED = ["health", "trend", "location", "cycle"];

  it("are never shown to the partner, nor that they have changed", async () => {
    const { a, aWatch, b, bWatch } = await pair();
    const at = Date.now();
    await put(b, "mood", at);
    const partnerWaits = [b, bWatch].map((device) => device.events(0, "&wait=1&stateRev=1"));
    const ownWatchWaits = aWatch.events(0, "&wait=20&stateRev=1");
    await sleep(100);
    const box = randomText(40);
    expect((await put(a, "settings", at, box)).body).toEqual({ rev: 2 });

    // The person's own watch learns about it at once.
    expect(await ownWatchWaits).toMatchObject({ items: [], stateRev: 2 });
    expect((await state(aWatch, 1)).slots).toEqual([{ sender: "a", slot: "settings", rev: 2, epoch: 1, at, box }]);
    // For the partner nothing has happened: the poll runs out, and there is no new revision.
    const started = performance.now();
    for (const page of await Promise.all(partnerWaits)) expect(page).toMatchObject({ items: [], stateRev: 1 });
    expect(performance.now() - started).toBeGreaterThan(500);
    const seenByPartner = await state(b);
    expect(seenByPartner).toMatchObject({ rev: 1, slots: [{ slot: "mood" }] });
    expect(seenByPartner.slots).toHaveLength(1);

    // The same goes for deleting them.
    expect((await a.delete(`/v1/state/settings?at=${at + 1}`)).body).toEqual({ rev: 3 });
    expect(await state(b)).toEqual(seenByPartner);
    expect(await b.events(0, "&stateRev=1")).toMatchObject({ stateRev: 1 });
    // Both can have their own, and each sees only that.
    await b.putSettings(at);
    expect((await state(b)).slots.filter(({ slot }) => slot === "settings")).toMatchObject([{ sender: "b" }]);
    expect((await state(a)).slots.filter(({ slot }) => slot === "settings")).toMatchObject([{ sender: "a", deleted: true }]);
  });

  it("decide whether anything can be shared at all", async () => {
    const { a, b } = await pair();
    const at = Date.now();
    await b.putSettings(at); // somebody else's settings do not help
    for (const slot of GUARDED) expectError(await put(a, slot, at, "AAAA", { settings: at }), 409, "stale_settings");
    await a.putSettings(at);
    for (const slot of GUARDED) {
      expectError(await put(a, slot, at), 400, "bad_request");
      expectError(await put(a, slot, at, "AAAA", { settings: "1" }), 400, "bad_request");
      expectError(await put(a, slot, at, "AAAA", { settings: at - 1 }), 409, "stale_settings");
      expect((await put(a, slot, at, "AAAA", { settings: at })).status).toBe(200);
    }
    // Without settings nothing is shared, also after they were deleted.
    await a.delete(`/v1/state/settings?at=${at + 1}`);
    for (const slot of GUARDED) expectError(await put(a, slot, at + 2, "AAAA", { settings: at + 2 }), 409, "stale_settings");
    // Everything else does not depend on them.
    for (const slot of ["mood", "profile", "shared"]) {
      expect((await put(a, slot, at, "AAAA", { settings: "ignored" })).status).toBe(200);
    }
  });

  it("stop a watch that still works with the old ones", async () => {
    const { a, aWatch, b } = await pair();
    const before = Date.now() - 10_000;
    await a.putSettings(before);
    const withHeartRate = randomText(80);
    await put(aWatch, "health", before + 1, withHeartRate, { settings: before });

    // The phone switches the heart rate off and shares the rest again.
    const now = Date.now();
    await a.putSettings(now);
    const withoutHeartRate = randomText(60);
    expect((await put(a, "health", now + 1, withoutHeartRate, { settings: now })).status).toBe(200);
    // The watch has measured something new, but has not heard of the change yet.
    expectError(await put(aWatch, "health", now + 500, withHeartRate, { settings: before }), 409, "stale_settings");
    const seen = (await state(b)).slots.filter(({ slot }) => slot === "health");
    expect(seen).toMatchObject([{ box: withoutHeartRate }]);
    // With the settings it finds on the server it may go on.
    const [{ at }] = (await state(aWatch)).slots.filter(({ slot }) => slot === "settings");
    expect((await put(aWatch, "health", now + 500, withoutHeartRate, { settings: at })).status).toBe(200);
  });

  it("can be followed even when the value on the server is ahead of the clock", async () => {
    const { a, aWatch, b } = await pair();
    const before = Date.now() - 10_000;
    await a.putSettings(before);
    // The watch's clock runs an hour ahead, so the server has pulled its value back to a minute ahead.
    await put(aWatch, "health", Date.now() + 3_600_000, randomText(80), { settings: before });
    const now = Date.now();
    await a.putSettings(now);
    const [stored] = (await state(a)).slots.filter(({ slot }) => slot === "health");
    expect(stored.at).toBeGreaterThan(now + 30_000);

    const trimmed = randomText(60);
    // With the time of its own clock the phone would achieve nothing.
    await put(a, "health", now + 1, trimmed, { settings: now });
    expect((await state(b)).slots).toMatchObject([{ slot: "health", box: stored.box }]);
    await put(a, "health", stored.at + 1, trimmed, { settings: now });
    expect((await state(b)).slots).toMatchObject([{ slot: "health", box: trimmed }]);
    // The same for something that is switched off as a whole.
    const [replaced] = (await state(a)).slots.filter(({ slot }) => slot === "health");
    await a.delete(`/v1/state/health?at=${replaced.at + 1}`);
    expect((await state(b)).slots).toMatchObject([{ slot: "health", deleted: true }]);
  });

  it("keep their time when they are encrypted again for a new key", async () => {
    const a = await createCouple();
    await join(a);
    const at = Date.now();
    await a.putSettings(at);
    await join(a, "b"); // the partner has a new phone, and the couple a new key
    const box = randomText(40);
    expectError(await put(a, "settings", at, box), 409, "stale_epoch");
    expect((await put(a, "settings", at, box, { epoch: 2 })).body).toEqual({ rev: 2 });
    expect((await state(a)).slots).toEqual([{ sender: "a", slot: "settings", rev: 2, epoch: 2, at, box }]);
    expect((await put(a, "health", at, "AAAA", { epoch: 2, settings: at })).status).toBe(200);
  });
});

describe("blobs", () => {
  it("come back as they were sent", async () => {
    const { a, b } = await pair();
    const path = `/v1/blobs/${crypto.randomUUID()}`;
    const data = randomBytes(LIMITS.blobBytes); // the largest that is allowed
    expect((await a.put(path, data)).status).toBe(204);
    for (const device of [a, b]) {
      const answer = await device.get(path);
      expect(answer.status).toBe(200);
      expect(answer.headers.get("content-type")).toBe("application/octet-stream");
      expect(answer.body.byteLength).toBe(data.byteLength);
      expect(crypto.subtle.timingSafeEqual(answer.body, data)).toBe(true);
    }
  });

  it("can be sent again, but not replaced", async () => {
    const { a, b } = await pair();
    const path = `/v1/blobs/${crypto.randomUUID()}`;
    await a.put(path, new Uint8Array([1, 2, 3]));
    expect((await a.put(path, new Uint8Array([9, 9, 9]))).status).toBe(204);
    expectError(await b.put(path, new Uint8Array([9])), 409, "conflict");
    expect([...(await b.get(path)).body]).toEqual([1, 2, 3]);
  });

  it("have limits", async () => {
    const { a } = await pair();
    const id = crypto.randomUUID();
    expectError(await a.put(`/v1/blobs/${id}`, new Uint8Array(LIMITS.blobBytes + 1)), 413, "too_large");
    expectError(await a.put(`/v1/blobs/${id}`, new Uint8Array(0)), 400, "bad_request");
    expectError(await a.put("/v1/blobs/nonsense", new Uint8Array(1)), 400, "bad_request");
    expectError(await a.get(`/v1/blobs/${id}`), 404, "not_found");
    expectError(await a.get("/v1/blobs/nonsense"), 404, "not_found");
  });

  it("make room by dropping the oldest beyond 200 MB", async () => {
    const { a, b } = await pair();
    const [first, second, third] = [1, 2, 3].map(() => crypto.randomUUID());
    await a.put(`/v1/blobs/${first}`, new Uint8Array(1000));
    await b.put(`/v1/blobs/${second}`, new Uint8Array(1000));
    // Pretend that the rest of the space is in use, instead of uploading 200 MB.
    await runInDurableObject(stubOf(a), (_, { storage }) => {
      storage.sql.exec("UPDATE couple SET blob_bytes = ?", LIMITS.blobTotalBytes);
    });
    await a.put(`/v1/blobs/${third}`, new Uint8Array(500));
    expect((await a.get(`/v1/blobs/${first}`)).status).toBe(404);
    expect((await a.get(`/v1/blobs/${second}`)).status).toBe(200);
    expect((await a.get(`/v1/blobs/${third}`)).status).toBe(200);
    expect(await sql(a, "SELECT blob_bytes FROM couple")).toEqual([{ blob_bytes: LIMITS.blobTotalBytes - 500 }]);
  });
});
