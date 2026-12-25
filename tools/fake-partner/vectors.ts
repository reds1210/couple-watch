/** Proves that this program encrypts exactly like the Swift side, using docs/test-vectors/v1.json. */

import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import {
  aad,
  confirmationCode,
  fromBase64url,
  fromUtf8,
  importPrivateKey,
  open,
  openKey,
  seal,
  sealKey,
  sha256,
  subkey,
  toBase64url,
  utf8,
  type Bytes,
  type Member,
  type Place,
  type Purpose,
} from "./crypto.ts";

const FILE = new URL("../../docs/test-vectors/v1.json", import.meta.url);

const hex = (bytes: Uint8Array): string => Buffer.from(bytes).toString("hex");
const fromHex = (text: string): Bytes => new Uint8Array(Buffer.from(text, "hex"));

/** Throws at the first difference; returns how many values were compared. */
export async function checkVectors(): Promise<number> {
  const vectors = JSON.parse(await readFile(FILE, "utf8"));
  const { coupleId, epoch, pairing, auth } = vectors;
  const K = fromHex(vectors.keyK);
  let compared = 0;
  const same = (actual: string, expected: string, what: string) => {
    assert.equal(actual, expected, `test vector differs: ${what}`);
    compared++;
  };

  for (const [name, expected] of Object.entries<string>(vectors.subkeys)) {
    const [purpose, sender] = name.split("/") as [Purpose, Member];
    same(hex(await subkey(K, coupleId, purpose, sender)), expected, `subkey ${name}`);
  }

  for (const box of vectors.boxes) {
    // couple/v1 | purpose | coupleId | epoch | sender | subject, where the subject of a live item has a | of its own.
    const subject = box.aad.split("|").slice(5).join("|");
    const place: Place = { coupleId, epoch, sender: box.sender, purpose: box.purpose, subject };
    same(aad(place), box.aad, `${box.name}: aad`);
    same(fromUtf8(await open(K, place, fromBase64url(box.box))), box.plaintext, `${box.name}: open`);
    same(toBase64url(await seal(K, place, utf8(box.plaintext), fromHex(vectors.nonce))), box.box, `${box.name}: seal`);
    // The same box under another sender's name must not open.
    const forged: Place = { ...place, sender: box.sender === "a" ? "b" : "a" };
    await assert.rejects(open(K, forged, fromBase64url(box.box)), `${box.name}: opened for the wrong sender`);
  }

  same(await confirmationCode(K, coupleId), vectors.sasCode, "confirmation code");

  const privateKey = await importPrivateKey(fromHex(pairing.recipientPrivateKey));
  const secret = toBase64url(fromHex(pairing.inviteSecret));
  const { inviteId, recipientPublicKey: publicKey } = pairing;
  same(hex(await openKey(pairing.sealed, inviteId, privateKey, secret)), pairing.plaintext, "pairing: open");
  // Sealing uses a new key every time, so only the way there and back can be compared.
  const sealed = await sealKey(K, { inviteId, publicKey, secret });
  same(hex(await openKey(sealed, inviteId, privateKey, secret)), vectors.keyK, "pairing: seal and open");
  const wrongSecret = toBase64url(await sha256(utf8("wrong")));
  await assert.rejects(openKey(pairing.sealed, inviteId, privateKey, wrongSecret), "pairing: opened with the wrong secret");

  same(toBase64url(await sha256(fromBase64url(auth.secret))), auth.secretHash, "secret hash");
  same(auth.token, `${coupleId}.${auth.deviceId}.${auth.secret}`, "token");
  return compared;
}
