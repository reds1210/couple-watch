/** What a person can switch on and off (docs/protocol.md, section 9, `settings`). */

/** `alert` and `location` also stand for events. The server cannot hold those back, so the sender has to. */
export const SHAREABLE = [
  "hr", "rhr", "hrv", "sleep", "steps", "rings", "spo2", "resp", "temp", "noise", "light", "alert", "location", "cycle",
] as const;
export type Shareable = (typeof SHAREABLE)[number];

/** The state slots that may only contain what is shared. */
export const GUARDED_SLOTS = ["health", "trend", "location", "cycle"] as const;
export type GuardedSlot = (typeof GUARDED_SLOTS)[number];
export const isGuarded = (slot: string): slot is GuardedSlot => (GUARDED_SLOTS as readonly string[]).includes(slot);

/** What is left of a slot's content when only `share` is switched on; undefined when all of it is off. */
export function onlyShared(slot: GuardedSlot, content: any, share: readonly string[]): object | undefined {
  // The hours are part of the steps. `v` and `d` say what the numbers are, not how somebody is.
  const isOn = (name: string) => name === "v" || name === "d" || share.includes(name === "hours" ? "steps" : name);
  const pick = (from: object) => Object.fromEntries(Object.entries(from).filter(([name]) => isOn(name)));
  switch (slot) {
    case "health":
      return pick(content);
    case "trend":
      return { ...content, days: content.days.map(pick) };
    default:
      return share.includes(slot) ? content : undefined;
  }
}
