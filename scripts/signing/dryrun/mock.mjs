// Replaces fetch with an in-memory App Store Connect API that keeps its state in a file.
import { execFileSync } from "node:child_process";
import { createPublicKey, createPrivateKey, verify, X509Certificate, randomUUID } from "node:crypto";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const dir = process.env.MOCK_DIR;
const file = join(dir, "state.json");
const state = existsSync(file) ? JSON.parse(readFileSync(file)) : { certificates: [], bundleIds: [], capabilities: {}, profiles: [], calls: [] };
const save = () => writeFileSync(file, JSON.stringify(state, null, 1));
const publicKey = createPublicKey(createPrivateKey(readFileSync(process.env.ASC_KEY_PATH)));
const reply = (status, body) => new Response(body === undefined ? null : JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
const fail = (status, code, detail) => reply(status, { errors: [{ status: String(status), code, title: "x", detail }] });

function page(items, url) {
  // One item per page, to test the paging.
  const at = Number(url.searchParams.get("cursor") ?? 0);
  const next = new URL(url); next.searchParams.set("cursor", at + 1);
  return reply(200, { data: items.slice(at, at + 1), links: { self: url.href, ...(at + 1 < items.length && { next: next.href }) }, meta: { paging: { total: items.length, limit: 1 } } });
}

globalThis.fetch = async (input, init = {}) => {
  const url = new URL(input);
  if (url.host !== "api.appstoreconnect.apple.com") throw new Error(`unexpected host ${url.host}`);
  const token = init.headers.authorization.replace("Bearer ", "");
  const [h, p, s] = token.split(".");
  if (!verify("sha256", Buffer.from(`${h}.${p}`), { key: publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(s, "base64url"))) return fail(401, "NOT_AUTHORIZED", "bad token");
  const claims = JSON.parse(Buffer.from(p, "base64url"));
  if (claims.aud !== "appstoreconnect-v1" || claims.exp - claims.iat > 1200 || claims.iss !== process.env.ASC_ISSUER_ID) return fail(401, "NOT_AUTHORIZED", "bad claims");
  const method = init.method ?? "GET";
  const body = init.body && JSON.parse(init.body);
  state.calls.push(`${method} ${url.pathname}${method === "GET" && !url.searchParams.get("cursor") ? decodeURIComponent(url.search) : ""}`);
  save();
  const path = url.pathname;
  let m;
  if (method === "GET" && path === "/v1/certificates") return page(state.certificates.filter((c) => c.attributes.certificateType === url.searchParams.get("filter[certificateType]")), url);
  if (method === "POST" && path === "/v1/certificates") {
    if (body.data.type !== "certificates" || body.data.attributes.certificateType !== "DISTRIBUTION" || !body.data.attributes.csrContent.includes("BEGIN CERTIFICATE REQUEST")) return fail(422, "BAD", "body");
    const csr = join(dir, "in.csr"), ca = join(dir, "ca"), out = join(dir, "out.pem");
    writeFileSync(csr, body.data.attributes.csrContent);
    execFileSync("openssl", ["x509", "-req", "-in", csr, "-CA", ca + ".pem", "-CAkey", ca + ".key", "-set_subject", "/CN=Apple Distribution: Test Person (ABCDE12345)/OU=ABCDE12345/O=Test Person/C=US", "-days", "365", "-out", out], { stdio: "ignore" });
    const x = new X509Certificate(readFileSync(out));
    const item = { type: "certificates", id: `CERT${state.certificates.length + 1}`, attributes: { certificateType: "DISTRIBUTION", certificateContent: x.raw.toString("base64"), displayName: "Test Person", expirationDate: new Date(x.validTo).toISOString() } };
    state.certificates.push(item); save();
    return reply(201, { data: item });
  }
  if (method === "GET" && path === "/v1/bundleIds") {
    // Apple's filter also matches longer identifiers.
    return page(state.bundleIds.filter((b) => b.attributes.identifier.startsWith(url.searchParams.get("filter[identifier]"))).reverse(), url);
  }
  if (method === "POST" && path === "/v1/bundleIds") {
    const a = body.data.attributes;
    if (body.data.type !== "bundleIds" || a.platform !== "IOS" || !a.name || /[^A-Za-z0-9 ]/.test(a.name)) return fail(422, "BAD", "body");
    if (state.bundleIds.some((b) => b.attributes.identifier === a.identifier)) return fail(409, "ENTITY_ERROR", "exists");
    const item = { type: "bundleIds", id: `B${state.bundleIds.length + 1}`, attributes: a };
    state.bundleIds.push(item); state.capabilities[item.id] = [{ type: "bundleIdCapabilities", id: `${item.id}_IAP`, attributes: { capabilityType: "IN_APP_PURCHASE" } }]; save();
    return reply(201, { data: item });
  }
  if (method === "GET" && (m = path.match(/^\/v1\/bundleIds\/(\w+)\/bundleIdCapabilities$/))) return page(state.capabilities[m[1]], url);
  if (method === "POST" && path === "/v1/bundleIdCapabilities") {
    const id = body.data.relationships.bundleId.data.id, type = body.data.attributes.capabilityType;
    if (state.capabilities[id].some((c) => c.attributes.capabilityType === type)) return fail(409, "ENTITY_ERROR", "already enabled");
    const item = { type: "bundleIdCapabilities", id: `${id}_${type}`, attributes: { capabilityType: type } };
    state.capabilities[id].push(item); save();
    return reply(201, { data: item });
  }
  if (method === "GET" && path === "/v1/profiles") {
    if (url.searchParams.get("filter[profileType]") !== "IOS_APP_STORE") return fail(400, "BAD", "type");
    return page(state.profiles.filter((x) => x.attributes.name.startsWith(url.searchParams.get("filter[name]"))).map(({ certificateIds, ...x }) => x), url);
  }
  if (method === "GET" && (m = path.match(/^\/v1\/profiles\/(\w+)\/certificates$/))) return page(state.certificates.filter((c) => state.profiles.find((x) => x.id === m[1]).certificateIds.includes(c.id)), url);
  if (method === "POST" && path === "/v1/profiles") {
    const { attributes: a, relationships: r } = body.data;
    if (a.profileType !== "IOS_APP_STORE" || r.devices) return fail(422, "BAD", "body");
    if (state.profiles.some((x) => x.attributes.name === a.name)) return fail(409, "ENTITY_ERROR", "Multiple profiles found with the name");
    const item = { type: "profiles", id: `P${randomUUID().slice(0, 6)}`, certificateIds: r.certificates.data.map((c) => c.id), attributes: { ...a, uuid: randomUUID(), profileState: "ACTIVE", expirationDate: "2027-12-25T00:00:00.000+00:00", profileContent: Buffer.from(`profile ${a.name} ${r.bundleId.data.id}`).toString("base64") } };
    state.profiles.push(item); save();
    const { certificateIds, ...shown } = item;
    return reply(201, { data: shown });
  }
  if (method === "DELETE" && (m = path.match(/^\/v1\/profiles\/(\w+)$/))) { state.profiles = state.profiles.filter((x) => x.id !== m[1]); save(); return reply(204); }
  return fail(404, "NOT_FOUND", path);
};
