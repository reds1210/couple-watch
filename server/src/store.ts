/** Everything a couple keeps, in the SQLite database of its Durable Object. All methods are synchronous. */

import { LIMITS, type DeviceKind, type InviteStatus, type Member, type Notify, type Slot } from "./protocol";

/**
 * Applied in order; the number already applied is remembered under the key `schema`. Only ever append.
 * No text may end with a comment: the runtime refuses it because it finds no statement after the last semicolon.
 */
const MIGRATIONS = [
  `
  CREATE TABLE couple (
    one INTEGER PRIMARY KEY CHECK (one = 1),
    couple_id TEXT NOT NULL,
    epoch INTEGER NOT NULL,
    seq INTEGER NOT NULL,            -- last number given to an event or a receipt
    event_count INTEGER NOT NULL,    -- events ever stored
    state_rev INTEGER NOT NULL,
    blob_bytes INTEGER NOT NULL,
    housekeeping_at INTEGER NOT NULL
  );
  CREATE TABLE members (
    member TEXT PRIMARY KEY,
    recovery_hash BLOB NOT NULL
  ) WITHOUT ROWID;
  CREATE TABLE devices (
    id TEXT PRIMARY KEY,
    member TEXT NOT NULL,
    kind TEXT NOT NULL,
    secret_hash BLOB NOT NULL,
    invite_id TEXT,                  -- set until the inviter confirms this device
    last_seen_at INTEGER NOT NULL,
    environment TEXT,
    alert_token TEXT,
    widgets_token TEXT,
    location_token TEXT,
    live_start_token TEXT,
    widgets_pushed_at INTEGER,
    widgets_due_at INTEGER,
    location_pushed_at INTEGER
  ) WITHOUT ROWID;
  CREATE TABLE invites (
    id TEXT PRIMARY KEY,
    inviter TEXT NOT NULL,
    seat TEXT NOT NULL,              -- the member the claimant becomes
    replaces INTEGER NOT NULL,
    status TEXT NOT NULL,            -- open, claimed, confirmed or cancelled; "expired" follows from expires_at
    expires_at INTEGER NOT NULL,
    sealed TEXT,
    recovery_hash BLOB,
    claim_hash BLOB,                 -- recognises the same claim when it is sent again
    device_id TEXT
  ) WITHOUT ROWID;
  CREATE TABLE events (
    seq INTEGER PRIMARY KEY,
    number INTEGER NOT NULL,         -- counts events only, to keep the newest 5000 without counting rows
    id TEXT NOT NULL UNIQUE,
    sender TEXT NOT NULL,
    epoch INTEGER NOT NULL,
    notify TEXT NOT NULL,
    at INTEGER NOT NULL,
    receipt_seq INTEGER,             -- the receipt lives in the row, so there can only ever be one
    receipt_device TEXT,
    receipt_at INTEGER,
    box TEXT NOT NULL
  );
  CREATE INDEX events_unreceived ON events (sender, seq) WHERE receipt_seq IS NULL;
  CREATE UNIQUE INDEX events_receipt ON events (receipt_seq) WHERE receipt_seq IS NOT NULL;
  CREATE TABLE fallbacks (           -- the next push of a touch nobody has confirmed yet
    seq INTEGER PRIMARY KEY,
    target TEXT NOT NULL,
    run_at INTEGER NOT NULL
  );
  CREATE TABLE state (
    owner TEXT NOT NULL,             -- a, b, or "both" for the shared slot
    slot TEXT NOT NULL,
    sender TEXT NOT NULL,
    rev INTEGER NOT NULL,
    epoch INTEGER NOT NULL,
    at INTEGER NOT NULL,
    deleted INTEGER NOT NULL,
    box TEXT NOT NULL,
    PRIMARY KEY (owner, slot)
  ) WITHOUT ROWID;
  CREATE TABLE blobs (
    number INTEGER PRIMARY KEY,
    id TEXT NOT NULL UNIQUE,
    sender TEXT NOT NULL,
    size INTEGER NOT NULL,
    at INTEGER NOT NULL,
    data BLOB NOT NULL               -- at most 512 KB, far below the 8 MB a row may hold, so no chunks
  );
  `,
  `
  -- The end of the recipient's quiet hours. There is no notification before that.
  ALTER TABLE events ADD COLUMN later_at INTEGER;
  CREATE INDEX events_late ON events (later_at) WHERE later_at IS NOT NULL AND receipt_seq IS NULL;
  -- Every later_at up to here has had its turn.
  ALTER TABLE couple ADD COLUMN late_until INTEGER NOT NULL DEFAULT 0;
  `,
];

export type CoupleRow = {
  couple_id: string;
  epoch: number;
  seq: number;
  housekeeping_at: number;
};

export type DeviceRow = {
  id: string;
  member: Member;
  kind: DeviceKind;
  secret_hash: ArrayBuffer;
  invite_id: string | null;
  last_seen_at: number;
  environment: "sandbox" | "production" | null;
  alert_token: string | null;
  widgets_token: string | null;
  location_token: string | null;
  live_start_token: string | null;
  widgets_pushed_at: number | null;
  widgets_due_at: number | null;
  location_pushed_at: number | null;
};

export const TOKEN_COLUMNS = {
  alert: "alert_token",
  widgets: "widgets_token",
  location: "location_token",
  liveStart: "live_start_token",
} as const;
export type TokenName = keyof typeof TOKEN_COLUMNS;

export type InviteRow = {
  id: string;
  inviter: Member;
  seat: Member;
  replaces: number;
  status: InviteStatus;
  expires_at: number;
  sealed: string | null;
  recovery_hash: ArrayBuffer | null;
  claim_hash: ArrayBuffer | null;
  device_id: string | null;
};

export type EventRow = {
  seq: number;
  id: string;
  sender: Member;
  epoch: number;
  notify: Notify;
  at: number;
  box: string;
};

/** What only the server needs to know about an event. */
export type StoredEvent = EventRow & { later_at: number | null };

type ReceiptRow = { seq: number; eventId: string; device: DeviceKind; at: number };

export type Item = ({ kind: "event" } & EventRow) | ({ kind: "receipt" } & ReceiptRow);

export type FallbackRow = { seq: number; target: DeviceKind; run_at: number };

export type StateRow = {
  sender: Member;
  slot: Slot;
  rev: number;
  epoch: number;
  at: number;
  deleted: number;
  box: string;
};

export type StoreStatus = "empty" | "active" | "unpaired";

export class Store {
  private readonly sql: SqlStorage;

  constructor(private readonly storage: DurableObjectStorage) {
    this.sql = storage.sql;
    const version = storage.kv.get<number>("schema");
    // A couple that was never created must not cost any storage: anyone can make up a coupleId.
    if (version !== undefined) this.migrate(version);
  }

  get status(): StoreStatus {
    if (this.storage.kv.get("unpairedAt") !== undefined) return "unpaired";
    return this.storage.kv.get("schema") === undefined ? "empty" : "active";
  }

  private migrate(from: number): void {
    if (from >= MIGRATIONS.length) return;
    this.storage.transactionSync(() => {
      for (const migration of MIGRATIONS.slice(from)) this.sql.exec(migration);
      this.storage.kv.put("schema", MIGRATIONS.length);
    });
  }

  /** Runs several writes as one: either all of them happen or none. */
  atomically<T>(change: () => T): T {
    return this.storage.transactionSync(change);
  }

  private all<T extends Record<string, SqlStorageValue>>(query: string, ...values: SqlStorageValue[]): T[] {
    return this.sql.exec<T>(query, ...values).toArray();
  }

  private first<T extends Record<string, SqlStorageValue>>(query: string, ...values: SqlStorageValue[]): T | undefined {
    return this.all<T>(query, ...values)[0];
  }

  // --- the couple -----------------------------------------------------------------------------------------------

  createCouple(coupleId: string, recoveryHash: Uint8Array<ArrayBuffer>, device: NewDevice, now: number): void {
    this.atomically(() => {
      this.migrate(0);
      this.sql.exec(
        "INSERT INTO couple (one, couple_id, epoch, seq, event_count, state_rev, blob_bytes, housekeeping_at) VALUES (1, ?, 1, 0, 0, 0, 0, ?)",
        coupleId,
        now + LIMITS.housekeepingMs,
      );
      this.setMember("a", recoveryHash);
      this.addDevice(device);
    });
  }

  couple(): CoupleRow {
    return this.sql.exec<CoupleRow>("SELECT couple_id, epoch, seq, housekeeping_at FROM couple").one();
  }

  nextEpoch(): number {
    return this.sql.exec<{ epoch: number }>("UPDATE couple SET epoch = epoch + 1 RETURNING epoch").one().epoch;
  }

  /** Deletes everything, then leaves a mark so that both people learn about it (410) instead of seeing a bad token. */
  unpair(now: number): Promise<void> {
    // No await in between: the deletion and the mark become durable together.
    const deleted = this.storage.deleteAll();
    this.storage.kv.put("unpairedAt", now);
    return deleted;
  }

  // --- members and devices ----------------------------------------------------------------------------------------

  setMember(member: Member, recoveryHash: Uint8Array<ArrayBuffer> | ArrayBuffer): void {
    this.sql.exec("INSERT OR REPLACE INTO members (member, recovery_hash) VALUES (?, ?)", member, recoveryHash);
  }

  recoveryHash(member: Member): ArrayBuffer | undefined {
    return this.first<{ recovery_hash: ArrayBuffer }>("SELECT recovery_hash FROM members WHERE member = ?", member)?.recovery_hash;
  }

  isPaired(): boolean {
    return this.recoveryHash("b") !== undefined;
  }

  device(id: string): DeviceRow | undefined {
    return this.first<DeviceRow>("SELECT * FROM devices WHERE id = ?", id);
  }

  /** The confirmed devices of one person: at most one phone and one watch. */
  devicesOf(member: Member): DeviceRow[] {
    return this.all<DeviceRow>("SELECT * FROM devices WHERE member = ? AND invite_id IS NULL ORDER BY kind", member);
  }

  addDevice(device: NewDevice): void {
    this.sql.exec(
      "INSERT INTO devices (id, member, kind, secret_hash, invite_id, last_seen_at) VALUES (?, ?, ?, ?, ?, ?)",
      device.id,
      device.member,
      device.kind,
      device.secretHash,
      device.inviteId ?? null,
      device.now,
    );
  }

  /** Revokes the confirmed devices of one person, or only the one of the given kind. */
  removeDevices(member: Member, kind?: DeviceKind): void {
    for (const device of this.devicesOf(member)) {
      if (kind === undefined || device.kind === kind) this.sql.exec("DELETE FROM devices WHERE id = ?", device.id);
    }
  }

  setDeviceSecret(id: string, secretHash: Uint8Array<ArrayBuffer>): void {
    this.sql.exec("UPDATE devices SET secret_hash = ? WHERE id = ?", secretHash, id);
  }

  setLastSeen(id: string, now: number): void {
    this.sql.exec("UPDATE devices SET last_seen_at = ? WHERE id = ?", now, id);
  }

  setPushToken(id: string, name: TokenName, token: string | null): void {
    this.sql.exec(`UPDATE devices SET ${TOKEN_COLUMNS[name]} = ? WHERE id = ?`, token, id);
  }

  setPushEnvironment(id: string, environment: "sandbox" | "production"): void {
    this.sql.exec("UPDATE devices SET environment = ? WHERE id = ?", environment, id);
  }

  /** Forgets a token Apple refused, unless the device has registered a new one in the meantime. */
  forgetPushToken(id: string, name: TokenName, token: string): void {
    const column = TOKEN_COLUMNS[name];
    this.sql.exec(`UPDATE devices SET ${column} = NULL WHERE id = ? AND ${column} = ?`, id, token);
  }

  setWidgetsPushed(id: string, now: number): void {
    this.sql.exec("UPDATE devices SET widgets_pushed_at = ?, widgets_due_at = NULL WHERE id = ?", now, id);
  }

  setWidgetsDue(id: string, at: number): void {
    this.sql.exec("UPDATE devices SET widgets_due_at = ? WHERE id = ?", at, id);
  }

  devicesWithWidgetsDue(now: number): DeviceRow[] {
    return this.all<DeviceRow>("SELECT * FROM devices WHERE widgets_due_at <= ?", now);
  }

  setLocationPushed(id: string, now: number): void {
    this.sql.exec("UPDATE devices SET location_pushed_at = ? WHERE id = ?", now, id);
  }

  // --- invites ----------------------------------------------------------------------------------------------------

  invite(id: string, now: number): InviteRow | undefined {
    const row = this.first<InviteRow>("SELECT * FROM invites WHERE id = ?", id);
    if (row && now >= row.expires_at && (row.status === "open" || row.status === "claimed")) row.status = "expired";
    return row;
  }

  addInvite(invite: { id: string; inviter: Member; seat: Member; replaces: boolean; expiresAt: number }): void {
    this.sql.exec(
      "INSERT INTO invites (id, inviter, seat, replaces, status, expires_at) VALUES (?, ?, ?, ?, 'open', ?)",
      invite.id,
      invite.inviter,
      invite.seat,
      invite.replaces ? 1 : 0,
      invite.expiresAt,
    );
  }

  claimInvite(
    id: string,
    claim: { sealed: string; recoveryHash: Uint8Array<ArrayBuffer>; claimHash: Uint8Array<ArrayBuffer>; deviceId: string; expiresAt: number },
  ): void {
    this.sql.exec(
      "UPDATE invites SET status = 'claimed', sealed = ?, recovery_hash = ?, claim_hash = ?, device_id = ?, expires_at = ? WHERE id = ?",
      claim.sealed,
      claim.recoveryHash,
      claim.claimHash,
      claim.deviceId,
      claim.expiresAt,
      id,
    );
  }

  /** Ends an invite. The sealed key has done its job by then and is deleted. */
  closeInvite(id: string, status: "confirmed" | "cancelled"): void {
    this.sql.exec("UPDATE invites SET status = ?, sealed = NULL, recovery_hash = NULL WHERE id = ?", status, id);
  }

  cancelPendingInvites(): void {
    this.sql.exec("UPDATE invites SET status = 'cancelled', sealed = NULL, recovery_hash = NULL WHERE status IN ('open', 'claimed')");
  }

  confirmDevice(id: string): void {
    this.sql.exec("UPDATE devices SET invite_id = NULL WHERE id = ?", id);
  }

  // --- events and receipts ----------------------------------------------------------------------------------------

  eventById(id: string): { seq: number; sender: Member } | undefined {
    return this.first("SELECT seq, sender FROM events WHERE id = ?", id);
  }

  eventBySeq(seq: number): StoredEvent | undefined {
    return this.first<StoredEvent>("SELECT seq, id, sender, epoch, notify, at, later_at, box FROM events WHERE seq = ?", seq);
  }

  addEvent(event: Omit<StoredEvent, "seq">): StoredEvent {
    const { seq, event_count } = this.sql
      .exec<{ seq: number; event_count: number }>("UPDATE couple SET seq = seq + 1, event_count = event_count + 1 RETURNING seq, event_count")
      .one();
    this.sql.exec(
      "INSERT INTO events (seq, number, id, sender, epoch, notify, at, later_at, box) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
      seq,
      event_count,
      event.id,
      event.sender,
      event.epoch,
      event.notify,
      event.at,
      event.later_at,
      event.box,
    );
    for (;;) {
      const oldest = this.first<{ seq: number; number: number }>("SELECT seq, number FROM events ORDER BY seq LIMIT 1");
      if (!oldest || oldest.number > event_count - LIMITS.events) break;
      this.sql.exec("DELETE FROM events WHERE seq = ?", oldest.seq);
    }
    return { seq, ...event };
  }

  /** Events and receipts share one numbering, so a device that knows the last number it has misses nothing. */
  itemsAfter(after: number, limit: number): Item[] {
    const events = this.all<EventRow>(
      "SELECT seq, id, sender, epoch, notify, at, box FROM events WHERE seq > ? ORDER BY seq LIMIT ?",
      after,
      limit,
    ).map((row): Item => ({ kind: "event", ...row }));
    const receipts = this.all<ReceiptRow>(
      `SELECT receipt_seq AS seq, id AS eventId, receipt_device AS device, receipt_at AS at
       FROM events WHERE receipt_seq > ? ORDER BY receipt_seq LIMIT ?`,
      after,
      limit,
    ).map((row): Item => ({ kind: "receipt", ...row }));
    return [...events, ...receipts].sort((x, y) => x.seq - y.seq).slice(0, limit);
  }

  /** Events from `sender` numbered up to `upTo` that nobody has reported as received. */
  unreceivedUpTo(sender: Member, upTo: number): number[] {
    return this.all<{ seq: number }>(
      "SELECT seq FROM events WHERE sender = ? AND receipt_seq IS NULL AND seq <= ? ORDER BY seq",
      sender,
      upTo,
    ).map((row) => row.seq);
  }

  unreceivedByIds(sender: Member, ids: string[]): number[] {
    const seqs: number[] = [];
    for (const id of new Set(ids)) {
      const row = this.first<{ seq: number }>("SELECT seq FROM events WHERE id = ? AND sender = ? AND receipt_seq IS NULL", id, sender);
      if (row) seqs.push(row.seq);
    }
    return seqs.sort((x, y) => x - y);
  }

  /** Adds one receipt per event and calls off the pushes that were still planned for it. */
  addReceipts(seqs: number[], device: DeviceKind, now: number): void {
    if (seqs.length === 0) return;
    const last = this.sql.exec<{ seq: number }>("UPDATE couple SET seq = seq + ? RETURNING seq", seqs.length).one().seq;
    seqs.forEach((seq, index) => {
      this.sql.exec(
        "UPDATE events SET receipt_seq = ?, receipt_device = ?, receipt_at = ? WHERE seq = ?",
        last - seqs.length + index + 1,
        device,
        now,
        seq,
      );
      this.dropFallback(seq);
    });
  }

  // --- pushes still to be sent for unconfirmed touches ------------------------------------------------------------

  /** Who sent something whose time (`later_at`) has come since the last call and that still has no receipt. */
  takeLateSenders(now: number): Member[] {
    const senders = this.all<{ sender: Member }>(
      `SELECT DISTINCT sender FROM events
       WHERE receipt_seq IS NULL AND later_at > (SELECT late_until FROM couple) AND later_at <= ?`,
      now,
    ).map((row) => row.sender);
    if (senders.length > 0) this.sql.exec("UPDATE couple SET late_until = ?", now);
    return senders;
  }

  /** Everything `sender` sent during quiet hours that are over by now and that still has no receipt. */
  lateEvents(sender: Member, now: number): { newest: number | null; count: number } {
    return this.sql
      .exec<{ newest: number | null; count: number }>(
        "SELECT MAX(seq) AS newest, COUNT(*) AS count FROM events WHERE receipt_seq IS NULL AND later_at <= ? AND sender = ?",
        now,
        sender,
      )
      .one();
  }

  planFallback(seq: number, target: DeviceKind, runAt: number): void {
    this.sql.exec("INSERT OR REPLACE INTO fallbacks (seq, target, run_at) VALUES (?, ?, ?)", seq, target, runAt);
  }

  fallback(seq: number): FallbackRow | undefined {
    return this.first<FallbackRow>("SELECT seq, target, run_at FROM fallbacks WHERE seq = ?", seq);
  }

  dropFallback(seq: number): void {
    this.sql.exec("DELETE FROM fallbacks WHERE seq = ?", seq);
  }

  fallbacksDue(now: number): FallbackRow[] {
    return this.all<FallbackRow>("SELECT seq, target, run_at FROM fallbacks WHERE run_at <= ? ORDER BY seq", now);
  }

  // --- state ------------------------------------------------------------------------------------------------------

  stateOf(owner: Member | "both", slot: Slot): StateRow | undefined {
    return this.first<StateRow>("SELECT sender, slot, rev, epoch, at, deleted, box FROM state WHERE owner = ? AND slot = ?", owner, slot);
  }

  // The other person's settings are left out everywhere, also from the revision: otherwise it would tell that they
  // have just changed what they share.

  stateSince(rev: number, reader: Member): StateRow[] {
    return this.all<StateRow>(
      `SELECT sender, slot, rev, epoch, at, deleted, box FROM state
       WHERE rev > ? AND (slot <> 'settings' OR owner = ?) ORDER BY rev`,
      rev,
      reader,
    );
  }

  /** The revision of the newest state this person can see. */
  stateRev(reader: Member): number {
    return this.sql
      .exec<{ rev: number }>("SELECT COALESCE(MAX(rev), 0) AS rev FROM state WHERE slot <> 'settings' OR owner = ?", reader)
      .one().rev;
  }

  putState(owner: Member | "both", row: Omit<StateRow, "rev">): number {
    const rev = this.sql.exec<{ state_rev: number }>("UPDATE couple SET state_rev = state_rev + 1 RETURNING state_rev").one().state_rev;
    this.sql.exec(
      "INSERT OR REPLACE INTO state (owner, slot, sender, rev, epoch, at, deleted, box) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
      owner,
      row.slot,
      row.sender,
      rev,
      row.epoch,
      row.at,
      row.deleted,
      row.box,
    );
    return rev;
  }

  setStateTime(owner: Member | "both", slot: Slot, at: number): void {
    this.sql.exec("UPDATE state SET at = ? WHERE owner = ? AND slot = ?", at, owner, slot);
  }

  // --- blobs ------------------------------------------------------------------------------------------------------

  blobSender(id: string): Member | undefined {
    return this.first<{ sender: Member }>("SELECT sender FROM blobs WHERE id = ?", id)?.sender;
  }

  blob(id: string): ArrayBuffer | undefined {
    return this.first<{ data: ArrayBuffer }>("SELECT data FROM blobs WHERE id = ?", id)?.data;
  }

  addBlob(id: string, sender: Member, data: ArrayBuffer, now: number): void {
    this.sql.exec("INSERT INTO blobs (id, sender, size, at, data) VALUES (?, ?, ?, ?, ?)", id, sender, data.byteLength, now, data);
    let total = this.changeBlobBytes(data.byteLength);
    while (total > LIMITS.blobTotalBytes) total = this.removeOldestBlob();
  }

  private changeBlobBytes(by: number): number {
    return this.sql.exec<{ blob_bytes: number }>("UPDATE couple SET blob_bytes = blob_bytes + ? RETURNING blob_bytes", by).one().blob_bytes;
  }

  private removeOldestBlob(): number {
    const oldest = this.sql.exec<{ number: number; size: number }>("SELECT number, size FROM blobs ORDER BY number LIMIT 1").one();
    this.sql.exec("DELETE FROM blobs WHERE number = ?", oldest.number);
    return this.changeBlobBytes(-oldest.size);
  }

  // --- housekeeping -----------------------------------------------------------------------------------------------

  /** Drops what has passed its retention time, and invites (with their unconfirmed devices) a day after they ended. */
  cleanUp(now: number): void {
    const oldest = now - LIMITS.retentionMs;
    // `at` grows with `seq` and `number`, so everything before the first young row is old.
    const firstEvent = this.first<{ seq: number }>("SELECT seq FROM events WHERE at >= ? ORDER BY seq LIMIT 1", oldest);
    this.sql.exec("DELETE FROM events WHERE seq < ?", firstEvent?.seq ?? Number.MAX_SAFE_INTEGER);

    for (;;) {
      const blob = this.first<{ at: number }>("SELECT at FROM blobs ORDER BY number LIMIT 1");
      if (!blob || blob.at >= oldest) break;
      this.removeOldestBlob();
    }

    this.sql.exec("DELETE FROM invites WHERE expires_at < ?", now - LIMITS.housekeepingMs);
    this.sql.exec("DELETE FROM devices WHERE invite_id IS NOT NULL AND invite_id NOT IN (SELECT id FROM invites)");
    this.sql.exec("UPDATE couple SET housekeeping_at = ?", now + LIMITS.housekeepingMs);
  }

  /** When the alarm has to go off next. */
  nextDeadline(): number {
    return this.sql
      .exec<{ at: number }>(
        `SELECT MIN(at) AS at FROM (
           SELECT housekeeping_at AS at FROM couple
           UNION ALL SELECT MIN(run_at) FROM fallbacks
           UNION ALL SELECT MIN(later_at) FROM events
             WHERE receipt_seq IS NULL AND later_at > (SELECT late_until FROM couple)
           UNION ALL SELECT MIN(widgets_due_at) FROM devices
         )`,
      )
      .one().at;
  }
}

export interface NewDevice {
  id: string;
  member: Member;
  kind: DeviceKind;
  secretHash: Uint8Array<ArrayBuffer>;
  /** Set when the device still waits for the inviter to confirm it. */
  inviteId?: string;
  now: number;
}
