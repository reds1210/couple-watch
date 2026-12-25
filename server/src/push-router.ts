/** Decides who gets which push, and when (docs/protocol.md, section 6). */

import {
  LOCATION_PAYLOAD,
  WIDGETS_PAYLOAD,
  eventPayload,
  sendPush,
  type PushKind,
  type PushResult,
  type PushedEvent,
} from "./apns";
import { ApnsTokenCache, type ProviderToken } from "./apns-token";
import type { Env } from "./env";
import { log } from "./http";
import type { LongPolls } from "./long-poll";
import { LIMITS, otherMember, type DeviceKind, type Member } from "./protocol";
import { TOKEN_COLUMNS, type DeviceRow, type Store, type StoredEvent } from "./store";

/**
 * The way a touch or message takes, set with the variable `TOUCH_ROUTE` because measurements on real watches may prove
 * the default wrong:
 * - `poll-then-phone-then-watch`: a listening watch gets 2.5 s to confirm, then the phone is pushed, and after another
 *   5 s without a receipt the watch as well
 * - `phone-only`, `watch-only`, `both`: push these at once and nothing else
 */
export const TOUCH_ROUTES = ["poll-then-phone-then-watch", "phone-only", "watch-only", "both"] as const;
export type TouchRoute = (typeof TOUCH_ROUTES)[number];

export function parseTouchRoute(value: string | undefined): TouchRoute {
  const route = TOUCH_ROUTES.find((known) => known === value);
  if (value && !route) log("unknown TOUCH_ROUTE, using the default");
  return route ?? TOUCH_ROUTES[0];
}

type AlertEvent = StoredEvent & Pick<PushedEvent, "notify">;

function wantsAlert(event: StoredEvent): event is AlertEvent {
  return event.notify !== "silent";
}

export class PushRouter {
  route: TouchRoute;
  private providerToken: ProviderToken | undefined;

  constructor(
    private readonly env: Env,
    private readonly store: Store,
    private readonly polls: LongPolls,
    /** Makes sure the alarm goes off at this time or earlier. */
    private readonly wakeAt: (time: number) => void,
    private readonly inBackground: (work: Promise<unknown>) => void,
  ) {
    this.route = parseTouchRoute(env.TOUCH_ROUTE);
  }

  /**
   * Call in the same turn that stores the event. Later steps are written to the database together with it and carried out
   * by the object's alarm, so they happen even if the object is evicted or restarted in between.
   */
  eventStored(event: StoredEvent, now: number): void {
    this.refreshWidgets(otherMember(event.sender), now);
    if (event.later_at !== null) this.wakeAt(event.later_at);
    else this.notify(event, now);
  }

  /** Sends an event the configured way. One with a `later_at` speaks for everything that waited together with it. */
  private notify(event: StoredEvent, now: number): void {
    if (!wantsAlert(event)) return;
    // Urgent events never wait for anything, whatever the route.
    const route = event.notify === "urgent" ? "both" : this.route;
    if (route === "poll-then-phone-then-watch") {
      const watch = this.device(otherMember(event.sender), "watch");
      if (watch && this.polls.isListening(watch.id, "events", now)) this.plan(event.seq, "phone", now + LIMITS.watchConfirmMs);
      else this.pushPhoneThenWatch(event, now);
      return;
    }
    if (route !== "watch-only") this.pushAlert(event, "phone");
    if (route !== "phone-only") this.pushAlert(event, "watch");
  }

  /** Steps 2 and 3 of the touch path. */
  private pushPhoneThenWatch(event: AlertEvent, now: number): void {
    const recipient = otherMember(event.sender);
    this.store.dropFallback(event.seq);
    if (!this.device(recipient, "phone")?.alert_token) {
      this.pushAlert(event, "watch");
      return;
    }
    if (this.device(recipient, "watch")?.alert_token) this.plan(event.seq, "watch", now + LIMITS.phoneReceiptMs);
    this.pushAlert(event, "phone", () => {
      // Apple does not know this phone any more, so there is no receipt to wait for.
      if (this.store.fallback(event.seq)) this.pushWatchNow(event);
    });
  }

  private pushWatchNow(event: AlertEvent): void {
    this.store.dropFallback(event.seq);
    this.pushAlert(event, "watch");
  }

  private plan(seq: number, target: DeviceKind, at: number): void {
    this.store.planFallback(seq, target, at);
    this.wakeAt(at);
  }

  /** Something this person's widgets may show has changed. */
  refreshWidgets(recipient: Member, now: number): void {
    for (const device of this.store.devicesOf(recipient)) {
      if (!device.widgets_token || device.widgets_due_at !== null) continue;
      const next = device.widgets_pushed_at === null ? now : device.widgets_pushed_at + LIMITS.widgetsGapMs;
      if (next <= now) {
        this.pushWidgets(device, now);
      } else {
        this.store.setWidgetsDue(device.id, next);
        this.wakeAt(next);
      }
    }
  }

  /** Asks the phone for its location. The caller must answer the same whether or not this did anything. */
  requestLocation(recipient: Member, now: number): void {
    const phone = this.device(recipient, "phone");
    if (!phone?.location_token) return;
    if (phone.location_pushed_at !== null && now - phone.location_pushed_at < LIMITS.locationGapMs) return;
    this.store.setLocationPushed(phone.id, now);
    this.inBackground(this.push(phone, "location", LOCATION_PAYLOAD));
  }

  /** Carries out what is due; called by the alarm. */
  runDue(now: number): void {
    // Somebody's quiet hours are over: one notification for all that is still unread, in the name of the newest.
    for (const sender of this.store.takeLateSenders(now)) {
      const { newest } = this.store.lateEvents(sender, now);
      const event = newest === null ? undefined : this.store.eventBySeq(newest);
      if (event) this.notify(event, now);
    }
    for (const { seq, target } of this.store.fallbacksDue(now)) {
      const event = this.store.eventBySeq(seq);
      // More quiet hours may have ended since then, and their notification includes this one.
      const replaced = event?.later_at != null && this.store.lateEvents(event.sender, now).newest !== seq;
      if (!event || !wantsAlert(event) || replaced) this.store.dropFallback(seq);
      else if (target === "phone") this.pushPhoneThenWatch(event, now);
      else this.pushWatchNow(event);
    }
    for (const device of this.store.devicesWithWidgetsDue(now)) this.pushWidgets(device, now);
  }

  private device(member: Member, kind: DeviceKind): DeviceRow | undefined {
    return this.store.devicesOf(member).find((device) => device.kind === kind);
  }

  private pushAlert(event: AlertEvent, target: DeviceKind, onGone?: () => void): void {
    const device = this.device(otherMember(event.sender), target);
    if (!device?.alert_token) return;
    const count = event.later_at === null ? undefined : this.store.lateEvents(event.sender, Date.now()).count;
    const push = this.push(device, "alert", eventPayload({ ...event, count }), event.id);
    this.inBackground(push.then((outcome) => (outcome === "gone" ? onGone?.() : undefined)));
  }

  private pushWidgets(device: DeviceRow, now: number): void {
    this.store.setWidgetsPushed(device.id, now);
    if (device.widgets_token) this.inBackground(this.push(device, "widgets", WIDGETS_PAYLOAD));
  }

  /** Never throws: a push that cannot be sent is only logged, without saying for whom or what it was. */
  private async push(device: DeviceRow, kind: PushKind, payload: string, collapseId?: string): Promise<PushResult["outcome"]> {
    const about = { kind, target: device.kind };
    const deviceToken = device[TOKEN_COLUMNS[kind]];
    if (!deviceToken || !device.environment) return "failed";
    try {
      const bundleId = this.env.APNS_BUNDLE_ID;
      const providerToken = await this.currentProviderToken();
      if (!bundleId || !providerToken) {
        log("push skipped: APNs is not configured", about);
        return "failed";
      }
      const { outcome, status, reason } = await sendPush(
        { kind, target: device.kind, environment: device.environment, deviceToken, payload, collapseId },
        { bundleId, providerToken },
      );
      log("push", { ...about, outcome, status, reason });
      if (this.store.status !== "active") return "failed"; // Unpaired while Apple was answering: nothing left to update.
      if (outcome === "gone") this.store.forgetPushToken(device.id, kind, deviceToken);
      return outcome;
    } catch (error) {
      log("push failed", { ...about, name: error instanceof Error ? error.name : "unknown" });
      return "failed";
    }
  }

  private async currentProviderToken(): Promise<string | undefined> {
    if (!this.providerToken || Date.now() >= this.providerToken.refreshAt) {
      this.providerToken = (await ApnsTokenCache.shared(this.env).current()) ?? undefined;
    }
    return this.providerToken?.token;
  }
}
