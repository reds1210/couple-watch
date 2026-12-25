/** Names and numbers from docs/protocol.md, in one place. */

export const PROTOCOL_VERSION = 1;

export const MEMBERS = ["a", "b"] as const;
export type Member = (typeof MEMBERS)[number];

export const DEVICE_KINDS = ["phone", "watch"] as const;
export type DeviceKind = (typeof DEVICE_KINDS)[number];

export const NOTIFY_KINDS = ["touch", "message", "urgent", "silent"] as const;
export type Notify = (typeof NOTIFY_KINDS)[number];

export const SLOTS = ["profile", "settings", "health", "trend", "location", "mood", "cycle", "shared"] as const;
export type Slot = (typeof SLOTS)[number];

/** Slots a person can stop sharing. Their content has to be worked out from the latest `settings`. */
export const GUARDED_SLOTS: readonly Slot[] = ["health", "trend", "location", "cycle"];

export type InviteStatus = "open" | "claimed" | "confirmed" | "cancelled" | "expired";

export function otherMember(member: Member): Member {
  return member === "a" ? "b" : "a";
}

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const DAY = 24 * 60 * MINUTE;
const KB = 1024;

export const LIMITS = {
  inviteMs: 15 * MINUTE,
  /** An invite claimed in its last minutes still leaves the inviter this long to confirm. */
  confirmMs: 5 * MINUTE,

  longPollMs: 25 * SECOND,
  /** Pause between two pieces of `/healthz?stream=1`. */
  streamGapMs: 5 * SECOND,
  pageSize: 50,
  maxPageSize: 100,

  /** Size of a box after decoding base64url. */
  boxBytes: 64 * KB,
  liveBoxBytes: 4 * KB,
  blobBytes: 512 * KB,
  blobTotalBytes: 200 * KB * KB,

  events: 5000,
  retentionMs: 180 * DAY,
  housekeepingMs: DAY,

  /** How far ahead the end of somebody's quiet hours may be. */
  laterMs: DAY,

  liveItems: 60,
  liveIdleMs: 2 * MINUTE,
  liveSessions: 16,

  writesPerMinute: 60,
  livePerSecond: 5,

  locationGapMs: 45 * SECOND,
  widgetsGapMs: 15 * MINUTE,

  /** Touch path, step 1: how long a listening watch gets to confirm. */
  watchConfirmMs: 2500,
  /** Touch path, step 3: how long the phone push gets before the watch is pushed too. */
  phoneReceiptMs: 5000,
  /** A watch between two polls (its answer is on the way, the next request not here yet) still counts as listening. */
  pollGapMs: 2500,

  /** The furthest a client clock may run ahead before a state's `at` is pulled back. */
  clockAheadMs: MINUTE,
  /** How much older than this a stored "last seen" must be before it is written again. */
  lastSeenMs: MINUTE,
} as const;
