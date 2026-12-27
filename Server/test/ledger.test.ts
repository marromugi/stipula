import { evictDurableObject, runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { beforeEach, describe, expect, it } from "vitest";
import type { Ledger, Session } from "../src/ledger";

const first: Session = { id: "first", place: "cloud" };
const second: Session = { id: "second", place: "mac" };

let count = 0;
let ledger: DurableObjectStub<Ledger>;
beforeEach(async () => {
  ledger = exports.Ledger.getByName(`test-${count++}`);
  await ledger.addProject("app", "App");
});

const addTask = async (title = "Sort the list") => {
  const added = await ledger.addTask({ project: "app", title, words: "Newest first" });
  if (!added.ok) throw new Error(added.why);
  return added.task;
};
const claim = async (session: Session, task: string, touches: string[] = []) => {
  const claimed = await ledger.claimTask(session, { task, branch: task, touches });
  if (!claimed.ok) throw new Error(claimed.why);
  return claimed.claim;
};
const ask = async (held: number) => {
  const asked = await ledger.ask(held, {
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
        ledger.claimTask({ id: `s${at}`, place: "cloud" }, { task, branch: `b${at}`, touches: [] }),
      ),
    );
    expect(all.filter(({ ok }) => ok)).toHaveLength(1);
    expect(all.filter((one) => !one.ok && one.why === "taken")).toHaveLength(19);
  });

  it("changes hands with a take-over, after which the one before can do nothing", async () => {
    const task = await addTask();
    const old = await claim(first, task);
    const taken = await ledger.claimTask(second, {
      task,
      branch: "again",
      touches: [],
      takeOver: "its machine is gone",
    });
    expect(taken.ok).toBe(true);
    const refused = { ok: false, why: "ended", holder: { session: "second" } };
    expect(await ledger.checkIn(old)).toMatchObject(refused);
    expect(await ledger.ask(old, { words: "?", options: [], kind: "direction" })).toMatchObject(
      refused,
    );
    expect(await ledger.decide(old, guess)).toMatchObject(refused);
    expect(await ledger.endTask(old, "done", "")).toMatchObject(refused);
    expect(await ledger.unread(old)).toBe("ended");
  });

  it("is told who else is changing the same places", async () => {
    await claim(first, await addTask(), ["src/list", "src/a"]);
    const claimed = await ledger.claimTask(second, {
      task: await addTask(),
      branch: "b",
      touches: ["src/list", "src/b"],
    });
    expect(claimed).toMatchObject({ overlaps: [{ session: "first", touches: ["src/list"] }] });
  });

  it("is nobody after a release, by the session or by the developer", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    expect(await ledger.endTask(held, "released", "stopping")).toMatchObject({ ok: true });
    const again = await claim(second, task);
    expect(await ledger.releaseTask(task)).toEqual({ ok: true });
    expect(await ledger.releaseTask(task)).toEqual({ ok: false, why: "notHeld" });
    expect(await ledger.checkIn(again)).toMatchObject({ ok: false, why: "ended" });
    await claim(first, task);
  });
});

describe("when a session was last heard of", () => {
  const forget = () =>
    runInDurableObject(ledger, (_, { storage }) => {
      storage.sql.exec("UPDATE sessions SET lastSeen = 0");
    });
  const lastSeen = async () => (await ledger.listTasks())[0]?.holder?.lastSeen;

  it("is the last thing it did, on this task or another", async () => {
    const held = await claim(first, await addTask());
    await forget();
    expect(await lastSeen()).toBe(0);
    await ledger.checkIn(held);
    expect(await lastSeen()).toBeGreaterThan(0);
    await forget();
    await claim(first, await addTask());
    expect(await lastSeen()).toBeGreaterThan(0);
  });
});

describe("what may be started", () => {
  it("is not what a session thought of, until the developer accepts it", async () => {
    const proposed = await ledger.proposeTask(first, { project: "app", title: "T", words: "W" });
    expect(proposed).toEqual({ ok: true, task: "app-1", state: "proposed" });
    const input = { task: "app-1", branch: "b", touches: [] };
    expect(await ledger.claimTask(first, input)).toEqual({ ok: false, why: "notReady" });
    expect(await ledger.acceptTask("app-1")).toEqual({ ok: true });
    expect(await ledger.acceptTask("app-1")).toEqual({ ok: false, why: "notProposed" });
    expect(await ledger.claimTask(first, input)).toMatchObject({ ok: true });
  });

  it("is what the developer said, and a part of what they accepted", async () => {
    const input = { project: "app", title: "T", words: "W" };
    expect(await ledger.proposeTask(first, { ...input, quote: "do it" })).toMatchObject({
      state: "ready",
    });
    expect(await ledger.proposeTask(first, { ...input, parent: "app-1" })).toMatchObject({
      state: "ready",
    });
    await ledger.proposeTask(first, input);
    expect(await ledger.proposeTask(first, { ...input, parent: "app-3" })).toMatchObject({
      state: "proposed",
    });
  });

  it("is not a task that was dropped or done, and whoever held it is off it", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    expect(await ledger.dropTask(task)).toEqual({ ok: true });
    expect(await ledger.dropTask(task)).toEqual({ ok: false, why: "over" });
    expect(await ledger.checkIn(held)).toMatchObject({ ok: false, why: "ended" });
    expect(await ledger.claimTask(first, { task, branch: "b", touches: [] })).toEqual({
      ok: false,
      why: "notReady",
    });
    expect(await ledger.listTasks()).toEqual([]);
  });

  it("belongs to a project and a parent that exist", async () => {
    await ledger.addProject("other", "Other");
    const task = await addTask();
    const input = { title: "T", words: "W" };
    expect(await ledger.addTask({ ...input, project: "none" })).toEqual({
      ok: false,
      why: "noSuchProject",
    });
    expect(await ledger.addTask({ ...input, project: "other", parent: task })).toEqual({
      ok: false,
      why: "noSuchParent",
    });
    expect(await ledger.addProject("app", "Again")).toEqual({ ok: false, why: "taken" });
  });
});

describe("a change made while a session works", () => {
  it("comes with everything it does until it says it was read", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    expect(await ledger.checkIn(held)).toMatchObject({ ok: true, unread: [] });
    await ledger.editTask(task, 1, { title: "Sort", words: "Oldest first" });
    const told = await ledger.checkIn(held);
    if (!("unread" in told)) throw new Error("not held");
    expect(told.unread).toMatchObject([
      { kind: "taskEdited", writer: "developer", detail: { after: { words: "Oldest first" } } },
    ]);
    expect(await ledger.unread(held)).toEqual(told.unread);
    expect(await ledger.endTask(held, "done", "sorted")).toMatchObject({
      ok: false,
      why: "unread",
    });
    const seq = told.unread[0]?.seq;
    expect(await ledger.checkIn(held, seq)).toMatchObject({ unread: [] });
    expect(await ledger.endTask(held, "done", "sorted")).toMatchObject({ ok: true });
  });

  it("is not hidden by a reading place that is ahead of the history, or behind the last one", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    await ledger.checkIn(held, 1_000_000);
    await ledger.editTask(task, 1, { title: "Sort", words: "Oldest first" });
    expect(await ledger.checkIn(held, 0)).toMatchObject({ unread: [{ kind: "taskEdited" }] });
  });

  it("is refused when it was made from an older version", async () => {
    const task = await addTask();
    const change = { title: "Sort", words: "Oldest first" };
    expect(await ledger.editTask(task, 1, change)).toEqual({ ok: true });
    expect(await ledger.editTask(task, 1, change)).toEqual({ ok: false, why: "changedSince" });
  });

  it("does not bring a session its own notes, or another task's changes", async () => {
    const held = await claim(first, await addTask());
    const other = await addTask();
    await ledger.checkIn(held, undefined, "half way");
    await ledger.editTask(other, 1, { title: "Other", words: "" });
    expect(await ledger.unread(held)).toEqual([]);
  });
});

describe("a question", () => {
  it("waits in the list until the developer answers, and the answer reaches the session", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const question = await ask(held);
    expect(await ledger.openQuestions()).toMatchObject([
      { id: question, options: ["Newest", "Oldest"] },
    ]);
    expect(await ledger.listTasks("app")).toMatchObject([{ id: task, isAsked: true }]);
    expect(await ledger.endTask(held, "done", "")).toMatchObject({ ok: false, why: "unanswered" });
    expect(await ledger.answer(question, "Newest")).toMatchObject({ ok: true });
    expect(await ledger.openQuestions()).toEqual([]);
    expect(await ledger.unread(held)).toMatchObject([
      { kind: "decided", detail: { question, what: "Newest", source: "developer" } },
    ]);
    expect(await ledger.answer(999, "?")).toEqual({ ok: false, why: "notFound" });
  });

  it("no longer waits when its task was dropped", async () => {
    const task = await addTask();
    await ask(await claim(first, task));
    await ledger.dropTask(task);
    expect(await ledger.openQuestions()).toEqual([]);
  });

  it("is not a session's to answer, unless it heard the answer", async () => {
    const held = await claim(first, await addTask());
    const settles = { question: await ask(held) };
    expect(await ledger.decide(held, { ...guess, settles })).toMatchObject({
      why: "developersToAnswer",
    });
    const source = { by: "heard", quote: "newest please" } as const;
    expect(await ledger.decide(held, { ...guess, source, settles })).toMatchObject({ ok: true });
    expect(await ledger.openQuestions()).toEqual([]);
  });

  it("keeps only the last answer standing, whichever way the ones before were replaced", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const question = await ask(held);
    const answered = await ledger.answer(question, "Newest");
    if (!answered.ok) throw new Error(answered.why);
    const source = { by: "heard", quote: "oldest" } as const;
    const settles = { decision: answered.decision };
    await ledger.decide(held, { what: "Oldest", why: "", source, settles });
    await ledger.answer(question, "Newest after all");
    expect((await ledger.readTask(task))?.decisions.map(({ what }) => what)).toEqual([
      "Newest after all",
    ]);
  });
});

describe("a decision", () => {
  it("can be overturned once, and the developer's only with their words", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const made = await ledger.decide(held, guess);
    if (!made.ok) throw new Error(made.why);
    const settles = { decision: made.decision };
    const source = { by: "heard", quote: "no index" } as const;
    const heard = await ledger.decide(held, { ...guess, source, settles });
    if (!heard.ok) throw new Error(heard.why);
    expect(await ledger.decide(held, { ...guess, settles })).toMatchObject({
      why: "replacedAlready",
    });
    expect(
      await ledger.decide(held, { ...guess, settles: { decision: heard.decision } }),
    ).toMatchObject({ why: "developersToAnswer" });
  });

  it("settles only what is on its own task", async () => {
    const other = await claim(second, await addTask());
    const question = await ask(other);
    const made = await ledger.decide(other, guess);
    if (!made.ok) throw new Error(made.why);
    const held = await claim(first, await addTask());
    for (const settles of [{ question }, { decision: made.decision }])
      expect(await ledger.decide(held, { ...guess, settles })).toMatchObject({
        why: "notOfThisTask",
      });
  });
});

describe("the history", () => {
  it("holds every step in order, and is read in parts", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    await ledger.endTask(held, "done", "sorted");
    const all = await ledger.history();
    expect(all.map(({ kind }) => kind)).toEqual([
      "projectAdded",
      "taskAdded",
      "claimed",
      "claimEnded",
      "stateChanged",
    ]);
    expect(await ledger.history(all[1]?.seq, 2)).toEqual(all.slice(2, 4));
    expect((await ledger.readTask(task))?.history).toEqual(all.slice(1));
  });

  it("and everything else are still there after the ledger is started again", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const before = await ledger.readTask(task);
    await evictDurableObject(ledger);
    expect(await ledger.readTask(task)).toEqual(before);
    expect(await ledger.checkIn(held)).toMatchObject({ ok: true });
  });

  it("is written with the change it tells of, or neither is", async () => {
    const task = await addTask();
    await runInDurableObject(ledger, (_, { storage }) => {
      storage.sql.exec(
        "CREATE TRIGGER full BEFORE INSERT ON events BEGIN SELECT raise(ABORT, 'full'); END",
      );
    });
    const edited = await runInDurableObject(ledger, (one) => {
      try {
        one.editTask(task, 1, { title: "Lost", words: "" });
        return "written";
      } catch {
        return "refused";
      }
    });
    expect(edited).toBe("refused");
    expect((await ledger.readTask(task))?.task.title).toBe("Sort the list");
  });
});
