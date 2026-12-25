/** One person with one phone: pairing, sending and receiving, everything encrypted. */

import { Api, ApiError } from "./api.ts";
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

  /** Returns the link to show, and a function that waits for the partner and gives the six-digit code. */
  async invite({ replace = false } = {}): Promise<{ link: string; expiresAt: number; inviteId: string; finish: (signal?: AbortSignal) => Promise<string> }> {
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
    return { link: formatLink({ inviteId, publicKey, secret }), expiresAt, inviteId, finish };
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

  async send(type: EventType, body: object, id: string = crypto.randomUUID()): Promise<{ id: string; seq: number }> {
    const box = await this.sealJson("event", id, { v: 1, type, at: Date.now(), body });
    const { seq } = await this.call<{ seq: number }>("POST", "/v1/events", {
      body: { id, epoch: this.profile.epoch, notify: NOTIFY[type], box },
    });
    return { id, seq };
  }

  async putState(slot: string, content: object, at = Date.now()): Promise<number> {
    const box = await this.sealJson("state", slot, content);
    const { rev } = await this.call<{ rev: number }>("PUT", `/v1/state/${slot}`, { body: { epoch: this.profile.epoch, at, box } });
    return rev;
  }

  async deleteState(slot: string): Promise<void> {
    await this.call("DELETE", `/v1/state/${slot}`);
  }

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
      if (item.kind !== "event") continue;
      const { box: _, kind: __, ...event } = item;
      news.events.push({ ...event, content: await this.openJson("event", item.id, item) });
    }
    if (page.stateRev !== stateRev) {
      const state = await this.call<{ rev: number; slots: any[] }>("GET", `/v1/state?since=${stateRev}`, { signal });
      for (const { box, ...slot } of state.slots) {
        const content = slot.deleted ? undefined : await this.openJson("state", slot.slot, { ...slot, box });
        news.states.push({ ...slot, deleted: slot.deleted === true, content });
      }
      this.change({ stateRev: state.rev });
    }
    this.change({ cursor: page.items.at(-1)?.seq ?? cursor });
    return news;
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
        if (error instanceof ApiError && error.status < 500) throw error;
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
        const items = await Promise.all(page.items.map((item) => this.openJson("live", `${session}|${item.n}`, item)));
        return { items, cursor: page.cursor };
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
  read: (cursor: number, wait: number, signal?: AbortSignal) => Promise<{ items: any[]; cursor: number }>;
}

export class LiveChannel {
  readonly session: string;
  private readonly transport: LiveTransport;
  private n = 0;
  private cursor = 0;

  constructor(session: string, transport: LiveTransport) {
    this.session = session;
    this.transport = transport;
  }

  post(content: object): Promise<void> {
    return this.transport.post(++this.n, content);
  }

  /** What the other person sent since the last call; waits up to `wait` seconds for something. */
  async read(wait: number, signal?: AbortSignal): Promise<any[]> {
    const { items, cursor } = await this.transport.read(this.cursor, wait, signal);
    this.cursor = cursor;
    return items;
  }
}

async function hashOf(secret: string): Promise<string> {
  return toBase64url(await sha256(fromBase64url(secret)));
}
