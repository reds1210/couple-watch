/** Requests that are held open until there is something to say. Lives in memory: a held request dies with it anyway. */

import { LIMITS } from "./protocol";

export type PollKind = "events" | "invite" | "live";

type End = "changed" | "timeout" | "replaced" | "gone";

interface Waiting {
  kind: PollKind;
  end: (how: End) => void;
}

export interface Poll {
  deviceId: string;
  kind: PollKind;
  /** How long to hold the request; 0 answers at once. */
  waitMs: number;
  /** Aborts when the client disconnects. */
  signal: AbortSignal;
  /**
   * Builds the answer, or returns undefined while there is nothing new. With `last` set it must answer.
   * Runs again after every change, so it also has to refuse (throw) when the device lost its access meanwhile.
   */
  answer: (last: boolean) => Response | undefined;
}

export class LongPolls {
  private readonly waiting = new Map<string, Waiting>();
  private readonly answeredAt = new Map<string, number>();

  async run(poll: Poll): Promise<Response> {
    const key = `${poll.kind}/${poll.deviceId}`;
    if (poll.waitMs <= 0) return poll.answer(true)!;

    // One poll of each kind per device: the older one answers right away with whatever it has.
    this.waiting.get(key)?.end("replaced");

    const deadline = Date.now() + poll.waitMs;
    let response = poll.answer(false);
    while (!response) {
      const how = await this.hold(key, poll, deadline - Date.now());
      if (how === "gone") {
        this.answeredAt.delete(key);
        return new Response(null, { status: 499 }); // Nobody is left to read it.
      }
      response = poll.answer(how !== "changed");
    }
    this.answeredAt.set(key, Date.now());
    return response;
  }

  /**
   * Whether the device is long polling right now. A moment after an answer it still counts: during a quick exchange of
   * touches the next request is usually on its way, and a push would only disturb the open app.
   */
  isListening(deviceId: string, kind: PollKind, now: number): boolean {
    const key = `${kind}/${deviceId}`;
    if (this.waiting.has(key)) return true;
    const answeredAt = this.answeredAt.get(key);
    return answeredAt !== undefined && now - answeredAt < LIMITS.pollGapMs;
  }

  /** Lets every held poll of these kinds look again. */
  wake(...kinds: PollKind[]): void {
    for (const waiting of [...this.waiting.values()]) {
      if (kinds.includes(waiting.kind)) waiting.end("changed");
    }
  }

  wakeAll(): void {
    this.wake("events", "invite", "live");
  }

  private hold(key: string, { kind, signal }: Poll, ms: number): Promise<End> {
    return new Promise((resolve) => {
      const end = (how: End) => {
        clearTimeout(timer);
        signal.removeEventListener("abort", onAbort);
        if (this.waiting.get(key) === waiting) this.waiting.delete(key);
        resolve(how);
      };
      const onAbort = () => end("gone");
      const waiting: Waiting = { kind, end };
      // A plain timer is fine here: the open request keeps the object alive, and if the object is lost, so is the request.
      const timer = setTimeout(() => end("timeout"), Math.max(ms, 0));
      if (signal.aborted) return end("gone");
      signal.addEventListener("abort", onAbort);
      this.waiting.set(key, waiting);
    });
  }
}
