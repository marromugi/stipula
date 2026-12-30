import { runInDurableObject } from "cloudflare:test";
import { env, exports } from "cloudflare:workers";
import { beforeEach, expect, it, vi } from "vitest";
import { appFor } from "../src/app";
import type { TaskStore } from "../src/store";
import { sessionToken } from "../src/signin";

let count = 0;
let store: DurableObjectStub<TaskStore>;
let app: ReturnType<typeof appFor>;
let developer: string;
beforeEach(async () => {
  store = exports.TaskStore.getByName(`app-${count++}`);
  app = appFor(store, () => Promise.resolve(), env);
  developer = await sessionToken(env.SESSION_SECRET);
});

/** The status, with what came back when anything did. */
const send = async (method: string, path: string, body?: unknown, token = developer) => {
  const response = await app.request(path, {
    method,
    headers: {
      authorization: `Bearer ${token}`,
      ...(body !== undefined && { "content-type": "application/json" }),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const said = await response.text();
  return said === "" ? [response.status] : [response.status, JSON.parse(said) as unknown];
};
const raw = async (path: string, body: BodyInit, type?: string) => {
  const headers = { authorization: `Bearer ${developer}`, ...(type && { "content-type": type }) };
  return (await app.request(path, { method: "POST", headers, body })).status;
};
const words = { title: "Sort the list", words: "Newest first" };
const start = async () => {
  await send("POST", "/v1/projects", { id: "app", name: "App" });
  await send("POST", "/v1/tasks", { project: "app", ...words });
};
const branchUrl = "https://example.com/tree/sort";
const claim = async () => {
  const session = { id: "first", place: "cloud", url: "https://example.com/first" };
  await store.claimTask(session, { task: "app-1", branch: "sort", branchUrl, touches: ["src"] });
};
const holder = {
  claim: 1,
  session: "first",
  place: "cloud",
  branch: "sort",
  branchUrl,
  touches: ["src"],
};

it("does nothing for anyone but the developer, on any path", async () => {
  await start();
  const before = await store.history();
  const paths = Object.entries(
    app.getOpenAPI31Document({ openapi: "3.1.0", info: { title: "", version: "" } }).paths ?? {},
  );
  const all = paths
    .flatMap(([path, methods]) =>
      Object.keys(methods).map((method) => ({ method: method.toUpperCase(), path })),
    )
    .filter(({ path }) => path !== "/v1/sessions");
  expect(all).toHaveLength(19);
  for (const { method, path } of all) {
    const at = path
      .replace("{task}", "app-1")
      .replace("{project}", "app")
      .replace("{question}", "1")
      .replace("{wait}", "1")
      .replace("{connection}", "1");
    const body = method === "GET" ? undefined : {};
    expect(await send(method, at, body, "someone")).toEqual([401, { code: "signedOut" }]);
  }
  expect(await store.history()).toEqual(before);
});

it("adds projects and tasks, and lists them", async () => {
  await start();
  const app1 = { id: "app", name: "App" };
  expect(await send("POST", "/v1/projects", app1)).toEqual([409, { code: "taken" }]);
  expect(await send("POST", "/v1/projects", { id: "other", name: "Another" })).toEqual([204]);
  expect(await send("GET", "/v1/projects")).toEqual([
    200,
    { projects: [app1, { id: "other", name: "Another" }] },
  ]);
  const part = { project: "app", parent: "app-1", ...words };
  expect(await send("POST", "/v1/tasks", part)).toEqual([201, { task: "app-2" }]);
  expect(await send("POST", "/v1/tasks", { ...part, project: "other" })).toEqual([
    404,
    { code: "notFound" },
  ]);
  expect(await send("POST", "/v1/tasks", { project: "none", ...words })).toEqual([
    404,
    { code: "notFound" },
  ]);
  await claim();
  const task = { id: "app-1", project: "app", ...words, version: 1, state: "ready" };
  expect(await send("GET", "/v1/tasks?project=app")).toMatchObject([
    200,
    {
      tasks: [
        { task, holder, isAsked: false, waits: [], isStartable: false },
        { isStartable: true, task: { id: "app-2", parent: "app-1" } },
      ],
    },
  ]);
  expect(await send("GET", "/v1/tasks?project=other")).toEqual([200, { tasks: [] }]);
});

it("keeps how a project looks, without a word in the history", async () => {
  await start();
  await send("POST", "/v1/projects", { id: "other", name: "Another" });
  const before = await store.history();
  const look = { icon: "coffee-bean", color: "orange" };
  expect(await send("PUT", "/v1/projects/app/look", look)).toEqual([204]);
  expect(await send("GET", "/v1/projects")).toEqual([
    200,
    {
      projects: [
        { id: "app", name: "App", look },
        { id: "other", name: "Another" },
      ],
    },
  ]);
  expect(await send("PUT", "/v1/projects/none/look", look)).toEqual([404, { code: "notFound" }]);
  for (const wrong of [{ icon: "leaf" }, { ...look, color: "brown" }, { ...look, icon: "../a" }])
    expect(await send("PUT", "/v1/projects/app/look", wrong)).toEqual([400, { code: "invalid" }]);
  expect(await store.history()).toEqual(before);
});

it("says what sort of work a task is, when its session did", async () => {
  await start();
  await store.proposeTask("first", { project: "app", ...words, kind: "fix" });
  const [, list] = await send("GET", "/v1/tasks");
  expect(list).toMatchObject({ tasks: [{ task: { id: "app-1" } }, { task: { kind: "fix" } }] });
  expect(JSON.stringify(list).match(/"kind"/g)).toHaveLength(1);
});

it("changes a task from the version that was seen, and ends it", async () => {
  await start();
  const edit = { version: 1, title: "Sort", words: "Oldest first" };
  expect(await send("PUT", "/v1/tasks/app-1", edit)).toEqual([204]);
  expect(await send("PUT", "/v1/tasks/app-1", edit)).toEqual([409, { code: "changedSince" }]);
  expect(await send("PUT", "/v1/tasks/app-9", edit)).toEqual([404, { code: "notFound" }]);
  expect(await send("POST", "/v1/tasks/app-1/release")).toEqual([409, { code: "notHeld" }]);
  await claim();
  expect(await send("POST", "/v1/tasks/app-1/release")).toEqual([204]);
  expect(await store.checkIn(1)).toMatchObject({ why: "ended" });
  expect(await send("POST", "/v1/tasks/app-1/drop")).toEqual([204]);
  expect(await send("POST", "/v1/tasks/app-1/drop")).toEqual([409, { code: "over" }]);
  expect(await send("POST", "/v1/tasks/app-9/drop")).toEqual([404, { code: "notFound" }]);
  expect(await send("GET", "/v1/tasks/app-1")).toMatchObject([
    200,
    { task: { title: "Sort", words: "Oldest first", version: 2, state: "dropped" } },
  ]);
  expect(await send("GET", "/v1/tasks/app-9")).toEqual([404, { code: "notFound" }]);
});

it("holds a task up until another is done, and lets it go", async () => {
  await start();
  const second = { project: "app", ...words, waitsFor: ["app-1"] };
  expect(await send("POST", "/v1/tasks", second)).toEqual([201, { task: "app-2" }]);
  expect(await send("POST", "/v1/tasks", { ...second, waitsFor: ["app-9"] })).toEqual([
    404,
    { code: "notFound" },
  ]);
  const held = { id: 1, task: "app-2", onTask: "app-1", why: "", writer: "developer" };
  const waits = [{ ...held, isBroken: false }];
  expect(await send("GET", "/v1/tasks")).toMatchObject([
    200,
    { tasks: [{ isStartable: true }, { waits, isStartable: false }] },
  ]);
  expect(await send("GET", "/v1/tasks/app-2")).toMatchObject([200, { waits }]);
  const path = "/v1/tasks/app-1/waits";
  expect(await send("POST", path, { onTask: "app-2" })).toEqual([409, { code: "circular" }]);
  expect(await send("POST", path, { onTask: "app-9" })).toEqual([404, { code: "notFound" }]);
  expect(await send("DELETE", "/v1/waits/1")).toEqual([204]);
  expect(await send("DELETE", "/v1/waits/1")).toEqual([404, { code: "notFound" }]);
  expect(await send("POST", path, { onTask: "app-2", why: "after" })).toEqual([201, { wait: 2 }]);
  await send("POST", "/v1/tasks/app-2/drop");
  expect(await send("GET", "/v1/tasks/app-1")).toMatchObject([
    200,
    { waits: [{ why: "after", isBroken: true }] },
  ]);
  expect(await send("POST", path, { onTask: "app-2" })).toEqual([409, { code: "overAlready" }]);
  expect(await send("POST", "/v1/tasks/app-2/waits", { onTask: "app-1" })).toEqual([
    409,
    { code: "over" },
  ]);
});

it("says yes to what a session proposed", async () => {
  await start();
  await store.proposeTask("first", { project: "app", ...words });
  expect(await send("POST", "/v1/tasks/app-2/accept")).toEqual([204]);
  expect(await send("POST", "/v1/tasks/app-2/accept")).toEqual([409, { code: "notProposed" }]);
  expect(await send("POST", "/v1/tasks/app-9/accept")).toEqual([404, { code: "notFound" }]);
  expect(await store.listTasks()).toMatchObject([{}, { id: "app-2", state: "ready" }]);
});

it("answers a question, and again only over the answer that was seen", async () => {
  await start();
  await claim();
  const asked = {
    words: "Order?",
    options: ["Newest", "Oldest"],
    recommended: 1,
    kind: "approval",
  } as const;
  await store.ask(1, { ...asked, options: [...asked.options] });
  expect(await send("GET", "/v1/questions")).toEqual([
    200,
    { questions: [{ id: 1, task: "app-1", ...asked }] },
  ]);
  const path = "/v1/questions/1/answer";
  expect(await send("PUT", path, { what: "Newest" })).toEqual([200, { decision: 1 }]);
  expect(await send("GET", "/v1/questions")).toEqual([200, { questions: [] }]);
  const again = { what: "Oldest" };
  expect(await send("PUT", path, again)).toEqual([409, { code: "changedSince" }]);
  expect(await send("PUT", path, { ...again, standing: 1 })).toEqual([200, { decision: 2 }]);
  expect(await send("PUT", "/v1/questions/9/answer", again)).toEqual([404, { code: "notFound" }]);
  expect(await send("GET", "/v1/tasks/app-1")).toMatchObject([
    200,
    {
      holder,
      agreements: [
        {
          id: 2,
          what: "Oldest",
          source: "developer",
          replaces: 1,
          session: { id: "first", place: "cloud" },
        },
      ],
      decisions: [],
      questions: [{ decision: 2 }],
    },
  ]);
});

it("takes a request as clients send it: with a charset, with an empty body, and up to 256 KiB", async () => {
  await start();
  const json = "application/json; charset=utf-8";
  const title = { project: "app", title: "T" };
  expect(await raw("/v1/tasks", JSON.stringify({ ...title, words: "W" }), json)).toBe(201);
  expect(await raw("/v1/tasks/app-2/drop", new Uint8Array())).toBe(204);
  const sized = (size: number) => {
    const empty = JSON.stringify({ ...title, words: "W", more: "" });
    return empty.replace('"more":""', `"more":"${"m".repeat(size - empty.length)}"`);
  };
  expect(await raw("/v1/tasks", sized(256 * 1024), json)).toBe(201);
  expect(await raw("/v1/tasks", sized(256 * 1024 + 1), json)).toBe(413);
});

it("gives the history in parts", async () => {
  await start();
  await runInDurableObject(store, (_, { storage }) => {
    storage.sql.exec(
      `WITH RECURSIVE n (i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 999)
       INSERT INTO events (at, writer, kind, task, detail) SELECT i, 'session:first', 'noted', 'app-1', '{"note":"n"}' FROM n`,
    );
  });
  // The first is on no task, and says so by leaving it out.
  const events = (await store.history(0, 2000)).map(({ task, ...event }) =>
    task === null ? event : { ...event, task },
  );
  expect(await send("GET", "/v1/history")).toEqual([
    200,
    { events: events.slice(0, 1000), isComplete: false },
  ]);
  expect(await send("GET", "/v1/history?after=1")).toEqual([
    200,
    { events: events.slice(1), isComplete: true },
  ]);
});

it("takes only what openapi.json says", async () => {
  await start();
  const before = await store.history();
  const invalid = [400, { code: "invalid" }];
  expect(await send("POST", "/v1/projects", { id: "Not An Id", name: "App" })).toEqual(invalid);
  expect(await send("POST", "/v1/tasks", { project: "app", title: " ", words: "W" })).toEqual(
    invalid,
  );
  expect(await send("PUT", "/v1/tasks/app-1", words)).toEqual(invalid);
  expect(await send("PUT", "/v1/questions/1/answer", { what: " " })).toEqual(invalid);
  expect(await send("GET", "/v1/tasks/nothing")).toEqual(invalid);
  expect(await send("GET", "/v1/history?after=-1")).toEqual(invalid);
  const large = { project: "app", title: "T", words: "w".repeat(300_000) };
  expect(await send("POST", "/v1/tasks", large)).toEqual([413, { code: "tooLarge" }]);
  expect(await send("GET", "/v1/other")).toEqual([404, { code: "notFound" }]);
  const task = JSON.stringify({ project: "app", ...words });
  expect(await raw("/v1/tasks", task, "text/plain")).toBe(400);
  expect(await raw("/v1/tasks", "{", "application/json")).toBe(400);
  expect(await raw("/v1/tasks", new TextEncoder().encode("{}"))).toBe(400);
  expect(await raw("/v1/tasks", new Uint8Array())).toBe(400);
  expect(await store.history()).toEqual(before);
});

it("logs a bug by its kind, and tells nothing of what it said", async () => {
  const log = vi.spyOn(console, "error").mockReturnValue();
  await runInDurableObject(store, (_, { storage }) => {
    storage.sql.exec("DROP TABLE questions");
  });
  expect(await send("GET", "/v1/questions")).toEqual([500, { code: "broken" }]);
  const line = { event: "request_failed", path: "/v1/questions", error: "Error" };
  expect(log.mock.calls).toEqual([[JSON.stringify(line)]]);
});
