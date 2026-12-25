// Generates docs/test-vectors/v1.json from fixed inputs (see docs/protocol.md, sections 2-4).
// All keys here are made up for tests. Never use them for anything real.
import { readFile, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { webcrypto as crypto } from "node:crypto";
import { CipherSuite, HkdfSha256 } from "@hpke/core";
import { DhkemX25519HkdfSha256 } from "@hpke/dhkem-x25519";
import { Chacha20Poly1305 } from "@hpke/chacha20poly1305";

const out = fileURLToPath(new URL("../../docs/test-vectors/v1.json", import.meta.url));
const enc = new TextEncoder();
const utf8 = (s) => enc.encode(s);
const range = (start, n) => Uint8Array.from({ length: n }, (_, i) => (start + i) & 0xff);
const b64u = (b) => Buffer.from(b).toString("base64url");
const unb64u = (s) => new Uint8Array(Buffer.from(s, "base64url"));
const hex = (b) => Buffer.from(b).toString("hex");
const buf = (b) => b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength);

const coupleId = b64u(range(0x00, 16));
const K = range(0x20, 32);
const epoch = 1;
const nonce = range(0xa0, 12);

async function hkdf(ikm, salt, info, length) {
  const key = await crypto.subtle.importKey("raw", ikm, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info }, key, length * 8));
}
const subkey = (purpose, sender) => hkdf(K, utf8(coupleId), utf8(`couple/v1/${purpose}/${sender}`), 32);

async function seal(key, plaintext, aad) {
  const k = await crypto.subtle.importKey("raw", key, "AES-GCM", false, ["encrypt"]);
  const ct = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce, additionalData: utf8(aad) }, k, plaintext));
  return b64u(Buffer.concat([nonce, ct]));
}
async function open(key, box, aad) {
  const raw = unb64u(box);
  const k = await crypto.subtle.importKey("raw", key, "AES-GCM", false, ["decrypt"]);
  return new Uint8Array(await crypto.subtle.decrypt({ name: "AES-GCM", iv: raw.slice(0, 12), additionalData: utf8(aad) }, k, raw.slice(12)));
}
const sha256 = async (b) => new Uint8Array(await crypto.subtle.digest("SHA-256", b));

async function build(existing) {
  const subkeys = {};
  for (const purpose of ["event", "state", "live", "blob"])
    for (const sender of ["a", "b"]) subkeys[`${purpose}/${sender}`] = hex(await subkey(purpose, sender));

  const eventId = "11111111-2222-4333-8444-555555555555";
  const session = b64u(range(0x40, 16));
  const blobId = "99999999-8888-4777-8666-555555555555";
  const cases = [
    { name: "touch event from a", purpose: "event", sender: "a", aad: `couple/v1|event|${coupleId}|${epoch}|a|${eventId}`,
      plaintext: '{"v":1,"type":"touch","at":1798214576742,"body":{"p":[0,180,900]}}' },
    { name: "mood event from b, non-ASCII text", purpose: "event", sender: "b", aad: `couple/v1|event|${coupleId}|${epoch}|b|${eventId}`,
      plaintext: '{"v":1,"type":"mood","at":1798214576742,"body":{"m":"calm","t":"想你了 ❤️"}}' },
    { name: "health state from b", purpose: "state", sender: "b", aad: `couple/v1|state|${coupleId}|${epoch}|b|health`,
      plaintext: '{"v":1,"hr":{"v":72,"at":1798214570000}}' },
    { name: "live heart rate from a", purpose: "live", sender: "a", aad: `couple/v1|live|${coupleId}|${epoch}|a|${session}|7`,
      plaintext: '{"k":"hr","bpm":72,"at":1798214576000}' },
    { name: "small blob from a", purpose: "blob", sender: "a", aad: `couple/v1|blob|${coupleId}|${epoch}|a|${blobId}`,
      plaintext: "not really audio" },
  ];
  const boxes = [];
  for (const c of cases) {
    const key = await subkey(c.purpose, c.sender);
    const box = await seal(key, utf8(c.plaintext), c.aad);
    if (Buffer.from(await open(key, box, c.aad)).toString("utf8") !== c.plaintext) throw new Error(`round trip failed: ${c.name}`);
    boxes.push({ ...c, box });
  }

  const sas = await hkdf(K, utf8(coupleId), utf8("couple/v1/sas"), 4);
  const code = String(new DataView(buf(sas)).getUint32(0, false) % 1_000_000).padStart(6, "0");

  // HPKE uses a fresh ephemeral key per message, so keep the committed ciphertext when it still opens.
  const suite = new CipherSuite({ kem: new DhkemX25519HkdfSha256(), kdf: new HkdfSha256(), aead: new Chacha20Poly1305() });
  const recipientPrivate = range(0x61, 32);
  const inviteSecret = range(0x81, 32);
  const inviteId = `${coupleId}.${b64u(range(0x50, 16))}`;
  const info = utf8("couple/v1/pair");
  const privateKey = await suite.kem.importKey("raw", buf(recipientPrivate), false);
  const kp = await suite.kem.deserializePrivateKey(buf(recipientPrivate));
  const pub = existing?.pairing?.recipientPublicKey ?? b64u(await derivePublic(recipientPrivate));
  const publicKey = await suite.kem.deserializePublicKey(buf(unb64u(pub)));
  const psk = { id: buf(utf8(inviteId)), key: buf(inviteSecret) };
  const openSealed = async (sealed) => {
    const raw = unb64u(sealed);
    const ctx = await suite.createRecipientContext({ recipientKey: kp ?? privateKey, enc: buf(raw.slice(0, 32)), info: buf(info), psk });
    return new Uint8Array(await ctx.open(buf(raw.slice(32)), buf(utf8(coupleId))));
  };
  let sealed = existing?.pairing?.sealed;
  if (sealed && hex(await openSealed(sealed).catch(() => new Uint8Array())) !== hex(K)) sealed = undefined;
  if (!sealed) {
    const ctx = await suite.createSenderContext({ recipientPublicKey: publicKey, info: buf(info), psk });
    const ct = new Uint8Array(await ctx.seal(buf(K), buf(utf8(coupleId))));
    sealed = b64u(Buffer.concat([new Uint8Array(ctx.enc), ct]));
    if (hex(await openSealed(sealed)) !== hex(K)) throw new Error("HPKE round trip failed");
  }

  const secret = range(0xc0, 32);
  const deviceId = b64u(range(0x70, 16));
  return {
    note: "Generated by tools/vectors/generate.mjs. Test keys only.",
    coupleId, epoch, keyK: hex(K), nonce: hex(nonce), subkeys, boxes, sasCode: code,
    pairing: { inviteId, inviteSecret: hex(inviteSecret), recipientPrivateKey: hex(recipientPrivate), recipientPublicKey: pub,
      info: "couple/v1/pair", aad: coupleId, sealed, plaintext: hex(K) },
    auth: { deviceId, token: `${coupleId}.${deviceId}.${b64u(secret)}`, secret: b64u(secret), secretHash: b64u(await sha256(secret)) },
  };
}

async function derivePublic(raw) {
  // PKCS#8 wrapper for an X25519 private key, then read the public half from the JWK.
  const pkcs8 = Buffer.concat([Buffer.from("302e020100300506032b656e04220420", "hex"), raw]);
  const key = await crypto.subtle.importKey("pkcs8", pkcs8, { name: "X25519" }, true, ["deriveBits"]);
  return unb64u((await crypto.subtle.exportKey("jwk", key)).x);
}

const previous = await readFile(out, "utf8").then(JSON.parse, () => undefined);
const text = JSON.stringify(await build(previous), null, 2) + "\n";
if (process.argv.includes("--check")) {
  if (JSON.stringify(previous, null, 2) + "\n" !== text) { console.error("test vectors are out of date"); process.exit(1); }
  console.log("test vectors match");
} else {
  await writeFile(out, text);
  console.log(`wrote ${out}`);
}
