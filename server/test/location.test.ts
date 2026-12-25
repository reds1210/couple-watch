import { evictDurableObject } from "cloudflare:test";
import { describe, expect, it } from "vitest";
import { LIMITS } from "../src/protocol";
import { FakeApns, PUSH_TOKENS, createCouple, pair, randomText, setClock, sleep, stubOf, useFakeApns, type Device } from "./helpers";

const apns = useFakeApns();
const LOCATION = PUSH_TOKENS.phone.location;

const settle = () => sleep(150);
const request = async (device: Device) => {
  const { status, body } = await device.post("/v1/location/request");
  return { status, body };
};
const ACCEPTED = { status: 202, body: {} };

describe("asking for the location", () => {
  it("wakes the partner's phone", async () => {
    const { a, b } = await pair();
    await b.setPush({ location: LOCATION });
    expect(await request(a)).toEqual(ACCEPTED);
    const [push] = await apns.waitFor(1, "location");
    expect(push!.token).toBe(LOCATION);
    expect(push!.headers).toMatchObject({
      "apns-push-type": "location",
      "apns-topic": "com.example.couple.location-query",
      "apns-priority": "10",
      "apns-expiration": "0",
    });
    // Nothing in it tells that somebody looked, let alone who.
    expect(push!.payload).toEqual({ aps: {} });
    expect(apns.received).toHaveLength(1);
  });

  it("leaves no trace the partner could see", async () => {
    const { a, b, bWatch } = await pair();
    await b.setPush({ location: LOCATION });
    const poll = b.events(0, "&wait=1&stateRev=0");
    await sleep(50);
    await request(a);
    expect(await poll).toMatchObject({ items: [], latest: 0, stateRev: 0 });
    expect((await bWatch.events(0)).items).toEqual([]);
  });

  it("happens at most every 45 seconds, whoever asks, also across an eviction", async () => {
    const { a, aWatch, b } = await pair();
    await b.setPush({ location: LOCATION });
    const start = Date.now();
    expect(await request(a)).toEqual(ACCEPTED);
    await apns.waitFor(1, "location");
    for (const device of [a, aWatch]) expect(await request(device)).toEqual(ACCEPTED);
    await evictDurableObject(stubOf(a));
    setClock(start + LIMITS.locationGapMs - 1000);
    expect(await request(a)).toEqual(ACCEPTED);
    await settle();
    expect(apns.of("location")).toHaveLength(1);

    setClock(start + LIMITS.locationGapMs + 1000);
    expect(await request(aWatch)).toEqual(ACCEPTED);
    await apns.waitFor(2, "location");
    await settle();
    expect(apns.of("location")).toHaveLength(2);
  });

  it("gets the same answer whether or not it can work", async () => {
    const alone = await createCouple();
    expect(await request(alone)).toEqual(ACCEPTED);
    const { a, b } = await pair();
    expect(await request(a)).toEqual(ACCEPTED); // the partner's phone has no location token
    await b.setPush({ location: LOCATION });
    apns.answer = () => FakeApns.reject(410, "Unregistered");
    expect(await request(a)).toEqual(ACCEPTED);
    await b.setPush({ location: null }); // sharing switched off
    expect(await request(a)).toEqual(ACCEPTED);
  });

  it("does not wait for Apple", async () => {
    const { a, b } = await pair();
    await b.setPush({ location: LOCATION });
    apns.answer = async () => {
      await sleep(1500);
      return new Response(null, { status: 200 });
    };
    const started = performance.now();
    await request(a);
    expect(performance.now() - started).toBeLessThan(1000);
    await apns.waitFor(1, "location");
  });

  it("is answered through the state", async () => {
    const { a, b } = await pair();
    await b.setPush({ location: LOCATION });
    const poll = a.events(0, "&wait=20&stateRev=0");
    await sleep(50);
    await request(a);
    await apns.waitFor(1, "location");
    const at = Date.now();
    await b.putSettings(at);
    await b.put("/v1/state/location", { epoch: 1, at, settings: at, box: randomText(60) });
    expect((await poll).stateRev).toBe(2);
  });
});
