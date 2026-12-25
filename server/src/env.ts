import type { ApnsKey } from "./apns";
import type { ApnsTokenCache } from "./apns-token";
import type { Couple } from "./couple";

export interface Env {
  COUPLE: DurableObjectNamespace<Couple>;
  APNS_TOKEN: DurableObjectNamespace<ApnsTokenCache>;

  /** How touches reach the other person; see push-router.ts. */
  TOUCH_ROUTE?: string;

  // Secrets. Without SIGNUP_CODE nobody can create a couple, without ADMIN_CODE the admin endpoint stays closed,
  // and without the APNS_* values pushes are skipped.
  SIGNUP_CODE?: string;
  ADMIN_CODE?: string;
  APNS_KEY_P8?: string;
  APNS_KEY_ID?: string;
  APNS_TEAM_ID?: string;
  APNS_BUNDLE_ID?: string;
}

export function apnsKey(env: Env): ApnsKey | undefined {
  const { APNS_KEY_P8: p8, APNS_KEY_ID: keyId, APNS_TEAM_ID: teamId } = env;
  return p8 && keyId && teamId ? { p8, keyId, teamId } : undefined;
}
