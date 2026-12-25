import { afterEach, describe, expect, it, vi } from "vitest";
import type { Env } from "../src/env";
import worker from "../src/index";
import { call, expectError, sleep } from "./helpers";

/** Without any bindings, so that a request that reached for a Durable Object would fail. */
const ask = (query: string, signal?: AbortSignal) => {
  const request = new Request(`https://couple.example/healthz${query}`, signal ? { signal } : {});
  return worker.fetch(request as Request<unknown, IncomingRequestCfProperties>, {} as Env);
};

const HEALTHY = { ok: true, protocol: 1 };

/** Every piece of a streamed answer with the time it took to arrive. */
async function piecesOf(response: Response): Promise<{ text: string; after: number }[]> {
  const started = performance.now();
  const pieces: { text: string; after: number }[] = [];
  const reader = response.body!.getReader();
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return pieces;
    pieces.push({ text: new TextDecoder().decode(value), after: performance.now() - started });
  }
}

/** Lets waits end at once and writes down how long they would have been. */
function skipWaits(): { waits: number[]; signals: AbortSignal[] } {
  const seen = { waits: [] as number[], signals: [] as AbortSignal[] };
  vi.spyOn(scheduler, "wait").mockImplementation(async (ms, options) => {
    seen.waits.push(ms);
    if (options?.signal) seen.signals.push(options.signal);
  });
  return seen;
}

afterEach(() => {
  vi.restoreAllMocks();
});

describe("the health check", () => {
  it("answers at once", async () => {
    const { waits } = skipWaits();
    for (const query of ["", "?wait=0", "?stream=0", "?other=1"]) {
      const response = await ask(query);
      expect(response.status).toBe(200);
      expect(response.headers.get("content-type")).toBe("application/json");
      expect(await response.json()).toEqual(HEALTHY);
    }
    expect(waits).toEqual([]);
  });

  it("can take its time", async () => {
    const started = performance.now();
    expect(await call("GET", "/healthz?wait=1")).toMatchObject({ status: 200, body: HEALTHY });
    expect(performance.now() - started).toBeGreaterThan(900);
    expect(performance.now() - started).toBeLessThan(3000);
  });

  it("takes 25 seconds at most", async () => {
    const { waits } = skipWaits();
    for (const seconds of [24, 25, 26, 86_400]) expect(await (await ask(`?wait=${seconds}`)).json()).toEqual(HEALTHY);
    expect(waits).toEqual([24_000, 25_000, 25_000, 25_000]);
  });

  it("sends a piece at once and another every five seconds until the time is over", async () => {
    const { waits } = skipWaits();
    const response = await ask("?wait=25&stream=1");
    expect(response.status).toBe(200);
    expect(response.headers.get("content-type")).toBe("text/event-stream");
    expect(response.headers.get("cache-control")).toBe("no-store");
    const pieces = await piecesOf(response);
    expect(pieces.map(({ text }) => text)).toEqual(Array(6).fill(`data: ${JSON.stringify(HEALTHY)}\n\n`));
    expect(waits).toEqual([5000, 5000, 5000, 5000, 5000]);

    waits.length = 0;
    expect(await piecesOf(await ask("?wait=7&stream=1"))).toHaveLength(3);
    expect(waits).toEqual([5000, 2000]);
    expect(await piecesOf(await ask("?stream=1"))).toHaveLength(1);
    await piecesOf(await ask("?wait=600&stream=1"));
    expect(waits).toHaveLength(2 + 5);
  });

  it("really sends the pieces one after the other", async () => {
    const pieces = await piecesOf(await ask("?wait=6&stream=1"));
    expect(pieces).toHaveLength(3);
    [0, 5000, 6000].forEach((expected, index) => {
      expect(pieces[index]!.after).toBeGreaterThan(expected - 100);
      expect(pieces[index]!.after).toBeLessThan(expected + 1000);
    });
  });

  it("stops when the client hangs up", async () => {
    const client = new AbortController();
    const started = performance.now();
    const held = ask("?wait=20", client.signal);
    await sleep(100);
    client.abort();
    expect((await held).status).toBe(499);
    expect(performance.now() - started).toBeLessThan(2000);

    const wait = vi.spyOn(scheduler, "wait");
    const reader = (await ask("?wait=20&stream=1")).body!.getReader();
    expect((await reader.read()).done).toBe(false);
    const next = reader.read(); // A connection always asks for more.
    await vi.waitFor(() => expect(wait).toHaveBeenCalledTimes(1));
    const { signal } = wait.mock.calls[0]![1]!;
    expect(signal!.aborted).toBe(false);
    await reader.cancel();
    expect((await next).done).toBe(true);
    expect(signal!.aborted).toBe(true);
    await sleep(100);
    expect(wait).toHaveBeenCalledTimes(1);
  });

  it("wants whole numbers", async () => {
    for (const query of ["wait=", "wait=x", "wait=-1", "wait=1.5", "wait=1&stream=yes"]) {
      expectError(await call("GET", `/healthz?${query}`), 400, "bad_request");
    }
  });
});
