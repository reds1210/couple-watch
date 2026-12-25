/** Live channels: heart rate, holding hands, breathing. Only ever in memory (docs/protocol.md, "即時通道"). */

import { LIMITS, type Member } from "./protocol";

export interface LiveItem {
  c: number;
  sender: Member;
  n: number;
  epoch: number;
  box: string;
  at: number;
}

interface Channel {
  last: number;
  items: (LiveItem & { deviceId: string })[];
  timer: number | null;
}

export class LiveChannels {
  /** Ordered by last use, oldest first. */
  private readonly channels = new Map<string, Channel>();

  /**
   * Returns false for a request that was sent again, so that it is not delivered twice. The box has to be the same as
   * well: an app that restarts in the middle of a session begins again at n = 1, and that is new content.
   */
  post(session: string, deviceId: string, item: Omit<LiveItem, "c">): boolean {
    const channel = this.use(session);
    if (channel.items.some((known) => known.deviceId === deviceId && known.n === item.n && known.box === item.box)) return false;
    channel.items.push({ c: ++channel.last, deviceId, ...item });
    const own = channel.items.filter((known) => known.sender === item.sender);
    if (own.length > LIMITS.liveItems) channel.items.splice(channel.items.indexOf(own[0]!), 1);
    return true;
  }

  /** What the other person sent after `cursor`, and the cursor to use next. */
  read(session: string, reader: Member, cursor: number): { items: LiveItem[]; cursor: number } {
    const channel = this.use(session);
    // A cursor from the future belongs to a channel that was cleared since: start over.
    const after = cursor > channel.last ? 0 : cursor;
    const items = channel.items
      .filter((item) => item.sender !== reader && item.c > after)
      .map(({ deviceId: _, ...item }) => item);
    return { items, cursor: items.at(-1)?.c ?? after };
  }

  clear(): void {
    for (const session of [...this.channels.keys()]) this.drop(session);
  }

  /** Finds or creates a channel and restarts its idle time. */
  private use(session: string): Channel {
    const channel: Channel = this.channels.get(session) ?? { last: 0, items: [], timer: null };
    clearTimeout(channel.timer);
    // Also keeps the object in memory for as long as the channel is supposed to exist. Losing the timer is harmless:
    // that only happens together with the memory it would have cleared.
    channel.timer = setTimeout(() => this.drop(session), LIMITS.liveIdleMs);
    this.channels.delete(session);
    this.channels.set(session, channel);
    if (this.channels.size > LIMITS.liveSessions) this.drop(this.channels.keys().next().value!);
    return channel;
  }

  private drop(session: string): void {
    clearTimeout(this.channels.get(session)?.timer ?? null);
    this.channels.delete(session);
  }
}
