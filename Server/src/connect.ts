import {
  AuthorizationError,
  CimdFetchError,
  getOAuthApi,
  type OAuthHelpers,
  OAuthProvider,
  type OAuthProviderOptions,
} from "@cloudflare/workers-oauth-provider";
import { z } from "zod";
import type { TaskStore } from "./store";
import { handleMcp } from "./tools";

const DEVELOPER = "developer";
const IDLE_SECONDS = 90 * 24 * 60 * 60;
const LONGEST_NAME = 200;

/** What is kept beside an access that was given, for the developer to tell them apart. */
const Kept = z.object({ name: z.string(), domain: z.string().optional(), host: z.string() });
export type Connection = z.infer<typeof Kept> & { id: string; allowedAt: number };
export type Connected = { list(): Promise<Connection[]>; end(id: string): Promise<void> };

/** How agents get in: any MCP client that speaks OAuth, once the developer allows it on the iPhone. */
export function connectionsFor(
  origin: string,
  store: DurableObjectStub<TaskStore>,
  env: Env,
  app: (request: Request, ctx: ExecutionContext) => Response | Promise<Response>,
) {
  const options: OAuthProviderOptions<Env> = {
    apiRoute: "/mcp",
    apiHandler: { fetch: (request) => handleMcp(request, store) },
    defaultHandler: {
      fetch: (request, _, ctx) => {
        const { pathname } = new URL(request.url);
        return pathname === "/authorize" || pathname.startsWith("/authorize/")
          ? authorize(request, oauth, store)
          : app(request, ctx);
      },
    },
    authorizeEndpoint: "/authorize",
    tokenEndpoint: "/token",
    clientRegistrationEndpoint: "/register",
    clientIdMetadataDocumentEnabled: true,
    refreshTokenTTL: IDLE_SECONDS,
    refreshTokenIdleTTL: IDLE_SECONDS,
    resourceMetadata: {
      resource: `${origin}/mcp`,
      authorization_servers: [origin],
      resource_name: "Stipula",
    },
    // The description may hold what a client sent, so only the kind of error is logged.
    onError: ({ code, status }) => {
      console.warn(JSON.stringify({ event: "oauth_refused", code, status }));
    },
  };
  const oauth = getOAuthApi(options, env);
  const provider = new OAuthProvider(options);
  return {
    fetch: (request: Request, ctx: ExecutionContext) => provider.fetch(request, env, ctx),
    connected: {
      async list() {
        const found: Connection[] = [];
        let cursor: string | undefined;
        do {
          const page = await oauth.listUserGrants(DEVELOPER, { cursor });
          for (const { id, createdAt, metadata } of page.items)
            found.push({ ...Kept.parse(metadata), id, allowedAt: createdAt * 1000 });
          cursor = page.cursor;
        } while (cursor !== undefined);
        return found.toSorted((a, b) => a.allowedAt - b.allowedAt);
      },
      end: (id) => oauth.revokeGrant(id, DEVELOPER),
    } satisfies Connected,
  };
}

/** The page that waits for the iPhone. It holds a handle that only this browser can use, and is known to the store by its hash. */
async function authorize(
  request: Request,
  oauth: OAuthHelpers,
  store: DurableObjectStub<TaskStore>,
): Promise<Response> {
  const { pathname } = new URL(request.url);
  try {
    if (request.method === "GET" && pathname !== "/authorize") {
      const state = await store.askingState(pathname.slice("/authorize/".length));
      return Response.json({ state }, { headers: { "cache-control": "no-store" } });
    }
    if (request.method === "GET") {
      const asked = await oauth.parseAuthRequest(request);
      const { clientName, clientDomain, redirectHost, redirectIsLoopback } =
        await oauth.describeConsent(asked);
      const { handle, headers } = await oauth.beginConsent(asked);
      const id = await sha256(handle);
      const name = clientName.slice(0, LONGEST_NAME);
      const domain = clientDomain ?? null;
      const { code } = await store.askToConnect({ id, name, domain, host: redirectHost });
      const nonce = crypto.randomUUID();
      headers.set("content-type", "text/html; charset=utf-8");
      headers.set("cache-control", "no-store");
      headers.set("referrer-policy", "no-referrer");
      // No form-action: browsers hold the redirect back to the client to it as well.
      headers.set(
        "content-security-policy",
        `default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'`,
      );
      const page = waitingPage({
        language: request.headers.get("accept-language")?.startsWith("ja") ? "ja" : "en",
        name,
        domain,
        host: redirectHost,
        redirectIsLoopback,
        code,
        handle,
        id,
        nonce,
      });
      return new Response(page, { headers });
    }
    if (request.method === "POST" && pathname === "/authorize") {
      const handle = (await request.clone().formData()).get("handle");
      if (typeof handle !== "string") return say("This page is out of date. Connect again.", 400);
      const state = await store.takeAsking(await sha256(handle));
      if (state === "waiting")
        return say("Allow it in Stipula on your iPhone first, then go back.", 409);
      if (state === "gone") return say("This page is out of date. Connect again.", 400);
      if (state === "refused") {
        const { redirectTo, headers } = await oauth.denyConsent(request, handle);
        headers.set("location", redirectTo);
        return new Response(null, { status: 302, headers });
      }
      const { request: asked, headers } = await oauth.approveConsent(request, handle);
      const about = await oauth.describeConsent(asked);
      const metadata: z.infer<typeof Kept> = {
        name: about.clientName.slice(0, LONGEST_NAME),
        domain: about.clientDomain,
        host: about.redirectHost,
      };
      const { redirectTo } = await oauth.completeAuthorization({
        request: asked,
        userId: DEVELOPER,
        metadata,
        scope: asked.scope,
        props: {},
      });
      headers.set("location", redirectTo);
      return new Response(null, { status: 302, headers });
    }
    return say("No such page.", 404);
  } catch (error) {
    if (error instanceof AuthorizationError && error.redirectTo)
      return Response.redirect(error.redirectTo, 302);
    if (error instanceof AuthorizationError || error instanceof CimdFetchError)
      return say(
        "This agent could not be checked, or the page is out of date. Connect again.",
        400,
      );
    throw error;
  }
}

const say = (words: string, status: number) =>
  new Response(words, { status, headers: { "content-type": "text/plain; charset=utf-8" } });
const escape = (value: string) =>
  value.replace(/[&<>"']/g, (character) => `&#${character.charCodeAt(0)};`);
async function sha256(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return new Uint8Array(digest).toHex();
}

const WORDS = {
  en: {
    title: (name: string) => `Allow ${name}?`,
    how: "Open Stipula on your iPhone and allow the one with this number.",
    published: (domain: string) => `Published by <b>${domain}</b>.`,
    unchecked: "It gave this name itself, and nobody has checked it.",
    goesTo: (host: string) => `Access goes to <b>${host}</b>.`,
    local:
      "<b>This gives access to an app on this computer.</b> Go on only if you just started it.",
    done: "I allowed it",
  },
  ja: {
    title: (name: string) => `${name}を許可しますか?`,
    how: "iPhoneでスティプラを開き、この番号のものを許可してください。",
    published: (domain: string) => `<b>${domain}</b>が公開しています。`,
    unchecked: "この名前は自分で名乗ったもので、確かめられていません。",
    goesTo: (host: string) => `アクセスは<b>${host}</b>に渡ります。`,
    local:
      "<b>このコンピュータのアプリに、アクセスを渡します。</b>今、自分で始めた時だけ進んでください。",
    done: "許可しました",
  },
};
function waitingPage(about: {
  language: keyof typeof WORDS;
  name: string;
  domain: string | null;
  host: string;
  redirectIsLoopback: boolean;
  code: string;
  handle: string;
  id: string;
  nonce: string;
}): string {
  const { language, domain, redirectIsLoopback, code, id, nonce } = about;
  const words = WORDS[language];
  return `<!doctype html>
<html lang="${language}"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Stipula</title>
<style nonce="${nonce}">
:root{color-scheme:light dark;font:17px/1.5 system-ui}
body{max-width:26rem;margin:15vh auto;padding:0 1.5rem;overflow-wrap:anywhere}
output{display:block;font-size:3.5rem;font-weight:600;letter-spacing:.15em;margin:1rem 0}
button{font:inherit;padding:.5rem 1rem}
</style>
<h1>${words.title(escape(about.name))}</h1>
<p>${words.how}</p>
<output>${code}</output>
<p>${domain === null ? words.unchecked : words.published(escape(domain))} ${words.goesTo(escape(about.host))}</p>
${redirectIsLoopback ? `<p>${words.local}</p>` : ""}
<form method="post" action="/authorize"><input type="hidden" name="handle" value="${escape(about.handle)}"><button>${words.done}</button></form>
<script nonce="${nonce}">
const look = async () => {
  const answer = await fetch("/authorize/${id}").then((r) => r.json()).catch(() => undefined);
  if (answer && answer.state !== "waiting") document.forms[0].submit();
  else setTimeout(look, 2000);
};
look();
</script></html>`;
}
