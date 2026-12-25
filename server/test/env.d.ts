import type { Env } from "../src/env";
import type worker from "../src/index";

declare global {
  namespace Cloudflare {
    interface Env extends TestEnv {}
    interface GlobalProps {
      mainModule: { default: typeof worker };
    }
  }
}

interface TestEnv extends Env {
  /** JWK of the key pair that vitest.config.ts makes up for each run. */
  TEST_APNS_PUBLIC_KEY: string;
}
