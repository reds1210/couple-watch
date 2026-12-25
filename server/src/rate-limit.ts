/**
 * Token buckets: a device may use its whole allowance at once and earns it back evenly, so somebody who catches up
 * after being offline waits seconds, not a full minute. Kept in memory; losing it only forgives past requests.
 */
export class RateLimiter {
  private readonly buckets = new Map<string, { tokens: number; at: number }>();

  /** Uses up one request. Returns 0 if it was allowed, otherwise how many seconds to wait. */
  take(key: string, allowance: number, perMs: number, now: number): number {
    const bucket = this.buckets.get(key) ?? { tokens: allowance, at: now };
    this.buckets.set(key, bucket);
    const earned = (Math.max(now - bucket.at, 0) * allowance) / perMs;
    bucket.tokens = Math.min(bucket.tokens + earned, allowance);
    bucket.at = now;
    if (bucket.tokens < 1) return Math.max(Math.ceil(((1 - bucket.tokens) * perMs) / allowance / 1000), 1);
    bucket.tokens -= 1;
    return 0;
  }
}
