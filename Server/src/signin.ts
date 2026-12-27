import { decode, sign, verify, verifyWithJwks } from "hono/jwt";
import { z } from "zod";

const APPLE = "https://appleid.apple.com";
const SESSION_SECONDS = 180 * 24 * 60 * 60;
const DEVELOPER = "developer";

const AppleKeys = z.object({ keys: z.array(z.looseObject({ kid: z.string(), kty: z.string() })) });
const AppleClaims = z.object({ sub: z.string().min(1), exp: z.number(), nonce: z.string() });
const SessionClaims = z.object({ sub: z.literal(DEVELOPER), exp: z.number() });

/** The person Apple says signed in, or undefined when the token isn't Apple's word for this app and this attempt. */
export async function personFromApple(
  identityToken: string,
  nonce: string,
  clientId: string,
): Promise<string | undefined> {
  const response = await fetch(`${APPLE}/auth/keys`);
  if (!response.ok) throw new Error(`Apple's keys could not be read: HTTP ${response.status}`);
  const { keys } = AppleKeys.parse(await response.json());
  const claims = await unlessRejected(identityToken, () =>
    verifyWithJwks(identityToken, {
      keys,
      allowedAlgorithms: ["RS256"],
      // Apple's clock may run a little ahead of ours, so the time of issue is not compared.
      verification: { iss: APPLE, aud: clientId, iat: false },
    }),
  );
  const parsed = AppleClaims.safeParse(claims);
  if (!parsed.success || parsed.data.nonce !== (await sha256(nonce))) return undefined;
  return parsed.data.sub;
}

export const sessionToken = (secret: string) =>
  sign({ sub: DEVELOPER, exp: Math.floor(Date.now() / 1000) + SESSION_SECONDS }, secret, "HS256");
export async function isSession(token: string, secret: string): Promise<boolean> {
  const claims = await unlessRejected(token, () => verify(token, secret, "HS256"));
  return SessionClaims.safeParse(claims).success;
}

async function unlessRejected<T>(token: string, check: () => Promise<T>): Promise<T | undefined> {
  try {
    // hono takes for granted that the claims are an object, and reads them before it checks who signed them.
    if (!z.looseObject({}).safeParse(decode(token).payload).success) return undefined;
    return await check();
  } catch (error) {
    // Every rejection hono throws is named Jwt…; its message holds the token, so it goes no further.
    if (error instanceof Error && error.name.startsWith("Jwt")) return undefined;
    throw error;
  }
}

async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return new Uint8Array(digest).toHex();
}
