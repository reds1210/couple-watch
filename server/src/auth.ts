/** Credentials: only their SHA-256 is stored, and they are always compared in constant time. */

import { fromBase64url, toBase64url, utf8 } from "./encoding";

/** `{coupleId}.{deviceId}.{secret}`: 16, 16 and 32 bytes in base64url. */
const TOKEN = /^([A-Za-z0-9_-]{22})\.([A-Za-z0-9_-]{22})\.([A-Za-z0-9_-]{43})$/;

export interface Token {
  coupleId: string;
  deviceId: string;
  secret: string;
}

export function parseBearer(header: string | null): Token | undefined {
  const match = /^bearer +(\S+)$/i.exec(header ?? "");
  const parts = TOKEN.exec(match?.[1] ?? "");
  if (!parts) return undefined;
  const [, coupleId, deviceId, secret] = parts as unknown as [string, string, string, string];
  return { coupleId, deviceId, secret };
}

export async function sha256(bytes: Uint8Array<ArrayBuffer>): Promise<Uint8Array<ArrayBuffer>> {
  return new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));
}

export function constantTimeEqual(a: Uint8Array | ArrayBuffer, b: Uint8Array | ArrayBuffer): boolean {
  return a.byteLength === b.byteLength && crypto.subtle.timingSafeEqual(a, b);
}

/** Hash of a secret in its base64url form, as stored for devices and recovery secrets. */
export function hashSecret(secret: string): Promise<Uint8Array<ArrayBuffer>> {
  return sha256(fromBase64url(secret));
}

/** Compares two codes of any length (sign-up and admin codes) without revealing how much of them matched. */
export async function codesMatch(given: string, expected: string): Promise<boolean> {
  const [a, b] = await Promise.all([sha256(utf8(given)), sha256(utf8(expected))]);
  return constantTimeEqual(a, b);
}

/** 16 random bytes: `coupleId`, `deviceId` and the second half of an `inviteId`. */
export function randomId(): string {
  return toBase64url(crypto.getRandomValues(new Uint8Array(16)));
}

export interface NewSecret {
  secret: string;
  hash: Uint8Array<ArrayBuffer>;
}

export async function newSecret(): Promise<NewSecret> {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return { secret: toBase64url(bytes), hash: await sha256(bytes) };
}
