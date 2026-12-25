import { runInDurableObject } from "cloudflare:test";
import { describe, expect, it, vi } from "vitest";
import { LiveChannels } from "../src/live";
import { LIMITS } from "../src/protocol";
import { expectError, pair, randomText, setClock, sleep, sql, stubOf, useFakeApns, type Device } from "./helpers";

useFakeApns();

const post = (device: Device, session: string, n: number, box = randomText(40)) =>
  device.post(`/v1/live/${session}`, { n, epoch: 1, box });

const read = async (device: Device, session: string, query = "") => {
  const answer = await device.get(`/v1/live/${session}${query}`);
  expect(answer.status).toBe(200);
  return answer.body as { items: any[]; cursor: number; now: number };
};

describe("the live channel", () => {
  it("shows each person only what the other one sent", async () => {
    const { a, b, aWatch } = await pair();
    const session = randomText(16);
    const box = randomText(50);
    expect((await post(a, session, 1, box)).status).toBe(204);
    await post(b, session, 1);
    await post(a, session, 2);

    const seenByB = await read(b, session);
    expect(seenByB).toEqual({
      items: [
        { c: 1, sender: "a", n: 1, epoch: 1, box, at: expect.any(Number) },
        { c: 3, sender: "a", n: 2, epoch: 1, box: expect.any(String), at: expect.any(Number) },
      ],
      cursor: 3,
      now: expect.any(Number),
    });
    for (const device of [a, aWatch]) expect((await read(device, session)).items).toMatchObject([{ c: 2, sender: "b" }]);
    expect((await read(b, session, "?after=1")).items).toMatchObject([{ c: 3 }]);
    expect(await read(b, session, "?after=3")).toMatchObject({ items: [], cursor: 3 });
  });

  it("keeps couples and sessions apart", async () => {
    const [one, two] = [await pair(), await pair()];
    await post(one.a, "session", 1);
    expect((await read(two.b, "session")).items).toEqual([]);
    expect((await read(one.b, "other")).items).toEqual([]);
    expect((await read(one.b, "session")).items).toHaveLength(1);
  });

  it("wakes the other person right away, but not the sender", async () => {
    const { a, b } = await pair();
    const waitsB = read(b, "s", "?after=0&wait=20");
    const waitsA = read(a, "s", "?after=0&wait=1");
    await sleep(100);
    const sentAt = performance.now();
    await post(a, "s", 7);
    expect((await waitsB).items).toMatchObject([{ sender: "a", n: 7 }]);
    expect(performance.now() - sentAt).toBeLessThan(500);
    expect((await waitsA).items).toEqual([]);
  });

  it("delivers an item once even if it is sent twice", async () => {
    const { a, aWatch, b } = await pair();
    const box = randomText(40);
    await post(a, "s", 1, box);
    expect((await post(a, "s", 1, box)).status).toBe(204);
    await post(aWatch, "s", 1, box); // every device counts on its own
    expect((await read(b, "s")).items.map((item) => item.c)).toEqual([1, 2]);
  });

  it("does not lose items when an app restarts and counts from 1 again", async () => {
    const { a, b } = await pair();
    await post(a, "s", 1);
    await post(a, "s", 2);
    const afterRestart = randomText(40);
    await post(a, "s", 1, afterRestart);
    expect((await read(b, "s", "?after=2")).items).toMatchObject([{ c: 3, n: 1, box: afterRestart }]);
  });

  it("starts over with a cursor from a channel that is gone", async () => {
    const { a, b } = await pair();
    await post(a, "s", 1);
    expect(await read(b, "s", "?after=500")).toMatchObject({ items: [{ c: 1 }], cursor: 1 });
    expect(await read(b, "new", "?after=500")).toMatchObject({ items: [], cursor: 0 });
  });

  it("is not written to disk", async () => {
    const { a, b } = await pair();
    await post(a, "s", 1, "bGl2ZS1zZWNyZXQ");
    const tables = await sql<{ name: string }>(a, "SELECT name FROM sqlite_master WHERE type = 'table'");
    for (const { name } of tables.filter(({ name }) => !name.startsWith("_"))) {
      expect(JSON.stringify(await sql(a, `SELECT * FROM ${name}`))).not.toContain("bGl2ZS1zZWNyZXQ");
    }
    expect((await read(b, "s")).items).toHaveLength(1);
  });

  it("checks what it gets", async () => {
    const { a } = await pair();
    let time = Date.now();
    const nextSecond = () => setClock((time += 1000)); // refused requests count against the rate limit as well
    for (const session of ["a b", "x".repeat(65), "%F0%9F%8E%89", "a.b"]) {
      nextSecond();
      expectError(await post(a, session, 1), 400, "bad_request");
      expectError(await a.get(`/v1/live/${session}`), 400, "bad_request");
    }
    const good = { n: 1, epoch: 1, box: "AAAA" };
    for (const body of [{ ...good, n: -1 }, { ...good, n: "1" }, { ...good, epoch: 2 }, { ...good, box: "?" }, {}]) {
      nextSecond();
      expectError(await a.post("/v1/live/s", body), 400, "bad_request");
    }
    expectError(await a.post("/v1/live/s", { ...good, box: randomText(LIMITS.liveBoxBytes + 1) }), 413, "too_large");
  });

  it("allows five posts a second and device", async () => {
    const { a, aWatch } = await pair();
    const start = Date.now();
    setClock(start);
    for (let n = 1; n <= 5; n++) expect((await post(a, "s", n)).status).toBe(204);
    const refused = await post(a, "s", 6);
    expectError(refused, 429, "rate_limited");
    expect(refused.headers.get("retry-after")).toBe("1");
    expect((await post(aWatch, "s", 1)).status).toBe(204);
    setClock(start + 200); // one is earned back after a fifth of a second
    expect((await post(a, "s", 6)).status).toBe(204);
    expect((await post(a, "s", 7)).status).toBe(429);
    // It has its own allowance and does not use up the one for other writes.
    expect((await a.post("/v1/receipts", { ids: [] })).status).toBe(204);
  });
});

describe("the memory of the live channel", () => {
  const item = (sender: "a" | "b", n: number) => ({ sender, n, epoch: 1, box: "AAAA", at: 0 });

  // Timers may only be created inside a Durable Object's own context.
  const inside = async (test: (channels: LiveChannels) => void) => {
    const { a } = await pair();
    await runInDurableObject(stubOf(a), () => {
      const channels = new LiveChannels();
      try {
        test(channels);
      } finally {
        channels.clear();
      }
    });
  };

  it("holds the last 60 items of each person", () =>
    inside((channels) => {
      for (let n = 1; n <= 70; n++) channels.post("s", "phone-a", item("a", n));
      channels.post("s", "phone-b", item("b", 1));
      const seenByB = channels.read("s", "b", 0);
      expect(seenByB.items).toHaveLength(LIMITS.liveItems);
      expect(seenByB.items[0]!.n).toBe(11);
      // A talkative person does not push out what the other one sent.
      expect(channels.read("s", "a", 0).items).toHaveLength(1);
    }));

  it("is cleared after two minutes without anybody sending or reading", async () => {
    const timers = vi.spyOn(globalThis, "setTimeout");
    await inside((channels) => {
      channels.post("s", "phone-a", item("a", 1));
      const lastIdleTimer = () => timers.mock.calls.filter(([, ms]) => ms === LIMITS.liveIdleMs).at(-1)![0] as () => void;
      const count = timers.mock.calls.length;
      channels.read("s", "b", 0); // reading keeps it alive
      expect(timers.mock.calls.length).toBe(count + 1);
      lastIdleTimer()();
      expect(channels.read("s", "b", 0)).toEqual({ items: [], cursor: 0 });
    });
  });

  it("does not grow without end", () =>
    inside((channels) => {
      for (let i = 0; i < 50; i++) channels.post(`s${i}`, "phone-a", item("a", 1));
      const { size } = (channels as unknown as { channels: Map<string, unknown> }).channels;
      expect(size).toBe(LIMITS.liveSessions);
      expect(channels.read("s49", "b", 0).items).toHaveLength(1);
      expect(channels.read("s0", "b", 0).items).toHaveLength(0);
    }));
});
