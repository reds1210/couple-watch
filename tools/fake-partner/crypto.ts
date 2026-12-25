/** The client side of docs/protocol.md, sections 2 and 3. None of these keys ever reaches the server. */

import type { webcrypto } from "node:crypto";
import { Chacha20Poly1305 } from "@hpke/chacha20poly1305";
import { CipherSuite, HkdfSha256 } from "@hpke/core";
import { DhkemX25519HkdfSha256 } from "@hpke/dhkem-x25519";

export type Member = "a" | "b";
export type Purpose = "event" | "state" | "live" | "blob";
export type Bytes = Uint8Array<ArrayBuffer>;
type CryptoKey = webcrypto.CryptoKey;

export const utf8 = (text: string): Bytes => new TextEncoder().encode(text);
export const fromUtf8 = (bytes: Uint8Array): string => new TextDecoder("utf-8", { fatal: true }).decode(bytes);
export const toBase64url = (bytes: Uint8Array): string => Buffer.from(bytes).toString("base64url");
export const fromBase64url = (text: string): Bytes => new Uint8Array(Buffer.from(text, "base64url"));
export const randomBytes = (length: number): Bytes => crypto.getRandomValues(new Uint8Array(length));
export const sha256 = async (bytes: Bytes): Promise<Bytes> => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));

async function hkdf(K: Bytes, coupleId: string, info: string, length: number): Promise<Bytes> {
  const key = await crypto.subtle.importKey("raw", K, "HKDF", false, ["deriveBits"]);
  const params = { name: "HKDF", hash: "SHA-256", salt: utf8(coupleId), info: utf8(info) };
  return new Uint8Array(await crypto.subtle.deriveBits(params, key, length * 8));
}

export function subkey(K: Bytes, coupleId: string, purpose: Purpose, sender: Member): Promise<Bytes> {
  return hkdf(K, coupleId, `couple/v1/${purpose}/${sender}`, 32);
}

/** Where a box belongs. It is authenticated along with the content, so a box cannot be passed off as another one. */
export interface Place {
  coupleId: string;
  epoch: number;
  sender: Member;
  purpose: Purpose;
  /** The eventId, the slot, `{session}|{n}` or the blobId. */
  subject: string;
}

export function aad({ coupleId, epoch, sender, purpose, subject }: Place): string {
  return ["couple/v1", purpose, coupleId, epoch, sender, subject].join("|");
}

async function boxKey(K: Bytes, place: Place, use: "encrypt" | "decrypt"): Promise<CryptoKey> {
  return crypto.subtle.importKey("raw", await subkey(K, place.coupleId, place.purpose, place.sender), "AES-GCM", false, [use]);
}

/** nonce || ciphertext || tag. Only the check against the test vectors may choose the nonce. */
export async function seal(K: Bytes, place: Place, content: Bytes, nonce = randomBytes(12)): Promise<Bytes> {
  const params = { name: "AES-GCM", iv: nonce, additionalData: utf8(aad(place)) };
  const sealed = await crypto.subtle.encrypt(params, await boxKey(K, place, "encrypt"), content);
  return new Uint8Array(Buffer.concat([nonce, new Uint8Array(sealed)]));
}

export async function open(K: Bytes, place: Place, box: Bytes): Promise<Bytes> {
  const params = { name: "AES-GCM", iv: box.slice(0, 12), additionalData: utf8(aad(place)) };
  return new Uint8Array(await crypto.subtle.decrypt(params, await boxKey(K, place, "decrypt"), box.slice(12)));
}

/** The six digits both phones show after pairing. */
export async function confirmationCode(K: Bytes, coupleId: string): Promise<string> {
  const sas = await hkdf(K, coupleId, "couple/v1/sas", 4);
  return String(new DataView(sas.buffer).getUint32(0) % 1_000_000).padStart(6, "0");
}

// --- pairing ------------------------------------------------------------------------------------------------------

const suite = new CipherSuite({ kem: new DhkemX25519HkdfSha256(), kdf: new HkdfSha256(), aead: new Chacha20Poly1305() });
const PAIRING_INFO = utf8("couple/v1/pair");
const ENC_BYTES = 32;

/** What the link contains; nothing but `inviteId` ever goes to a server. */
export interface Invitation {
  inviteId: string;
  publicKey: string;
  secret: string;
  /** What the inviter is called, only for display. */
  name?: string;
}

export function formatLink({ inviteId, publicKey, secret, name }: Invitation): string {
  return `couple://invite#v=1&i=${inviteId}&k=${publicKey}&s=${secret}${name ? `&n=${encodeURIComponent(name)}` : ""}`;
}

export function parseLink(link: string): Invitation {
  const [address, fragment = ""] = link.trim().split("#", 2);
  // A plus sign is not a space here, unlike in a form.
  const fields = new URLSearchParams(fragment.replaceAll("+", "%2B"));
  const [inviteId, publicKey, secret] = ["i", "k", "s"].map((name) => fields.get(name) ?? "") as [string, string, string];
  const complete =
    address === "couple://invite" &&
    fields.get("v") === "1" &&
    /^[\w-]{22}\.[\w-]{22}$/.test(inviteId) &&
    [publicKey, secret].every((part) => /^[\w-]{43}$/.test(part));
  if (!complete) throw new Error("這不是完整的邀請連結。連結裡有 # 和 &，貼到終端機時要用引號包起來。");
  return { inviteId, publicKey, secret, name: fields.get("n") || undefined };
}

export async function createInviteKeys(): Promise<{ privateKey: CryptoKey; publicKey: string; secret: string }> {
  const pair = await suite.kem.generateKeyPair();
  const publicKey = toBase64url(new Uint8Array(await suite.kem.serializePublicKey(pair.publicKey)));
  return { privateKey: pair.privateKey, publicKey, secret: toBase64url(randomBytes(32)) };
}

export function importPrivateKey(raw: Bytes): Promise<CryptoKey> {
  return suite.kem.deserializePrivateKey(raw);
}

const coupleOf = (inviteId: string): Bytes => utf8(inviteId.split(".")[0]!);
const psk = (inviteId: string, secret: string) => ({ id: utf8(inviteId).buffer, key: fromBase64url(secret).buffer });

/** The person who scanned the link hands over the key they have just made up. */
export async function sealKey(K: Bytes, { inviteId, publicKey, secret }: Invitation): Promise<string> {
  const recipientPublicKey = await suite.kem.deserializePublicKey(fromBase64url(publicKey));
  const params = { recipientPublicKey, info: PAIRING_INFO, psk: psk(inviteId, secret) };
  const { enc, ct } = await suite.seal(params, K, coupleOf(inviteId));
  return toBase64url(Buffer.concat([new Uint8Array(enc), new Uint8Array(ct)]));
}

/** Throws when the key was not sealed by somebody who has seen the link. */
export async function openKey(sealed: string, inviteId: string, privateKey: CryptoKey, secret: string): Promise<Bytes> {
  const bytes = fromBase64url(sealed);
  const params = { recipientKey: privateKey, enc: bytes.slice(0, ENC_BYTES), info: PAIRING_INFO, psk: psk(inviteId, secret) };
  const K = new Uint8Array(await suite.open(params, bytes.slice(ENC_BYTES), coupleOf(inviteId)));
  if (K.byteLength !== 32) throw new Error("the sealed key has the wrong length");
  return K;
}
