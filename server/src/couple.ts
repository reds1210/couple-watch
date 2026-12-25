import { DurableObject } from "cloudflare:workers";
import { constantTimeEqual, hashSecret, newSecret, parseBearer, randomId, sha256, type NewSecret } from "./auth";
import { fromBase64url, utf8 } from "./encoding";
import type { Env } from "./env";
import { ApiError, binary, errorResponse, json, noContent } from "./http";
import { LiveChannels } from "./live";
import { LongPolls } from "./long-poll";
import {
  DEVICE_KINDS,
  GUARDED_SLOTS,
  LIMITS,
  MEMBERS,
  NOTIFY_KINDS,
  SLOTS,
  otherMember,
  type Member,
  type Notify,
  type Slot,
} from "./protocol";
import { PushRouter } from "./push-router";
import { RateLimiter } from "./rate-limit";
import { matchRoute, type RouteName } from "./routes";
import { Store, TOKEN_COLUMNS, type DeviceRow, type InviteRow, type StoreStatus, type TokenName } from "./store";
import { box, bytes, integer, isUuid, object, oneOf, parseObject, queryInteger, text, uuid, type Fields } from "./validate";

/** A request from a device whose token has been checked. */
interface Call {
  device: DeviceRow;
  /** The variable part of the path: an inviteId, slot, blobId or session. */
  param: string;
  query: URLSearchParams;
  body: ArrayBuffer;
  signal: AbortSignal;
  now: number;
}

type Handler = (call: Call) => Response | Promise<Response>;

/** Requests that come without a device token. */
type OpenRoute = "createCouple" | "claimInvite" | "recover";
type DeviceRoute = Exclude<RouteName, OpenRoute | "health" | "apnsCheck">;

const SESSION = /^[A-Za-z0-9_-]{1,64}$/;
const PUSH_TOKEN = /^(?:[0-9a-f]{2}){8,256}$/i;

/** One write from a clock that is far ahead must not block its slot until that time has come. */
const stateTime = (at: number, now: number) => Math.min(at, now + LIMITS.clockAheadMs);

/**
 * Everything two people share, in one place. The object handles one thing at a time, so whatever a handler does between
 * two `await`s happens as a whole: that is why handlers check, write and plan pushes without awaiting anything.
 */
export class Couple extends DurableObject<Env> {
  private readonly store: Store;
  private readonly polls = new LongPolls();
  private readonly live = new LiveChannels();
  private readonly limiter = new RateLimiter();
  private readonly pushes: PushRouter;
  /** Exact times for `seen()`; the database only gets them once a minute. */
  private readonly lastSeen = new Map<string, number>();
  private status: StoreStatus;
  private alarmAt: number | null = null;

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.store = new Store(ctx.storage);
    this.status = this.store.status;
    this.pushes = new PushRouter(
      env,
      this.store,
      this.polls,
      (time) => this.wakeAt(time),
      (work) => ctx.waitUntil(work),
    );
    if (this.status === "active") {
      void ctx.blockConcurrencyWhile(async () => {
        this.alarmAt = await ctx.storage.getAlarm();
      });
    }
  }

  override async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const route = matchRoute(request.method, url.pathname);
    try {
      if (!route) throw new ApiError("not_found", "there is no such endpoint");
      const body = await request.arrayBuffer();
      switch (route.name) {
        case "createCouple":
          return await this.create(parseObject(body));
        case "claimInvite":
          return await this.claimInvite(parseObject(body));
        case "recover":
          return await this.recover(parseObject(body));
        case "health":
        case "apnsCheck":
          throw new ApiError("not_found", "there is no such endpoint");
        default: {
          const device = await this.authenticate(request.headers.get("authorization"));
          const now = Date.now();
          // Until the inviter has confirmed it, a device may only watch its invite.
          if (device.invite_id !== null && route.name !== "getInvite") {
            throw new ApiError("forbidden", "this device has not been confirmed yet");
          }
          if (request.method !== "GET") this.limitWrites(device, route.name === "postLive", now);
          return await this.handlers[route.name]({
            device,
            param: route.param,
            query: url.searchParams,
            body,
            signal: request.signal,
            now,
          });
        }
      }
    } catch (error) {
      return errorResponse(error, route?.name ?? "unknown");
    }
  }

  private readonly handlers: Record<DeviceRoute, Handler> = {
    createInvite: (call) => this.createInvite(call),
    getInvite: (call) => this.getInvite(call),
    confirmInvite: (call) => this.confirmInvite(call),
    cancelInvite: (call) => this.cancelInvite(call),
    createDevice: (call) => this.createDevice(call),
    putPushTokens: (call) => this.putPushTokens(call),
    getCouple: (call) => this.getCouple(call),
    deleteCouple: (call) => this.deleteCouple(call),
    postEvent: (call) => this.postEvent(call),
    getEvents: (call) => this.getEvents(call),
    postReceipts: (call) => this.postReceipts(call),
    putState: (call) => this.putState(call),
    getState: (call) => this.getState(call),
    deleteState: (call) => this.deleteState(call),
    putBlob: (call) => this.putBlob(call),
    getBlob: (call) => this.getBlob(call),
    postLive: (call) => this.postLive(call),
    getLive: (call) => this.getLive(call),
    requestLocation: (call) => this.requestLocation(call),
  };

  // --- access -----------------------------------------------------------------------------------------------------

  private refuseIfUnpaired(): void {
    if (this.status === "unpaired") throw new ApiError("unpaired", "this couple was deleted");
  }

  private async authenticate(header: string | null): Promise<DeviceRow> {
    const token = parseBearer(header);
    const hash = await hashSecret(token?.secret ?? "");
    // After the await, so that nothing can change between this check and the handler.
    this.refuseIfUnpaired();
    const device = token && this.status === "active" ? this.store.device(token.deviceId) : undefined;
    if (!device || !constantTimeEqual(hash, device.secret_hash)) throw new ApiError("unauthorized", "the token is not valid");
    return device;
  }

  /**
   * `lastSeenAt` tells the partner whether the app is open right now. So only what an open app does counts: polling and
   * live sessions. Uploads in the background, widgets and the notification extension would look the same otherwise.
   */
  private seen(device: DeviceRow, now: number): void {
    this.lastSeen.set(device.id, now);
    if (now - device.last_seen_at >= LIMITS.lastSeenMs) this.store.setLastSeen(device.id, now);
  }

  /** For requests that were held open: the couple or the device may be gone by now. */
  private refuseIfRevoked(device: DeviceRow): void {
    this.refuseIfUnpaired();
    if (!this.store.device(device.id)) throw new ApiError("unauthorized", "the token is no longer valid");
  }

  private limitWrites(device: DeviceRow, live: boolean, now: number): void {
    const wait = live
      ? this.limiter.take(`live/${device.id}`, LIMITS.livePerSecond, 1000, now)
      : this.limiter.take(`write/${device.id}`, LIMITS.writesPerMinute, 60_000, now);
    if (wait > 0) throw new ApiError("rate_limited", "too many requests", { retryAfter: wait });
  }

  private tokenFor(deviceId: string, { secret }: NewSecret): string {
    return `${this.store.couple().couple_id}.${deviceId}.${secret}`;
  }

  // --- pairing (section 3) ----------------------------------------------------------------------------------------

  /** The Worker has checked the sign-up code and chosen the coupleId. */
  private async create(input: Fields): Promise<Response> {
    const coupleId = bytes(input, "coupleId", 16);
    const recoveryHash = fromBase64url(bytes(input, "recoveryHash", 32));
    const kind = oneOf(object(input, "device"), "kind", DEVICE_KINDS);
    const secret = await newSecret();
    if (this.status !== "empty") throw new ApiError("conflict", "this couple already exists");

    const now = Date.now();
    const deviceId = randomId();
    this.store.createCouple(coupleId, recoveryHash, { id: deviceId, member: "a", kind, secretHash: secret.hash, now }, now);
    this.status = "active";
    this.wakeAt(this.store.nextDeadline());
    return json({ coupleId, member: "a", deviceId, token: this.tokenFor(deviceId, secret), epoch: 1 }, 201);
  }

  private createInvite({ device, body, now }: Call): Response {
    const input = parseObject(body);
    const replace = input.replace === undefined ? undefined : oneOf(input, "replace", MEMBERS);
    const paired = this.store.isPaired();
    if (replace === undefined && paired) throw new ApiError("conflict", "this couple already has two people");
    if (replace !== undefined && !paired) throw new ApiError("conflict", "there is nobody to replace yet");
    if (replace === device.member) throw new ApiError("forbidden", "only the other person can be replaced");

    const id = randomId();
    const expiresAt = now + LIMITS.inviteMs;
    this.store.atomically(() => {
      // Only the newest invite counts. This also makes repeating a request safe whose answer got lost.
      this.store.cancelPendingInvites();
      this.store.addInvite({ id, inviter: device.member, seat: replace ?? "b", replaces: replace !== undefined, expiresAt });
    });
    this.polls.wake("invite");
    return json({ inviteId: `${this.store.couple().couple_id}.${id}`, expiresAt }, 201);
  }

  private async claimInvite(input: Fields): Promise<Response> {
    const inviteId = text(input, "inviteId");
    const sealed = bytes(input, "sealed", 1, 1024);
    const recoveryHash = bytes(input, "recoveryHash", 32);
    const kind = oneOf(object(input, "device"), "kind", DEVICE_KINDS);
    const claimHash = await sha256(utf8(`${sealed}.${recoveryHash}.${kind}`));
    const secret = await newSecret();

    this.refuseIfUnpaired();
    const now = Date.now();
    const invite = this.findInvite(inviteId, now);
    if (!invite || invite.status === "expired" || invite.status === "cancelled") {
      throw new ApiError("not_found", "this invite does not exist or is no longer valid");
    }

    let deviceId: string;
    if (invite.status === "open") {
      deviceId = randomId();
      this.store.atomically(() => {
        this.store.addDevice({ id: deviceId, member: invite.seat, kind, secretHash: secret.hash, inviteId: invite.id, now });
        this.store.claimInvite(invite.id, {
          sealed,
          recoveryHash: fromBase64url(recoveryHash),
          claimHash,
          deviceId,
          expiresAt: Math.max(invite.expires_at, now + LIMITS.confirmMs),
        });
      });
      this.polls.wake("invite");
    } else {
      // The same claim once more means that the first answer got lost. Its token cannot be repeated, only its hash is
      // known, so the device gets a new one. Anybody else is too late.
      const again = invite.claim_hash !== null && constantTimeEqual(invite.claim_hash, claimHash) && now < invite.expires_at;
      if (!again || !invite.device_id || !this.store.device(invite.device_id)) {
        throw new ApiError("conflict", "this invite has already been used");
      }
      deviceId = invite.device_id;
      this.store.setDeviceSecret(deviceId, secret.hash);
    }
    return json(
      {
        coupleId: this.store.couple().couple_id,
        member: invite.seat,
        deviceId,
        token: this.tokenFor(deviceId, secret),
        epoch: this.epochAfter(invite),
      },
      201,
    );
  }

  /** The key version the claimant's new `K` stands for: replacing somebody starts a new one as soon as it is confirmed. */
  private epochAfter(invite: InviteRow): number {
    return this.store.couple().epoch + (invite.replaces && invite.status !== "confirmed" ? 1 : 0);
  }

  private findInvite(inviteId: string, now: number): InviteRow | undefined {
    const [coupleId, id, ...rest] = inviteId.split(".");
    if (this.status !== "active" || !id || rest.length > 0 || coupleId !== this.store.couple().couple_id) return undefined;
    return this.store.invite(id, now);
  }

  private getInvite({ device, param, query, signal, now }: Call): Promise<Response> {
    const { expires_at: expiresAt } = this.requireInvite(param, now);
    const answer = (last: boolean): Response | undefined => {
      this.refuseIfRevoked(device);
      const invite = this.requireInvite(param, Date.now());
      const inviter = device.invite_id === null && device.member === invite.inviter;
      const claimant = device.id === invite.device_id;
      if (!inviter && !claimant) throw new ApiError("forbidden", "this invite belongs to somebody else");
      const undecided = invite.status === (claimant ? "claimed" : "open");
      if (undecided && !last) return undefined;
      return json({ status: invite.status, ...(inviter && invite.sealed ? { sealed: invite.sealed } : {}) });
    };
    // Answer right when the invite expires instead of leaving the client to find out later.
    const waitMs = Math.min(this.waitMs(query), Math.max(expiresAt - now, 0));
    return this.polls.run({ deviceId: device.id, kind: "invite", waitMs, signal, answer });
  }

  private requireInvite(inviteId: string, now: number): InviteRow {
    const invite = this.findInvite(inviteId, now);
    if (!invite) throw new ApiError("not_found", "there is no such invite");
    return invite;
  }

  private ownInvite({ device, body, now }: Call): InviteRow {
    const invite = this.requireInvite(text(parseObject(body), "inviteId"), now);
    if (device.member !== invite.inviter) throw new ApiError("forbidden", "only the inviter can do this");
    return invite;
  }

  private confirmInvite(call: Call): Response {
    const invite = this.ownInvite(call);
    if (invite.status === "claimed" && invite.device_id && invite.recovery_hash) {
      const { device_id, recovery_hash } = invite;
      this.store.atomically(() => {
        if (invite.replaces) {
          this.store.removeDevices(invite.seat);
          this.store.nextEpoch();
        }
        this.store.setMember(invite.seat, recovery_hash);
        this.store.confirmDevice(device_id);
        this.store.closeInvite(invite.id, "confirmed");
      });
      this.polls.wakeAll(); // Also ends the polls of replaced devices.
    } else if (invite.status !== "confirmed") {
      throw new ApiError("conflict", `this invite cannot be confirmed: it is ${invite.status}`);
    }
    return json({ status: "confirmed", epoch: this.store.couple().epoch });
  }

  private cancelInvite(call: Call): Response {
    const invite = this.ownInvite(call);
    if (invite.status === "confirmed") throw new ApiError("conflict", "this invite has already been confirmed");
    this.store.closeInvite(invite.id, "cancelled");
    this.polls.wake("invite");
    return json({ status: "cancelled" });
  }

  // --- devices ----------------------------------------------------------------------------------------------------

  private async createDevice({ device: { id: callerId, member }, body }: Call): Promise<Response> {
    oneOf(parseObject(body), "kind", ["watch"]);
    const secret = await newSecret();
    this.refuseIfUnpaired();
    if (!this.store.device(callerId)) throw new ApiError("unauthorized", "the token is no longer valid");
    const deviceId = this.replaceDevice(member, "watch", secret);
    return json({ deviceId, token: this.tokenFor(deviceId, secret) }, 201);
  }

  private async recover(input: Fields): Promise<Response> {
    const member = oneOf(input, "member", MEMBERS);
    const recoveryHash = await hashSecret(bytes(input, "recoverySecret", 16, 64));
    oneOf(object(input, "device"), "kind", ["phone"]);
    const secret = await newSecret();
    this.refuseIfUnpaired();
    const known = this.status === "active" ? this.store.recoveryHash(member) : undefined;
    if (!known || !constantTimeEqual(known, recoveryHash)) throw new ApiError("unauthorized", "the recovery secret is not valid");
    const deviceId = this.replaceDevice(member, "phone", secret);
    return json({ deviceId, token: this.tokenFor(deviceId, secret), epoch: this.store.couple().epoch }, 201);
  }

  private replaceDevice(member: Member, kind: "phone" | "watch", secret: NewSecret): string {
    const id = randomId();
    this.store.atomically(() => {
      this.store.removeDevices(member, kind);
      this.store.addDevice({ id, member, kind, secretHash: secret.hash, now: Date.now() });
    });
    this.polls.wakeAll(); // Ends the polls of the replaced device.
    return id;
  }

  private putPushTokens({ device, body }: Call): Response {
    const input = parseObject(body);
    const environment = oneOf(input, "environment", ["sandbox", "production"]);
    const changes: [TokenName, string | null][] = [];
    for (const name of Object.keys(TOKEN_COLUMNS) as TokenName[]) {
      const token = input[name];
      if (token === undefined) continue;
      if (token !== null && !(typeof token === "string" && PUSH_TOKEN.test(token))) {
        throw new ApiError("bad_request", `${name} must be a push token in hex, or null`);
      }
      changes.push([name, token === null ? null : token.toLowerCase()]);
    }
    this.store.atomically(() => {
      this.store.setPushEnvironment(device.id, environment);
      for (const [name, token] of changes) this.store.setPushToken(device.id, name, token);
    });
    return noContent();
  }

  private getCouple({ device, now }: Call): Response {
    const devices = this.store.devicesOf(otherMember(device.member)).map(({ id, kind, last_seen_at }) => ({
      kind,
      lastSeenAt: Math.max(last_seen_at, this.lastSeen.get(id) ?? 0),
    }));
    return json({ member: device.member, epoch: this.store.couple().epoch, paired: this.store.isPaired(), partner: { devices }, now });
  }

  private async deleteCouple({ now }: Call): Promise<Response> {
    this.status = "unpaired";
    this.alarmAt = null;
    const deleted = this.store.unpair(now);
    this.live.clear();
    this.lastSeen.clear();
    this.polls.wakeAll(); // The other person learns it right away.
    await deleted;
    return noContent();
  }

  // --- events and receipts ----------------------------------------------------------------------------------------

  private postEvent({ device, body, now }: Call): Response {
    const input = parseObject(body);
    const id = uuid(input, "id");
    // First of all, so that a repeated request gets its answer even if the couple has a new key by now.
    const known = this.store.eventById(id);
    if (known) {
      if (known.sender !== device.member) throw new ApiError("conflict", "this id is already in use");
      return json({ seq: known.seq });
    }
    const notify = oneOf(input, "notify", NOTIFY_KINDS);
    const event = {
      id,
      sender: device.member,
      epoch: this.epoch(input),
      notify,
      at: now,
      later_at: this.later(input, notify, now),
      box: box(input, LIMITS.boxBytes),
    };
    const stored = this.store.atomically(() => this.store.addEvent(event));
    this.pushes.eventStored(stored, now); // Before waking anybody: it looks at who is listening.
    this.polls.wake("events");
    return json({ seq: stored.seq });
  }

  /** The end of the recipient's quiet hours, or null when the notification does not have to wait. */
  private later(input: Fields, notify: Notify, now: number): number | null {
    if (input.later === undefined || notify === "urgent" || notify === "silent") return null;
    const later = integer(input, "later", 0);
    if (later > now + LIMITS.laterMs) throw new ApiError("bad_request", "later may be at most 24 hours ahead");
    return later > now ? later : null;
  }

  private getEvents({ device, query, signal, now }: Call): Promise<Response> {
    const after = queryInteger(query, "after", 0);
    const limit = Math.min(Math.max(queryInteger(query, "limit", LIMITS.pageSize), 1), LIMITS.maxPageSize);
    const knownRev = queryInteger(query, "stateRev", this.store.stateRev(device.member));
    // Widgets and the notification extension only have a look: no receipts, no waiting, no effect on the app's own poll.
    const peek = queryInteger(query, "peek", 0) === 1;
    if (!peek) {
      this.seen(device, now);
      // Asking for what comes after N says that everything up to N has arrived.
      this.received(this.store.unreceivedUpTo(otherMember(device.member), after), device, now);
    }

    const answer = (last: boolean): Response | undefined => {
      this.refuseIfRevoked(device);
      const items = this.store.itemsAfter(after, limit);
      const stateRev = this.store.stateRev(device.member);
      if (items.length === 0 && stateRev === knownRev && !last) return undefined;
      return json({ items, latest: this.store.couple().seq, stateRev, now: Date.now() });
    };
    return this.polls.run({ deviceId: device.id, kind: "events", waitMs: peek ? 0 : this.waitMs(query), signal, answer });
  }

  private postReceipts({ device, body, now }: Call): Response {
    const { ids } = parseObject(body);
    if (!Array.isArray(ids) || !ids.every((id): id is string => typeof id === "string" && isUuid(id))) {
      throw new ApiError("bad_request", "ids must be a list of lowercase UUIDs");
    }
    this.received(this.store.unreceivedByIds(otherMember(device.member), ids), device, now);
    return noContent();
  }

  private received(seqs: number[], device: DeviceRow, now: number): void {
    if (seqs.length === 0) return;
    this.store.atomically(() => this.store.addReceipts(seqs, device.kind, now));
    this.polls.wake("events");
  }

  /** The key version of something new. It has to be the current one, otherwise the partner's phone may not have the key. */
  private epoch(input: Fields): number {
    const epoch = integer(input, "epoch", 1);
    const current = this.store.couple().epoch;
    if (epoch < current) throw new ApiError("stale_epoch", "the couple has a newer key");
    if (epoch > current) throw new ApiError("bad_request", "epoch is newer than the couple's");
    return epoch;
  }

  private waitMs(query: URLSearchParams): number {
    return Math.min(queryInteger(query, "wait", 0) * 1000, LIMITS.longPollMs);
  }

  // --- state ------------------------------------------------------------------------------------------------------

  private slot(param: string): Slot {
    const slot = SLOTS.find((known) => known === param);
    if (!slot) throw new ApiError("not_found", "there is no such state slot");
    return slot;
  }

  private putState({ device, param, body, now }: Call): Response {
    const slot = this.slot(param);
    const input = parseObject(body);
    const epoch = this.epoch(input);
    const at = stateTime(integer(input, "at", 0), now);
    const content = box(input, LIMITS.boxBytes);
    if (GUARDED_SLOTS.includes(slot)) this.refuseOldSettings(device.member, integer(input, "settings", 0));

    const owner = slot === "shared" ? "both" : device.member;
    const known = this.store.stateOf(owner, slot);
    if (known) {
      const repeated = known.at === at && known.epoch === epoch && known.sender === device.member && known.box === content;
      if (at < known.at || repeated) return json({ rev: this.store.stateRev(device.member) });
    }
    const rev = this.store.atomically(() => this.store.putState(owner, { sender: device.member, slot, epoch, at, deleted: 0, box: content }));
    this.stateChanged(device.member, slot, now);
    return json({ rev });
  }

  /**
   * Refuses content that was worked out before the person last changed what they share. Without this, a watch that has
   * not heard of the change yet could publish once more what was just switched off.
   */
  private refuseOldSettings(member: Member, basis: number): void {
    const settings = this.store.stateOf(member, "settings");
    if (!settings || settings.deleted || basis < settings.at) {
      throw new ApiError("stale_settings", "the settings have changed since this was worked out, or there are none");
    }
  }

  private deleteState({ device, param, query, now }: Call): Response {
    const slot = this.slot(param);
    const at = stateTime(queryInteger(query, "at"), now);
    const owner = slot === "shared" ? "both" : device.member;
    const known = this.store.stateOf(owner, slot);
    // The time stays behind, so that an upload from before the deletion cannot bring the content back.
    if (known && (known.deleted || at < known.at)) {
      if (at > known.at) this.store.setStateTime(owner, slot, at);
      return json({ rev: this.store.stateRev(device.member) });
    }
    const { epoch } = this.store.couple();
    const rev = this.store.atomically(() => this.store.putState(owner, { sender: device.member, slot, epoch, at, deleted: 1, box: "" }));
    this.stateChanged(device.member, slot, now);
    return json({ rev });
  }

  private stateChanged(by: Member, slot: Slot, now: number): void {
    if (slot !== "settings") this.pushes.refreshWidgets(otherMember(by), now);
    this.polls.wake("events");
  }

  private getState({ device, query }: Call): Response {
    const slots = this.store.stateSince(queryInteger(query, "since", 0), device.member).map(({ deleted, ...slot }) => ({
      ...slot,
      ...(deleted ? { deleted: true } : {}),
    }));
    return json({ rev: this.store.stateRev(device.member), slots });
  }

  // --- blobs ------------------------------------------------------------------------------------------------------

  private putBlob({ device, param, body, now }: Call): Response {
    if (!isUuid(param)) throw new ApiError("bad_request", "blobId must be a lowercase UUID");
    if (body.byteLength === 0) throw new ApiError("bad_request", "the blob is empty");
    const sender = this.store.blobSender(param);
    if (sender !== undefined && sender !== device.member) throw new ApiError("conflict", "this id is already in use");
    if (sender === undefined) this.store.atomically(() => this.store.addBlob(param, device.member, body, now));
    return noContent();
  }

  private getBlob({ param }: Call): Response {
    const data = this.store.blob(param);
    if (!data) throw new ApiError("not_found", "there is no such blob");
    return binary(data);
  }

  // --- live channel -----------------------------------------------------------------------------------------------

  private session(param: string): string {
    if (!SESSION.test(param)) throw new ApiError("bad_request", "session may have up to 64 letters, digits, - and _");
    return param;
  }

  private postLive({ device, param, body, now }: Call): Response {
    const session = this.session(param);
    this.seen(device, now);
    const input = parseObject(body);
    const item = {
      sender: device.member,
      n: integer(input, "n", 0),
      epoch: this.epoch(input),
      box: box(input, LIMITS.liveBoxBytes),
      at: now,
    };
    if (this.live.post(session, device.id, item)) this.polls.wake("live");
    return noContent();
  }

  private getLive({ device, param, query, signal, now }: Call): Promise<Response> {
    const session = this.session(param);
    this.seen(device, now);
    const cursor = queryInteger(query, "after", 0);
    const answer = (last: boolean): Response | undefined => {
      this.refuseIfRevoked(device);
      const page = this.live.read(session, device.member, cursor);
      if (page.items.length === 0 && !last) return undefined;
      return json({ ...page, now: Date.now() });
    };
    return this.polls.run({ deviceId: device.id, kind: "live", waitMs: this.waitMs(query), signal, answer });
  }

  // --- location ---------------------------------------------------------------------------------------------------

  /** Always the same answer: nobody can tell from it whether the other person shares a location or was asked just now. */
  private requestLocation({ device, now }: Call): Response {
    this.pushes.requestLocation(otherMember(device.member), now);
    return json({}, 202);
  }

  // --- alarm ------------------------------------------------------------------------------------------------------

  /** One alarm serves everything that has a time. Called in the same turn as the write that needs it. */
  private wakeAt(time: number): void {
    if (this.alarmAt !== null && this.alarmAt <= time) return;
    this.alarmAt = time;
    void this.ctx.storage.setAlarm(time);
  }

  override async alarm(): Promise<void> {
    this.alarmAt = null;
    if (this.status !== "active") return;
    const now = Date.now();
    this.pushes.runDue(now);
    if (this.store.couple().housekeeping_at <= now) this.store.atomically(() => this.store.cleanUp(now));
    this.wakeAt(this.store.nextDeadline());
  }
}
