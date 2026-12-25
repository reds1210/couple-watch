#!/usr/bin/env node
// Signing assets for TestFlight through Apple's App Store Connect API. Needs Node 22 or newer and, for the
// certificate, the openssl command. No packages.
//
//   node scripts/signing/appstoreconnect.mjs certificate <new folder>
//     Run once on your own computer. Creates a private key and one distribution certificate, and writes
//     distribution.p12.base64 and password.txt for the GitHub secrets.
//
//   node scripts/signing/appstoreconnect.mjs profiles <certificate.pem> <folder>
//     Run by testflight.yml. Registers missing bundle identifiers and downloads one App Store profile for each.
//
// Environment: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (path of the .p8 file). For `profiles` also APP_BUNDLE_ID,
// and LOCATION_PUSH=false when the location push extension is left out of the build.
//
// This script never revokes a certificate. It only ever deletes profiles that it created itself.
//
// Documentation: https://developer.apple.com/documentation/appstoreconnectapi

import { execFileSync } from "node:child_process";
import { createPrivateKey, randomBytes, sign, X509Certificate } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const HOST = "https://api.appstoreconnect.apple.com";
const PROFILE_PREFIX = "Couple CI ";

/** Suffix of each bundle identifier, and the capabilities that the API can switch on for it. */
export const BUNDLES = [
  { suffix: "", capabilities: ["PUSH_NOTIFICATIONS", "APP_GROUPS", "HEALTHKIT"] },
  { suffix: ".widgets", capabilities: ["PUSH_NOTIFICATIONS", "APP_GROUPS"] },
  { suffix: ".notify", capabilities: ["APP_GROUPS"] },
  { suffix: ".location", capabilities: ["APP_GROUPS"] },
  { suffix: ".watchkitapp", capabilities: ["PUSH_NOTIFICATIONS", "APP_GROUPS", "HEALTHKIT"] },
  { suffix: ".watchkitapp.widgets", capabilities: ["PUSH_NOTIFICATIONS", "APP_GROUPS"] },
  { suffix: ".watchkitapp.notify", capabilities: ["APP_GROUPS"] },
];

export function profileName(bundleId) {
  return PROFILE_PREFIX + bundleId;
}

// MARK: API

/** A token for ten minutes. Apple accepts at most twenty. */
export function makeToken({ keyId, issuerId, privateKey, now = Date.now() }) {
  const seconds = Math.floor(now / 1000);
  const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
  const unsigned = [
    encode({ alg: "ES256", kid: keyId, typ: "JWT" }),
    encode({ iss: issuerId, iat: seconds - 30, exp: seconds + 600, aud: "appstoreconnect-v1" }),
  ].join(".");
  const signature = sign("sha256", Buffer.from(unsigned), { key: privateKey, dsaEncoding: "ieee-p1363" });
  return `${unsigned}.${signature.toString("base64url")}`;
}

function environment(name) {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

function connect() {
  const keyId = environment("ASC_KEY_ID");
  const issuerId = environment("ASC_ISSUER_ID");
  const privateKey = createPrivateKey(readFileSync(environment("ASC_KEY_PATH")));

  async function request(method, path, body) {
    const response = await fetch(new URL(path, HOST), {
      method,
      headers: {
        authorization: `Bearer ${makeToken({ keyId, issuerId, privateKey })}`,
        ...(body && { "content-type": "application/json" }),
      },
      body: body && JSON.stringify(body),
    });
    if (response.status === 204) return null;
    const text = await response.text();
    if (!response.ok) {
      let detail = text.slice(0, 300);
      try {
        detail = JSON.parse(text).errors.map((error) => `${error.code}: ${error.detail}`).join("; ");
      } catch {
        // Not every error has the documented format.
      }
      throw new Error(`${method} ${path.split("?")[0]} failed with ${response.status}: ${detail}`);
    }
    return JSON.parse(text);
  }

  return {
    async list(path, parameters) {
      const items = [];
      const query = new URLSearchParams({ limit: "200", ...parameters }).toString().replaceAll("+", "%20");
      let next = `${path}?${query}`;
      while (next) {
        const page = await request("GET", next);
        items.push(...page.data);
        next = page.links?.next;
      }
      return items;
    },
    async create(type, attributes, relationships) {
      const body = { data: { type, attributes, ...(relationships && { relationships }) } };
      return (await request("POST", `/v1/${type}`, body)).data;
    },
    delete: (type, id) => request("DELETE", `/v1/${type}/${id}`),
  };
}

const toOne = (type, id) => ({ data: { type, id } });

// MARK: Certificate

/** Creates the private key and the request for a certificate. Apple ignores the subject and uses the team's name. */
export function createSigningRequest(folder) {
  const key = join(folder, "private-key.pem");
  const request = join(folder, "request.csr");
  execFileSync("openssl", [
    "req", "-new", "-newkey", "rsa:2048", "-sha256", "-noenc",
    "-keyout", key, "-out", request, "-subj", "/CN=Couple distribution",
  ], { stdio: "ignore" });
  return { key, request };
}

/** Packs key and certificate for the keychain of the runner. */
export function writePKCS12({ folder, key, certificate, password }) {
  const file = join(folder, "distribution.p12");
  // The `security` command of macOS cannot read the newer default encryption of OpenSSL 3.
  execFileSync("openssl", [
    "pkcs12", "-export", "-inkey", key, "-in", certificate, "-out", file, "-name", "Apple Distribution",
    "-keypbe", "PBE-SHA1-3DES", "-certpbe", "PBE-SHA1-3DES", "-macalg", "sha1", "-passout", "env:P12_PASSWORD",
  ], { env: { ...process.env, P12_PASSWORD: password }, stdio: ["ignore", "ignore", "inherit"] });
  return file;
}

async function certificate(folder) {
  if (!folder) throw new Error("usage: appstoreconnect.mjs certificate <new folder>");
  if (existsSync(folder)) throw new Error(`${folder} already exists. A second certificate is probably not what you want.`);
  const api = connect();
  const existing = await api.list("/v1/certificates", { "filter[certificateType]": "DISTRIBUTION" });
  console.log(`This account has ${existing.length} distribution certificate(s). They stay untouched.`);

  mkdirSync(folder, { recursive: true, mode: 0o700 });
  const { key, request } = createSigningRequest(folder);
  const created = await api.create("certificates", {
    certificateType: "DISTRIBUTION",
    csrContent: readFileSync(request, "utf8"),
  });
  const x509 = new X509Certificate(Buffer.from(created.attributes.certificateContent, "base64"));
  const pem = join(folder, "certificate.pem");
  writeFileSync(pem, x509.toString());

  const password = randomBytes(24).toString("base64url");
  const file = writePKCS12({ folder, key, certificate: pem, password });
  writeFileSync(join(folder, "distribution.p12.base64"), readFileSync(file).toString("base64"));
  writeFileSync(join(folder, "password.txt"), password);
  console.log(`Created a certificate that is valid until ${x509.validTo}.`);
  console.log(`Store distribution.p12.base64 and password.txt from ${folder} as GitHub secrets, keep a copy in a`);
  console.log("password manager, and then delete the folder. Never commit these files.");
}

// MARK: Profiles

async function profiles(certificatePath, folder) {
  if (!folder) throw new Error("usage: appstoreconnect.mjs profiles <certificate.pem> <folder>");
  const base = environment("APP_BUNDLE_ID");
  const api = connect();

  const fingerprint = new X509Certificate(readFileSync(certificatePath)).fingerprint256;
  const certificates = await api.list("/v1/certificates", { "filter[certificateType]": "DISTRIBUTION" });
  const ours = certificates.find((item) => {
    const content = item.attributes.certificateContent;
    return content && new X509Certificate(Buffer.from(content, "base64")).fingerprint256 === fingerprint;
  });
  if (!ours) throw new Error("The certificate in the GitHub secret does not exist in this account, or it was revoked.");

  mkdirSync(folder, { recursive: true });
  const bundles = BUNDLES.filter(({ suffix }) => suffix !== ".location" || process.env.LOCATION_PUSH !== "false");
  for (const { suffix, capabilities } of bundles) {
    const identifier = base + suffix;
    const bundle = await findOrRegister(api, identifier, suffix);
    await enable(api, bundle, capabilities);
    const profile = await currentProfile(api, identifier, bundle, ours);
    writeFileSync(
      join(folder, `${profile.attributes.uuid}.mobileprovision`),
      Buffer.from(profile.attributes.profileContent, "base64"),
    );
    console.log(`${identifier}: profile valid until ${profile.attributes.expirationDate}`);
  }
}

async function findOrRegister(api, identifier, suffix) {
  // The filter also returns longer identifiers that start the same way.
  const found = await api.list("/v1/bundleIds", { "filter[identifier]": identifier });
  const existing = found.find((item) => item.attributes.identifier === identifier);
  if (existing) return existing;
  console.log(`${identifier}: registering`);
  // Watch apps are registered for iOS as well.
  const name = `Couple${suffix.replaceAll(".", " ")}`;
  return api.create("bundleIds", { identifier, name, platform: "IOS" });
}

async function enable(api, bundle, wanted) {
  const enabled = await api.list(`/v1/bundleIds/${bundle.id}/bundleIdCapabilities`, {});
  const names = new Set(enabled.map((item) => item.attributes.capabilityType));
  for (const capabilityType of wanted.filter((name) => !names.has(name))) {
    console.log(`${bundle.attributes.identifier}: enabling ${capabilityType}`);
    await api.create("bundleIdCapabilities", { capabilityType }, { bundleId: toOne("bundleIds", bundle.id) });
  }
}

/** Reuses our profile while it is valid and contains the certificate, otherwise replaces it. */
async function currentProfile(api, identifier, bundle, ours) {
  const name = profileName(identifier);
  const found = await api.list("/v1/profiles", { "filter[name]": name, "filter[profileType]": "IOS_APP_STORE" });
  for (const profile of found.filter((item) => item.attributes.name === name)) {
    const certificates = await api.list(`/v1/profiles/${profile.id}/certificates`, {});
    const isCurrent = profile.attributes.profileState === "ACTIVE"
      && Date.parse(profile.attributes.expirationDate) > Date.now()
      && certificates.some((item) => item.id === ours.id);
    if (isCurrent) return profile;
    console.log(`${identifier}: replacing an outdated profile`);
    await api.delete("profiles", profile.id);
  }
  return api.create("profiles", { name, profileType: "IOS_APP_STORE" }, {
    bundleId: toOne("bundleIds", bundle.id),
    certificates: { data: [{ type: "certificates", id: ours.id }] },
  });
}

// MARK: Command line

const commands = { certificate, profiles };
const [command, ...parameters] = process.argv.slice(2);
if (commands[command]) {
  commands[command](...parameters).catch((error) => {
    console.error(`error: ${error.message}`);
    process.exitCode = 1;
  });
} else if (command) {
  console.error(`error: unknown command ${command}, expected ${Object.keys(commands).join(" or ")}`);
  process.exitCode = 64;
}
