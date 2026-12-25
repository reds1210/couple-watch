/**
 * `GET /healthz`: says that the server is there. With `wait` it takes its time, and with `stream` it sends something every
 * few seconds, so that the probe can find out what a real watch puts up with. No Durable Object is involved.
 */

import { utf8 } from "./encoding";
import { eventStream, json } from "./http";
import { LIMITS, PROTOCOL_VERSION } from "./protocol";
import { queryInteger } from "./validate";

const ANSWER = { ok: true, protocol: PROTOCOL_VERSION };

/** The signal aborts when the client hangs up, which ends the wait with an error. */
export async function health(query: URLSearchParams, signal: AbortSignal): Promise<Response> {
  const waitMs = Math.min(queryInteger(query, "wait", 0) * 1000, LIMITS.longPollMs);
  if (queryInteger(query, "stream", 0) === 1) return eventStream(pieces(waitMs));
  if (waitMs > 0) await scheduler.wait(waitMs, { signal });
  return json(ANSWER);
}

/** The answer again and again: the first at once, the last when the time is over. */
function pieces(ms: number): ReadableStream<Uint8Array> {
  const piece = utf8(`data: ${JSON.stringify(ANSWER)}\n\n`);
  const client = new AbortController();
  let left = ms;
  return new ReadableStream<Uint8Array>({
    start: (controller) => controller.enqueue(piece),
    async pull(controller) {
      if (left <= 0) return controller.close();
      const pause = Math.min(left, LIMITS.streamGapMs);
      await scheduler.wait(pause, { signal: client.signal });
      left -= pause;
      controller.enqueue(piece);
    },
    cancel: () => client.abort(),
  });
}
