import { evictDurableObject, runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { beforeEach, describe, expect, it } from "vitest";
import type { Ask, TaskStore, Session } from "../src/store";
import { MIGRATIONS } from "../src/schema";

const first: Session = { id: "first", place: "cloud" };
const second: Session = { id: "second", place: "mac" };

let count = 0;
let store: DurableObjectStub<TaskStore>;
beforeEach(async () => {
  store = exports.TaskStore.getByName(`test-${count++}`);
  await store.addProject("app", "App");
});

const addTask = async (title = "Sort the list") => {
  const added = await store.addTask({ project: "app", title, words: "Newest first" });
  if (!added.ok) throw new Error(added.why);
  return added.task;
};
const claim = async (session: Session, task: string, touches: string[] = []) => {
  const claimed = await store.claimTask(session, { task, branch: task, touches });
  if (!claimed.ok) throw new Error(claimed.why);
  return claimed.claim;
};
/** On the task, with all there was to read behind it. */
const claimRead = async (session: Session, task: string) => {
  const held = await claim(session, task);
  await store.checkIn(held, (await store.history()).at(-1)?.seq);
  return held;
};
const ask = async (held: number) => {
  const asked = await store.ask(held, {
    words: "Which order?",
    options: ["Newest", "Oldest"],
    kind: "direction",
  });
  if (!asked.ok) throw new Error(asked.why);
  return asked.question;
};
const guess = { what: "Use an index", why: "Faster", source: { by: "session" } } as const;

describe("who is on a task", () => {
  it("is one session, however many ask at once", async () => {
    const task = await addTask();
    const all = await Promise.all(
      Array.from({ length: 20 }, (_, at) =>
        store.claimTask({ id: `s${at}`, place: "cloud" }, { task, branch: `b${at}`, touches: [] }),
      ),
    );
    expect(all.filter(({ ok }) => ok)).toHaveLength(1);
    expect(all.filter((one) => !one.ok && one.why === "taken")).toHaveLength(19);
  });

  it("changes hands with a take-over, after which the one before can do nothing", async () => {
    const task = await addTask();
    const old = await claim(first, task);
    const taken = await store.claimTask(second, {
      task,
      branch: "again",
      touches: [],
      takeOver: { claim: old, why: "its machine is gone" },
    });
    expect(taken.ok).toBe(true);
    const refused = { ok: false, why: "ended", holder: { session: "second" } };
    expect(await store.checkIn(old)).toMatchObject(refused);
    expect(await store.ask(old, { words: "?", options: [], kind: "direction" })).toMatchObject(
      refused,
    );
    expect(await store.decide(old, guess)).toMatchObject(refused);
    expect(await store.endTask(old, "done", "")).toMatchObject(refused);
    expect(await store.unread(old)).toMatchObject(refused);
  });

  it("changes hands once, when two sessions saw the same one gone", async () => {
    const task = await addTask();
    const takeOver = { claim: await claim(first, task), why: "gone" };
    const go = (id: string) =>
      store.claimTask({ id, place: "cloud" }, { task, branch: id, touches: [], takeOver });
    const all = await Promise.all([go("second"), go("third")]);
    expect(all.filter(({ ok }) => ok)).toHaveLength(1);
  });

  it("is one session even for code that forgets to look", async () => {
    await claim(first, await addTask());
    const written = await runInDurableObject(store, (_, { storage }) => {
      try {
        storage.sql.exec(
          "INSERT INTO claims (task, session, branch, touches) SELECT task, session, branch, touches FROM claims",
        );
        return "written";
      } catch {
        return "refused";
      }
    });
    expect(written).toBe("refused");
  });

  it("is told who else is changing the same places in the project", async () => {
    await claim(first, await addTask(), ["src/list", "src/a.ts", "docs/"]);
    await store.addProject("other", "Other");
    await store.addTask({ project: "other", title: "T", words: "W" });
    await claim({ id: "elsewhere", place: "mac" }, "other-1", ["src/list"]);
    const overlapsOf = async (touches: string[]) => {
      const claimed = await store.claimTask(second, {
        task: await addTask(),
        branch: "b",
        touches,
      });
      if (!claimed.ok) throw new Error(claimed.why);
      await store.endTask(claimed.claim, "released", "");
      return claimed.overlaps.map(({ session, touches: both }) => [session, both]);
    };
    expect(await overlapsOf(["src/list/row.ts"])).toEqual([["first", ["src/list"]]]);
    expect(await overlapsOf(["src", "docs"])).toEqual([
      ["first", ["src/list", "src/a.ts", "docs/"]],
    ]);
    expect(await overlapsOf(["src/listing", "src/a"])).toEqual([]);
    expect(await overlapsOf(["docs/a.md"])).toEqual([["first", ["docs/"]]]);
    for (const whole of [".", "/", "./"]) expect(await overlapsOf([whole])).toHaveLength(1);
    expect(await overlapsOf(["./src//list"])).toEqual([["first", ["src/list"]]]);
  });

  it("is nobody after a release, by the session or by the developer", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    expect(await store.endTask(held, "released", "stopping")).toMatchObject({ ok: true });
    const again = await claim(second, task);
    expect(await store.releaseTask(task)).toEqual({ ok: true });
    expect(await store.releaseTask(task)).toEqual({ ok: false, why: "notHeld" });
    expect(await store.checkIn(again)).toMatchObject({ ok: false, why: "ended" });
    await claim(first, task);
  });
});

describe("when a session was last heard of", () => {
  const forget = () =>
    runInDurableObject(store, (_, { storage }) => {
      storage.sql.exec("UPDATE sessions SET lastSeen = 0");
    });
  const lastSeen = async () => (await store.listTasks())[0]?.holder?.lastSeen;

  it("is the last thing it did, on this task or another", async () => {
    const held = await claim(first, await addTask());
    await forget();
    expect(await lastSeen()).toBe(0);
    await store.checkIn(held);
    expect(await lastSeen()).toBeGreaterThan(0);
    await forget();
    await claim(first, await addTask());
    expect(await lastSeen()).toBeGreaterThan(0);
  });
});

describe("what may be started", () => {
  it("is not what a session thought of, until the developer accepts it", async () => {
    const proposed = await store.proposeTask("first", { project: "app", title: "T", words: "W" });
    expect(proposed).toEqual({ ok: true, task: "app-1", state: "proposed" });
    const input = { task: "app-1", branch: "b", touches: [] };
    expect(await store.claimTask(first, input)).toEqual({ ok: false, why: "notReady" });
    expect(await store.acceptTask("app-1")).toEqual({ ok: true });
    expect(await store.acceptTask("app-1")).toEqual({ ok: false, why: "notProposed" });
    expect(await store.claimTask(first, input)).toMatchObject({ ok: true });
  });

  it("is what the developer said yes to in conversation", async () => {
    await store.proposeTask("first", { project: "app", title: "T", words: "W" });
    const heard = { session: "second", quote: "yes, that one" };
    expect(await store.acceptTask("app-1", heard)).toEqual({ ok: true });
    expect((await store.readTask("app-1"))?.history.at(-1)).toMatchObject({
      writer: "session:second",
      detail: { before: "proposed", after: "ready", quote: "yes, that one" },
    });
  });

  it("is what the developer said, and a part of what they accepted", async () => {
    const input = { project: "app", title: "T", words: "W" };
    expect(await store.proposeTask("first", { ...input, quote: "do it" })).toMatchObject({
      state: "ready",
    });
    expect(await store.proposeTask("first", { ...input, parent: "app-1" })).toMatchObject({
      state: "ready",
    });
    await store.proposeTask("first", input);
    expect(await store.proposeTask("first", { ...input, parent: "app-3" })).toMatchObject({
      state: "proposed",
    });
  });

  it("is not a task that is over, which nothing changes any more", async () => {
    const dropped = await addTask();
    const held = await claim(first, dropped);
    expect(await store.dropTask(dropped)).toEqual({ ok: true });
    expect(await store.checkIn(held)).toMatchObject({ ok: false, why: "ended" });
    const done = await addTask();
    const finished = await claim(first, done);
    const question = await ask(finished);
    await store.answer(question, "Newest");
    await store.endTask(finished, "done", "", (await store.history()).at(-1)?.seq);
    for (const task of [dropped, done]) {
      const input = { task, branch: "b", touches: [] };
      expect(await store.claimTask(first, input)).toEqual({ ok: false, why: "notReady" });
      expect(await store.dropTask(task)).toEqual({ ok: false, why: "over" });
      const edit = await store.editTask(task, 1, { title: "Late", words: "" });
      expect(edit).toEqual({ ok: false, why: "over" });
      const part = { project: "app", parent: task, title: "T", words: "W" };
      expect(await store.proposeTask("first", part)).toMatchObject({ state: "proposed" });
    }
    expect(await store.answer(question, "Oldest")).toEqual({ ok: false, why: "over" });
  });

  it("is listed by project, in the order it was written, with what waits for a yes", async () => {
    await store.addProject("other", "Other");
    await addTask("One");
    await store.proposeTask("first", { project: "app", title: "Two", words: "" });
    await store.addTask({ project: "other", title: "Three", words: "" });
    await store.dropTask(await addTask("Four"));
    const titles = (tasks: { title: string }[]) => tasks.map(({ title }) => title);
    expect(titles(await store.listTasks())).toEqual(["One", "Two", "Three"]);
    expect(titles(await store.listTasks("app"))).toEqual(["One", "Two"]);
  });

  it("is only what exists", async () => {
    const none = { ok: false, why: "notFound" };
    expect(await store.editTask("app-9", 1, { title: "", words: "" })).toEqual(none);
    expect(await store.acceptTask("app-9")).toEqual(none);
    expect(await store.dropTask("app-9")).toEqual(none);
    expect(await store.claimTask(first, { task: "app-9", branch: "b", touches: [] })).toEqual(none);
    expect(await store.checkIn(9)).toEqual(none);
    expect(await store.unread(9)).toEqual(none);
    expect(await store.readTask("app-9")).toBeUndefined();
  });

  it("belongs to a project and a parent that exist", async () => {
    await store.addProject("other", "Other");
    const task = await addTask();
    const input = { title: "T", words: "W" };
    expect(await store.addTask({ ...input, project: "none" })).toEqual({
      ok: false,
      why: "noSuchProject",
    });
    expect(await store.addTask({ ...input, project: "other", parent: task })).toEqual({
      ok: false,
      why: "noSuchParent",
    });
    expect(await store.addProject("app", "Again")).toEqual({ ok: false, why: "taken" });
  });
});

describe("what can start", () => {
  const input = { project: "app", title: "T", words: "W" };
  const startable = async () =>
    (await store.listTasks()).filter(({ isStartable }) => isStartable).map(({ id }) => id);
  const waitFor = async (held: number, task: string) => {
    const added = await store.waitFor(held, { task }, "needs it");
    if (!added.ok) throw new Error(added.why);
    return added.wait;
  };
  const readAll = async () => (await store.history()).at(-1)?.seq;

  it("is given out oldest first, a different one to each session that asks", async () => {
    for (const title of ["One", "Two", "Three"]) await addTask(title);
    await store.proposeTask("first", input);
    await store.addProject("other", "Other");
    await store.addTask({ ...input, project: "other" });
    const all = await Promise.all(
      ["a", "b", "c", "d"].map((id) => store.nextTask({ id, place: "cloud" }, "app")),
    );
    expect(all.map((one) => (one.ok ? one.task.id : one.why))).toEqual([
      "app-1",
      "app-2",
      "app-3",
      "nothing",
    ]);
    expect(await startable()).toEqual(["other-1"]);
    expect(await store.nextTask(first)).toMatchObject({
      ok: true,
      claim: 4,
      task: { id: "other-1" },
      unread: [{ kind: "taskAdded" }],
    });
  });

  it("is what waits for nothing that is still to be done, through every step", async () => {
    const base = await addTask();
    await store.addTask({ ...input, waitsFor: [base, base] });
    await store.proposeTask("first", { ...input, quote: "do it", waitsFor: ["app-2"] });
    expect(await startable()).toEqual([base]);
    const waits = [{ onTask: base, isBroken: false, until: null, writer: "developer" }];
    expect(await store.claimTask(first, { task: "app-2" })).toMatchObject({
      why: "waiting",
      waits,
    });
    expect((await store.listTasks())[1]).toMatchObject({ id: "app-2", waits, isStartable: false });
    expect((await store.readTask("app-2"))?.waits).toMatchObject(waits);
    await store.endTask(await claimRead(first, base), "done", "");
    expect(await startable()).toEqual(["app-2"]);
    expect((await store.readTask("app-2"))?.waits).toEqual([]);
    await store.endTask(await claimRead(first, "app-2"), "done", "");
    expect(await startable()).toEqual(["app-3"]);
  });

  it("is not what a session found something to be done before, until that is done", async () => {
    const task = await addTask();
    const held = await claimRead(first, task);
    const found = await store.proposeTask("first", { ...input, parent: task });
    if (!found.ok) throw new Error(found.why);
    await waitFor(held, found.task);
    expect(await store.endTask(held, "done", "")).toMatchObject({ ok: false, why: "waiting" });
    expect(await store.endTask(held, "released", "waits")).toMatchObject({ ok: true });
    const next = await store.nextTask(second);
    expect(next).toMatchObject({ task: { id: found.task } });
    if (!next.ok) throw new Error(next.why);
    await store.endTask(next.claim, "done", "", await readAll());
    expect(await store.nextTask(second)).toMatchObject({ task: { id: task } });
  });

  it("is told to the session that stayed on the task, however the wait ended", async () => {
    const [held, kept, dropped] = [
      await claimRead(first, await addTask()),
      await addTask(),
      await addTask(),
    ];
    const waits = [await waitFor(held, kept), await waitFor(held, dropped)];
    await store.endTask(await claimRead(second, kept), "done", "");
    await store.dropTask(dropped);
    const told = await store.unread(held);
    if (!told.ok) throw new Error(told.why);
    expect(told.unread).toMatchObject([
      { kind: "targetEnded", detail: { wait: waits[0], onTask: kept, how: "done" } },
      { kind: "targetEnded", detail: { wait: waits[1], onTask: dropped, how: "dropped" } },
    ]);
    const seen = told.unread.at(-1)?.seq;
    expect((await store.readTask("app-1"))?.waits).toMatchObject([
      { id: waits[1], isBroken: true },
    ]);
    expect(await store.endTask(held, "done", "", seen)).toMatchObject({ why: "waiting" });
    expect(await store.stopWaiting(held, waits[0] ?? 0, "late")).toMatchObject({
      why: "overAlready",
    });
    expect(await store.stopWaiting(held, waits[1] ?? 0, "found another way")).toMatchObject({
      ok: true,
    });
    expect(await store.endTask(held, "done", "")).toMatchObject({ ok: true });
  });

  it("is not a task whose question has no answer, and is again once it has", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const question = await ask(held);
    await store.endTask(held, "released", "asked");
    expect(await startable()).toEqual([]);
    expect(await store.nextTask(second)).toEqual({ ok: false, why: "nothing" });
    await store.answer(question, "Newest");
    expect(await startable()).toEqual([task]);
  });

  it("can be taken by name to write down an answer heard, or to end a wait nothing will", async () => {
    const [task, other] = [await addTask(), await addTask()];
    const held = await claim(first, task);
    const question = await ask(held);
    await waitFor(held, other);
    await store.endTask(held, "released", "asked");
    expect(await store.claimTask(second, { task })).toMatchObject({ why: "waiting" });
    await store.dropTask(other);
    expect(await startable()).toEqual([]);
    const again = await claim(second, task);
    const source = { by: "heard", quote: "newest" } as const;
    await store.decide(again, { ...guess, source, settles: { question } });
    await store.stopWaiting(again, 1, "dropped");
    await store.endTask(again, "released", "ready");
    expect(await startable()).toEqual([task]);
  });

  it("can change hands while it waits, with what is known of where its work is", async () => {
    const [task, other, near] = [await addTask(), await addTask(), await addTask()];
    const held = await claim(first, task, ["src"]);
    await waitFor(held, other);
    const taken = { ok: true, claim: 2 };
    const takeOver = { claim: held, why: "gone" };
    expect(await store.claimTask(second, { task, takeOver })).toMatchObject(taken);
    expect((await store.readTask(task))?.holder).toMatchObject({ branch: task, touches: ["src"] });
    const third = { id: "third", place: "mac" };
    const place = { branch: "new", touches: ["docs"] };
    await store.claimTask(third, { task, takeOver: { claim: 2, why: "gone" }, ...place });
    expect((await store.readTask(task))?.holder).toMatchObject(place);
    expect(await store.claimTask(second, { task: near, touches: ["docs/a"] })).toMatchObject({
      overlaps: [{ session: "third", touches: ["docs"] }],
    });
  });

  it("keeps the page of its branch until the work is on another branch", async () => {
    const task = await addTask();
    const branchUrl = "https://example.com/tree/sort";
    const page = async () => {
      const { branch, branchUrl: url } = (await store.readTask(task))?.holder ?? {};
      return [branch, url];
    };
    const held = await claim(first, task);
    expect(await page()).toEqual([task, null]);
    expect(await store.checkIn(held, undefined, { branchUrl })).toMatchObject({ ok: true });
    expect(await page()).toEqual([task, branchUrl]);
    await store.checkIn(held, undefined, { branch: task, touches: ["src"] });
    expect(await page()).toEqual([task, branchUrl]);
    await store.claimTask(second, { task, takeOver: { claim: held, why: "gone" } });
    expect(await page()).toEqual([task, branchUrl]);
    await store.checkIn(2, undefined, { branch: "other" });
    expect(await page()).toEqual(["other", null]);
    await store.checkIn(2, undefined, { branch: "third", branchUrl });
    expect(await page()).toEqual(["third", branchUrl]);
    const moved = "https://example.com/tree/third";
    await store.checkIn(2, undefined, { branchUrl: moved });
    expect(await page()).toEqual(["third", moved]);
    const third = { id: "third", place: "mac" };
    const takeOver = { claim: 2, why: "gone" };
    await store.claimTask(third, { task, branch: "fourth", takeOver });
    expect(await page()).toEqual(["fourth", null]);
    const history = (await store.readTask(task))?.history ?? [];
    expect(history.filter(({ kind }) => kind === "claimed" || kind === "moved")).toMatchObject([
      { detail: { claim: 1, branch: task, touches: [] } },
      { detail: { claim: 1, branch: task, branchUrl, touches: [] } },
      { detail: { claim: 1, branch: task, branchUrl, touches: ["src"] } },
      { detail: { claim: 2, branch: task, branchUrl, touches: ["src"] } },
      { detail: { claim: 2, branch: "other", touches: ["src"] } },
      { detail: { claim: 2, branch: "third", branchUrl, touches: ["src"] } },
      { detail: { claim: 2, branch: "third", branchUrl: moved, touches: ["src"] } },
      { detail: { claim: 3, branch: "fourth", touches: ["src"] } },
    ]);
  });

  it("keeps a page that was said before its branch", async () => {
    await addTask();
    await store.nextTask(first);
    const branchUrl = "https://example.com/tree/sort";
    await store.checkIn(1, undefined, { branchUrl });
    await store.checkIn(1, undefined, { branch: "sort" });
    expect((await store.readTask("app-1"))?.holder).toMatchObject({ branch: "sort", branchUrl });
  });

  it("can wait for a moment", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    expect(await store.waitFor(held, { until: Date.now() - 1 }, "past")).toMatchObject({
      why: "overAlready",
    });
    const until = Date.now() + 3_600_000;
    expect(await store.waitFor(held, { until }, "the release")).toMatchObject({ ok: true });
    await store.endTask(held, "released", "waits");
    expect(await store.claimTask(first, { task })).toMatchObject({ waits: [{ until }] });
    await runInDurableObject(store, (_, { storage }) => {
      storage.sql.exec("UPDATE waits SET until = ?", Date.now() - 1);
    });
    expect(await startable()).toEqual([task]);
  });

  it("never waits in a circle, or for what is over or was never written", async () => {
    const [one, two, three] = [await addTask(), await addTask(), await addTask()];
    const held = await claim(first, one);
    expect(await store.waitFor(held, { task: one }, "itself")).toMatchObject({ why: "circular" });
    expect(await store.addWait(two, { task: one }, "")).toMatchObject({ ok: true });
    expect(await store.addWait(three, { task: two }, "")).toMatchObject({ ok: true });
    expect(await store.waitFor(held, { task: three }, "")).toMatchObject({ why: "circular" });
    expect(await store.waitFor(held, { task: "app-9" }, "")).toMatchObject({ why: "notFound" });
    const dropped = await addTask();
    await store.dropTask(dropped);
    expect(await store.waitFor(held, { task: dropped }, "")).toMatchObject({ why: "overAlready" });
    expect(await store.addWait(dropped, { task: one }, "")).toEqual({ ok: false, why: "over" });
    expect(await store.addWait("app-9", { task: one }, "")).toEqual({ ok: false, why: "notFound" });
    for (const other of [dropped, "app-9"])
      expect(await store.addTask({ ...input, waitsFor: [other] })).toEqual({
        ok: false,
        why: "noSuchTask",
      });
    expect((await store.listTasks()).map(({ id }) => id)).toEqual([one, two, three]);
  });

  it("is in a circle through a task that is only proposed", async () => {
    const task = await addTask();
    await store.proposeTask("first", { ...input, waitsFor: [task] });
    expect(await store.addWait(task, { task: "app-2" }, "")).toMatchObject({ why: "circular" });
  });

  it("is not in a circle through a task that was dropped", async () => {
    const [one, two, three] = [await addTask(), await addTask(), await addTask()];
    await store.addWait(one, { task: two }, "");
    await store.addWait(two, { task: three }, "");
    await store.dropTask(two);
    expect(await store.addWait(three, { task: one }, "")).toMatchObject({ ok: true });
  });

  it("tells nothing to a task that is over when what it waited for ends", async () => {
    const [one, two] = [await addTask(), await addTask()];
    await store.addWait(two, { task: one }, "");
    await store.dropTask(two);
    await store.dropTask(one);
    expect((await store.readTask(two))?.history.at(-1)).toMatchObject({ kind: "stateChanged" });
  });

  it("is freed by whoever added the wait, or by the developer", async () => {
    const [one, two] = [await addTask(), await addTask()];
    const held = await claimRead(first, one);
    const mine = await waitFor(held, two);
    const theirs = await store.addWait(one, { task: two }, "after it");
    if (!theirs.ok) throw new Error(theirs.why);
    expect(await store.unread(held)).toMatchObject({ unread: [{ kind: "waitAdded" }] });
    expect(await store.stopWaiting(held, theirs.wait, "no")).toMatchObject({
      why: "developersToRemove",
    });
    const other = await claim(second, two);
    expect(await store.stopWaiting(other, mine, "no")).toMatchObject({ why: "notOfThisTask" });
    expect(await store.removeWait(mine)).toEqual({ ok: true });
    expect(await store.removeWait(mine)).toEqual({ ok: false, why: "notFound" });
    expect(await store.removeWait(theirs.wait)).toEqual({ ok: true });
    expect((await store.readTask(one))?.waits).toEqual([]);
    expect(await store.unread(held)).toMatchObject({
      unread: [
        {},
        { kind: "waitRemoved", detail: { wait: mine } },
        { kind: "waitRemoved", detail: { wait: theirs.wait } },
      ],
    });
  });
});

describe("where a session works", () => {
  it("can be said later, and reaches those already at work there once", async () => {
    const [one, two] = [await addTask(), await addTask()];
    const early = await claimRead(first, one);
    await store.checkIn(early, undefined, { touches: ["src/list", "docs"] });
    const late = await claimRead(second, two);
    const overlaps = [{ task: one, session: "first", touches: ["src/list"] }];
    expect(await store.checkIn(late, undefined, { branch: "b", touches: ["src"] })).toMatchObject({
      overlaps,
    });
    const told = { kind: "overlapped", detail: { with: two, touches: ["src"] } };
    expect(await store.unread(early)).toMatchObject({ unread: [told] });
    expect(await store.checkIn(late, undefined, { touches: ["src/list/a", "test"] })).toMatchObject(
      { overlaps },
    );
    expect(await store.unread(early)).toMatchObject({ unread: [told] });
    await store.checkIn(late, undefined, { touches: ["src/list/a", "src/list/b", "docs/a.md"] });
    await store.checkIn(late, undefined, { touches: ["src/list", "docs/a.md"] });
    const wider = { with: two, touches: ["src/list"] };
    await store.checkIn(late, undefined, { touches: ["src/list/a", "src/list/b", "docs/a.md"] });
    const more = { with: two, touches: ["src/list/b", "docs/a.md"] };
    expect(await store.unread(early)).toMatchObject({
      unread: [told, { detail: more }, { detail: wider }],
    });
    expect((await store.readTask(two))?.holder).toMatchObject({
      branch: "b",
      touches: ["src/list/a", "src/list/b", "docs/a.md"],
    });
    expect(await store.checkIn(late, undefined, { branch: "c" })).toMatchObject({ ok: true });
    expect((await store.readTask(two))?.holder).toMatchObject({
      branch: "c",
      touches: ["src/list/a", "src/list/b", "docs/a.md"],
    });
    expect(await store.unread(late)).toEqual({ ok: true, unread: [] });
    await addTask();
    const own = await store.claimTask(second, { task: "app-3", touches: ["src/list/b"] });
    expect(own).toMatchObject({ overlaps: [{ session: "first" }] });
    expect(own.ok && own.overlaps).toHaveLength(1);
  });
});

describe("a change made while a session works", () => {
  it("comes with everything it does until it says it was read", async () => {
    const task = await addTask();
    const held = await claimRead(first, task);
    expect(await store.checkIn(held)).toEqual({ ok: true, unread: [] });
    await store.editTask(task, 1, { title: "Sort", words: "Oldest first" });
    const told = await store.checkIn(held);
    if (!told.ok) throw new Error(told.why);
    expect(told.unread).toMatchObject([{ kind: "taskEdited", writer: "developer" }]);
    expect(await store.unread(held)).toEqual(told);
    const refused = { ok: false, why: "unread", unread: told.unread };
    expect(await store.endTask(held, "done", "sorted")).toEqual(refused);
    expect(await store.checkIn(held, told.unread[0]?.seq)).toMatchObject({ unread: [] });
    expect(await store.endTask(held, "done", "sorted")).toMatchObject({ ok: true });
  });

  it("stays unread for a number not given out yet, and read after an older one", async () => {
    const task = await addTask();
    const held = await claimRead(first, task);
    await store.editTask(task, 1, { title: "Sort", words: "Oldest first" });
    expect(await store.checkIn(held, 1_000_000)).toMatchObject({
      unread: [{ kind: "taskEdited" }],
    });
    await store.checkIn(held, (await store.history()).at(-1)?.seq);
    expect(await store.checkIn(held, 0)).toMatchObject({ unread: [] });
  });

  it("reaches the next holder, whoever had read it before", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const question = await ask(held);
    expect(await store.endTask(held, "released", "waiting")).toMatchObject({ ok: true });
    await store.answer(question, "Newest");
    const next = await store.claimTask(second, { task, branch: "b", touches: [] });
    if (!next.ok) throw new Error(next.why);
    expect(next.unread.map(({ kind }) => kind)).toEqual([
      "taskAdded",
      "claimed",
      "asked",
      "claimEnded",
      "decided",
    ]);
    expect(await store.endTask(next.claim, "done", "")).toMatchObject({ ok: false, why: "unread" });
  });

  it("is refused when it was made from an older version", async () => {
    const task = await addTask();
    const change = { title: "Sort", words: "Oldest first" };
    expect(await store.editTask(task, 1, change)).toEqual({ ok: true });
    expect(await store.editTask(task, 1, change)).toEqual({ ok: false, why: "changedSince" });
  });

  it("does not bring a session its own notes, or another task's changes", async () => {
    const held = await claimRead(first, await addTask());
    const other = await addTask();
    await store.checkIn(held, undefined, { note: "half way" });
    await ask(await claim(second, other));
    await store.editTask(other, 1, { title: "Other", words: "" });
    expect(await store.unread(held)).toEqual({ ok: true, unread: [] });
    expect(await store.endTask(held, "done", "")).toMatchObject({ ok: true });
  });
});

describe("a question", () => {
  it("waits in the list until the developer answers, and the answer reaches the session", async () => {
    const task = await addTask();
    const held = await claimRead(first, task);
    const question = await ask(held);
    expect(await store.openQuestions()).toMatchObject([
      { id: question, options: ["Newest", "Oldest"] },
    ]);
    expect(await store.listTasks("app")).toMatchObject([{ id: task, isAsked: true }]);
    expect(await store.endTask(held, "done", "")).toMatchObject({ ok: false, why: "unanswered" });
    expect(await store.answer(question, "Newest")).toMatchObject({ ok: true });
    expect(await store.openQuestions()).toEqual([]);
    expect(await store.unread(held)).toMatchObject({
      unread: [{ kind: "decided", detail: { question, what: "Newest", source: "developer" } }],
    });
    expect(await store.answer(999, "?")).toEqual({ ok: false, why: "notFound" });
  });

  it("no longer waits when its task was dropped", async () => {
    const task = await addTask();
    await ask(await claim(first, task));
    await store.dropTask(task);
    expect(await store.openQuestions()).toEqual([]);
  });

  it("is not a session's to answer, unless it heard the answer", async () => {
    const held = await claim(first, await addTask());
    const settles = { question: await ask(held) };
    expect(await store.decide(held, { ...guess, settles })).toMatchObject({
      why: "developersToAnswer",
    });
    const source = { by: "heard", quote: "newest please" } as const;
    expect(await store.decide(held, { ...guess, source, settles })).toMatchObject({ ok: true });
    expect(await store.openQuestions()).toEqual([]);
    expect(await store.decide(held, { ...guess, source, settles })).toMatchObject({
      why: "answeredAlready",
    });
  });

  it("keeps only the last answer standing, whichever way the ones before were replaced", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const question = await ask(held);
    const answered = await store.answer(question, "Newest");
    if (!answered.ok) throw new Error(answered.why);
    const source = { by: "heard", quote: "oldest" } as const;
    const settles = { decision: answered.decision };
    expect(await store.decide(held, { ...guess, settles })).toMatchObject({
      why: "developersToAnswer",
    });
    const oldest = await store.decide(held, { what: "Oldest", why: "", source, settles });
    if (!oldest.ok) throw new Error(oldest.why);
    const unseen = { ok: false, why: "changedSince" };
    expect(await store.answer(question, "Newest after all")).toEqual(unseen);
    expect(await store.answer(question, "Newest after all", answered.decision)).toEqual(unseen);
    await store.answer(question, "Newest after all", oldest.decision);
    expect((await store.readTask(task))?.agreements.map(({ what }) => what)).toEqual([
      "Newest after all",
    ]);
  });
});

describe("a decision", () => {
  it("can be overturned once, and the developer's only with their words", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const made = await store.decide(held, guess);
    if (!made.ok) throw new Error(made.why);
    const better = await store.decide(held, { ...guess, settles: { decision: made.decision } });
    if (!better.ok) throw new Error(better.why);
    const settles = { decision: better.decision };
    const source = { by: "heard", quote: "no index" } as const;
    const heard = await store.decide(held, { ...guess, source, settles });
    if (!heard.ok) throw new Error(heard.why);
    expect(await store.decide(held, { ...guess, settles })).toMatchObject({
      why: "replacedAlready",
    });
    expect(
      await store.decide(held, { ...guess, settles: { decision: heard.decision } }),
    ).toMatchObject({ why: "developersToAnswer" });
  });

  it("settles only what is on its own task", async () => {
    const other = await claim(second, await addTask());
    const question = await ask(other);
    const made = await store.decide(other, guess);
    if (!made.ok) throw new Error(made.why);
    const held = await claim(first, await addTask());
    for (const settles of [{ question }, { decision: made.decision }])
      expect(await store.decide(held, { ...guess, settles })).toMatchObject({
        why: "notOfThisTask",
      });
  });
});

describe("an agreement", () => {
  const url = "https://example.com/first";
  const heard = { by: "heard", quote: "yes", proposal: "Sort by date?" } as const;

  it("names the session it was made with, whoever holds the task now", async () => {
    const task = await addTask();
    const held = await store.claimTask({ ...first, url }, { task, touches: [] });
    if (!held.ok) throw new Error(held.why);
    await store.decide(held.claim, { what: "By date", why: "Asked", source: heard });
    const question = await ask(held.claim);
    await store.endTask(held.claim, "released", "over to another");
    await claim(second, task);
    await store.answer(question, "Newest");
    const session = { id: "first", place: "cloud", url };
    expect((await store.readTask(task))?.agreements).toMatchObject([
      { what: "By date", source: "heard", quote: "yes", proposal: "Sort by date?", session },
      { what: "Newest", source: "developer", quote: null, session },
    ]);
  });

  it("is what a choice with the developer's words was before there were agreements", async () => {
    const added = MIGRATIONS.splice(4);
    const older = exports.TaskStore.getByName(`test-${count++}`);
    await older.addProject("app", "App");
    await older.addTask({ project: "app", title: "T", words: "W" });
    await runInDurableObject(older, (_, { storage }) => {
      storage.sql.exec(
        "INSERT INTO decisions (task, what, why, source, quote) VALUES ('app-1', 'By date', 'Asked', 'heard', 'yes'), ('app-1', 'Index', 'Fast', 'session', NULL)",
      );
    });
    MIGRATIONS.push(...added);
    await evictDurableObject(older);
    expect(await older.readTask("app-1")).toMatchObject({
      agreements: [{ id: 1, what: "By date", quote: "yes", proposal: null }],
      decisions: [{ id: 2, what: "Index" }],
    });
  });
});

describe("the history", () => {
  it("holds every step in order, with all that was said", async () => {
    const developer = "developer";
    const one = "session:first";
    const two = "session:second";
    const words = { title: "Sort the list", words: "Newest first" };
    const edited = { title: "Sort it", words: "Oldest first" };
    const asked: Ask = {
      words: "Index?",
      options: ["Yes", "No"],
      recommended: 1,
      kind: "approval",
    };
    const said = { what: "No", why: "Small", source: { by: "heard", quote: "no need" } } as const;
    const url = "https://example.com/second";

    await store.addTask({ project: "app", ...words });
    await store.proposeTask("first", { project: "app", parent: "app-1", ...words, quote: "do it" });
    await store.editTask("app-2", 1, edited);
    await claim(first, "app-2", ["src"]);
    await store.checkIn(1, undefined, { note: "half way" });
    await store.ask(1, asked);
    await store.claimTask(
      { ...second, url },
      { task: "app-2", branch: "b", touches: [], takeOver: { claim: 1, why: "gone" } },
    );
    await store.decide(2, { ...guess });
    await store.decide(2, { ...said, settles: { question: 1 } });
    await store.answer(1, "Yes", 2);
    const last = (await store.history()).at(-1)?.seq;

    const task = {
      id: "app-2",
      project: "app",
      parent: "app-1",
      ...edited,
      version: 2,
      state: "ready",
    };
    const read = await store.readTask("app-2");
    expect(read).toMatchObject({
      task,
      holder: { claim: 2, session: "second", place: "mac", url, branch: "b" },
      questions: [{ id: 1, task: "app-2", ...asked, decision: 3 }],
    });
    expect(read?.decisions).toEqual([
      { id: 1, task: "app-2", what: guess.what, why: guess.why, source: "session", replaces: null },
    ]);
    expect(read?.agreements).toEqual([
      {
        id: 3,
        task: "app-2",
        what: "Yes",
        why: "",
        source: "developer",
        quote: null,
        proposal: null,
        replaces: 2,
        session: { id: "first", place: "cloud", url: null },
      },
    ]);

    await store.endTask(2, "done", "sorted", last);
    await claim(first, "app-1");
    await store.releaseTask("app-1");
    await store.dropTask("app-1");
    const all = await store.history();
    expect(all.map(({ writer, task: on, kind, detail }) => [writer, on, kind, detail])).toEqual([
      [developer, null, "projectAdded", { id: "app", name: "App" }],
      [developer, "app-1", "taskAdded", { ...words, state: "ready" }],
      [one, "app-2", "taskAdded", { ...words, parent: "app-1", state: "ready", quote: "do it" }],
      [developer, "app-2", "taskEdited", { before: words, after: edited }],
      [one, "app-2", "claimed", { claim: 1, branch: "app-2", touches: ["src"] }],
      [one, "app-2", "noted", { note: "half way" }],
      [one, "app-2", "asked", { question: 1, ...asked }],
      [two, "app-2", "claimEnded", { claim: 1, why: "gone" }],
      [two, "app-2", "claimed", { claim: 2, branch: "b", touches: [] }],
      [
        two,
        "app-2",
        "decided",
        { decision: 1, what: guess.what, why: guess.why, source: "session" },
      ],
      [
        two,
        "app-2",
        "decided",
        { decision: 2, what: "No", why: "Small", source: "heard", quote: "no need", question: 1 },
      ],
      [
        developer,
        "app-2",
        "decided",
        { decision: 3, what: "Yes", why: "", source: "developer", question: 1, replaces: 2 },
      ],
      [two, "app-2", "claimEnded", { claim: 2, why: "sorted" }],
      [two, "app-2", "stateChanged", { before: "ready", after: "done" }],
      [one, "app-1", "claimed", { claim: 3, branch: "app-1", touches: [] }],
      [developer, "app-1", "claimEnded", { claim: 3, why: "released by the developer" }],
      [developer, "app-1", "stateChanged", { before: "ready", after: "dropped" }],
    ]);
    expect(await store.history(all[1]?.seq, 2)).toEqual(all.slice(2, 4));
    expect((await store.readTask("app-1"))?.history).toEqual(
      all.filter((event) => event.task === "app-1"),
    );
  });

  it("is kept when an older version starts on it and the newer one comes back", async () => {
    MIGRATIONS.push("ALTER TABLE tasks ADD COLUMN extra TEXT");
    await evictDurableObject(store);
    await store.listTasks();
    const newer = MIGRATIONS.pop();
    await evictDurableObject(store);
    await store.listTasks();
    if (newer) MIGRATIONS.push(newer);
    await evictDurableObject(store);
    expect(await store.history()).toHaveLength(1);
    MIGRATIONS.pop();
  });

  it("is kept, with who is on a task, when what is stored gains a page for each branch", async () => {
    const added = MIGRATIONS.splice(2);
    const older = exports.TaskStore.getByName(`test-${count++}`);
    await older.addProject("app", "App");
    await older.addTask({ project: "app", title: "T", words: "W" });
    await runInDurableObject(older, (_, { storage }) => {
      storage.sql.exec("INSERT INTO sessions VALUES ('first', 'cloud', NULL, 1)");
      storage.sql.exec(
        "INSERT INTO claims (task, session, branch, touches) VALUES ('app-1', 'first', 'sort', '[]')",
      );
    });
    MIGRATIONS.push(...added);
    await evictDurableObject(older);
    const holder = { claim: 1, session: "first", branch: "sort", branchUrl: null };
    expect((await older.readTask("app-1"))?.holder).toMatchObject(holder);
    expect(await older.history()).toHaveLength(2);
  });

  it("tells what the developer allowed from what they decided", async () => {
    await addTask();
    await claim(first, "app-1");
    const heard = { by: "heard", quote: "go ahead" } as const;
    await store.decide(1, { what: "Merge it", why: "Asked", source: heard, isPermission: true });
    const asked: Ask = { words: "Delete?", options: ["No", "Yes"], kind: "approval", permits: 1 };
    for (const answer of ["Yes", "Yes\nbut not the tests", "No", "Yes, later"]) {
      await store.ask(1, asked);
      const question = (await store.openQuestions())[0];
      await store.answer(question?.id ?? 0, answer);
    }
    await store.ask(1, { words: "Which?", options: ["A"], kind: "direction" });
    await store.answer(5, "A");
    await store.decide(1, { what: "Stop", why: "Late", source: heard, settles: { decision: 2 } });
    const read = await store.readTask("app-1");
    const allowed = ["Merge it", "Yes\nbut not the tests"];
    const permitted = read?.agreements.filter(({ isPermission }) => isPermission);
    expect(permitted?.map(({ what }) => what)).toEqual(allowed);
    const told = read?.history.flatMap((event) =>
      event.kind === "decided" && event.detail.isPermission ? [event.detail.what] : [],
    );
    expect(told).toEqual(["Merge it", "Yes", "Yes\nbut not the tests"]);
    expect(read?.history.at(-1)).toMatchObject({ detail: { what: "Stop", question: 1 } });
  });

  it("and everything else are still there after the store is started again", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const before = await store.readTask(task);
    await evictDurableObject(store);
    expect(await store.readTask(task)).toEqual(before);
    expect(await store.checkIn(held)).toMatchObject({ ok: true });
  });

  it("is written with the change it tells of, or neither is", async () => {
    const task = await addTask();
    await runInDurableObject(store, (_, { storage }) => {
      storage.sql.exec(
        "CREATE TRIGGER full BEFORE INSERT ON events BEGIN SELECT raise(ABORT, 'full'); END",
      );
    });
    const edited = await runInDurableObject(store, (one) => {
      try {
        one.editTask(task, 1, { title: "Lost", words: "" });
        return "written";
      } catch {
        return "refused";
      }
    });
    expect(edited).toBe("refused");
    expect((await store.readTask(task))?.task.title).toBe("Sort the list");
  });
});
