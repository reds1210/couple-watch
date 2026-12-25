import { env } from "cloudflare:workers";
import { evictDurableObject, runDurableObjectAlarm, runInDurableObject } from "cloudflare:test";
import { describe, expect, it, vi } from "vitest";
import { ApnsTokenCache } from "../src/apns-token";
import { fromBase64url, utf8 } from "../src/encoding";
import { LIMITS, type Notify } from "../src/protocol";
import type { TouchRoute } from "../src/push-router";
import {
  FakeApns,
  PUSH_TOKENS,
  pair,
  randomText,
  setClock,
  sleep,
  sql,
  stubOf,
  useFakeApns,
  type Device,
  type Pair,
} from "./helpers";

const apns = useFakeApns();
const { phone: PHONE, watch: WATCH } = PUSH_TOKENS;

/** Two paired people, and b's devices can receive alerts. */
async function pairWithPushes(): Promise<Pair> {
  const people = await pair();
  await people.b.setPush({ alert: PHONE.alert });
  await people.bWatch.setPush({ alert: WATCH.alert });
  return people;
}

/** Internals that tests may set or read. */
interface Internals {
  pushes: { route: TouchRoute };
}

function setRoute(device: Device, route: TouchRoute): Promise<void> {
  return runInDurableObject(stubOf(device), (couple) => {
    (couple as unknown as Internals).pushes.route = route;
  });
}

const planned = (device: Device) => sql<{ target: string; run_at: number }>(device, "SELECT target, run_at FROM fallbacks");

const nextAlarm = (device: Device) => runInDurableObject(stubOf(device), (_, state) => state.storage.getAlarm());

/** Time for pushes that must not happen to show up anyway. */
const settle = () => sleep(150);

/** Moves the clock and lets the object's alarm go off, as it would at that time. */
async function passTime(device: Device, ms: number): Promise<void> {
  setClock(Date.now() + ms);
  await runDurableObjectAlarm(stubOf(device));
  await settle();
}

describe("the alert", () => {
  it("has the headers and payload of the protocol", async () => {
    const { a } = await pairWithPushes();
    const box = randomText(120);
    const { id, seq } = await a.send("touch", { box });
    const [push] = await apns.waitFor(1);

    expect(push!.url).toBe(`https://api.push.apple.com/3/device/${PHONE.alert}`);
    expect(push!.headers).toEqual({
      authorization: expect.stringMatching(/^bearer [\w-]+\.[\w-]+\.[\w-]+$/),
      "apns-push-type": "alert",
      "apns-topic": "com.example.couple",
      "apns-priority": "10",
      "apns-collapse-id": id,
    });
    expect(push!.payload).toEqual({
      aps: {
        alert: { "title-loc-key": "push.touch.title", "loc-key": "push.touch.body" },
        "mutable-content": 1,
        category: "TOUCH",
        "thread-id": "couple",
        sound: "default",
      },
      e: { seq, id, s: "a", ep: 1, at: expect.any(Number), b: box },
    });
    // The time the server got it, the same as everywhere else.
    expect(push!.payload.e.at).toBe((await a.events(0)).items[0]!.at);
  });

  it("goes to the watch under its own topic", async () => {
    const people = await pairWithPushes();
    await setRoute(people.a, "watch-only");
    await people.a.send("touch");
    const [push] = await apns.waitFor(1);
    expect(push!.token).toBe(WATCH.alert);
    expect(push!.headers["apns-topic"]).toBe("com.example.couple.watchkitapp");
  });

  it("uses the server that fits the device", async () => {
    const { a, b } = await pairWithPushes();
    for (const [environment, host] of [
      ["sandbox", "api.sandbox.push.apple.com"],
      ["production", "api.push.apple.com"],
    ] as const) {
      apns.received = [];
      await b.setPush({ alert: PHONE.alert }, environment);
      await a.send("message");
      const [push] = await apns.waitFor(1);
      expect(new URL(push!.url).host).toBe(host);
    }
  });

  it.each([
    ["message", "MESSAGE", undefined],
    ["urgent", "URGENT", "time-sensitive"],
  ] as const)("for %s has its own texts", async (notify, category, level) => {
    const { a } = await pairWithPushes();
    await a.send(notify);
    const [push] = await apns.waitFor(1);
    expect(push!.payload.aps.alert).toEqual({ "title-loc-key": `push.${notify}.title`, "loc-key": `push.${notify}.body` });
    expect(push!.payload.aps.category).toBe(category);
    expect(push!.payload.aps["interruption-level"]).toBe(level);
  });

  it("carries the box up to exactly 4096 bytes and leaves it out beyond that", async () => {
    const { a } = await pairWithPushes();
    await a.send("message", { box: "A".repeat(400) });
    const [probe] = await apns.waitFor(1);
    const around = utf8(probe!.raw).byteLength - 400;

    // seq and id keep their length, so the size of the payload only depends on the box.
    const fitting = 4096 - around;
    await a.send("message", { box: "A".repeat(fitting) });
    const largest = (await apns.waitFor(2))[1]!;
    expect(utf8(largest.raw).byteLength).toBe(4096);
    expect(largest.payload.e.b).toHaveLength(fitting);

    // Three more characters: one more would not be valid base64url at every length.
    for (const more of [1, 2, 3, 4]) {
      if ((fitting + more) % 4 === 1) continue;
      const { id, seq } = await a.send("message", { box: "A".repeat(fitting + more) });
      const push = (await vi.waitFor(() => {
        const found = apns.received.find((received) => received.headers["apns-collapse-id"] === id);
        expect(found).toBeDefined();
        return found;
      }))!;
      expect(push.payload.e).toEqual({ seq, id, s: "a", ep: 1, at: expect.any(Number) });
      expect(push.payload.aps["mutable-content"]).toBe(1);
      expect(utf8(push.raw).byteLength).toBeLessThan(4096);
    }
  });

  it("is not sent for silent events, repeated events, or to the sender", async () => {
    const { a, b, aWatch } = await pairWithPushes();
    await a.setPush({ alert: "c1".repeat(32) });
    await aWatch.setPush({ alert: "c2".repeat(32) });
    await a.send("silent");
    await settle();
    expect(apns.received).toEqual([]);

    const { id } = await a.send("touch", { box: "AAAA" });
    await a.send("touch", { id, box: "AAAA" });
    await b.post("/v1/receipts", { ids: [id] });
    await settle();
    expect(apns.alerted).toEqual([PHONE.alert]);
  });
});

describe("the touch path: poll, then phone, then watch", () => {
  it("pushes nothing when a listening watch confirms in time", async () => {
    const { a, bWatch } = await pairWithPushes();
    const poll = bWatch.events(0, "&wait=20");
    await sleep(50);
    const start = Date.now();
    const { seq } = await a.send("touch");
    expect((await poll).items).toMatchObject([{ seq }]);
    const [step] = await planned(a);
    expect(step!.target).toBe("phone");
    expect(step!.run_at - start).toBeGreaterThanOrEqual(2500);
    expect(step!.run_at - start).toBeLessThan(3000);

    await bWatch.events(seq); // the next poll is the receipt
    expect(await planned(a)).toEqual([]);
    await passTime(a, 60_000);
    expect(apns.received).toEqual([]);
  });

  it("pushes the phone after 2.5 s and the watch 5 s later when nobody confirms", async () => {
    const { a, bWatch } = await pairWithPushes();
    const poll = bWatch.events(0, "&wait=20");
    await sleep(50);
    const { id } = await a.send("touch");
    await poll;
    await settle();
    expect(apns.received).toEqual([]);

    await passTime(a, LIMITS.watchConfirmMs + 1);
    expect(apns.alerted).toEqual([PHONE.alert]);
    expect(await planned(a)).toMatchObject([{ target: "watch" }]);

    await passTime(a, LIMITS.phoneReceiptMs - 1000);
    expect(apns.alerted).toEqual([PHONE.alert]);
    await passTime(a, 1000);
    expect(apns.alerted).toEqual([PHONE.alert, WATCH.alert]);
    // The same collapse id, so that the second one replaces the first.
    expect(apns.received.map((push) => push.headers["apns-collapse-id"])).toEqual([id, id]);
    expect(await planned(a)).toEqual([]);
    await passTime(a, 60_000);
    expect(apns.received).toHaveLength(2);
  });

  it("keeps these times on a real clock", async () => {
    const { a, bWatch } = await pairWithPushes();
    const poll = bWatch.events(0, "&wait=20");
    await sleep(50);
    const start = performance.now();
    await a.send("touch");
    await poll;
    const [first, second] = await apns.waitFor(2, "alert", 12_000);
    expect(first!.token).toBe(PHONE.alert);
    expect(first!.at - start).toBeGreaterThanOrEqual(2400);
    expect(first!.at - start).toBeLessThan(4500);
    expect(second!.token).toBe(WATCH.alert);
    expect(second!.at - first!.at).toBeGreaterThanOrEqual(4900);
    expect(second!.at - first!.at).toBeLessThan(7000);
  });

  it("goes to the phone at once when no watch is listening", async () => {
    const { a, b, bWatch } = await pairWithPushes();
    const phonePoll = b.events(0, "&wait=20"); // a phone that listens does not count
    await bWatch.events(0); // neither does a watch that only had a quick look
    await bWatch.events(0, "&wait=20&peek=1");
    await sleep(50);
    await a.send("touch");
    await apns.waitFor(1);
    expect(apns.alerted).toEqual([PHONE.alert]);
    expect(await planned(a)).toMatchObject([{ target: "watch" }]);
    await phonePoll;
  });

  it("stops after a receipt from the notification extension", async () => {
    const { a, b } = await pairWithPushes();
    const { id } = await a.send("touch");
    await apns.waitFor(1);
    await b.post("/v1/receipts", { ids: [id] });
    expect(await planned(a)).toEqual([]);
    await passTime(a, 60_000);
    expect(apns.alerted).toEqual([PHONE.alert]);
  });

  it("still counts a watch as listening while its next request is on the way", async () => {
    const { a, bWatch } = await pairWithPushes();
    const poll = bWatch.events(0, "&wait=20");
    await sleep(50);
    const first = await a.send("touch");
    await poll;
    // The answer to the first touch is still travelling when the second one comes.
    const second = await a.send("touch");
    expect((await planned(a)).map((step) => step.target)).toEqual(["phone", "phone"]);
    await bWatch.events(second.seq);
    expect(second.seq).toBe(first.seq + 1);
    await passTime(a, 60_000);
    expect(apns.received).toEqual([]);
  });

  it("does not wait for a watch that hung up", async () => {
    const { a, bWatch } = await pairWithPushes();
    const abort = new AbortController();
    const gone = bWatch.get("/v1/events?after=0&wait=25", abort.signal).catch(() => undefined);
    await sleep(50);
    abort.abort();
    await gone;
    await sleep(50);
    await a.send("touch");
    await apns.waitFor(1);
    expect(apns.alerted).toEqual([PHONE.alert]);
  });

  it("goes straight to the watch when there is no phone to push", async () => {
    const { a, b } = await pairWithPushes();
    await b.setPush({ alert: null });
    await a.send("touch");
    await apns.waitFor(1);
    expect(apns.alerted).toEqual([WATCH.alert]);
    expect(await planned(a)).toEqual([]);
  });

  it("does not wait for a phone that Apple no longer knows", async () => {
    const { a } = await pairWithPushes();
    apns.answer = (push) => (push.token === PHONE.alert ? FakeApns.reject(410, "Unregistered") : new Response(null, { status: 200 }));
    await a.send("touch");
    await apns.waitFor(2);
    expect(apns.alerted).toEqual([PHONE.alert, WATCH.alert]);
    expect(await planned(a)).toEqual([]);
  });

  it("carries on after the object was evicted", async () => {
    const { a, bWatch } = await pairWithPushes();
    const poll = bWatch.events(0, "&wait=20");
    await sleep(50);
    await a.send("touch");
    await poll;
    await evictDurableObject(stubOf(a));
    await passTime(a, LIMITS.watchConfirmMs + 1);
    expect(apns.alerted).toEqual([PHONE.alert]);
    await evictDurableObject(stubOf(a));
    await passTime(a, LIMITS.phoneReceiptMs + 1);
    expect(apns.alerted).toEqual([PHONE.alert, WATCH.alert]);
  });

  it("works the same for messages and in the other direction", async () => {
    const { a, b, aWatch } = await pairWithPushes();
    await a.setPush({ alert: "c1".repeat(32) });
    await aWatch.setPush({ alert: "c2".repeat(32) });
    await b.send("message");
    await apns.waitFor(1);
    await passTime(a, LIMITS.phoneReceiptMs + 1);
    expect(apns.alerted).toEqual(["c1".repeat(32), "c2".repeat(32)]);
  });
});

describe("quiet hours", () => {
  const HOUR = 3_600_000;
  /** Everything that says which notification it is, without the parts every alert has. */
  const summary = () =>
    apns.of("alert").map(({ token, headers, payload: { aps, e } }) => ({
      token,
      category: aps.category,
      args: aps.alert["loc-args"],
      names: headers["apns-collapse-id"],
      id: e.id,
      c: e.c,
    }));
  const morning = (token: string, id: string, count: number) => ({
    token,
    category: "MORNING",
    args: [String(count)],
    names: id,
    id,
    c: count,
  });

  it("turn a night with three touches into one notification in the morning", async () => {
    const { a, b } = await pairWithPushes();
    const later = Date.now() + 8 * HOUR;
    const sent = [];
    const box = randomText(80);
    for (const notify of ["touch", "message", "touch"] as const) sent.push(await a.send(notify, { later, box }));
    await settle();
    expect(apns.received).toEqual([]);
    expect(await planned(a)).toEqual([]);
    await passTime(a, 7 * HOUR);
    expect(apns.received).toEqual([]);

    await passTime(a, HOUR + 1);
    const { id, seq } = sent[2]!;
    expect(apns.received).toHaveLength(1);
    const [push] = apns.received;
    expect(push!.token).toBe(PHONE.alert);
    expect(push!.headers).toMatchObject({ "apns-push-type": "alert", "apns-topic": "com.example.couple", "apns-collapse-id": id });
    expect(push!.payload).toEqual({
      aps: {
        alert: { "title-loc-key": "push.morning.title", "loc-key": "push.morning.body", "loc-args": ["3"] },
        "mutable-content": 1,
        category: "MORNING",
        "thread-id": "couple",
        sound: "default",
      },
      e: { seq, id, s: "a", ep: 1, at: expect.any(Number), c: 3, b: box },
    });
    // The time of the touch, not of the notification.
    expect(push!.payload.e.at).toBeLessThan(later - 7 * HOUR);

    // The extension reports the whole night at once, and that was it.
    await b.post("/v1/receipts", { ids: sent.map((event) => event.id) });
    expect(await planned(a)).toEqual([]);
    await passTime(a, 20 * HOUR);
    expect(apns.received).toHaveLength(1);
  });

  it("go to the watch when the phone does not answer within 5 s", async () => {
    const { a, b } = await pairWithPushes();
    const later = Date.now() + 8 * HOUR;
    const first = await a.send("touch", { later });
    await a.send("touch", { later });
    const third = await a.send("touch", { later });
    await passTime(a, 8 * HOUR + 1);
    expect(summary()).toEqual([morning(PHONE.alert, third.id, 3)]);
    expect(await planned(a)).toMatchObject([{ target: "watch" }]);

    // One of the older ones is read meanwhile. That is no answer to the notification, but the number changes.
    await b.post("/v1/receipts", { ids: [first.id] });
    await passTime(a, LIMITS.phoneReceiptMs - 100);
    expect(apns.received).toHaveLength(1);
    await passTime(a, 100);
    expect(summary()).toEqual([morning(PHONE.alert, third.id, 3), morning(WATCH.alert, third.id, 2)]);
    expect(await planned(a)).toEqual([]);
    await passTime(a, 60_000);
    expect(apns.received).toHaveLength(2);
  });

  it("only count what is still unread", async () => {
    const { a, b } = await pairWithPushes();
    const later = Date.now() + 8 * HOUR;
    const sent = [await a.send("touch", { later }), await a.send("touch", { later }), await a.send("touch", { later })];
    await b.post("/v1/receipts", { ids: [sent[2]!.id] });
    await passTime(a, 8 * HOUR + 1);
    // The newest of those that are left gives its name.
    expect(summary()).toEqual([morning(PHONE.alert, sent[1]!.id, 2)]);
  });

  it("end quietly when everything has been read", async () => {
    const { a, bWatch } = await pairWithPushes();
    const later = Date.now() + 8 * HOUR;
    // Somebody who is awake after all and has the app open gets it at once.
    const poll = bWatch.events(0, "&wait=20");
    await sleep(50);
    const { id, seq } = await a.send("touch", { later });
    expect((await poll).items).toMatchObject([{ id }]);
    expect(await planned(a)).toEqual([]);
    await bWatch.events(seq);
    await passTime(a, 8 * HOUR + 1);
    await passTime(a, 60_000);
    expect(apns.received).toEqual([]);
  });

  it("are remembered when the object is evicted, and only once per event", async () => {
    const { a } = await pairWithPushes();
    const later = Date.now() + 8 * HOUR;
    const { id } = await a.send("touch", { later, box: "AAAA" });
    await a.send("touch", { id, later, box: "AAAA" });
    await evictDurableObject(stubOf(a));
    await a.send("touch", { id, later, box: "AAAA" });
    expect(await nextAlarm(a)).toBe(later);
    await evictDurableObject(stubOf(a));
    await passTime(a, 8 * HOUR + 1);
    expect(summary()).toEqual([morning(PHONE.alert, id, 1)]);
    // The steps after that survive it as well.
    await evictDurableObject(stubOf(a));
    await passTime(a, LIMITS.phoneReceiptMs + 1);
    expect(summary()).toEqual([morning(PHONE.alert, id, 1), morning(WATCH.alert, id, 1)]);
    // And nothing starts again because of a request that was sent once more.
    await a.send("touch", { id, later, box: "AAAA" });
    await passTime(a, 60_000);
    expect(apns.received).toHaveLength(2);
  });

  it("are not forgotten when the alarm goes off for something else before", async () => {
    const { a } = await pairWithPushes();
    const later = Date.now() + 8 * HOUR;
    const { id } = await a.send("touch", { later });
    await a.send("touch"); // to the phone at once, and to the watch after 5 s
    await passTime(a, LIMITS.phoneReceiptMs + 1);
    expect(apns.alerted).toEqual([PHONE.alert, WATCH.alert]);
    expect(await nextAlarm(a)).toBe(later);
    apns.received = [];
    await passTime(a, 8 * HOUR);
    expect(summary()).toEqual([morning(PHONE.alert, id, 1)]);
  });

  it("do not hold back urgent events, and never announce silent ones", async () => {
    const { a, b } = await pairWithPushes();
    const later = Date.now() + 8 * HOUR;
    await a.send("urgent", { later });
    await apns.waitFor(2);
    expect(apns.received.map(({ payload }) => payload.aps.category)).toEqual(["URGENT", "URGENT"]);
    await a.send("silent", { later });
    await passTime(a, 8 * HOUR + 1);
    expect(apns.received).toHaveLength(2);
    // Neither of them counts in the morning, although both are unread.
    const { id } = await a.send("touch", { later: Date.now() + HOUR });
    await passTime(a, HOUR + 1);
    expect(summary().at(-1)).toEqual(morning(PHONE.alert, id, 1));
    expect((await b.events(0, "&peek=1")).items).toHaveLength(3);
  });

  it("that are over already make no difference", async () => {
    const { a } = await pairWithPushes();
    for (const later of [0, Date.now() - HOUR]) {
      apns.received = [];
      const { id } = await a.send("touch", { later });
      await apns.waitFor(1);
      expect(summary()).toEqual([{ token: PHONE.alert, category: "TOUCH", args: undefined, names: id, id, c: undefined }]);
    }
  });

  it("of several nights add up, and a newer notification replaces the older one's next step", async () => {
    const { a } = await pairWithPushes();
    const start = Date.now();
    await a.send("touch", { later: start + 8 * HOUR });
    const second = await a.send("touch", { later: start + 8 * HOUR });
    // The profile changed in between, so this one ends two seconds later.
    const third = await a.send("touch", { later: start + 8 * HOUR + 2000 });
    await passTime(a, 8 * HOUR);
    expect(summary()).toEqual([morning(PHONE.alert, second.id, 2)]);
    await passTime(a, 2000);
    expect(summary().slice(1)).toEqual([morning(PHONE.alert, third.id, 3)]);
    await passTime(a, 3000); // when the watch would have been next with the first notification
    expect(apns.received).toHaveLength(2);
    await passTime(a, 2000);
    expect(summary().slice(2)).toEqual([morning(WATCH.alert, third.id, 3)]);

    const next = await a.send("touch", { later: Date.now() + 23 * HOUR });
    await passTime(a, 23 * HOUR);
    expect(summary().slice(3)).toEqual([morning(PHONE.alert, next.id, 4)]);
  });

  it("are counted for each person on their own", async () => {
    const { a, b } = await pairWithPushes();
    const tokenOfA = "c1".repeat(32);
    await a.setPush({ alert: tokenOfA });
    const later = Date.now() + 8 * HOUR;
    await a.send("touch", { later });
    const toB = await a.send("touch", { later });
    const toA = await b.send("touch", { later });
    await passTime(a, 8 * HOUR + 1);
    expect(summary()).toHaveLength(2);
    expect(summary()).toContainEqual(morning(PHONE.alert, toB.id, 2));
    expect(summary()).toContainEqual(morning(tokenOfA, toA.id, 1));
  });

  it.each([
    ["poll-then-phone-then-watch", [PHONE.alert], [WATCH.alert]],
    ["phone-only", [PHONE.alert], []],
    ["watch-only", [WATCH.alert], []],
    ["both", [PHONE.alert, WATCH.alert], []],
  ] as const)("end on the way a touch would take: %s", async (route, atOnce, afterwards) => {
    const { a } = await pairWithPushes();
    await setRoute(a, route);
    await a.send("touch", { later: Date.now() + HOUR });
    await passTime(a, HOUR + 1);
    expect([...apns.alerted].sort()).toEqual([...atOnce].sort());
    apns.received = [];
    await passTime(a, 60_000);
    expect(apns.alerted).toEqual(afterwards);
  });

  it("do not delay the watch when Apple no longer knows the phone", async () => {
    const { a } = await pairWithPushes();
    apns.answer = (push) => (push.token === PHONE.alert ? FakeApns.reject(410, "Unregistered") : new Response(null, { status: 200 }));
    const { id } = await a.send("touch", { later: Date.now() + HOUR });
    await passTime(a, HOUR + 1);
    expect(summary()).toEqual([morning(PHONE.alert, id, 1), morning(WATCH.alert, id, 1)]);
  });

  it("keep to 4096 bytes as well", async () => {
    const { a } = await pairWithPushes();
    const first = await a.send("touch", { later: Date.now() + HOUR, box: "A".repeat(3000) });
    await passTime(a, HOUR + 1);
    const around = utf8(apns.received[0]!.raw).byteLength - 3000;
    for (const [size, fits] of [[4096 - around, true], [4096 - around + 4, false]] as const) {
      apns.received = [];
      const { id, seq } = await a.send("touch", { later: Date.now() + HOUR, box: "A".repeat(size) });
      await passTime(a, HOUR + 1);
      const [push] = apns.received;
      const count = seq - first.seq + 1;
      expect(push!.payload.e).toEqual({
        seq,
        id,
        s: "a",
        ep: 1,
        at: expect.any(Number),
        c: count,
        ...(fits ? { b: "A".repeat(size) } : {}),
      });
      if (fits) expect(utf8(push!.raw).byteLength).toBe(4096);
    }
  });

  it("let the widgets follow at once", async () => {
    const { a, b } = await pairWithPushes();
    await b.setPush({ widgets: PHONE.widgets });
    await a.send("touch", { later: Date.now() + HOUR });
    await apns.waitFor(1, "widgets");
    await settle();
    expect(apns.alerted).toEqual([]);
  });
});

describe("the other touch routes", () => {
  it.each([
    ["phone-only", [PHONE.alert]],
    ["watch-only", [WATCH.alert]],
    ["both", [PHONE.alert, WATCH.alert]],
  ] as const)("%s pushes at once and has no further steps", async (route, expected) => {
    const { a, bWatch } = await pairWithPushes();
    await setRoute(a, route);
    const poll = bWatch.events(0, "&wait=20"); // being connected makes no difference
    await sleep(50);
    await a.send("touch");
    await poll;
    await apns.waitFor(expected.length);
    expect([...apns.alerted].sort()).toEqual([...expected].sort());
    expect(await planned(a)).toEqual([]);
    await passTime(a, 60_000);
    expect(apns.received).toHaveLength(expected.length);
  });

  it.each(["poll-then-phone-then-watch", "phone-only", "watch-only", "both"] as const)(
    "urgent events reach both devices with %s",
    async (route) => {
      const { a, bWatch } = await pairWithPushes();
      await setRoute(a, route);
      const poll = bWatch.events(0, "&wait=20");
      await sleep(50);
      await a.send("urgent");
      await poll;
      await apns.waitFor(2);
      expect([...apns.alerted].sort()).toEqual([PHONE.alert, WATCH.alert].sort());
      expect(await planned(a)).toEqual([]);
    },
  );

  it("come from the variable TOUCH_ROUTE", async () => {
    const { parseTouchRoute } = await import("../src/push-router");
    expect(parseTouchRoute(undefined)).toBe("poll-then-phone-then-watch");
    for (const route of ["poll-then-phone-then-watch", "phone-only", "watch-only", "both"]) expect(parseTouchRoute(route)).toBe(route);
    expect(parseTouchRoute("typo")).toBe("poll-then-phone-then-watch");
    // Every object reads it when it starts.
    const { a } = await pairWithPushes();
    expect(await runInDurableObject(stubOf(a), (couple) => (couple as unknown as Internals).pushes.route)).toBe(env.TOUCH_ROUTE);
  });
});

describe("push tokens", () => {
  const stored = async (device: Device) =>
    (await sql(device, "SELECT kind, environment, alert_token, widgets_token, location_token, live_start_token FROM devices WHERE member = 'b' AND kind = 'phone'"))[0];

  it("can be set one by one and deleted with null", async () => {
    const { b } = await pair();
    await b.setPush({ alert: PHONE.alert.toUpperCase(), widgets: PHONE.widgets, location: PHONE.location, liveStart: "ff".repeat(32) }, "sandbox");
    expect(await stored(b)).toEqual({
      kind: "phone",
      environment: "sandbox",
      alert_token: PHONE.alert,
      widgets_token: PHONE.widgets,
      location_token: PHONE.location,
      live_start_token: "ff".repeat(32),
    });
    await b.setPush({ widgets: null, liveStart: null }, "production");
    expect(await stored(b)).toMatchObject({
      environment: "production",
      alert_token: PHONE.alert,
      widgets_token: null,
      location_token: PHONE.location,
      live_start_token: null,
    });
  });

  it("are checked", async () => {
    const { b } = await pair();
    for (const body of [
      { alert: PHONE.alert },
      { alert: PHONE.alert, environment: "moon" },
      { alert: "xyz", environment: "production" },
      { alert: "abc", environment: "production" },
      { alert: "", environment: "production" },
      { alert: 5, environment: "production" },
      { alert: `${PHONE.alert}/../x`, environment: "production" },
    ]) {
      expect((await b.put("/v1/devices/me/push", body)).status).toBe(400);
    }
    expect((await stored(b))!.alert_token).toBeNull();
  });

  it.each([
    [410, "Unregistered"],
    [410, "ExpiredToken"],
    [400, "BadDeviceToken"],
  ])("are deleted after %i %s", async (status, reason) => {
    const { a, b } = await pairWithPushes();
    apns.answer = () => FakeApns.reject(status, reason);
    await a.send("touch");
    await vi.waitFor(async () => expect((await stored(b))!.alert_token).toBeNull());
  });

  it.each([
    [400, "DeviceTokenNotForTopic"],
    [403, "InvalidProviderToken"],
    [429, "TooManyRequests"],
    [500, "InternalServerError"],
  ])("are kept after %i %s", async (status, reason) => {
    const { a, b } = await pairWithPushes();
    apns.answer = () => FakeApns.reject(status, reason);
    await a.send("touch");
    await apns.waitFor(1);
    await settle();
    expect((await stored(b))!.alert_token).toBe(PHONE.alert);
  });

  it("are kept when the device registered a new one meanwhile", async () => {
    const { a, b } = await pairWithPushes();
    let released = false;
    apns.answer = async () => {
      while (!released) await sleep(10);
      return FakeApns.reject(410, "Unregistered");
    };
    await a.send("touch");
    await apns.waitFor(1);
    await b.setPush({ alert: "dd".repeat(32) });
    released = true;
    await settle();
    expect((await stored(b))!.alert_token).toBe("dd".repeat(32));
  });

  it("do not matter to the sender: a failing Apple changes nothing for them", async () => {
    const { a, b } = await pairWithPushes();
    apns.answer = () => {
      throw new TypeError("network");
    };
    const { id } = await a.send("touch");
    await apns.waitFor(2); // tried once more
    await settle();
    expect(apns.received).toHaveLength(2);
    expect((await b.events(0)).items).toMatchObject([{ id }]);
  });
});

describe("widget pushes", () => {
  async function pairWithWidgets(): Promise<Pair> {
    const people = await pair();
    await people.b.setPush({ widgets: PHONE.widgets });
    await people.bWatch.setPush({ widgets: WATCH.widgets });
    return people;
  }

  it("tell both devices to reload", async () => {
    const { a } = await pairWithWidgets();
    await a.send("silent");
    const pushes = await apns.waitFor(2, "widgets");
    expect(pushes.map((push) => [push.token, push.headers["apns-topic"]]).sort()).toEqual([
      [PHONE.widgets, "com.example.couple.push-type.widgets"],
      [WATCH.widgets, "com.example.couple.watchkitapp.push-type.widgets"],
    ]);
    for (const push of pushes) expect(push.payload).toEqual({ aps: { "content-changed": true } });
    expect(apns.of("alert")).toEqual([]);
  });

  it("do not tell the partner that the settings have changed", async () => {
    const { a } = await pairWithWidgets();
    const at = Date.now();
    await a.putSettings(at);
    await a.delete(`/v1/state/settings?at=${at + 1}`);
    await settle();
    expect(apns.received).toEqual([]);
  });

  it("are merged into one every 15 minutes", async () => {
    const { a, b } = await pairWithWidgets();
    await a.put("/v1/state/mood", { epoch: 1, at: Date.now(), box: randomText(40) });
    await apns.waitFor(2, "widgets");
    for (const notify of ["silent", "touch", "message"] as Notify[]) await a.send(notify);
    await a.put("/v1/state/mood", { epoch: 1, at: Date.now() + 1, box: randomText(40) });
    await settle();
    expect(apns.of("widgets")).toHaveLength(2);

    await passTime(a, LIMITS.widgetsGapMs - 60_000);
    expect(apns.of("widgets")).toHaveLength(2);
    await passTime(a, 60_000);
    expect(apns.of("widgets")).toHaveLength(4);
    // Nothing new since then, so nothing more to push.
    await passTime(a, LIMITS.widgetsGapMs + 1);
    expect(apns.of("widgets")).toHaveLength(4);

    // What a person does does not refresh their own widgets.
    await b.send("silent");
    await settle();
    expect(apns.of("widgets")).toHaveLength(4);
  });
});

describe("the provider token", () => {
  async function verify(jwt: string): Promise<{ header: any; claims: any }> {
    const [header, claims, signature] = jwt.split(".") as [string, string, string];
    const algorithm = { name: "ECDSA", namedCurve: "P-256" };
    const key = await crypto.subtle.importKey("jwk", JSON.parse(env.TEST_APNS_PUBLIC_KEY), algorithm, false, ["verify"]);
    const valid = await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, fromBase64url(signature), utf8(`${header}.${claims}`));
    expect(valid).toBe(true);
    const parse = (part: string) => JSON.parse(new TextDecoder().decode(fromBase64url(part)));
    return { header: parse(header), claims: parse(claims) };
  }

  it("is signed with ES256 and shared by all couples", async () => {
    const couples = await Promise.all([pairWithPushes(), pairWithPushes(), pairWithPushes()]);
    await Promise.all(couples.map(({ a }) => a.send("touch")));
    const pushes = await apns.waitFor(3);
    const tokens = new Set(pushes.map((push) => push.headers.authorization));
    expect(tokens.size).toBe(1);
    const { header, claims } = await verify([...tokens][0]!.replace("bearer ", ""));
    expect(header).toEqual({ alg: "ES256", kid: "TESTKEY001" });
    expect(claims).toEqual({ iss: "TESTTEAM01", iat: expect.any(Number) });
    expect(Math.abs(claims.iat - Date.now() / 1000)).toBeLessThan(10);
  });

  it("is used for 45 minutes, even across an eviction", async () => {
    const cache = ApnsTokenCache.shared(env);
    const start = Date.now();
    const first = (await cache.current())!;
    expect(first.refreshAt - start).toBeLessThan(45 * 60_000 + 1000);
    await evictDurableObject(cache);
    setClock(first.refreshAt - 1);
    expect(await cache.current()).toEqual(first);
    setClock(first.refreshAt);
    const second = (await cache.current())!;
    expect(second.token).not.toBe(first.token);
    expect((await verify(second.token)).claims.iat).toBe(Math.floor(first.refreshAt / 1000));
  });

  it("is replaced in the couples as well", async () => {
    const { a, b } = await pairWithPushes();
    await a.send("touch");
    await apns.waitFor(1);
    setClock(Date.now() + 46 * 60_000);
    const { id } = await a.send("touch");
    await vi.waitFor(() => expect(apns.of("alert").some((push) => push.headers["apns-collapse-id"] === id)).toBe(true));
    const used = apns.of("alert").map((push) => push.headers.authorization);
    expect(new Set(used).size).toBe(2);
    await b.events(0);
  });

  it("accepts a key whose line breaks were pasted as \\n", async () => {
    const { createProviderToken } = await import("../src/apns");
    const key = { p8: env.APNS_KEY_P8!.replaceAll("\n", "\\n"), keyId: "TESTKEY001", teamId: "TESTTEAM01" };
    await verify(await createProviderToken(key, Date.now()));
  });
});

describe("a server without an APNs key", () => {
  it("skips pushes and only logs that it did", async () => {
    const log = vi.spyOn(console, "log").mockImplementation(() => {});
    const { a, b } = await pairWithPushes();
    await runInDurableObject(stubOf(a), (couple) => {
      const { pushes } = couple as unknown as { pushes: { env: object } };
      pushes.env = { ...env, APNS_BUNDLE_ID: undefined };
    });
    const { id } = await a.send("touch", { box: "c2VjcmV0" });
    await settle();
    expect(apns.received).toEqual([]);
    expect((await b.events(0)).items).toMatchObject([{ id }]);

    const lines = log.mock.calls.map(([line]) => String(line));
    expect(lines).toContain(JSON.stringify({ event: "push skipped: APNs is not configured", kind: "alert", target: "phone" }));
    for (const secret of [id, "c2VjcmV0", PHONE.alert, a.coupleId, a.token, b.token]) expect(lines.join("\n")).not.toContain(secret);
  });

  it("has no provider token", async () => {
    const cache = ApnsTokenCache.shared(env);
    const token = await runInDurableObject(cache, async (instance) => {
      const internals = instance as unknown as { env: object };
      const original = internals.env;
      internals.env = { ...env, APNS_KEY_P8: undefined };
      const current = await instance.current();
      internals.env = original;
      return current;
    });
    expect(token).toBeNull();
  });
});
