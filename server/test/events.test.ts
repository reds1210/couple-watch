import { evictDurableObject, runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { describe, expect, it, vi } from "vitest";
import { LIMITS } from "../src/protocol";
import {
  createCouple,
  expectError,
  join,
  pair,
  randomText,
  setClock,
  sleep,
  sql,
  stubOf,
  useFakeApns,
  type EventItem,
  type ReceiptItem,
} from "./helpers";

useFakeApns();

const receipts = (items: (EventItem | ReceiptItem)[]) => items.filter((item): item is ReceiptItem => item.kind === "receipt");
const eventsOf = (items: (EventItem | ReceiptItem)[]) => items.filter((item): item is EventItem => item.kind === "event");

describe("events", () => {
  it("are numbered in order and reach both people", async () => {
    const { a, b } = await pair();
    const box = randomText(100);
    const first = await a.send("touch", { box });
    const second = await b.send("message");
    const third = await a.send("silent");
    expect([first.seq, second.seq, third.seq]).toEqual([1, 2, 3]);

    for (const device of [a, b]) {
      const page = await device.events(0);
      expect(page.items.map((item) => item.seq)).toEqual([1, 2, 3]);
      expect(page).toMatchObject({ latest: 3, stateRev: 0, now: expect.any(Number) });
      expect(page.items[0]).toEqual({
        seq: 1,
        kind: "event",
        id: first.id,
        sender: "a",
        epoch: 1,
        notify: "touch",
        box,
        at: expect.any(Number),
      });
    }
  });

  it("get distinct numbers without gaps when sent at the same time", async () => {
    const { a, b } = await pair();
    const sent = await Promise.all(Array.from({ length: 20 }, (_, i) => (i % 2 ? a : b).send("silent")));
    expect(sent.map(({ seq }) => seq).sort((x, y) => x - y)).toEqual(Array.from({ length: 20 }, (_, i) => i + 1));
    const { items } = await a.events(0);
    expect(items.map((item) => item.seq)).toEqual(Array.from({ length: 20 }, (_, i) => i + 1));
  });

  it("keep their number when they are sent again", async () => {
    const { a, b } = await pair();
    const body = { id: crypto.randomUUID(), epoch: 1, notify: "touch", box: randomText(60) };
    const answers = await Promise.all(Array.from({ length: 5 }, () => a.post("/v1/events", body)));
    for (const answer of answers) expect(answer).toMatchObject({ status: 200, body: { seq: 1 } });
    await a.send("silent");
    expect((await a.post("/v1/events", body)).body).toEqual({ seq: 1 });
    expect((await b.events(0)).items).toHaveLength(2);
    // An id belongs to whoever used it first.
    expectError(await b.post("/v1/events", body), 409, "conflict");
  });

  it("come in pages", async () => {
    const { a, b } = await pair();
    for (let i = 0; i < 5; i++) await a.send("silent");
    const first = await b.events(0, "&limit=2");
    expect(first.items.map((item) => item.seq)).toEqual([1, 2]);
    expect(first.latest).toBe(5);
    // Asking for the second page confirms the first, whose receipts are numbered after everything else.
    const second = await b.events(2, "&limit=2");
    expect(second.items.map((item) => item.seq)).toEqual([3, 4]);
    expect(second.latest).toBe(7);
    const rest = await b.events(4, "&limit=100");
    expect(rest.items.map((item) => [item.seq, item.kind])).toEqual([
      [5, "event"],
      [6, "receipt"],
      [7, "receipt"],
      [8, "receipt"],
      [9, "receipt"],
    ]);
    expect(eventsOf((await b.events(0, "&limit=0")).items)).toHaveLength(1);
    // Five events and four receipts: nobody has confirmed the fifth yet.
    expect((await b.events(0, "&limit=5000")).items).toHaveLength(9);
  });

  it("are refused when something is wrong with them", async () => {
    const { a } = await pair();
    const good = { id: crypto.randomUUID(), epoch: 1, notify: "touch", box: randomText(60) };
    const bad: Record<string, unknown>[] = [
      { ...good, id: "not-a-uuid" },
      { ...good, id: good.id.toUpperCase().replace(/[0-9]/g, "A") },
      { ...good, id: undefined },
      { ...good, epoch: 0 },
      { ...good, epoch: 2 }, // no such key version yet
      { ...good, epoch: "1" },
      { ...good, notify: "loud" },
      { ...good, box: "not base64url!" },
      { ...good, box: "abc=" },
      { ...good, box: undefined },
    ];
    for (const body of bad) expectError(await a.post("/v1/events", body), 400, "bad_request");
    for (const body of ["", "nonsense", "[]", "null", "5"]) expectError(await a.post("/v1/events", body), 400, "bad_request");
    for (const query of ["after=-1", "after=x", "after=1.5", "after=0&wait=x", "after=0&limit=x"]) {
      expectError(await a.get(`/v1/events?${query}`), 400, "bad_request");
    }
    for (const later of ["1", 1.5, -1, true, null, Date.now() + LIMITS.laterMs + 60_000]) {
      expectError(await a.post("/v1/events", { ...good, later }), 400, "bad_request");
      // Nobody waits for the end of the quiet hours with these, so the field does not matter.
      for (const notify of ["urgent", "silent"]) {
        expect((await a.post("/v1/events", { ...good, id: crypto.randomUUID(), notify, later })).status).toBe(200);
      }
    }
    expect((await a.events(0)).items.filter((item) => item.kind === "event" && item.notify === "touch")).toEqual([]);
    expect((await a.post("/v1/events", { ...good, later: Date.now() + LIMITS.laterMs - 60_000 })).status).toBe(200);
    // Unknown fields are ignored.
    expect((await a.post("/v1/events", { ...good, id: crypto.randomUUID(), unknown: true })).status).toBe(200);
  });

  it("may hold a box of 64 KB and no more", async () => {
    const { a, b } = await pair();
    const largest = randomText(LIMITS.boxBytes);
    const { seq } = await a.send("silent", { box: largest });
    expect(eventsOf((await b.events(seq - 1)).items)[0]!.box === largest).toBe(true);
    const tooLarge = { id: crypto.randomUUID(), epoch: 1, notify: "silent", box: randomText(LIMITS.boxBytes + 1) };
    expectError(await a.post("/v1/events", tooLarge), 413, "too_large");
    expectError(await a.post("/v1/events", { ...tooLarge, box: "A".repeat(200_000) }), 413, "too_large");
  });
});

describe("the key version", () => {
  it("has to be the current one for everything new", async () => {
    const a = await createCouple();
    await join(a);
    const early = { id: crypto.randomUUID(), epoch: 1, notify: "touch", box: randomText(60) };
    expect((await a.post("/v1/events", early)).body).toEqual({ seq: 1 });
    await join(a, "b"); // the partner has a new phone, and the couple a new key

    const writes = (epoch: number) => [
      a.post("/v1/events", { id: crypto.randomUUID(), epoch, notify: "touch", box: "AAAA" }),
      a.put("/v1/state/mood", { epoch, at: Date.now(), box: "AAAA" }),
      a.post("/v1/live/s", { epoch, n: Date.now(), box: "AAAA" }),
    ];
    for (const answer of await Promise.all(writes(1))) expectError(answer, 409, "stale_epoch");
    for (const answer of await Promise.all(writes(3))) expectError(answer, 400, "bad_request");
    expect((await a.events(0)).items).toHaveLength(1);
    expect((await a.get("/v1/state")).body).toEqual({ rev: 0, slots: [] });
    expect((await Promise.all(writes(2))).map(({ status }) => status)).toEqual([200, 200, 204]);
    // What is already stored keeps its number: the first answer may have got lost before the key changed.
    expect(await a.post("/v1/events", early)).toMatchObject({ status: 200, body: { seq: 1 } });
  });
});

describe("a quick look", () => {
  it("shows events without confirming them", async () => {
    const { a, b, bWatch } = await pair();
    const { seq } = await a.send("touch");
    const second = await a.send("touch");
    // How the notification extension fetches one event.
    const page = await b.events(second.seq - 1, "&limit=1&peek=1");
    expect(page).toMatchObject({ items: [{ kind: "event", id: second.id }], latest: 2 });
    for (const device of [b, bWatch]) await device.events(second.seq, "&peek=1");
    expect(receipts((await a.events(0)).items)).toEqual([]);

    await b.events(seq, "&peek=0"); // the same as without it
    expect(receipts((await a.events(0)).items)).toHaveLength(1);
    expectError(await b.get("/v1/events?after=0&peek=yes"), 400, "bad_request");
  });

  it("does not wait and leaves the app's own poll alone", async () => {
    const { a, b } = await pair();
    let ended = false;
    const held = b.events(0, "&wait=20").finally(() => (ended = true));
    await sleep(50);
    const started = performance.now();
    expect((await b.events(0, "&wait=20&peek=1")).items).toEqual([]);
    expect(performance.now() - started).toBeLessThan(1000);
    await sleep(100);
    expect(ended).toBe(false);
    const { id } = await a.send("silent");
    expect((await held).items).toMatchObject([{ id }]);
  });
});

describe("long polling", () => {
  it("answers as soon as an event arrives", async () => {
    const { a, bWatch } = await pair();
    const poll = bWatch.events(0, "&wait=20");
    await sleep(100);
    const sentAt = performance.now();
    const { id } = await a.send("touch");
    const page = await poll;
    expect(performance.now() - sentAt).toBeLessThan(1000);
    expect(page.items).toMatchObject([{ kind: "event", id }]);
  });

  it("wakes every device that is waiting", async () => {
    const { a, b, aWatch, bWatch } = await pair();
    const polls = [b, aWatch, bWatch].map((device) => device.events(0, "&wait=20"));
    await sleep(100);
    const { id } = await a.send("silent");
    for (const page of await Promise.all(polls)) expect(page.items).toMatchObject([{ id }]);
  });

  it("answers at once when there already is something", async () => {
    const { a, b } = await pair();
    await a.send("silent");
    const started = performance.now();
    expect((await b.events(0, "&wait=20")).items).toHaveLength(1);
    expect(performance.now() - started).toBeLessThan(1000);
  });

  it("gives up after the requested time", async () => {
    const { b } = await pair();
    const started = performance.now();
    expect(await b.events(0, "&wait=1")).toMatchObject({ items: [], latest: 0, stateRev: 0 });
    expect(performance.now() - started).toBeGreaterThan(900);
    expect(performance.now() - started).toBeLessThan(3000);
  });

  it("never holds a request longer than 25 seconds", async () => {
    const { b } = await pair();
    const timers = vi.spyOn(globalThis, "setTimeout");
    const abort = new AbortController();
    const poll = b.get("/v1/events?after=0&wait=600", abort.signal).catch(() => "aborted");
    await sleep(100);
    const longest = Math.max(...timers.mock.calls.map(([, ms]) => ms ?? 0));
    expect(longest).toBeGreaterThan(24_000);
    expect(longest).toBeLessThanOrEqual(25_000);
    abort.abort();
    await poll;
  });

  it("answers when the state has changed", async () => {
    const { a, b } = await pair();
    const poll = b.events(0, "&wait=20");
    const known = b.events(0, "&wait=20&stateRev=0"); // replaces the first one
    await sleep(100);
    await a.put("/v1/state/mood", { epoch: 1, at: Date.now(), box: randomText(40) });
    expect(await known).toMatchObject({ items: [], stateRev: 1 });
    expect((await poll).items).toEqual([]);
    // Whoever still has the old revision is told right away.
    expect(await b.events(0, "&wait=20&stateRev=0")).toMatchObject({ items: [], stateRev: 1 });
  });

  it("ends an older poll of the same device", async () => {
    const { a, b } = await pair();
    const older = b.events(0, "&wait=20");
    await sleep(100);
    const started = performance.now();
    const newer = b.events(0, "&wait=20");
    expect(await older).toMatchObject({ items: [] });
    expect(performance.now() - started).toBeLessThan(1000);
    const { id } = await a.send("silent");
    expect((await newer).items).toMatchObject([{ id }]);
  });

  it("keeps different kinds of polls apart", async () => {
    const { a, b } = await pair();
    const events = b.events(0, "&wait=20");
    const live = b.get("/v1/live/session?wait=1");
    expect((await live).body.items).toEqual([]);
    const { id } = await a.send("silent");
    expect((await events).items).toMatchObject([{ id }]);
  });

  it("does not disturb a held poll with a quick look", async () => {
    const { a, b } = await pair();
    const held = b.events(0, "&wait=20");
    await sleep(50);
    expect((await b.events(0)).items).toEqual([]);
    await sleep(50);
    const { id } = await a.send("silent");
    expect((await held).items).toMatchObject([{ id }]);
  });

  it("forgets a client that hangs up", async () => {
    const { b, bWatch } = await pair();
    const abort = new AbortController();
    const gone = bWatch.get("/v1/events?after=0&wait=25", abort.signal).then(
      () => "answered",
      () => "aborted",
    );
    await sleep(100);
    const listening = () =>
      runInDurableObject(stubOf(b), (couple) => {
        const { polls } = couple as unknown as { polls: { waiting: Map<string, unknown> } };
        return polls.waiting.size;
      });
    expect(await listening()).toBe(1);
    abort.abort();
    expect(await gone).toBe("aborted");
    await vi.waitFor(async () => expect(await listening()).toBe(0));
  });
});

describe("receipts", () => {
  it("are created by asking for what comes next", async () => {
    const { a, bWatch } = await pair();
    const { id, seq } = await a.send("touch");
    // Reading alone is not enough: the answer may get lost on the way.
    await bWatch.events(0);
    expect(receipts((await a.events(0)).items)).toEqual([]);

    await bWatch.events(seq);
    expect(receipts((await a.events(0)).items)).toEqual([
      { seq: 2, kind: "receipt", eventId: id, device: "watch", at: expect.any(Number) },
    ]);
  });

  it("reach the sender while it waits", async () => {
    const { a, bWatch } = await pair();
    const { id, seq } = await a.send("touch");
    const poll = a.events(seq, "&wait=20");
    await sleep(100);
    await bWatch.events(seq);
    expect((await poll).items).toMatchObject([{ kind: "receipt", eventId: id, device: "watch" }]);
  });

  it("can be sent by the notification extension", async () => {
    const { a, b } = await pair();
    const { id } = await a.send("touch");
    expect((await b.post("/v1/receipts", { ids: [id] })).status).toBe(204);
    expect(receipts((await a.events(0)).items)).toMatchObject([{ eventId: id, device: "phone" }]);
  });

  it("exist once per event, however often and on however many devices it arrives", async () => {
    const { a, b, bWatch } = await pair();
    const first = await a.send("touch");
    const second = await a.send("touch");
    await Promise.all([
      b.post("/v1/receipts", { ids: [first.id, first.id] }),
      bWatch.post("/v1/receipts", { ids: [first.id] }),
      b.events(first.seq),
      bWatch.events(first.seq),
    ]);
    await b.events(second.seq);
    await bWatch.events(second.seq);
    await b.post("/v1/receipts", { ids: [first.id, second.id] });
    const all = receipts((await a.events(0)).items);
    expect(all.map((receipt) => receipt.eventId).sort()).toEqual([first.id, second.id].sort());
    expect(all.map((receipt) => receipt.seq).sort()).toEqual([3, 4]);
  });

  it("are not created by the sender's own devices", async () => {
    const { a, aWatch } = await pair();
    const { id, seq } = await a.send("touch");
    await a.events(seq);
    await aWatch.events(seq);
    await aWatch.post("/v1/receipts", { ids: [id] });
    expect(receipts((await a.events(0)).items)).toEqual([]);
  });

  it("ignore unknown events but not nonsense", async () => {
    const { a, b } = await pair();
    expect((await b.post("/v1/receipts", { ids: [crypto.randomUUID()] })).status).toBe(204);
    expect((await b.post("/v1/receipts", { ids: [] })).status).toBe(204);
    for (const ids of [undefined, "x", ["x"], [5], {}]) expectError(await b.post("/v1/receipts", { ids }), 400, "bad_request");
    expect((await a.events(0)).items).toEqual([]);
  });
});

describe("keeping events", () => {
  it("catches up after being away, also when the object was evicted", async () => {
    const { a, b } = await pair();
    const sent = [];
    for (let i = 0; i < 3; i++) sent.push(await a.send("silent"));
    await b.events(1);
    await evictDurableObject(stubOf(a));
    sent.push(await a.send("silent"));
    const { items } = await b.events(1);
    expect(eventsOf(items).map((item) => item.id)).toEqual(sent.slice(1).map(({ id }) => id));
    expect(receipts(items)).toMatchObject([{ eventId: sent[0]!.id }]);
  });

  it("goes on with what an earlier version of the server has stored", async () => {
    const { a, b } = await pair();
    const { id } = await a.send("silent");
    // Back to the first version of the tables.
    await runInDurableObject(stubOf(a), (_, { storage }) => {
      storage.sql.exec("DROP INDEX events_late; ALTER TABLE events DROP COLUMN later_at; ALTER TABLE couple DROP COLUMN late_until;");
      storage.kv.put("schema", 1);
    });
    await evictDurableObject(stubOf(a));
    expect((await b.events(0)).items).toMatchObject([{ id }]);
    const later = Date.now() + 60_000;
    await a.send("touch", { later });
    expect(await sql(a, "SELECT later_at FROM events ORDER BY seq")).toEqual([{ later_at: null }, { later_at: later }]);
  });

  it("drops events and blobs after 180 days", async () => {
    const a = await createCouple();
    const b = await join(a);
    const start = Date.now();
    const old = await a.send("silent");
    await b.events(old.seq);
    const oldBlob = crypto.randomUUID();
    await a.put(`/v1/blobs/${oldBlob}`, new Uint8Array([1, 2, 3]));

    setClock(start + LIMITS.retentionMs - 60_000);
    const young = await a.send("silent");
    const youngBlob = crypto.randomUUID();
    await a.put(`/v1/blobs/${youngBlob}`, new Uint8Array([4, 5, 6]));
    expect((await b.events(0)).items).toHaveLength(3);

    setClock(start + LIMITS.retentionMs + 60_000);
    expect(await runDurableObjectAlarm(stubOf(a))).toBe(true);
    expect((await b.events(0)).items).toMatchObject([{ kind: "event", id: young.id }]);
    expect((await b.get(`/v1/blobs/${oldBlob}`)).status).toBe(404);
    expect((await b.get(`/v1/blobs/${youngBlob}`)).status).toBe(200);
    // And it will look again tomorrow.
    const alarm = await runInDurableObject(stubOf(a), (_, state) => state.storage.getAlarm());
    expect(alarm).toBe(start + LIMITS.retentionMs + 60_000 + LIMITS.housekeepingMs);
  });

  it("keeps the newest 5000", async () => {
    const { a, b } = await pair();
    const first = await a.send("silent");
    const second = await a.send("silent");
    await b.events(second.seq);
    // 4998 more, written directly because the rate limit would take 83 minutes.
    await runInDurableObject(stubOf(a), (_, state) => {
      state.storage.transactionSync(() => {
        for (let i = 3; i <= LIMITS.events; i++) {
          state.storage.sql.exec(
            "INSERT INTO events (seq, number, id, sender, epoch, notify, at, box) VALUES (?, ?, ?, 'b', 1, 'silent', 0, 'AA')",
            i + 2, // two receipts came in between
            i,
            `made-up-${i}`,
          );
        }
        state.storage.sql.exec("UPDATE couple SET seq = ?, event_count = ?", LIMITS.events + 2, LIMITS.events);
      });
    });
    const count = async () => (await sql<{ n: number }>(a, "SELECT COUNT(*) AS n FROM events"))[0]!.n;
    expect(await count()).toBe(LIMITS.events);

    const newest = await a.send("silent");
    expect(newest.seq).toBe(LIMITS.events + 3);
    expect(await count()).toBe(LIMITS.events);
    const { items } = await b.events(0, "&limit=100");
    // The oldest event is gone together with its receipt.
    expect(items.some((item) => item.kind === "event" && item.id === first.id)).toBe(false);
    expect(receipts(items).map((item) => item.eventId)).toEqual([second.id]);
    expect((await b.events(newest.seq - 1)).items[0]).toMatchObject({ id: newest.id });
  });
});
