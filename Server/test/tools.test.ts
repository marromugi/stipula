import { Client, StreamableHTTPClientTransport } from "@modelcontextprotocol/client";
import { exports } from "cloudflare:workers";
import { beforeEach, expect, it } from "vitest";
import { z } from "zod";
import type { Ledger } from "../src/ledger";
import { handleMcp } from "../src/tools";

let count = 0;
let ledger: DurableObjectStub<Ledger>;
let client: Client;
const send = (input: string | URL | Request, init?: RequestInit) =>
  handleMcp(new Request(input, init), ledger);
beforeEach(async () => {
  ledger = exports.Ledger.getByName(`tools-${count++}`);
  await ledger.addProject("app", "App");
  await ledger.addTask({ project: "app", title: "Sort the list", words: "Newest first" });
  client = new Client({ name: "test", version: "1" });
  await client.connect(
    new StreamableHTTPClientTransport(new URL("https://example.com/mcp"), { fetch: send }),
  );
});

const Said = z.object({ content: z.tuple([z.object({ text: z.string() })]) });
const call = async (name: string, input: object) => {
  const { content } = Said.parse(await client.callTool({ name, arguments: { ...input } }));
  return JSON.parse(content[0].text) as unknown;
};
/** What the tool says when it does not take what it is given. */
const refusal = async (name: string, input: object) =>
  (await client.callTool({ name, arguments: { ...input } })).isError;

const session = { id: "first", place: "cloud", url: "https://example.com/first" };
const claiming = { session, task: "app-1", branch: "sort", touches: ["src/list"] };

it("offers eight tools, and says how to work with them", async () => {
  const { tools } = await client.listTools();
  expect(tools.map(({ name }) => name).toSorted()).toEqual([
    "ask",
    "check_in",
    "claim_task",
    "end_task",
    "list_tasks",
    "propose_task",
    "read_task",
    "record_decision",
  ]);
  const reading = tools.filter(({ annotations }) => annotations?.readOnlyHint);
  expect(reading.map(({ name }) => name)).toEqual(["list_tasks", "read_task"]);
  expect(client.getInstructions()).toContain("claim_task");
});

it("takes a task from its claim to its end, with an answer on the way", async () => {
  expect(await call("claim_task", claiming)).toMatchObject({ ok: true, claim: 1, overlaps: [] });
  expect(await call("list_tasks", { project: "app" })).toMatchObject([
    { id: "app-1", holder: { session: "first", place: "cloud", url: session.url, branch: "sort" } },
  ]);
  expect(await call("list_tasks", { project: "none" })).toEqual([]);
  const asked = {
    words: "Which order?",
    options: ["Newest", "Oldest"],
    recommended: 1,
    kind: "approval",
  };
  expect(await call("ask", { claim: 1, seen: 2, ...asked })).toMatchObject({
    question: 1,
    unread: [],
  });
  expect(await ledger.openQuestions()).toMatchObject([asked]);
  await ledger.answer(1, "Newest");
  const told = z
    .object({
      unread: z.array(z.object({ seq: z.number(), detail: z.object({ what: z.string() }) })),
    })
    .parse(await call("check_in", { claim: 1, note: "half way" }));
  expect(told.unread.map(({ detail }) => detail.what)).toEqual(["Newest"]);
  const ending = { claim: 1, outcome: "done", summary: "sorted" };
  expect(await call("end_task", ending)).toMatchObject({ ok: false, why: "unread" });
  expect(await call("end_task", { ...ending, seen: told.unread[0]?.seq })).toMatchObject({
    ok: true,
  });
  expect(await call("read_task", { task: "app-1" })).toMatchObject({
    task: { state: "done" },
    history: expect.arrayContaining([
      expect.objectContaining({ kind: "noted", detail: { note: "half way" } }),
      expect.objectContaining({ kind: "claimEnded", detail: { claim: 1, why: "sorted" } }),
    ]),
  });
});

it("takes over a claim that is named, and tells who holds it otherwise", async () => {
  await call("claim_task", claiming);
  const second = { ...claiming, session: { id: "second", place: "mac" } };
  expect(await call("claim_task", second)).toMatchObject({ why: "taken", holder: { claim: 1 } });
  const take_over = { claim: 1, why: "its machine is gone" };
  expect(await call("claim_task", { ...second, take_over })).toMatchObject({ ok: true, claim: 2 });
});

it("tells the developer's words from the session's own", async () => {
  await call("claim_task", claiming);
  const made = { claim: 1, what: "Use an index", why: "Faster" };
  await call("record_decision", made);
  await call("record_decision", { ...made, quote: "use it", settles: { decision: 1 } });
  expect((await ledger.readTask("app-1"))?.decisions).toMatchObject([
    { source: "heard", quote: "use it", replaces: 1 },
  ]);
  const found = { session: "first", project: "app", title: "Search", words: "By name" };
  expect(await call("propose_task", found)).toMatchObject({ task: "app-2", state: "proposed" });
  expect(await call("propose_task", { ...found, quote: "do it" })).toMatchObject({
    state: "ready",
  });
  expect(await call("propose_task", { ...found, parent: "app-1" })).toMatchObject({
    state: "ready",
  });
});

it("takes nothing that is empty, out of range or half said, and writes nothing then", async () => {
  await call("claim_task", claiming);
  const before = await ledger.history();
  const made = { claim: 1, what: "Use an index", why: "Faster" };
  const asked = { claim: 1, words: "?", options: ["Yes"], kind: "direction" };
  const refused = await Promise.all([
    refusal("propose_task", {
      session: "first",
      project: "app",
      title: "T",
      words: "W",
      quote: " ",
    }),
    refusal("record_decision", { ...made, quote: "" }),
    refusal("record_decision", { ...made, settles: { decision: 1, question: 1 } }),
    refusal("ask", { ...asked, recommended: 1 }),
    refusal("ask", { ...asked, options: [], recommended: 0 }),
    refusal("ask", { ...asked, kind: "other" }),
    refusal("claim_task", { ...claiming, session: { ...session, url: "javascript:alert(1)" } }),
    refusal("claim_task", { ...claiming, take_over: { claim: 1, why: "" } }),
    refusal("end_task", { claim: 1, outcome: "done", summary: "" }),
  ]);
  expect(refused).toEqual(refused.map(() => true));
  expect(await ledger.history()).toEqual(before);
  expect(await call("read_task", { task: "app-9" })).toEqual({ ok: false, why: "notFound" });
});

it("is still not reached from outside", async () => {
  expect((await exports.default.fetch("https://example.com/mcp", { method: "POST" })).status).toBe(
    404,
  );
});
