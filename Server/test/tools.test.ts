import { Client, StreamableHTTPClientTransport } from "@modelcontextprotocol/client";
import { runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { beforeEach, expect, it, vi } from "vitest";
import { z } from "zod";
import type { TaskStore } from "../src/store";
import { handleMcp } from "../src/tools";

let count = 0;
let store: DurableObjectStub<TaskStore>;
let client: Client;
const send = (input: string | URL | Request, init?: RequestInit) =>
  handleMcp(new Request(input, init), store);
beforeEach(async () => {
  store = exports.TaskStore.getByName(`tools-${count++}`);
  await store.addProject("app", "App");
  await store.addTask({ project: "app", title: "Sort the list", words: "Newest first" });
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

it("offers thirteen tools, and says how to work with them", async () => {
  const { tools } = await client.listTools();
  expect(tools.map(({ name }) => name).toSorted()).toEqual([
    "add_project",
    "ask",
    "check_in",
    "claim_task",
    "end_task",
    "list_tasks",
    "next_task",
    "propose_task",
    "read_task",
    "record_agreement",
    "record_decision",
    "stop_waiting",
    "wait_for",
  ]);
  const reading = tools.filter(({ annotations }) => annotations?.readOnlyHint);
  expect(reading.map(({ name }) => name)).toEqual(["list_tasks", "read_task"]);
  const destroying = tools.filter(({ annotations }) => annotations?.destructiveHint !== false);
  expect(destroying).toEqual(reading);
  expect(client.getInstructions()).toContain("claim_task");
});

it("takes a task from its claim to its end, with an answer on the way", async () => {
  const page = "https://example.com/tree/sort";
  expect(await refusal("claim_task", { ...claiming, branch_url: "tel:1" })).toBe(true);
  expect(await call("claim_task", { ...claiming, branch_url: page })).toMatchObject({
    ok: true,
    claim: 1,
    overlaps: [],
  });
  expect(await call("list_tasks", { project: "app" })).toMatchObject([
    {
      id: "app-1",
      holder: {
        session: "first",
        place: "cloud",
        url: session.url,
        branch: "sort",
        branchUrl: page,
      },
    },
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
  expect(await store.openQuestions()).toMatchObject([asked]);
  await store.answer(1, "Newest");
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

it("keeps a change unread when the number read is another task's", async () => {
  await call("claim_task", claiming);
  await store.editTask("app-1", 1, { title: "Sort the list", words: "Oldest first" });
  await store.addTask({ project: "app", title: "Other", words: "Other" });
  const seen = (await store.history()).at(-1)?.seq;
  const unread = [{ kind: "taskAdded" }, { kind: "taskEdited" }];
  expect(await call("check_in", { claim: 1, seen })).toMatchObject({ unread });
  await store.editTask("app-1", 2, { title: "Sort the list", words: "Newest first" });
  expect(await call("check_in", { claim: 1, seen })).toMatchObject({
    unread: [...unread, unread[1]],
  });
  const added = (await store.readTask("app-1"))?.history[0]?.seq;
  expect(await call("check_in", { claim: 1, seen: added })).toMatchObject({
    unread: [unread[1], unread[1]],
  });
  const edit = (await store.readTask("app-1"))?.history.at(-1)?.seq;
  const made = { claim: 1, what: "Use an index", why: "Faster" };
  expect(await call("record_decision", { ...made, seen: edit })).toMatchObject({ unread: [] });
});

it("takes over a claim that is named, and tells who holds it otherwise", async () => {
  await call("claim_task", claiming);
  const second = { ...claiming, session: { id: "second", place: "mac" } };
  expect(await call("claim_task", second)).toMatchObject({ why: "taken", holder: { claim: 1 } });
  const take_over = { claim: 1, why: "its machine is gone" };
  expect(await call("claim_task", { ...second, take_over })).toMatchObject({ ok: true, claim: 2 });
  await store.addTask({ project: "app", title: "Other", words: "Other" });
  const near = { ...claiming, task: "app-2", touches: ["src"] };
  expect(await call("claim_task", near)).toMatchObject({
    overlaps: [{ session: "second", touches: ["src/list"] }],
  });
  expect((await store.history()).find(({ kind }) => kind === "claimEnded")).toMatchObject({
    writer: "session:second",
    detail: { why: take_over.why },
  });
});

it("waits for what has to be done first, and takes up the task again after it", async () => {
  const who = { session };
  expect(await call("next_task", { ...who, project: "none" })).toMatchObject({ why: "nothing" });
  expect(await call("next_task", { ...who, project: "app" })).toMatchObject({
    claim: 1,
    task: { id: "app-1" },
  });
  const page = "https://example.com/tree/sort";
  const moved = { claim: 1, note: "started", branch: "sort", touches: ["src/list"] };
  expect(await refusal("check_in", { ...moved, branch_url: "http://example.com/sort" })).toBe(true);
  expect(await call("check_in", { claim: 1, branch: "sort", branch_url: page })).toMatchObject({
    ok: true,
  });
  expect(await call("check_in", moved)).toMatchObject({ ok: true, overlaps: [] });
  expect((await store.readTask("app-1"))?.holder).toMatchObject({
    branch: "sort",
    branchUrl: page,
    touches: ["src/list"],
  });
  const found = { session: "first", project: "app", parent: "app-1", title: "Index", words: "W" };
  await call("propose_task", found);
  await call("propose_task", { ...found, title: "Tidy", waits_for: ["app-1"] });
  expect(await store.unread(1)).toMatchObject({ unread: [{ kind: "taskAdded" }] });
  const waiting = { claim: 1, seen: 2, on: { task: "app-2" }, why: "needs the index" };
  expect(await call("wait_for", waiting)).toMatchObject({ ok: true, wait: 2, unread: [] });
  const until = "2999-01-01T09:00:00+09:00";
  expect(await call("wait_for", { ...waiting, on: { until } })).toMatchObject({ wait: 3 });
  expect((await store.readTask("app-1"))?.waits).toMatchObject([
    { onTask: "app-2", why: "needs the index", writer: "session:first" },
    { until: Date.parse(until) },
  ]);
  await store.editTask("app-1", 1, { title: "Sort", words: "Oldest first" });
  const seenEdit = (await store.history()).at(-1)?.seq;
  const stopping = { claim: 1, seen: seenEdit, wait: 3, why: "no need" };
  expect(await call("stop_waiting", stopping)).toMatchObject({ ok: true, unread: [] });
  expect((await store.history()).at(-1)).toMatchObject({
    kind: "waitRemoved",
    detail: { wait: 3, why: "no need" },
  });
  await call("end_task", { claim: 1, outcome: "released", summary: "waits" });
  expect(await call("next_task", who)).toMatchObject({ claim: 2, task: { id: "app-2" } });
  expect(await call("next_task", who)).toEqual({ ok: false, why: "nothing" });
  const seen = (await store.history()).at(-1)?.seq;
  const seenHere = (await store.readTask("app-2"))?.history.at(-1)?.seq;
  expect(seen).toBe(seenHere);
  await call("end_task", { claim: 2, seen, outcome: "done", summary: "built" });
  expect(await call("list_tasks", {})).toMatchObject([
    { id: "app-1", isStartable: true, waits: [] },
    { id: "app-3", isStartable: false, waits: [{ onTask: "app-1" }] },
  ]);
});

it("tells the developer's words from the session's own", async () => {
  await call("claim_task", claiming);
  const made = { claim: 1, what: "Use an index", why: "Faster" };
  await call("record_decision", made);
  const proposal = "An index makes it faster. Shall I?";
  const agreed = { ...made, quote: "use it", proposal, settles: { decision: 1 } };
  await call("record_agreement", agreed);
  expect(await call("record_decision", { ...made, settles: { decision: 2 } })).toMatchObject({
    why: "developersToAnswer",
  });
  const note = { note: "Opened it", needs: "Look at it" };
  await call("check_in", { claim: 1, ...note });
  expect((await store.readTask("app-1"))?.history.at(-1)).toMatchObject({ detail: note });
  await call("record_decision", { ...made, what: "Merge", quote: "go", is_permission: true });
  expect((await store.readTask("app-1"))?.agreements.at(-1)).toMatchObject({ isPermission: true });
  await call("ask", { claim: 1, words: "Which order?", options: [], kind: "direction" });
  const heard = {
    claim: 1,
    what: "Newest",
    why: "As asked",
    quote: "newest",
    settles: { question: 1 },
  };
  await call("record_agreement", heard);
  await call("record_agreement", { ...made, what: "Delete", quote: "go", is_permission: true });
  await call("record_decision", { ...made, what: "By name" });
  const read = await store.readTask("app-1");
  expect(read?.decisions).toMatchObject([{ what: "By name", source: "session" }]);
  expect(read?.agreements).toMatchObject([
    { what: made.what, why: made.why, source: "heard", quote: "use it", proposal, replaces: 1 },
    { what: "Merge", why: made.why, source: "heard", quote: "go", isPermission: true },
    { what: "Newest", why: "As asked", source: "heard", quote: "newest" },
    { what: "Delete", source: "heard", quote: "go", isPermission: true },
  ]);
  expect(await store.openQuestions()).toEqual([]);
  const found = { project: "app", title: "Search", words: "By name" };
  const propose = (more: object) => call("propose_task", { session: "first", ...found, ...more });
  expect(await propose({})).toMatchObject({ task: "app-2", state: "proposed" });
  expect(await propose({ quote: "do it" })).toMatchObject({ state: "ready" });
  expect(await propose({ parent: "app-1" })).toMatchObject({ state: "ready" });
  for (const [index, kind] of ["add", "fix", "polish", "study"].entries()) {
    await propose({ kind });
    expect((await store.readTask(`app-${index + 5}`))?.task).toMatchObject({ kind });
  }
  expect((await store.readTask("app-2"))?.task).toMatchObject({ kind: null });
  const { project: _, ...words } = found;
  expect((await store.history()).slice(-7, -4)).toMatchObject([
    { writer: "session:first", detail: { ...words, state: "proposed" } },
    { writer: "session:first", detail: { ...words, quote: "do it" } },
    { writer: "session:first", detail: { ...words, parent: "app-1" } },
  ]);
});

it("adds a project, which takes tasks from then on", async () => {
  const task = { session: "first", project: "other", title: "T", words: "W" };
  expect(await call("propose_task", task)).toEqual({ ok: false, why: "noSuchProject" });
  const added = { session: "first", id: "other", name: " Another " };
  expect(await call("add_project", added)).toEqual({ ok: true });
  expect((await store.history()).at(-1)).toMatchObject({
    writer: "session:first",
    task: null,
    kind: "projectAdded",
    detail: { id: "other", name: "Another" },
  });
  expect(await call("propose_task", task)).toMatchObject({ ok: true, task: "other-1" });

  const before = await store.history();
  expect(await call("add_project", { ...added, name: "Again" })).toEqual({
    ok: false,
    why: "taken",
  });
  for (const wrong of [
    { id: "Other" },
    { id: "my-app" },
    { id: "1app" },
    { id: "a".repeat(21) },
    { id: "new", name: " " },
    { id: "new", session: "" },
    { id: "new", session: undefined },
  ])
    expect(await refusal("add_project", { ...added, ...wrong })).toBe(true);
  expect(await store.history()).toEqual(before);
  expect(await store.listProjects()).toEqual([
    { id: "app", name: "App" },
    { id: "other", name: "Another" },
  ]);
});

it("takes nothing that is empty, out of range or half said, and writes nothing then", async () => {
  await call("claim_task", claiming);
  const before = await store.history();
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
    refusal("propose_task", {
      session: "first",
      project: "app",
      title: "T",
      words: "W",
      kind: "other",
    }),
    refusal("record_decision", { ...made, quote: "" }),
    refusal("record_decision", { ...made, settles: { decision: 1, question: 1 } }),
    refusal("ask", { ...asked, recommended: 1 }),
    refusal("ask", { ...asked, options: [], recommended: 0 }),
    refusal("ask", { ...asked, recommended: -1 }),
    refusal("ask", { ...asked, options: ["1", "2", "3", "4", "5", "6", "7"] }),
    refusal("ask", { ...asked, kind: "other" }),
    refusal("ask", { ...asked, kind: "direction", permits: 0 }),
    refusal("ask", { ...asked, kind: "approval", permits: 1 }),
    refusal("record_decision", { ...made, is_permission: true }),
    refusal("record_agreement", made),
    refusal("record_agreement", { ...made, quote: "yes", task: "app-1", session }),
    refusal("record_agreement", { what: "A", why: "B", quote: "yes", task: "app-1" }),
    refusal("record_agreement", { ...made, quote: "yes", proposal: " " }),
    refusal("claim_task", { ...claiming, session: { ...session, url: "javascript:alert(1)" } }),
    refusal("claim_task", { ...claiming, take_over: { claim: 1, why: "" } }),
    refusal("end_task", { claim: 1, outcome: "done", summary: "" }),
    refusal("check_in", { claim: 1, summary: "a note under another name" }),
    refusal("check_in", { claim: 1, needs: "Merge it" }),
    refusal("record_decision", { ...made, qoute: "yes" }),
    refusal("wait_for", { claim: 1, on: {}, why: "?" }),
    refusal("wait_for", { claim: 1, on: { until: "tomorrow" }, why: "?" }),
    refusal("wait_for", {
      claim: 1,
      on: { task: "app-1", until: "2999-01-01T00:00:00Z" },
      why: "?",
    }),
  ]);
  expect(refused).toEqual(refused.map(() => true));
  expect(await store.history()).toEqual(before);
  const most = { ...asked, options: ["1", "2", "3", "4", "5", "6"] };
  expect(await call("ask", most)).toMatchObject({ ok: true });
  expect(await call("read_task", { task: "app-9" })).toEqual({ ok: false, why: "notFound" });
});

it("takes no argument it does not know, in any tool", async () => {
  const objectsIn = (schema: unknown): object[] => {
    if (typeof schema !== "object" || schema === null) return [];
    const inside = Object.values(schema).flatMap(objectsIn);
    return "type" in schema && schema.type === "object" ? [schema, ...inside] : inside;
  };
  const { tools } = await client.listTools();
  const objects = tools.flatMap(({ inputSchema }) => objectsIn(inputSchema));
  expect(objects.length).toBeGreaterThan(tools.length);
  expect(objects).toEqual(objects.map((schema) => ({ ...schema, additionalProperties: false })));
});

it("lets go of a task with something unread, for another to carry on", async () => {
  await call("claim_task", claiming);
  const ending = { claim: 1, outcome: "released", summary: "half way" };
  expect(await call("end_task", ending)).toMatchObject({ ok: true });
  expect(await store.listTasks()).toMatchObject([{ id: "app-1", state: "ready" }]);
});

it("logs a bug by its kind, and tells nothing of what it said", async () => {
  const log = vi.spyOn(console, "error").mockReturnValue();
  await runInDurableObject(store, (_, { storage }) => {
    storage.sql.exec("DROP INDEX eventsOfTask; DROP TABLE events");
  });
  const failed = await client.callTool({ name: "read_task", arguments: { task: "app-1" } });
  expect(failed.isError).toBe(true);
  expect(JSON.stringify(failed)).not.toContain("events");
  expect(log.mock.calls).toEqual([[JSON.stringify({ event: "tool_failed", error: "Error" })]]);
});

it("writes an agreement again on a task that nobody holds, also while it waits", async () => {
  await store.addTask({ project: "app", title: "First", words: "W" });
  await call("claim_task", claiming);
  const agreed = { what: "By date", why: "Asked", quote: "yes" };
  await call("record_agreement", { claim: 1, ...agreed });
  await call("wait_for", { claim: 1, on: { task: "app-2" }, why: "Needs it" });
  const again = {
    ...agreed,
    task: "app-1",
    session,
    what: "By name",
    quote: "by name, I meant",
    settles: { decision: 1 },
  };
  expect(await call("record_agreement", again)).toMatchObject({ why: "taken" });
  await call("end_task", { claim: 1, outcome: "released", summary: "waits" });
  expect(await call("record_agreement", again)).toEqual({ ok: true, decision: 2 });
  expect(await store.readTask("app-1")).toMatchObject({
    agreements: [{ what: "By name", replaces: 1, session: { id: session.id } }],
  });
  await store.dropTask("app-1");
  const later = { ...again, settles: { decision: 2 } };
  expect(await call("record_agreement", later)).toEqual({ ok: false, why: "over" });
  expect(await call("record_agreement", { ...later, task: "app-9" })).toMatchObject({
    why: "notFound",
  });
});
