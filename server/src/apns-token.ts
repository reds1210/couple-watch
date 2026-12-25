import { DurableObject } from "cloudflare:workers";
import { createProviderToken, type ApnsKey } from "./apns";
import { apnsKey, type Env } from "./env";

/** Apple wants a new provider token after at most 60 minutes, but refuses more than one every 20 minutes. */
const LIFETIME_MS = 45 * 60 * 1000;

export type ProviderToken = { token: string; refreshAt: number };

/**
 * The one place that signs provider tokens. All couples use the same instance (`ApnsTokenCache.shared`), otherwise each
 * of them would present its own token and Apple would answer `TooManyProviderTokenUpdates`.
 */
export class ApnsTokenCache extends DurableObject<Env> {
  private signing: Promise<ProviderToken> | undefined;

  static shared(env: Env): DurableObjectStub<ApnsTokenCache> {
    return env.APNS_TOKEN.get(env.APNS_TOKEN.idFromName("shared"));
  }

  /** Returns the current token, or null when the server has no key. */
  async current(): Promise<ProviderToken | null> {
    const key = apnsKey(this.env);
    if (!key) return null;
    const owner = `${key.teamId}/${key.keyId}`;
    // Stored, because an idle object loses its memory after seconds and would sign a new token far too soon.
    const saved = this.ctx.storage.kv.get<ProviderToken & { owner: string }>("token");
    if (saved && saved.owner === owner && Date.now() < saved.refreshAt) return { token: saved.token, refreshAt: saved.refreshAt };
    // Requests that arrive while one is being signed share it.
    this.signing ??= this.sign(key, owner).finally(() => (this.signing = undefined));
    return this.signing;
  }

  private async sign(key: ApnsKey, owner: string): Promise<ProviderToken> {
    const now = Date.now();
    const fresh = { token: await createProviderToken(key, now), refreshAt: now + LIFETIME_MS };
    this.ctx.storage.kv.put("token", { ...fresh, owner });
    return fresh;
  }
}
