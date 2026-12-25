import { generateKeyPairSync } from "node:crypto";
import { cloudflareTest } from "@cloudflare/vitest-plugin";
import { defineConfig } from "vitest/config";

// A new key for every run, so that no private key has to be in the repository.
const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });

export default defineConfig({
  plugins: [
    cloudflareTest({
      wrangler: { configPath: "./wrangler.jsonc" },
      miniflare: {
        bindings: {
          SIGNUP_CODE: "test-signup-code",
          ADMIN_CODE: "test-admin-code",
          APNS_KEY_P8: privateKey.export({ type: "pkcs8", format: "pem" }),
          APNS_KEY_ID: "TESTKEY001",
          APNS_TEAM_ID: "TESTTEAM01",
          APNS_BUNDLE_ID: "com.example.couple",
          TEST_APNS_PUBLIC_KEY: JSON.stringify(publicKey.export({ format: "jwk" })),
        },
      },
    }),
  ],
  test: {
    // Some tests wait for the real 2.5 s and 5 s of the touch path.
    testTimeout: 20_000,
  },
});
