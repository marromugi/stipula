import { evictDurableObject, runInDurableObject } from "cloudflare:test";
import { exports } from "cloudflare:workers";
import { beforeEach, describe, expect, it } from "vitest";
import type { Ask, Ledger, Session } from "../src/ledger";
import { MIGRATIONS } from "../src/schema";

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
/** On the task, with all there was to read behind it. */
const claimRead = async (session: Session, task: string) => {
  const held = await claim(session, task);
  await ledger.checkIn(held, (await ledger.history()).at(-1)?.seq);
  return held;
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
      takeOver: { claim: old, why: "its machine is gone" },
    });
    expect(taken.ok).toBe(true);
    const refused = { ok: false, why: "ended", holder: { session: "second" } };
    expect(await ledger.checkIn(old)).toMatchObject(refused);
    expect(await ledger.ask(old, { words: "?", options: [], kind: "direction" })).toMatchObject(
      refused,
    );
    expect(await ledger.decide(old, guess)).toMatchObject(refused);
    expect(await ledger.endTask(old, "done", "")).toMatchObject(refused);
    expect(await ledger.unread(old)).toMatchObject(refused);
  });

  it("changes hands once, when two sessions saw the same one gone", async () => {
    const task = await addTask();
    const takeOver = { claim: await claim(first, task), why: "gone" };
    const go = (id: string) =>
      ledger.claimTask({ id, place: "cloud" }, { task, branch: id, touches: [], takeOver });
    const all = await Promise.all([go("second"), go("third")]);
    expect(all.filter(({ ok }) => ok)).toHaveLength(1);
  });

  it("is one session even for code that forgets to look", async () => {
    await claim(first, await addTask());
    const written = await runInDurableObject(ledger, (_, { storage }) => {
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
    await ledger.addProject("other", "Other");
    await ledger.addTask({ project: "other", title: "T", words: "W" });
    await claim({ id: "elsewhere", place: "mac" }, "other-1", ["src/list"]);
    const overlapsOf = async (touches: string[]) => {
      const claimed = await ledger.claimTask(second, {
        task: await addTask(),
        branch: "b",
        touches,
      });
      if (!claimed.ok) throw new Error(claimed.why);
      await ledger.endTask(claimed.claim, "released", "");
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
    expect(await ledger.endTask(held, "released", "stopping")).toMatchObject({ ok: true });
    const again = await claim(second, task);
    await ask(again);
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
    const proposed = await ledger.proposeTask("first", { project: "app", title: "T", words: "W" });
    expect(proposed).toEqual({ ok: true, task: "app-1", state: "proposed" });
    const input = { task: "app-1", branch: "b", touches: [] };
    expect(await ledger.claimTask(first, input)).toEqual({ ok: false, why: "notReady" });
    expect(await ledger.acceptTask("app-1")).toEqual({ ok: true });
    expect(await ledger.acceptTask("app-1")).toEqual({ ok: false, why: "notProposed" });
    expect(await ledger.claimTask(first, input)).toMatchObject({ ok: true });
  });

  it("is what the developer said yes to in conversation", async () => {
    await ledger.proposeTask("first", { project: "app", title: "T", words: "W" });
    const heard = { session: "second", quote: "yes, that one" };
    expect(await ledger.acceptTask("app-1", heard)).toEqual({ ok: true });
    expect((await ledger.readTask("app-1"))?.history.at(-1)).toMatchObject({
      writer: "session:second",
      detail: { before: "proposed", after: "ready", quote: "yes, that one" },
    });
  });

  it("is what the developer said, and a part of what they accepted", async () => {
    const input = { project: "app", title: "T", words: "W" };
    expect(await ledger.proposeTask("first", { ...input, quote: "do it" })).toMatchObject({
      state: "ready",
    });
    expect(await ledger.proposeTask("first", { ...input, parent: "app-1" })).toMatchObject({
      state: "ready",
    });
    await ledger.proposeTask("first", input);
    expect(await ledger.proposeTask("first", { ...input, parent: "app-3" })).toMatchObject({
      state: "proposed",
    });
  });

  it("is not a task that is over, which nothing changes any more", async () => {
    const dropped = await addTask();
    const held = await claim(first, dropped);
    expect(await ledger.dropTask(dropped)).toEqual({ ok: true });
    expect(await ledger.checkIn(held)).toMatchObject({ ok: false, why: "ended" });
    const done = await addTask();
    const finished = await claim(first, done);
    const question = await ask(finished);
    await ledger.answer(question, "Newest");
    await ledger.endTask(finished, "done", "", (await ledger.history()).at(-1)?.seq);
    for (const task of [dropped, done]) {
      const input = { task, branch: "b", touches: [] };
      expect(await ledger.claimTask(first, input)).toEqual({ ok: false, why: "notReady" });
      expect(await ledger.dropTask(task)).toEqual({ ok: false, why: "over" });
      const edit = await ledger.editTask(task, 1, { title: "Late", words: "" });
      expect(edit).toEqual({ ok: false, why: "over" });
      const part = { project: "app", parent: task, title: "T", words: "W" };
      expect(await ledger.proposeTask("first", part)).toMatchObject({ state: "proposed" });
    }
    expect(await ledger.answer(question, "Oldest")).toEqual({ ok: false, why: "over" });
  });

  it("is listed by project, in the order it was written, with what waits for a yes", async () => {
    await ledger.addProject("other", "Other");
    await addTask("One");
    await ledger.proposeTask("first", { project: "app", title: "Two", words: "" });
    await ledger.addTask({ project: "other", title: "Three", words: "" });
    await ledger.dropTask(await addTask("Four"));
    const titles = (tasks: { title: string }[]) => tasks.map(({ title }) => title);
    expect(titles(await ledger.listTasks())).toEqual(["One", "Two", "Three"]);
    expect(titles(await ledger.listTasks("app"))).toEqual(["One", "Two"]);
  });

  it("is only what exists", async () => {
    const none = { ok: false, why: "notFound" };
    expect(await ledger.editTask("app-9", 1, { title: "", words: "" })).toEqual(none);
    expect(await ledger.acceptTask("app-9")).toEqual(none);
    expect(await ledger.dropTask("app-9")).toEqual(none);
    expect(await ledger.claimTask(first, { task: "app-9", branch: "b", touches: [] })).toEqual(
      none,
    );
    expect(await ledger.checkIn(9)).toEqual(none);
    expect(await ledger.unread(9)).toEqual(none);
    expect(await ledger.readTask("app-9")).toBeUndefined();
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
    const held = await claimRead(first, task);
    expect(await ledger.checkIn(held)).toEqual({ ok: true, unread: [] });
    await ledger.editTask(task, 1, { title: "Sort", words: "Oldest first" });
    const told = await ledger.checkIn(held);
    if (!told.ok) throw new Error(told.why);
    expect(told.unread).toMatchObject([{ kind: "taskEdited", writer: "developer" }]);
    expect(await ledger.unread(held)).toEqual(told);
    const refused = { ok: false, why: "unread", unread: told.unread };
    expect(await ledger.endTask(held, "done", "sorted")).toEqual(refused);
    expect(await ledger.checkIn(held, told.unread[0]?.seq)).toMatchObject({ unread: [] });
    expect(await ledger.endTask(held, "done", "sorted")).toMatchObject({ ok: true });
  });

  it("stays unread for a number not given out yet, and read after an older one", async () => {
    const task = await addTask();
    const held = await claimRead(first, task);
    await ledger.editTask(task, 1, { title: "Sort", words: "Oldest first" });
    expect(await ledger.checkIn(held, 1_000_000)).toMatchObject({
      unread: [{ kind: "taskEdited" }],
    });
    await ledger.checkIn(held, (await ledger.history()).at(-1)?.seq);
    expect(await ledger.checkIn(held, 0)).toMatchObject({ unread: [] });
  });

  it("reaches the next holder, whoever had read it before", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const question = await ask(held);
    expect(await ledger.endTask(held, "released", "waiting")).toMatchObject({ ok: true });
    await ledger.answer(question, "Newest");
    const next = await ledger.claimTask(second, { task, branch: "b", touches: [] });
    if (!next.ok) throw new Error(next.why);
    expect(next.unread.map(({ kind }) => kind)).toEqual([
      "taskAdded",
      "claimed",
      "asked",
      "claimEnded",
      "decided",
    ]);
    expect(await ledger.endTask(next.claim, "done", "")).toMatchObject({
      ok: false,
      why: "unread",
    });
  });

  it("is refused when it was made from an older version", async () => {
    const task = await addTask();
    const change = { title: "Sort", words: "Oldest first" };
    expect(await ledger.editTask(task, 1, change)).toEqual({ ok: true });
    expect(await ledger.editTask(task, 1, change)).toEqual({ ok: false, why: "changedSince" });
  });

  it("does not bring a session its own notes, or another task's changes", async () => {
    const held = await claimRead(first, await addTask());
    const other = await addTask();
    await ledger.checkIn(held, undefined, "half way");
    await ask(await claim(second, other));
    await ledger.editTask(other, 1, { title: "Other", words: "" });
    expect(await ledger.unread(held)).toEqual({ ok: true, unread: [] });
    expect(await ledger.endTask(held, "done", "")).toMatchObject({ ok: true });
  });
});

describe("a question", () => {
  it("waits in the list until the developer answers, and the answer reaches the session", async () => {
    const task = await addTask();
    const held = await claimRead(first, task);
    const question = await ask(held);
    expect(await ledger.openQuestions()).toMatchObject([
      { id: question, options: ["Newest", "Oldest"] },
    ]);
    expect(await ledger.listTasks("app")).toMatchObject([{ id: task, isAsked: true }]);
    expect(await ledger.endTask(held, "done", "")).toMatchObject({ ok: false, why: "unanswered" });
    expect(await ledger.answer(question, "Newest")).toMatchObject({ ok: true });
    expect(await ledger.openQuestions()).toEqual([]);
    expect(await ledger.unread(held)).toMatchObject({
      unread: [{ kind: "decided", detail: { question, what: "Newest", source: "developer" } }],
    });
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
    expect(await ledger.decide(held, { ...guess, source, settles })).toMatchObject({
      why: "answeredAlready",
    });
  });

  it("keeps only the last answer standing, whichever way the ones before were replaced", async () => {
    const task = await addTask();
    const held = await claim(first, task);
    const question = await ask(held);
    const answered = await ledger.answer(question, "Newest");
    if (!answered.ok) throw new Error(answered.why);
    const source = { by: "heard", quote: "oldest" } as const;
    const settles = { decision: answered.decision };
    expect(await ledger.decide(held, { ...guess, settles })).toMatchObject({
      why: "developersToAnswer",
    });
    const oldest = await ledger.decide(held, { what: "Oldest", why: "", source, settles });
    if (!oldest.ok) throw new Error(oldest.why);
    const unseen = { ok: false, why: "changedSince" };
    expect(await ledger.answer(question, "Newest after all")).toEqual(unseen);
    expect(await ledger.answer(question, "Newest after all", answered.decision)).toEqual(unseen);
    await ledger.answer(question, "Newest after all", oldest.decision);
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
    const better = await ledger.decide(held, { ...guess, settles: { decision: made.decision } });
    if (!better.ok) throw new Error(better.why);
    const settles = { decision: better.decision };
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

    await ledger.addTask({ project: "app", ...words });
    await ledger.proposeTask("first", {
      project: "app",
      parent: "app-1",
      ...words,
      quote: "do it",
    });
    await ledger.editTask("app-2", 1, edited);
    await claim(first, "app-2", ["src"]);
    await ledger.checkIn(1, undefined, "half way");
    await ledger.ask(1, asked);
    await ledger.claimTask(
      { ...second, url },
      { task: "app-2", branch: "b", touches: [], takeOver: { claim: 1, why: "gone" } },
    );
    await ledger.decide(2, { ...guess });
    await ledger.decide(2, { ...said, settles: { question: 1 } });
    await ledger.answer(1, "Yes", 2);
    const last = (await ledger.history()).at(-1)?.seq;

    const task = {
      id: "app-2",
      project: "app",
      parent: "app-1",
      ...edited,
      version: 2,
      state: "ready",
    };
    const read = await ledger.readTask("app-2");
    expect(read).toMatchObject({
      task,
      holder: { claim: 2, session: "second", place: "mac", url, branch: "b" },
      questions: [{ id: 1, task: "app-2", ...asked, decision: 3 }],
    });
    expect(read?.decisions).toEqual([
      {
        id: 1,
        task: "app-2",
        what: guess.what,
        why: guess.why,
        source: "session",
        quote: null,
        replaces: null,
      },
      { id: 3, task: "app-2", what: "Yes", why: "", source: "developer", quote: null, replaces: 2 },
    ]);

    await ledger.endTask(2, "done", "sorted", last);
    await claim(first, "app-1");
    await ledger.releaseTask("app-1");
    await ledger.dropTask("app-1");
    const all = await ledger.history();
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
    expect(await ledger.history(all[1]?.seq, 2)).toEqual(all.slice(2, 4));
    expect((await ledger.readTask("app-1"))?.history).toEqual(
      all.filter((event) => event.task === "app-1"),
    );
  });

  it("is kept when an older version starts on it and the newer one comes back", async () => {
    MIGRATIONS.push("ALTER TABLE tasks ADD COLUMN extra TEXT");
    await evictDurableObject(ledger);
    await ledger.listTasks();
    const newer = MIGRATIONS.pop();
    await evictDurableObject(ledger);
    await ledger.listTasks();
    if (newer) MIGRATIONS.push(newer);
    await evictDurableObject(ledger);
    expect(await ledger.history()).toHaveLength(1);
    MIGRATIONS.pop();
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
