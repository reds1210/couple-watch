/** One person with one phone: pairing, sending and receiving, everything encrypted. */

import { isDeepStrictEqual } from "node:util";
import { Api, isRefusal } from "./api.ts";
import {
  confirmationCode,
  createInviteKeys,
  formatLink,
  fromBase64url,
  fromUtf8,
  open,
  openKey,
  parseLink,
  randomBytes,
  seal,
  sealKey,
  sha256,
  toBase64url,
  utf8,
  type Bytes,
  type Member,
  type Place,
  type Purpose,
} from "./crypto.ts";
import { GUARDED_SLOTS, onlyShared, type GuardedSlot, type Shareable } from "./sharing.ts";

/** What a phone has to remember. The keys would be in the keychain; here everything is made up anyway. */
export interface Profile {
  server: string;
  coupleId: string;
  member: Member;
  token: string;
  recoverySecret: string;
  epoch: number;
  /** One key per epoch: things sent before somebody got a new phone stay readable. */
  keys: Record<string, string>;
  /** The last event or receipt that has been dealt with. */
  cursor: number;
  stateRev: number;
}

/** Which `notify` goes with which event type (section 7). */
const NOTIFY = {
  touch: "touch",
  live: "touch",
  beat: "message",
  mood: "message",
  doodle: "message",
  voice: "message",
  arrive: "message",
  alert: "urgent",
} as const;
export type EventType = keyof typeof NOTIFY;

interface Decrypted {
  /** Missing when it could not be decrypted, for example because it is older than this phone's key. */
  content?: any;
}
export interface ReceivedEvent extends Decrypted {
  seq: number;
  id: string;
  sender: Member;
  epoch: number;
  notify: string;
  at: number;
}
export interface Receipt {
  seq: number;
  eventId: string;
  device: string;
  at: number;
}
export interface ReceivedState extends Decrypted {
  sender: Member;
  slot: string;
  rev: number;
  at: number;
  deleted: boolean;
}
export interface News {
  events: ReceivedEvent[];
  receipts: Receipt[];
  states: ReceivedState[];
}
/** What a person shares, and the time the server knows it by. */
export interface Settings {
  share: Shareable[];
  at: number;
}

type InviteStatus = { status: "open" | "claimed" | "confirmed" | "cancelled" | "expired"; sealed?: string };

/** The invitation ended without a partner. */
export class PairingError extends Error {
  override readonly name = "PairingError";
}

export class Partner {
  readonly api: Api;
  readonly profile: Profile;
  /** Called with whatever has changed in the profile, to save it. */
  onChange: (changes: Partial<Profile>) => void = () => {};

  constructor(profile: Profile) {
    this.api = new Api(profile.server);
    this.profile = profile;
  }

  get other(): Member {
    return this.profile.member === "a" ? "b" : "a";
  }

  private call<T>(method: string, path: string, options: Parameters<Api["request"]>[2] = {}): Promise<T> {
    return this.api.request<T>(method, path, { token: this.profile.token, ...options });
  }

  private change(changes: Partial<Profile>): void {
    Object.assign(this.profile, changes);
    this.onChange(changes);
  }

  // --- pairing (section 3) --------------------------------------------------------------------------------------

  static async createCouple(server: string, signupCode: string): Promise<Partner> {
    const recoverySecret = toBase64url(randomBytes(32));
    const created = await new Api(server).request<{ coupleId: string; member: Member; token: string; epoch: number }>("POST", "/v1/couples", {
      body: { signupCode, recoveryHash: await hashOf(recoverySecret), device: { kind: "phone" } },
    });
    const { coupleId, member, token, epoch } = created;
    return new Partner({ server, coupleId, member, token, recoverySecret, epoch, keys: {}, cursor: 0, stateRev: 0 });
  }

  /**
   * Returns the link to show, and a function that waits for the partner and gives the six-digit code. The name is only
   * for the partner's screen.
   */
  async invite({ replace = false, name }: { replace?: boolean; name?: string } = {}): Promise<{
    link: string;
    expiresAt: number;
    finish: (signal?: AbortSignal) => Promise<string>;
  }> {
    const { privateKey, publicKey, secret } = await createInviteKeys();
    const { inviteId, expiresAt } = await this.call<{ inviteId: string; expiresAt: number }>("POST", "/v1/invites", {
      body: replace ? { replace: this.other } : {},
    });
    const finish = async (signal?: AbortSignal): Promise<string> => {
      const { sealed } = await this.waitForInvite(inviteId, "claimed", signal);
      let K: Bytes;
      try {
        K = await openKey(sealed!, inviteId, privateKey, secret);
      } catch {
        await this.call("POST", "/v1/invites/cancel", { body: { inviteId } });
        throw new PairingError("對方的金鑰解不開，已取消這個邀請");
      }
      const { epoch } = await this.call<{ epoch: number }>("POST", "/v1/invites/confirm", { body: { inviteId } });
      this.change({ epoch, keys: { ...this.profile.keys, [epoch]: toBase64url(K) } });
      return confirmationCode(K, this.profile.coupleId);
    };
    return { link: formatLink({ inviteId, publicKey, secret, name }), expiresAt, finish };
  }

  /** Accepts a link. The code has to be compared with the one on the inviter's phone. */
  static async join(server: string, link: string, signal?: AbortSignal): Promise<{ partner: Partner; code: string }> {
    const invitation = parseLink(link);
    const K = randomBytes(32);
    const recoverySecret = toBase64url(randomBytes(32));
    const claimed = await new Api(server).request<{ coupleId: string; member: Member; token: string; epoch: number }>("POST", "/v1/invites/claim", {
      body: {
        inviteId: invitation.inviteId,
        sealed: await sealKey(K, invitation),
        recoveryHash: await hashOf(recoverySecret),
        device: { kind: "phone" },
      },
    });
    const { coupleId, member, token, epoch } = claimed;
    const keys = { [epoch]: toBase64url(K) };
    const partner = new Partner({ server, coupleId, member, token, recoverySecret, epoch, keys, cursor: 0, stateRev: 0 });
    await partner.waitForInvite(invitation.inviteId, "confirmed", signal);
    return { partner, code: await confirmationCode(K, coupleId) };
  }

  private async waitForInvite(inviteId: string, wanted: "claimed" | "confirmed", signal?: AbortSignal): Promise<InviteStatus> {
    for (;;) {
      const invite = await this.call<InviteStatus>("GET", `/v1/invites/${inviteId}?wait=20`, { wait: 20, signal, attempts: 20 });
      if (invite.status === wanted) return invite;
      if (invite.status === "cancelled") throw new PairingError("邀請已取消");
      if (invite.status === "expired") throw new PairingError("邀請已過期");
    }
  }

  // --- encryption -------------------------------------------------------------------------------------------------

  private place(purpose: Purpose, subject: string, sender = this.profile.member, epoch = this.profile.epoch): Place {
    return { coupleId: this.profile.coupleId, epoch, sender, purpose, subject };
  }

  private key(epoch: number): Bytes {
    const key = this.profile.keys[epoch];
    if (!key) throw new Error(`there is no key for epoch ${epoch}`);
    return fromBase64url(key);
  }

  private async sealJson(purpose: Purpose, subject: string, content: object): Promise<string> {
    return toBase64url(await seal(this.key(this.profile.epoch), this.place(purpose, subject), utf8(JSON.stringify(content))));
  }

  /** Undefined when the box cannot be opened: somebody else's key, or not what it claims to be. */
  private async openJson(purpose: Purpose, subject: string, from: { sender: Member; epoch: number; box: string }): Promise<any> {
    try {
      const content = await open(this.key(from.epoch), this.place(purpose, subject, from.sender, from.epoch), fromBase64url(from.box));
      return JSON.parse(fromUtf8(content));
    } catch {
      return undefined;
    }
  }

  // --- sending ----------------------------------------------------------------------------------------------------

  /** `later` is the end of the recipient's quiet hours, before which there is no notification. */
  async send(
    type: EventType,
    body: object,
    { id = crypto.randomUUID(), later }: { id?: string; later?: number } = {},
  ): Promise<{ id: string; seq: number }> {
    const box = await this.sealJson("event", id, { v: 1, type, at: Date.now(), body });
    const { seq } = await this.call<{ seq: number }>("POST", "/v1/events", {
      body: { id, epoch: this.profile.epoch, notify: NOTIFY[type], later, box },
    });
    return { id, seq };
  }

  /** `settings` is only needed for what can be switched off; `putShared` takes care of it. */
  async putState(slot: string, content: object, { at = Date.now(), settings }: { at?: number; settings?: number } = {}): Promise<number> {
    const box = await this.sealJson("state", slot, content);
    const { rev } = await this.call<{ rev: number }>("PUT", `/v1/state/${slot}`, {
      body: { epoch: this.profile.epoch, at, settings, box },
    });
    return rev;
  }

  async deleteState(slot: string, at = Date.now()): Promise<number> {
    return (await this.call<{ rev: number }>("DELETE", `/v1/state/${slot}?at=${at}`)).rev;
  }

  // --- what is shared ---------------------------------------------------------------------------------------------

  /** This person's own states by slot. Deleted ones are included, because their time still counts. */
  private async ownStates(): Promise<Map<string, ReceivedState>> {
    const { states } = await this.states();
    return new Map(states.filter(({ sender }) => sender === this.profile.member).map((state) => [state.slot, state]));
  }

  /** Undefined until this person has chosen something. */
  async settings(): Promise<Settings | undefined> {
    const stored = (await this.ownStates()).get("settings");
    return stored?.content && { share: stored.content.share, at: stored.at };
  }

  /** Changes what is shared. Whatever is switched off disappears from the server at once. */
  async share(items: readonly Shareable[]): Promise<void> {
    const before = (await this.ownStates()).get("settings");
    await this.putState("settings", { v: 1, share: items }, { at: Math.max(Date.now(), (before?.at ?? 0) + 1) });
    // The server may have corrected the time, and the watch may have uploaded something in the meantime.
    const stored = await this.ownStates();
    const settings = stored.get("settings")!.at;
    for (const slot of GUARDED_SLOTS) {
      const old = stored.get(slot);
      if (!old || old.deleted) continue;
      const rest = old.content && onlyShared(slot, old.content, items);
      if (rest && isDeepStrictEqual(rest, old.content)) continue;
      // Just after the stored value instead of by the clock: another device's clock may be ahead of this one, and then
      // the server would ignore the change.
      const at = old.at + 1;
      if (rest) await this.putState(slot, rest, { at, settings });
      else await this.deleteState(slot, at);
    }
  }

  /**
   * Publishes something that can be switched off, as far as it is shared. Returns what was sent, or undefined when it is
   * switched off. Starts again when the settings have changed in the meantime.
   */
  async putShared(slot: GuardedSlot, content: object): Promise<object | undefined> {
    for (let attempt = 1; ; attempt++) {
      const settings = await this.settings();
      const shared = settings && onlyShared(slot, content, settings.share);
      if (!shared) return undefined;
      try {
        await this.putState(slot, shared, { settings: settings.at });
        return shared;
      } catch (error) {
        if (!isRefusal(error, "stale_settings") || attempt >= 3) throw error;
      }
    }
  }

  // --- files ------------------------------------------------------------------------------------------------------

  async putBlob(content: Bytes): Promise<string> {
    const blobId = crypto.randomUUID();
    const body = await seal(this.key(this.profile.epoch), this.place("blob", blobId), content);
    await this.call("PUT", `/v1/blobs/${blobId}`, { body });
    return blobId;
  }

  /** A blob belongs to the event that mentions it, so it has the same sender and epoch. */
  async getBlob(blobId: string, { sender, epoch }: { sender: Member; epoch: number }): Promise<Bytes> {
    const box = await this.call<Bytes>("GET", `/v1/blobs/${blobId}`);
    return open(this.key(epoch), this.place("blob", blobId, sender, epoch), box);
  }

  // --- receiving --------------------------------------------------------------------------------------------------

  /** Waits up to `wait` seconds for news. Asking again confirms what this call returned. */
  async poll(wait: number, signal?: AbortSignal): Promise<News> {
    const { cursor, stateRev } = this.profile;
    const page = await this.call<{ items: any[]; latest: number; stateRev: number }>(
      "GET",
      `/v1/events?after=${cursor}&wait=${wait}&stateRev=${stateRev}`,
      { wait, signal },
    );
    const news: News = { events: [], receipts: [], states: [] };
    for (const item of page.items) {
      if (item.kind === "receipt") news.receipts.push(item);
      if (item.kind === "event") news.events.push(await this.openEvent(item));
    }
    if (page.stateRev !== stateRev) {
      const { rev, states } = await this.states(stateRev, signal);
      news.states.push(...states);
      this.change({ stateRev: rev });
    }
    this.change({ cursor: page.items.at(-1)?.seq ?? cursor });
    return news;
  }

  private async openEvent({ box, kind: _, ...event }: any): Promise<ReceivedEvent> {
    return { ...event, content: await this.openJson("event", event.id, { ...event, box }) };
  }

  /** The states of both people that have changed since the revision `since`. */
  async states(since = 0, signal?: AbortSignal): Promise<{ rev: number; states: ReceivedState[] }> {
    const { rev, slots } = await this.call<{ rev: number; slots: any[] }>("GET", `/v1/state?since=${since}`, { signal });
    const open = async ({ box, ...slot }: any): Promise<ReceivedState> => ({
      ...slot,
      deleted: slot.deleted === true,
      content: slot.deleted ? undefined : await this.openJson("state", slot.slot, { ...slot, box }),
    });
    return { rev, states: await Promise.all(slots.map(open)) };
  }

  /** Fetches one event the way the notification extension does: that confirms nothing and disturbs no poll. */
  async look(seq: number): Promise<ReceivedEvent | undefined> {
    const { items } = await this.call<{ items: any[] }>("GET", `/v1/events?after=${seq - 1}&limit=1&peek=1`);
    return items[0]?.kind === "event" ? this.openEvent(items[0]) : undefined;
  }

  /** Reports events as received, the other thing the notification extension does. */
  async confirm(ids: string[]): Promise<void> {
    await this.call("POST", "/v1/receipts", { body: { ids } });
  }

  /** Polls until `signal` aborts. */
  async listen(onNews: (news: News) => void | Promise<void>, signal: AbortSignal): Promise<void> {
    while (!signal.aborted) {
      const started = Date.now();
      let news: News;
      try {
        news = await this.poll(25, signal);
      } catch (error) {
        if (signal.aborted) return;
        if (isRefusal(error)) throw error;
        await new Promise((resolve) => setTimeout(resolve, 5000));
        continue;
      }
      await onNews(news);
      // An early answer without news means that another program polls with the same token. Without a pause the two
      // would throw each other out as fast as they can.
      const empty = news.events.length + news.receipts.length + news.states.length === 0;
      if (empty && Date.now() - started < 1000) await new Promise((resolve) => setTimeout(resolve, 1000));
    }
  }

  // --- live channel (section 8) -----------------------------------------------------------------------------------

  liveChannel(session: string): LiveChannel {
    return new LiveChannel(session, {
      post: async (n, content) => {
        const box = await this.sealJson("live", `${session}|${n}`, content);
        await this.call("POST", `/v1/live/${session}`, { body: { n, epoch: this.profile.epoch, box } });
      },
      read: async (cursor, wait, signal) => {
        const page = await this.call<{ items: any[]; cursor: number }>("GET", `/v1/live/${session}?after=${cursor}&wait=${wait}`, { wait, signal });
        const open = async (item: any) => ({ n: item.n, content: await this.openJson("live", `${session}|${item.n}`, item) });
        return { items: await Promise.all(page.items.map(open)), cursor: page.cursor };
      },
    });
  }

  // --- the end ----------------------------------------------------------------------------------------------------

  async unpair(): Promise<void> {
    await this.call("DELETE", "/v1/couple");
  }
}

interface LiveTransport {
  post: (n: number, content: object) => Promise<void>;
  read: (cursor: number, wait: number, signal?: AbortSignal) => Promise<{ items: { n: number; content: any }[]; cursor: number }>;
}

/** How much older than the newest item one may be and still count. */
const LIVE_TOLERANCE_MS = 5000;

export class LiveChannel {
  readonly session: string;
  private readonly transport: LiveTransport;
  private n = 0;
  private cursor = 0;
  private readonly received = new Set<number>();
  private newest = 0;

  constructor(session: string, transport: LiveTransport) {
    this.session = session;
    this.transport = transport;
  }

  post(content: object): Promise<void> {
    // The clock, but always more than last time.
    this.n = Math.max(Date.now(), this.n + 1);
    return this.transport.post(this.n, content);
  }

  /** What the other person sent since the last call; waits up to `wait` seconds for something. */
  async read(wait: number, signal?: AbortSignal): Promise<any[]> {
    const { items, cursor } = await this.transport.read(this.cursor, wait, signal);
    this.cursor = cursor;
    return items.filter(({ n }) => this.isNew(n)).map(({ content }) => content);
  }

  /** Something repeated or late must not turn the clock back, whoever has sent it again. */
  private isNew(n: number): boolean {
    if (this.received.has(n) || n < this.newest - LIVE_TOLERANCE_MS) return false;
    this.received.add(n);
    this.newest = Math.max(this.newest, n);
    return true;
  }
}

async function hashOf(secret: string): Promise<string> {
  return toBase64url(await sha256(fromBase64url(secret)));
}
