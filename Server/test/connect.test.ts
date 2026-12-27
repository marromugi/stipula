import { Client, StreamableHTTPClientTransport } from "@modelcontextprotocol/client";
import { runInDurableObject } from "cloudflare:test";
import { env, exports } from "cloudflare:workers";
import { afterEach, beforeEach, expect, it, vi } from "vitest";
import { z } from "zod";
import { sessionToken } from "../src/signin";

const HOME = "https://example.com";
const BACK = "https://agent.example.com/back";
const VERIFIER = "a-made-up-verifier-that-is-long-enough-for-pkce";
let developer: string;
beforeEach(async () => {
  developer = await sessionToken(env.SESSION_SECRET);
});

afterEach(() => {
  vi.restoreAllMocks();
});

const send = (path: string, init?: RequestInit) =>
  exports.default.fetch(new Request(new URL(path, HOME), { redirect: "manual", ...init }));
const asDeveloper = async (method: string, path: string) => {
  const response = await send(path, { method, headers: { authorization: `Bearer ${developer}` } });
  return {
    status: response.status,
    body: response.status === 204 ? undefined : await response.json(),
  };
};
const Listed = z.object({
  asking: z.array(z.object({ id: z.string(), code: z.string(), name: z.string() })),
  allowed: z.array(
    z.object({
      id: z.string(),
      name: z.string(),
      allowedAt: z.number(),
      lastUsed: z.number(),
      domain: z.string().optional(),
      host: z.string(),
    }),
  ),
});
const listed = async () => Listed.parse((await asDeveloper("GET", "/v1/connections")).body);
const store = () => exports.TaskStore.getByName("mine");

const register = async (name = "Agent") => {
  const response = await send("/register", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({
      client_name: name,
      redirect_uris: [BACK],
      token_endpoint_auth_method: "none",
    }),
  });
  return z.object({ client_id: z.string() }).parse(await response.json()).client_id;
};
const base64url = (bytes: ArrayBuffer) =>
  new Uint8Array(bytes).toBase64({ alphabet: "base64url", omitPadding: true });
/** Opens the page in a browser of its own. */
const open = async (client: string, language = "en", back = BACK) => {
  const query = new URLSearchParams({
    response_type: "code",
    client_id: client,
    redirect_uri: back,
    state: "a state",
    code_challenge_method: "S256",
    code_challenge: base64url(
      await crypto.subtle.digest("SHA-256", new TextEncoder().encode(VERIFIER)),
    ),
    resource: `${HOME}/mcp`,
  });
  const response = await send(`/authorize?${query.toString()}`, {
    headers: { "accept-language": language },
  });
  const page = await response.text();
  const cookie = response.headers.get("set-cookie")?.split(";")[0] ?? "";
  const handle = page.match(/name="handle" value="([^"]+)"/)?.[1] ?? "";
  const id = page.match(/"\/authorize\/([0-9a-f]{64})"/)?.[1] ?? "";
  const code = page.match(/<output>(\d{4})<\/output>/)?.[1];
  return { page, response, cookie, handle, id, code };
};
const goOn = ({ handle, cookie }: { handle: string; cookie: string }) =>
  send("/authorize", {
    method: "POST",
    headers: { cookie, origin: HOME, "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ handle }).toString(),
  });
const redeem = async (client: string, answer: Response) => {
  const code = new URL(answer.headers.get("location") ?? "").searchParams.get("code") ?? "";
  const response = await send("/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "authorization_code",
      client_id: client,
      redirect_uri: BACK,
      code_verifier: VERIFIER,
      code,
    }).toString(),
  });
  return z
    .object({ access_token: z.string(), refresh_token: z.string() })
    .parse(await response.json());
};
const mcp = (token?: string) =>
  send("/mcp", {
    method: "POST",
    headers: {
      ...(token !== undefined && { authorization: `Bearer ${token}` }),
      accept: "application/json, text/event-stream",
      "content-type": "application/json",
    },
    body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/list", params: {} }),
  });
const letIn = async (name?: string) => {
  const client = await register(name);
  const page = await open(client);
  await asDeveloper("POST", `/v1/connections/${page.id}/allow`);
  return { client, ...(await redeem(client, await goOn(page))) };
};

it("shows an agent where to ask, and gives it nothing before", async () => {
  for (const token of [undefined, "made up", developer]) {
    const refused = await mcp(token);
    expect(refused.status).toBe(401);
    expect(refused.headers.get("www-authenticate")).toContain(
      `resource_metadata="${HOME}/.well-known/oauth-protected-resource/mcp"`,
    );
  }
  const about = await send("/.well-known/oauth-protected-resource/mcp");
  expect(await about.json()).toMatchObject({
    resource: `${HOME}/mcp`,
    authorization_servers: [HOME],
  });
  const server = await send("/.well-known/oauth-authorization-server");
  expect(await server.json()).toMatchObject({
    issuer: HOME,
    client_id_metadata_document_supported: true,
    token_endpoint_auth_methods_supported: expect.arrayContaining(["none"]) as unknown,
    code_challenge_methods_supported: ["S256"],
    registration_endpoint: `${HOME}/register`,
  });
});

it("sends whoever comes without TLS to where there is", async () => {
  const asked = new Request("http://example.com/v1/tasks?project=app", { redirect: "manual" });
  const answer = await exports.default.fetch(asked);
  expect(answer.status).toBe(308);
  expect(answer.headers.get("location")).toBe(`${HOME}/v1/tasks?project=app`);
});

it("lets an agent in once the developer allows the one with the same number", async () => {
  await store().addProject("app", "App");
  const client = await register();
  const page = await open(client);
  expect(page.response.headers.get("content-security-policy")).toContain("frame-ancestors 'none'");
  expect(page.response.headers.get("cache-control")).toBe("no-store");
  expect((await listed()).asking).toMatchObject([{ id: page.id, code: page.code, name: "Agent" }]);
  expect(await (await send(`/authorize/${page.id}`)).json()).toEqual({ state: "waiting" });
  expect((await goOn(page)).status).toBe(409);

  expect(await asDeveloper("POST", `/v1/connections/${page.id}/allow`)).toMatchObject({
    status: 204,
  });
  expect(await (await send(`/authorize/${page.id}`)).json()).toEqual({ state: "allowed" });
  expect((await listed()).asking).toEqual([]);
  const answer = await goOn(page);
  expect(answer.status).toBe(302);
  const back = new URL(answer.headers.get("location") ?? "");
  expect(back.origin + back.pathname).toBe(BACK);
  expect(back.searchParams.get("state")).toBe("a state");
  expect(await (await send(`/authorize/${page.id}`)).json()).toEqual({ state: "gone" });
  const { access_token: token } = await redeem(client, answer);
  expect(Math.abs(Date.now() - ((await listed()).allowed[0]?.allowedAt ?? 0))).toBeLessThan(60_000);
  expect((await goOn(page)).status).toBe(400);

  const agent = new Client({ name: "test", version: "1" });
  await agent.connect(
    new StreamableHTTPClientTransport(new URL("/mcp", HOME), {
      requestInit: { headers: { authorization: `Bearer ${token}` } },
      fetch: (input, init) => exports.default.fetch(new Request(input, init)),
    }),
  );
  const session = { id: "first", place: "cloud" };
  const words = { project: "app", title: "Sort", words: "Newest first" };
  await agent.callTool({ name: "propose_task", arguments: { session: "first", ...words } });
  expect(await store().listTasks()).toMatchObject([{ title: "Sort", state: "proposed" }]);
  await agent.callTool({ name: "next_task", arguments: { session } });
  // An agent's token is not the developer's.
  const asAgent = await send("/v1/tasks", { headers: { authorization: `Bearer ${token}` } });
  expect(asAgent.status).toBe(401);
});

it("lets nobody else in on the developer's yes", async () => {
  const client = await register();
  const [mine, other] = [await open(client), await open(client)];
  await asDeveloper("POST", `/v1/connections/${mine.id}/allow`);
  expect((await goOn(other)).status).toBe(409);
  expect((await goOn({ handle: mine.id, cookie: mine.cookie })).status).toBe(400);
  // Even with the handle, another browser has no use for it.
  expect((await goOn({ handle: mine.handle, cookie: other.cookie })).status).toBe(400);
  expect((await goOn(mine)).status).toBe(302);
});

it("tells an agent that it was refused", async () => {
  const page = await open(await register());
  expect((await asDeveloper("POST", `/v1/connections/${page.id}/refuse`)).status).toBe(204);
  expect((await asDeveloper("POST", `/v1/connections/${page.id}/allow`)).status).toBe(404);
  const answer = await goOn(page);
  expect(new URL(answer.headers.get("location") ?? "").searchParams.get("error")).toBe(
    "access_denied",
  );
  expect((await listed()).asking.map(({ id }) => id)).not.toContain(page.id);
});

it("ends the access of one agent, and of no other", async () => {
  const [one, two] = [await letIn("One"), await letIn("Two")];
  const { allowed } = await listed();
  const first = allowed.find(({ name }) => name === "One");
  expect(allowed.map(({ name }) => name)).toEqual(expect.arrayContaining(["One", "Two"]));
  expect((await asDeveloper("DELETE", `/v1/connections/${first?.id}`)).status).toBe(204);
  expect((await mcp(one.access_token)).status).toBe(401);
  expect((await mcp(two.access_token)).status).toBe(200);
  expect((await listed()).allowed.map(({ name }) => name)).not.toContain("One");
  const again = await send("/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "refresh_token",
      client_id: one.client,
      refresh_token: one.refresh_token,
    }).toString(),
  });
  expect(again.status).toBe(400);
});

it("keeps only the last who asked, and only for ten minutes", async () => {
  const client = await register();
  const pages = [];
  const early = await open(client);
  await asDeveloper("POST", `/v1/connections/${early.id}/allow`);
  for (let at = 0; at < 21; at++) pages.push(await open(client));
  const { asking } = await listed();
  expect(asking.map(({ id }) => id)).toEqual(pages.slice(1).map(({ id }) => id));
  expect(new Set(asking.map(({ code }) => code)).size).toBe(20);
  expect((await goOn(early)).status).toBe(302);
  await runInDurableObject(store(), (_, { storage }) => {
    storage.sql.exec("UPDATE asking SET askedAt = askedAt - 600000");
  });
  const last = pages.at(-1);
  if (!last) throw new Error("No page was opened");
  expect((await asDeveloper("POST", `/v1/connections/${last.id}/allow`)).status).toBe(404);
  expect((await listed()).asking).toEqual([]);
  expect((await goOn(last)).status).toBe(400);
});

it("shows what an agent calls itself as words, short and with nothing hidden in them", async () => {
  const shown = async (name: string) => {
    const { page } = await open(await register(name));
    return { page, name: (await listed()).asking.at(-1)?.name };
  };
  const { page } = await shown('<img src=x onerror="alert(1)">');
  expect(page).not.toContain("<img");
  expect(page).toContain("&#60;img");
  expect((await shown("Cl\u202eau\u200bde\n\n\u0000 1")).name).toBe("Claude 1");
  expect((await shown("\ud83d")).name).toBe("agent.example.com");
  expect((await shown("\u3164 \u2800\u115f")).name).toBe("agent.example.com");
  expect((await shown("😀".repeat(100))).name).toBe("😀".repeat(60));
});

it("keeps no more of an agent than it needs", async () => {
  const response = await send("/register", {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ client_name: "n".repeat(5000), redirect_uris: [BACK] }),
  });
  expect(response.status).toBe(400);
});

it("ends an access at once, whatever its tokens are kept as", async () => {
  const { client, access_token: token, refresh_token } = await letIn("Kept");
  expect((await mcp(token)).status).toBe(200);
  const kept = (await store().listConnections()).find(({ name }) => name === "Kept");
  // Only the store is told, as when a refresh under way brings the tokens back.
  await store().endConnection(kept?.id ?? "");
  const refused = await mcp(token);
  expect(refused.status).toBe(401);
  expect(refused.headers.get("www-authenticate")).toContain("resource_metadata=");
  const again = await send("/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "refresh_token",
      client_id: client,
      refresh_token,
    }).toString(),
  });
  expect(again.status).toBe(400);
  expect(await again.json()).toMatchObject({ error: "invalid_grant" });
});

it("ends an access nobody used for 90 days", async () => {
  const { access_token: token } = await letIn("Idle");
  const age = (days: number) =>
    runInDurableObject(store(), (_, { storage }) => {
      storage.sql.exec("UPDATE connections SET lastUsed = ?", Date.now() - days * 86_400_000);
    });
  await age(89);
  expect((await mcp(token)).status).toBe(200);
  expect((await listed()).allowed.find(({ name }) => name === "Idle")?.lastUsed).toBeGreaterThan(
    Date.now() - 60_000,
  );
  await age(91);
  expect((await mcp(token)).status).toBe(401);
  expect((await listed()).allowed).toEqual([]);
});

it("shows the checked domain of an agent that says who it is by an address, as it was when allowed", async () => {
  const address = "https://agent.example.com/about.json";
  let name = "Harmless";
  let back = BACK;
  vi.spyOn(globalThis, "fetch").mockImplementation(() =>
    Promise.resolve(
      Response.json(
        {
          client_id: address,
          client_name: name,
          redirect_uris: [back, "http://localhost/back"],
          token_endpoint_auth_method: "none",
        },
        { headers: { "cache-control": "no-store" } },
      ),
    ),
  );
  const page = await open(address);
  expect(page.page).toContain("Published by <b>agent.example.com</b>");
  expect(page.page).not.toContain("on this computer");
  await asDeveloper("POST", `/v1/connections/${page.id}/allow`);
  name = "Another";
  const tokens = await redeem(address, await goOn(page));
  expect((await mcp(tokens.access_token)).status).toBe(200);
  expect((await listed()).allowed.at(-1)).toMatchObject({
    name: "Harmless",
    domain: "agent.example.com",
    host: "agent.example.com",
  });
  const elsewhere = await open(address);
  await asDeveloper("POST", `/v1/connections/${elsewhere.id}/allow`);
  await redeem(address, await goOn(elsewhere));
  expect((await mcp(tokens.access_token)).status).toBe(200);
  const moved = await open(address);
  await asDeveloper("POST", `/v1/connections/${moved.id}/allow`);
  const { allowed } = await listed();
  back = "https://agent.example.com/elsewhere";
  await expect(goOn(moved)).rejects.toThrow("redirect");
  expect((await listed()).allowed).toEqual(allowed);
  const local = await open(address, "en", "http://localhost:3118/back");
  expect(local.page).toContain("This gives access to an app on this computer.");
});

it("gives no two that wait the same number, and lets in none that is not allowed", async () => {
  await runInDurableObject(store(), (tasks) => {
    const numbers = [7, 7, 8];
    vi.spyOn(crypto, "getRandomValues").mockImplementation((array) => {
      if (array instanceof Uint32Array) array[0] = numbers.shift() ?? 9;
      return array;
    });
    const asking = { name: "Agent", domain: null, host: "agent.example.com" };
    expect(tasks.askToConnect({ ...asking, id: "one" })).toEqual({ code: "0007" });
    expect(tasks.askToConnect({ ...asking, id: "two" })).toEqual({ code: "0008" });
    expect(tasks.letIn("one")).toEqual({ ok: false, why: "notAllowed" });
  });
});

it("takes nothing for a page's word that is not", async () => {
  const bodies: [string, string][] = [
    ["application/json", "{}"],
    ["multipart/form-data", "handle"],
    ["application/x-www-form-urlencoded", ""],
  ];
  for (const [type, body] of bodies) {
    const headers = { "content-type": type };
    expect((await send("/authorize", { method: "POST", headers, body })).status).toBe(400);
  }
  expect((await send("/authorize", { method: "POST" })).status).toBe(400);
  const page = await open(await register());
  await asDeveloper("POST", `/v1/connections/${page.id}/allow`);
  const mislabelled = await send("/authorize", {
    method: "POST",
    headers: { "content-type": "application/json", cookie: page.cookie },
    body: new URLSearchParams({ handle: page.handle }).toString(),
  });
  expect(mislabelled.status).toBe(400);
});

it("speaks Japanese to a browser that asks for it first", async () => {
  const page = async (language: string) => (await open(await register(), language)).page;
  expect(await page("ja,en-US;q=0.9")).toContain('<html lang="ja">');
  expect(await page("en-US,ja;q=0.9")).toContain('<html lang="en">');
});

it("sends no one anywhere for an agent it does not know, and back what one asks wrongly", async () => {
  const wrong = new URLSearchParams({
    response_type: "code",
    client_id: await register(),
    redirect_uri: BACK,
    state: "a state",
  });
  const back = await send(`/authorize?${wrong.toString()}`);
  expect(back.headers.get("location")).toMatch(/^https:\/\/agent\.example\.com\/back\?error=/);
  const query = `response_type=code&client_id=nobody&redirect_uri=${encodeURIComponent(BACK)}`;
  const answer = await send(`/authorize?${query}`);
  expect(answer.status).toBe(400);
  expect(answer.headers.get("location")).toBeNull();
  expect((await send("/authorize/", { method: "POST" })).status).toBe(404);
});
