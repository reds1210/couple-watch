/** Checks on client input. Unknown fields are ignored, as the protocol asks; error messages never quote values. */

import { ApiError } from "./http";
import { base64urlBytes, isBase64url } from "./encoding";

export type Fields = Record<string, unknown>;

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

function invalid(message: string): ApiError {
  return new ApiError("bad_request", message);
}

/** An empty body counts as `{}`: some requests have nothing to say. */
export function parseObject(body: ArrayBuffer): Fields {
  if (body.byteLength === 0) return {};
  let value: unknown;
  try {
    value = JSON.parse(new TextDecoder("utf-8", { fatal: true }).decode(body));
  } catch {
    throw invalid("the body is not valid JSON");
  }
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw invalid("the body must be a JSON object");
  return value as Fields;
}

export function object(fields: Fields, name: string): Fields {
  const value = fields[name];
  if (typeof value !== "object" || value === null || Array.isArray(value)) throw invalid(`${name} must be an object`);
  return value as Fields;
}

export function text(fields: Fields, name: string): string {
  const value = fields[name];
  if (typeof value !== "string") throw invalid(`${name} must be a string`);
  return value;
}

export function oneOf<T extends string>(fields: Fields, name: string, allowed: readonly T[]): T {
  const value = fields[name];
  if (!allowed.includes(value as T)) throw invalid(`${name} must be one of: ${allowed.join(", ")}`);
  return value as T;
}

export function integer(fields: Fields, name: string, min: number, max = Number.MAX_SAFE_INTEGER): number {
  const value = fields[name];
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < min || value > max) {
    throw invalid(`${name} must be an integer${max === Number.MAX_SAFE_INTEGER ? "" : ` between ${min} and ${max}`}`);
  }
  return value;
}

/** Event and blob IDs. */
export function isUuid(value: string): boolean {
  return UUID.test(value);
}

export function uuid(fields: Fields, name: string): string {
  const value = text(fields, name);
  if (!isUuid(value)) throw invalid(`${name} must be a lowercase UUID`);
  return value;
}

/** Base64url of a value with a known size, or with a size inside the given range. */
export function bytes(fields: Fields, name: string, min: number, max = min): string {
  const value = text(fields, name);
  if (!isBase64url(value) || base64urlBytes(value) < min || base64urlBytes(value) > max) {
    throw invalid(`${name} must be base64url without padding, ${min === max ? min : `${min} to ${max}`} bytes long`);
  }
  return value;
}

/** An encrypted box. The server cannot look inside, so only its alphabet and size are checked. */
export function box(fields: Fields, limit: number): string {
  const value = text(fields, "box");
  if (!isBase64url(value)) throw invalid("box must be base64url without padding");
  if (base64urlBytes(value) > limit) throw new ApiError("too_large", `box may hold at most ${limit} bytes`);
  return value;
}

/** A whole number from the query string. Without a `fallback` it must be there. */
export function queryInteger(query: URLSearchParams, name: string, fallback?: number): number {
  const value = query.get(name);
  if (value === null && fallback !== undefined) return fallback;
  if (value === null || !/^\d{1,15}$/.test(value)) throw invalid(`${name} must be a whole number`);
  return Number(value);
}
