import {
  AuthorizationError,
  CimdFetchError,
  getOAuthApi,
  OAuthError,
  type OAuthHelpers,
  OAuthProvider,
  type OAuthProviderOptions,
} from "@cloudflare/workers-oauth-provider";
import { z } from "zod";
import { IDLE_MILLISECONDS, type TaskStore } from "./store";
import { handleMcp } from "./tools";

const DEVELOPER = "developer";
const DAY_SECONDS = 24 * 60 * 60;
const IDLE_SECONDS = IDLE_MILLISECONDS / 1000;
const LONGEST_NAME = 60;
const LARGEST_REGISTRATION = 4000;

/** What goes with every access: the connection it is for, whose word is the store's alone. */
const Held = z.object({ connection: z.string() });

/** How agents get in: any MCP client that speaks OAuth, once the developer allows it on the iPhone. */
export function connectionsFor(
  origin: string,
  store: DurableObjectStub<TaskStore>,
  env: Env,
  app: (request: Request, ctx: ExecutionContext) => Response | Promise<Response>,
) {
  const options: OAuthProviderOptions<Env> = {
    apiRoute: "/mcp",
    apiHandler: {
      async fetch(request, _, ctx) {
        // The tokens are kept where an end can take a minute to be seen, and be undone by a refresh under way.
        if (await store.useConnection(Held.parse(ctx.props).connection))
          return handleMcp(request, store);
        const about = `${origin}/.well-known/oauth-protected-resource/mcp`;
        return new Response(null, {
          status: 401,
          headers: {
            "www-authenticate": `Bearer realm="OAuth", error="invalid_token", resource_metadata="${about}"`,
          },
        });
      },
    },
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
    clientRegistrationCallback: ({ clientMetadata }) =>
      JSON.stringify(clientMetadata).length > LARGEST_REGISTRATION
        ? { code: "invalid_client_metadata", description: "Too much to keep", status: 400 }
        : undefined,
    clientIdMetadataDocumentEnabled: true,
    async tokenExchangeCallback({ props }) {
      // An agent that was ended asks to be let in again, rather than refresh for nothing.
      if (!(await store.useConnection(Held.parse(props).connection)))
        throw new OAuthError("invalid_grant", { description: "This access was ended" });
    },
    // Each refresh writes, and ending an access doesn't wait for the token to run out.
    accessTokenTTL: DAY_SECONDS,
    refreshTokenTTL: IDLE_SECONDS,
    refreshTokenIdleTTL: IDLE_SECONDS,
    resourceMetadata: {
      resource: `${origin}/mcp`,
      authorization_servers: [origin],
      resource_name: "Stipula",
    },
    onError: ({ code, status }) => {
      console.warn(JSON.stringify({ event: "oauth_refused", code, status }));
    },
  };
  const oauth = getOAuthApi(options, env);
  const provider = new OAuthProvider(options);
  return {
    fetch: (request: Request, ctx: ExecutionContext) => provider.fetch(request, env, ctx),
    async forget(connection: string) {
      let cursor: string | undefined;
      do {
        const page = await oauth.listUserGrants(DEVELOPER, { cursor });
        for (const { id, metadata } of page.items)
          if (Held.parse(metadata).connection === connection)
            await oauth.revokeGrant(id, DEVELOPER);
        cursor = page.cursor;
      } while (cursor !== undefined);
    },
  };
}

/** The page that waits for the iPhone. It holds a handle that only this browser can use, and is known to the store by its hash. */
async function authorize(
  request: Request,
  oauth: OAuthHelpers,
  store: DurableObjectStub<TaskStore>,
): Promise<Response> {
  const { pathname } = new URL(request.url);
  const language = request.headers.get("accept-language")?.startsWith("ja") ? "ja" : "en";
  const words = WORDS[language];
  try {
    if (request.method === "GET" && pathname !== "/authorize") {
      const state = await store.askingState(pathname.slice("/authorize/".length));
      return Response.json({ state }, { headers: { "cache-control": "no-store" } });
    }
    if (request.method === "GET") {
      const asked = await oauth.parseAuthRequest(request);
      const about = await oauth.describeConsent(asked);
      const { handle, headers } = await oauth.beginConsent(asked);
      const id = await sha256(handle);
      const host = about.redirectHost;
      const name = nameToShow(about.clientName) || host;
      const domain = about.clientDomain ?? null;
      const { code } = await store.askToConnect({ id, name, domain, host });
      const nonce = crypto.randomUUID();
      headers.set("content-type", "text/html; charset=utf-8");
      headers.set("cache-control", "no-store");
      headers.set("referrer-policy", "no-referrer");
      // No form-action: browsers hold the redirect back to the client to it as well.
      headers.set(
        "content-security-policy",
        `default-src 'none'; style-src 'nonce-${nonce}'; script-src 'nonce-${nonce}'; connect-src 'self'; base-uri 'none'; frame-ancestors 'none'`,
      );
      const isLocal = about.redirectIsLoopback;
      const page = { language, name, domain, host, isLocal, code, handle, id, nonce } as const;
      return new Response(waitingPage(page), { headers });
    }
    if (request.method === "POST" && pathname === "/authorize") {
      const handle = await handleIn(request);
      if (handle === undefined) return say(words.outOfDate, 400);
      const id = await sha256(handle);
      const state = await store.askingState(id);
      if (state === "waiting") return say(words.notYet, 409);
      if (state === "refused") {
        const { redirectTo, headers } = await oauth.denyConsent(request, handle);
        return goTo(redirectTo, headers);
      }
      // The browser is checked first, so that another one can't use the allowance up.
      const { request: asked, headers } = await oauth.approveConsent(request, handle);
      const connected = await store.letIn(id);
      if (!connected.ok) return say(words.outOfDate, 400);
      const held: z.infer<typeof Held> = { connection: connected.connection };
      try {
        const { redirectTo } = await oauth.completeAuthorization({
          request: asked,
          userId: DEVELOPER,
          metadata: held,
          scope: asked.scope,
          props: held,
          // Another place where the same agent runs keeps its access, until the developer ends it.
          revokeExistingGrants: false,
        });
        return goTo(redirectTo, headers);
      } catch (error) {
        await store.endConnection(connected.connection);
        throw error;
      }
    }
    return say(words.noPage, 404);
  } catch (error) {
    if (error instanceof AuthorizationError && error.redirectTo)
      return Response.redirect(error.redirectTo, 302);
    if (error instanceof AuthorizationError || error instanceof CimdFetchError)
      return say(words.unknown, 400);
    throw error;
  }
}

/** What our own page sends. Anything else is nobody's handle. */
async function handleIn(request: Request): Promise<string | undefined> {
  const type = request.headers.get("content-type")?.split(";")[0]?.trim().toLowerCase();
  if (type !== "application/x-www-form-urlencoded") return undefined;
  return new URLSearchParams(await request.text()).get("handle") ?? undefined;
}
/** An agent names itself, so nothing in it may hide, turn the text around, or fill the page. */
const nameToShow = (name: string) =>
  Array.from(
    name
      .replace(/\s/g, " ")
      .replace(/[\p{C}\p{Default_Ignorable_Code_Point}\u2800]/gu, "")
      .replace(/ +/g, " ")
      .trim(),
  )
    .slice(0, LONGEST_NAME)
    .join("");
function goTo(address: string, headers: Headers): Response {
  headers.set("location", address);
  return new Response(null, { status: 302, headers });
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
    title: (name: string) => `Allow “<bdi>${name}</bdi>”?`,
    how: "Open Stipula on your iPhone and allow the one with this number.",
    published: (domain: string) => `Published by <b>${domain}</b>.`,
    unchecked: "It gave this name itself, and nobody has checked it.",
    goesTo: (host: string) => `Access goes to <b>${host}</b>.`,
    local:
      "<b>This gives access to an app on this computer.</b> Go on only if you just started it.",
    noScript: "Turn on JavaScript and connect again.",
    notYet: "Not allowed on the iPhone yet. Connect again.",
    outOfDate: "This page is out of date. Connect again.",
    unknown: "This agent could not be checked, or the page is out of date. Connect again.",
    noPage: "No such page.",
  },
  ja: {
    title: (name: string) => `「<bdi>${name}</bdi>」を許可しますか?`,
    how: "iPhoneでStipulaを開き、この番号のものを許可してください。",
    published: (domain: string) => `<b>${domain}</b>が公開しています。`,
    unchecked: "この名前は自分で名乗ったもので、確かめられていません。",
    goesTo: (host: string) => `アクセスは<b>${host}</b>に渡ります。`,
    local:
      "<b>このコンピュータのアプリに、アクセスを渡します。</b>今、自分で始めた時だけ進んでください。",
    noScript: "JavaScriptをオンにして、つなぎ直してください。",
    notYet: "まだiPhoneで許可されていません。つなぎ直してください。",
    outOfDate: "このページは古くなりました。つなぎ直してください。",
    unknown: "このエージェントを確かめられないか、ページが古くなりました。つなぎ直してください。",
    noPage: "このページはありません。",
  },
};
function waitingPage(about: {
  language: keyof typeof WORDS;
  name: string;
  domain: string | null;
  host: string;
  isLocal: boolean;
  code: string;
  handle: string;
  id: string;
  nonce: string;
}): string {
  const { language, domain, isLocal, code, id, nonce } = about;
  const words = WORDS[language];
  return `<!doctype html>
<html lang="${language}"><meta charset="utf-8"><meta name="viewport" content="width=device-width">
<title>Stipula</title>
<style nonce="${nonce}">
:root{color-scheme:light dark;font:17px/1.5 system-ui}
body{max-width:26rem;margin:15vh auto;padding:0 1.5rem;overflow-wrap:anywhere}
output{display:block;font-size:3.5rem;font-weight:600;letter-spacing:.15em;margin:1rem 0}
</style>
<h1>${words.title(escape(about.name))}</h1>
<p>${words.how}</p>
<output>${code}</output>
<p>${domain === null ? words.unchecked : words.published(escape(domain))} ${words.goesTo(escape(about.host))}</p>
${isLocal ? `<p>${words.local}</p>` : ""}
<form method="post" action="/authorize"><input type="hidden" name="handle" value="${escape(about.handle)}"></form>
<noscript>${words.noScript}</noscript>
<script nonce="${nonce}">
const look = async () => {
  const answer = await fetch("/authorize/${id}").then((r) => r.json()).catch(() => undefined);
  if (answer && answer.state !== "waiting") document.forms[0].submit();
  else setTimeout(look, 2000);
};
look();
</script></html>`;
}
