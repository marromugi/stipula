import { env, exports } from "cloudflare:workers";
import { sign } from "hono/jwt";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { z } from "zod";
import { appFor } from "../src/app";

const NONCE = "a made-up nonce of the app";
const APPLE = "https://appleid.apple.com";
const seconds = () => Math.floor(Date.now() / 1000);
const pair = () =>
  crypto.subtle.generateKey(
    {
      name: "RSASSA-PKCS1-v1_5",
      modulusLength: 2048,
      publicExponent: new Uint8Array([1, 0, 1]),
      hash: "SHA-256",
    },
    true,
    ["sign", "verify"],
  );
const jwk = async (key: CryptoKey) => {
  const part = z.string().optional();
  const parts = z.object({
    n: part,
    e: part,
    d: part,
    p: part,
    q: part,
    dp: part,
    dq: part,
    qi: part,
  });
  const made = parts.parse(await crypto.subtle.exportKey("jwk", key));
  return { ...made, kty: "RSA", kid: "made-up", alg: "RS256" };
};

let count = 0;
let app: ReturnType<typeof appFor>;
let apple: CryptoKeyPair;
beforeEach(async () => {
  app = appFor(exports.Ledger.getByName(`signin-${count++}`), env);
  const made = await pair();
  if (!("privateKey" in made)) throw new Error("not a pair");
  apple = made;
  vi.spyOn(globalThis, "fetch").mockImplementation(async (asked) => {
    expect(asked).toBe(`${APPLE}/auth/keys`);
    return Response.json({ keys: [await jwk(apple.publicKey)] });
  });
});
afterEach(() => vi.restoreAllMocks());

const vouched = async (changed: object = {}, by = apple.privateKey) => {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(NONCE));
  const claims = {
    iss: APPLE,
    aud: "com.marromugi.stipula",
    sub: "the developer",
    exp: seconds() + 600,
    nonce: new Uint8Array(digest).toHex(),
    ...changed,
  };
  return sign(claims, await jwk(by), "RS256");
};
const signIn = async (identityToken: string, nonce = NONCE) => {
  const response = await app.request("/v1/sessions", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ identityToken, nonce }),
  });
  return { status: response.status, said: (await response.json()) as { token?: string } };
};
const reach = async (token: string) =>
  (await app.request("/v1/projects", { headers: { authorization: `Bearer ${token}` } })).status;

it("lets in the first to sign in, each time, and nobody else", async () => {
  const { status, said } = await signIn(await vouched());
  expect(status).toBe(200);
  expect(await reach(said.token ?? "")).toBe(200);
  expect(await signIn(await vouched({ sub: "someone else" }))).toEqual({
    status: 403,
    said: { code: "notYours" },
  });
  // Apple's clock runs a little ahead.
  expect((await signIn(await vouched({ iat: seconds() + 30 }))).status).toBe(200);
});

it("takes only Apple's word, for this app and this attempt, and makes nobody the developer by another", async () => {
  const other = await pair();
  if (!("privateKey" in other)) throw new Error("not a pair");
  const refused = { status: 401, said: { code: "signedOut" } };
  const stranger = { sub: "stranger" };
  expect(await signIn(await vouched(stranger, other.privateKey))).toEqual(refused);
  expect(await signIn(await vouched({ ...stranger, aud: "com.example.other" }))).toEqual(refused);
  expect(await signIn(await vouched({ ...stranger, iss: "https://example.com" }))).toEqual(refused);
  expect(await signIn(await vouched({ ...stranger, exp: seconds() - 1 }))).toEqual(refused);
  expect(await signIn(await vouched({ ...stranger, nonce: undefined }))).toEqual(refused);
  expect(await signIn(await vouched(stranger), "another nonce of the app")).toEqual(refused);
  expect(await signIn("not a token")).toEqual(refused);
  expect(await signIn("e30.bnVsbA.e30")).toEqual(refused);
  expect((await signIn(await vouched())).status).toBe(200);
});

it("takes only its own tokens, while they last", async () => {
  const lasting = { sub: "developer", exp: seconds() + 60 };
  const secret = env.SESSION_SECRET;
  expect(await reach(await sign(lasting, secret, "HS256"))).toBe(200);
  expect(await reach(await sign(lasting, "another secret", "HS256"))).toBe(401);
  expect(await reach(await sign({ ...lasting, exp: seconds() - 1 }, secret, "HS256"))).toBe(401);
  expect(await reach(await sign({ sub: "developer" }, secret, "HS256"))).toBe(401);
  expect(await reach(await sign({ ...lasting, sub: "other" }, secret, "HS256"))).toBe(401);
  expect(await reach(await vouched())).toBe(401);
  expect(await reach("not a token")).toBe(401);
  // Its claims are null.
  expect(await reach(`${btoa('{"alg":"HS256","typ":"JWT"}').replaceAll("=", "")}.bnVsbA.e30`)).toBe(
    401,
  );
  expect((await app.request("/v1/projects")).status).toBe(401);
});

it("fails, and says nobody signed in, when Apple can't be asked", async () => {
  const log = vi.spyOn(console, "error").mockReturnValue();
  const token = await vouched();
  vi.mocked(globalThis.fetch).mockResolvedValue(new Response(null, { status: 503 }));
  expect(await signIn(token)).toEqual({ status: 500, said: { code: "broken" } });
  expect(JSON.stringify(log.mock.calls)).not.toContain(token);
});

it("is what answers from outside", async () => {
  expect((await exports.default.fetch("https://example.com/v1/projects")).status).toBe(401);
  expect((await exports.default.fetch("https://example.com/openapi.json")).status).toBe(200);
});
