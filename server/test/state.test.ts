import { runInDurableObject } from "cloudflare:test";
import { describe, expect, it } from "vitest";
import { LIMITS, SLOTS } from "../src/protocol";
import { expectError, pair, randomBytes, randomText, sleep, sql, stubOf, useFakeApns, type Device } from "./helpers";

useFakeApns();

const put = (device: Device, slot: string, at: number, box = randomText(40), epoch = 1) =>
  device.put(`/v1/state/${slot}`, { epoch, at, box });

const state = async (device: Device, since = 0) => (await device.get(`/v1/state?since=${since}`)).body as { rev: number; slots: any[] };

describe("state", () => {
  it("holds the latest value of every slot for both people", async () => {
    const { a, b } = await pair();
    const at = Date.now();
    expect(await state(a)).toEqual({ rev: 0, slots: [] });
    const box = randomText(80);
    expect(await put(a, "mood", at, box)).toMatchObject({ status: 200, body: { rev: 1 } });
    expect((await put(b, "mood", at)).body).toEqual({ rev: 2 });
    expect((await put(b, "health", at)).body).toEqual({ rev: 3 });

    const seen = await state(b);
    expect(seen.rev).toBe(3);
    expect(seen.slots.map(({ sender, slot, rev }) => [sender, slot, rev])).toEqual([
      ["a", "mood", 1],
      ["b", "mood", 2],
      ["b", "health", 3],
    ]);
    expect(seen.slots[0]).toEqual({ sender: "a", slot: "mood", rev: 1, epoch: 1, at, box });
    expect(await state(a)).toEqual(seen);
    expect((await state(a, 2)).slots.map((slot) => slot.slot)).toEqual(["health"]);
    expect(await state(a, 3)).toEqual({ rev: 3, slots: [] });
  });

  it("knows exactly the slots of the protocol", async () => {
    const { a } = await pair();
    for (const slot of SLOTS) expect((await put(a, slot, Date.now())).status).toBe(200);
    for (const slot of ["other", "Mood", "health2"]) {
      expectError(await put(a, slot, Date.now()), 404, "not_found");
      expectError(await a.delete(`/v1/state/${slot}`), 404, "not_found");
    }
  });

  it("lets the newest value win, in whatever order they arrive", async () => {
    const { a, aWatch, b } = await pair();
    const at = Date.now() - 10_000;
    const newest = randomText(40);
    expect((await put(aWatch, "health", at + 2, newest)).body).toEqual({ rev: 1 });
    // The phone was offline and only now uploads what it measured before.
    expect(await put(a, "health", at + 1)).toMatchObject({ status: 200, body: { rev: 1 } });
    expect((await state(b)).slots).toMatchObject([{ rev: 1, at: at + 2, box: newest }]);
    // Sending the same value again changes nothing either.
    expect((await put(aWatch, "health", at + 2, newest)).body).toEqual({ rev: 1 });
    // Another value for the same moment replaces it, so that a correction is possible.
    expect((await put(a, "health", at + 2)).body).toEqual({ rev: 2 });
    expect((await put(a, "health", at + 3)).body).toEqual({ rev: 3 });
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
    await put(a, "location", at, "c2VjcmV0");
    await put(b, "location", at);
    const deleted = await a.delete("/v1/state/location");
    expect(deleted).toMatchObject({ status: 200, body: { rev: 3 } });

    const after = await state(b, 2);
    expect(after.slots).toEqual([
      { sender: "a", slot: "location", rev: 3, epoch: 1, at: expect.any(Number), box: "", deleted: true },
    ]);
    expect(await sql(a, "SELECT 1 FROM state WHERE box = 'c2VjcmV0'")).toEqual([]);
    // The other person's own value is untouched.
    expect((await state(b)).slots.find((slot) => slot.sender === "b")).not.toHaveProperty("deleted");

    // An upload from before the deletion arrives late.
    expect((await put(a, "location", at + 1)).body).toEqual({ rev: 3 });
    expect((await state(b, 2)).slots).toMatchObject([{ deleted: true }]);
    // Deleting twice is no news.
    expect((await a.delete("/v1/state/location")).body).toEqual({ rev: 3 });
    // Sharing again works.
    await sleep(5);
    expect((await put(a, "location", Date.now() + 1000)).body).toEqual({ rev: 4 });
    expect((await state(b, 3)).slots[0]).not.toHaveProperty("deleted");
  });

  it("remembers a deletion even when nothing had arrived yet", async () => {
    const { a, b } = await pair();
    const at = Date.now() - 1000;
    expect((await a.delete("/v1/state/health")).body).toEqual({ rev: 1 });
    expect((await put(a, "health", at)).body).toEqual({ rev: 1 });
    expect((await state(b)).slots).toMatchObject([{ slot: "health", deleted: true, box: "" }]);
  });

  it("tells the waiting partner about a deletion", async () => {
    const { a, b } = await pair();
    await put(a, "location", Date.now());
    const poll = b.events(0, "&wait=20&stateRev=1");
    await sleep(100);
    await a.delete("/v1/state/location");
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
