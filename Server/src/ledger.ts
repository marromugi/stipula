import { DurableObject } from "cloudflare:workers";
import { MIGRATIONS } from "./schema";

export type Project = { id: string; name: string };
export type TaskState = "proposed" | "ready" | "done" | "dropped";
export type Task = {
  id: string;
  project: string;
  parent: string | null;
  title: string;
  words: string;
  version: number;
  state: TaskState;
};
export type Session = { id: string; place: string; url?: string };
export type Holder = {
  claim: number;
  task: string;
  session: string;
  place: string;
  url: string | null;
  branch: string;
  touches: string[];
  lastSeen: number;
};
/** `heard` is the developer's answer as a session heard it in conversation, kept with their words. */
export type Source = { by: "developer" } | { by: "session" } | { by: "heard"; quote: string };
/** What a new decision answers or overturns. A question's answer is overturned through either. */
export type Settled = { question: number } | { decision: number };
export type Decision = {
  id: number;
  task: string;
  what: string;
  why: string;
  source: "developer" | "heard" | "session";
  quote: string | null;
  replaces: number | null;
};
export type Ask = {
  words: string;
  options: string[];
  /** Which of `options` the session would take. */
  recommended?: number;
  /** An approval is for what spends money or can't be undone. */
  kind: "direction" | "approval";
};
export type Question = Ask & { id: number; task: string; decision: number | null };
type Written = { title: string; words: string };
type Happening =
  | { kind: "projectAdded"; detail: { id: string; name: string } }
  | { kind: "taskAdded"; detail: Written & { state: TaskState; parent?: string; quote?: string } }
  | { kind: "taskEdited"; detail: { before: Written; after: Written } }
  | { kind: "stateChanged"; detail: { before: TaskState; after: TaskState; quote?: string } }
  | { kind: "claimed"; detail: { claim: number; branch: string; touches: string[] } }
  | { kind: "claimEnded"; detail: { claim: number; why: string } }
  | { kind: "noted"; detail: { note: string } }
  | { kind: "asked"; detail: Ask & { question: number } }
  | {
      kind: "decided";
      detail: {
        decision: number;
        what: string;
        why: string;
        source: Source["by"];
        quote?: string;
        question?: number;
        replaces?: number;
      };
    };
export type Event = Happening & {
  seq: number;
  at: number;
  /** `developer`, or a session's id after `session:`. */
  writer: string;
  task: string | null;
};

type No<Why extends string> = { ok: false; why: Why };
type Yes<What = unknown> = { ok: true } & What;
const no = <Why extends string>(why: Why): No<Why> => ({ ok: false, why });
/** What a holder gets back from everything it does: `unread` comes again until `readTo` says it was read. */
type Held<What, Why extends string = never> =
  | ((Yes<What> | No<Why>) & { unread: Event[] })
  | (No<"ended"> & { holder?: Holder })
  | No<"notFound">;
type Claim = { id: number; task: string; session: string; readTo: number; endedAt: number | null };

const DEVELOPER = "developer";
const isOver = ({ state }: Task) => state === "done" || state === "dropped";
/** Whether one of two paths is the other, or holds it. */
const meets = (one: string, other: string) => {
  const a = asFolder(one);
  const b = asFolder(other);
  return a.startsWith(b) || b.startsWith(a);
};
const asFolder = (path: string) =>
  path
    .split("/")
    .filter((part) => part !== "" && part !== ".")
    .map((part) => `${part}/`)
    .join("");
const writerOf = (session: string) => `session:${session}`;

/** The one place where tasks, who is on them, what was decided, and everything that happened are kept. */
export class Ledger extends DurableObject {
  private readonly sql = this.ctx.storage.sql;

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.storage.transactionSync(() => {
      this.sql.exec("CREATE TABLE IF NOT EXISTS migrations (count INTEGER NOT NULL) STRICT");
      const done = this.first<{ count: number }>("SELECT count FROM migrations")?.count ?? 0;
      for (const migration of MIGRATIONS.slice(done)) this.sql.exec(migration);
      this.sql.exec("DELETE FROM migrations");
      // An older version may start on what a newer one left, and the newer one comes back after it.
      this.sql.exec("INSERT INTO migrations VALUES (?)", Math.max(done, MIGRATIONS.length));
    });
  }

  /** The first to sign in is the developer from then on, and nobody else ever is. */
  belongsTo(person: string): boolean {
    this.sql.exec("INSERT INTO owner VALUES (1, ?) ON CONFLICT DO NOTHING", person);
    return this.first<{ person: string }>("SELECT person FROM owner")?.person === person;
  }

  // What the developer does.

  addProject(id: string, name: string): Yes | No<"taken"> {
    return this.write(() => {
      if (this.first("SELECT 1 FROM projects WHERE id = ?", id)) return no("taken");
      this.sql.exec("INSERT INTO projects (id, name) VALUES (?, ?)", id, name);
      this.record(DEVELOPER, null, { kind: "projectAdded", detail: { id, name } });
      return { ok: true };
    });
  }
  addTask(input: { project: string; parent?: string; title: string; words: string }) {
    return this.write(() => this.newTask(DEVELOPER, "ready", input));
  }
  /** `version` is the one the developer was looking at, so that a change made since is not lost. */
  editTask(
    id: string,
    version: number,
    { title, words }: { title: string; words: string },
  ): Yes | No<"notFound" | "over" | "changedSince"> {
    return this.write(() => {
      const task = this.task(id);
      if (!task) return no("notFound");
      if (isOver(task)) return no("over");
      if (task.version !== version) return no("changedSince");
      this.sql.exec(
        "UPDATE tasks SET title = ?, words = ?, version = version + 1 WHERE id = ?",
        title,
        words,
        id,
      );
      this.record(DEVELOPER, id, {
        kind: "taskEdited",
        detail: { before: { title: task.title, words: task.words }, after: { title, words } },
      });
      return { ok: true };
    });
  }
  /** `heard` is a yes given in conversation, with the session that heard it. */
  acceptTask(
    id: string,
    heard?: { session: string; quote: string },
  ): Yes | No<"notFound" | "notProposed"> {
    return this.write(() => {
      const task = this.task(id);
      if (!task) return no("notFound");
      if (task.state !== "proposed") return no("notProposed");
      this.setState(heard ? writerOf(heard.session) : DEVELOPER, task, "ready", heard?.quote);
      return { ok: true };
    });
  }
  /** Whoever is on it is taken off, and hears of it at the next thing it does. */
  dropTask(id: string): Yes | No<"notFound" | "over"> {
    return this.write(() => {
      const task = this.task(id);
      if (!task) return no("notFound");
      if (isOver(task)) return no("over");
      this.endClaim(DEVELOPER, id, "dropped");
      this.setState(DEVELOPER, task, "dropped");
      return { ok: true };
    });
  }
  releaseTask(id: string): Yes | No<"notHeld"> {
    return this.write(() =>
      this.endClaim(DEVELOPER, id, "released by the developer") ? { ok: true } : no("notHeld"),
    );
  }
  /** `standing` is the decision the developer saw on the question, if any, so that an answer given since is not replaced unseen. */
  answer(
    question: number,
    what: string,
    standing?: number,
  ): Yes<{ decision: number }> | No<"notFound" | "over" | "changedSince"> {
    return this.write(() => {
      const asked = this.question(question);
      const task = asked && this.task(asked.task);
      if (!task) return no("notFound");
      if (isOver(task)) return no("over");
      if (asked.decision !== (standing ?? null)) return no("changedSince");
      return {
        ok: true,
        decision: this.newDecision(DEVELOPER, task.id, {
          what,
          why: "",
          source: { by: "developer" },
          settles: { question },
        }),
      };
    });
  }

  // What a session does.

  /** With the developer's words, it is what they asked for; without them, it waits for their yes, unless it is part of a task they accepted. */
  proposeTask(
    session: string,
    {
      quote,
      ...input
    }: { project: string; parent?: string; title: string; words: string; quote?: string },
  ) {
    return this.write(() => {
      const parent = input.parent === undefined ? undefined : this.task(input.parent);
      const isWanted = quote !== undefined || parent?.state === "ready";
      return this.newTask(writerOf(session), isWanted ? "ready" : "proposed", input, quote);
    });
  }
  /**
   * `takeOver` names the claim that is not coming back, so that whoever took it over since stays, and says why.
   * All that others did on the task is unread to begin with, as nobody knows what the holder before had read.
   */
  claimTask(
    session: Session,
    {
      task: id,
      branch,
      touches,
      takeOver,
    }: {
      task: string;
      branch: string;
      touches: string[];
      takeOver?: { claim: number; why: string };
    },
  ):
    | Yes<{ claim: number; task: Task; overlaps: Holder[]; unread: Event[] }>
    | No<"notFound" | "notReady">
    | (No<"taken"> & { holder: Holder }) {
    return this.write(() => {
      this.meet(session);
      const task = this.task(id);
      if (!task) return no("notFound");
      if (task.state !== "ready") return no("notReady");
      const holder = this.holder(id);
      if (holder && holder.claim !== takeOver?.claim) return { ...no("taken"), holder };
      const writer = writerOf(session.id);
      if (holder && takeOver) this.endClaim(writer, id, takeOver.why);
      const overlaps = this.holders(task.project).flatMap(({ touches: theirs, ...other }) => {
        const both = theirs.filter((path) => touches.some((mine) => meets(path, mine)));
        return both.length > 0 ? [{ ...other, touches: both }] : [];
      });
      const claim = this.insert(
        "INSERT INTO claims (task, session, branch, touches) VALUES (?, ?, ?, ?)",
        id,
        session.id,
        branch,
        JSON.stringify(touches),
      );
      this.record(writer, id, { kind: "claimed", detail: { claim, branch, touches } });
      const unread = this.unreadOf({ task: id, session: session.id, readTo: 0 });
      return { ok: true, claim, task, overlaps, unread };
    });
  }
  checkIn(claim: number, readTo?: number, note?: string): Held<unknown> {
    return this.hold(claim, readTo, ({ task, session }) => {
      if (note !== undefined)
        this.record(writerOf(session), task, { kind: "noted", detail: { note } });
      return { ok: true };
    });
  }
  ask(claim: number, ask: Ask, readTo?: number): Held<{ question: number }> {
    return this.hold(claim, readTo, ({ task, session }) => {
      const question = this.insert(
        "INSERT INTO questions (task, words, options, recommended, kind) VALUES (?, ?, ?, ?, ?)",
        task,
        ask.words,
        JSON.stringify(ask.options),
        ask.recommended ?? null,
        ask.kind,
      );
      this.record(writerOf(session), task, { kind: "asked", detail: { question, ...ask } });
      return { ok: true, question };
    });
  }
  decide(
    claim: number,
    decision: {
      what: string;
      why: string;
      source: Exclude<Source, { by: "developer" }>;
      settles?: Settled;
    },
    readTo?: number,
  ): Held<
    { decision: number },
    "notOfThisTask" | "answeredAlready" | "replacedAlready" | "developersToAnswer"
  > {
    return this.hold(claim, readTo, ({ task, session }) => {
      const { settles, source } = decision;
      const isGuess = source.by === "session";
      if (settles && "question" in settles) {
        const question = this.question(settles.question);
        if (question?.task !== task) return no("notOfThisTask");
        if (question.decision !== null) return no("answeredAlready");
        if (isGuess) return no("developersToAnswer");
      }
      if (settles && "decision" in settles) {
        const old = this.first<Decision>("SELECT * FROM decisions WHERE id = ?", settles.decision);
        if (old?.task !== task) return no("notOfThisTask");
        if (this.first("SELECT 1 FROM decisions WHERE replaces = ?", old.id))
          return no("replacedAlready");
        if (old.source !== "session" && isGuess) return no("developersToAnswer");
      }
      return { ok: true, decision: this.newDecision(writerOf(session), task, decision) };
    });
  }
  /** Not done while anything is unread or unanswered: the work may not be what is wanted any more. */
  endTask(
    claim: number,
    outcome: "done" | "released",
    summary: string,
    readTo?: number,
  ): Held<unknown, "unread" | "unanswered"> {
    return this.hold(claim, readTo, (held) => {
      const task = this.task(held.task);
      if (!task) throw new Error(`Claim ${claim} is on ${held.task}, which was never written`);
      if (outcome === "done") {
        if (this.unreadOf(held).length > 0) return no("unread");
        if (this.first("SELECT 1 FROM questions WHERE task = ? AND decision IS NULL", task.id))
          return no("unanswered");
      }
      this.endClaim(writerOf(held.session), task.id, summary);
      if (outcome === "done") this.setState(writerOf(held.session), task, "done");
      return { ok: true };
    });
  }
  /** For a command that waits. It marks nothing read, so an answer that is lost on the way comes again. */
  unread(claim: number): Held<unknown> {
    const held = this.claim(claim);
    if (!held) return no("notFound");
    if (held.endedAt !== null) return { ...no("ended"), holder: this.holder(held.task) };
    return { ok: true, unread: this.unreadOf(held) };
  }

  // What both read.

  listProjects(): Project[] {
    return this.all<Project>("SELECT id, name FROM projects ORDER BY rowid");
  }
  listTasks(project?: string): (Task & { holder?: Holder; isAsked: boolean })[] {
    const holders = new Map(this.holders().map((holder) => [holder.task, holder]));
    const asked = new Set(this.openQuestions().map(({ task }) => task));
    return this.all<Task>(
      "SELECT * FROM tasks WHERE state IN ('proposed', 'ready') AND project = coalesce(?, project) ORDER BY rowid",
      project ?? null,
    ).map((task) => ({ ...task, holder: holders.get(task.id), isAsked: asked.has(task.id) }));
  }
  readTask(id: string) {
    const task = this.task(id);
    return (
      task && {
        task,
        holder: this.holder(id),
        decisions: this.all<Decision>(
          "SELECT * FROM decisions WHERE task = ?1 AND id NOT IN (SELECT replaces FROM decisions WHERE replaces IS NOT NULL) ORDER BY id",
          id,
        ),
        questions: this.questionsWhere("task = ?", id),
        history: this.eventsWhere("task = ?", id),
      }
    );
  }
  openQuestions(): Question[] {
    return this.questionsWhere(
      "decision IS NULL AND (SELECT state FROM tasks WHERE id = task) IN ('proposed', 'ready')",
    );
  }
  /** Everything that was done to the projects and their tasks. */
  history(after = 0, most = 1000): Event[] {
    return this.eventsWhere(
      "seq IN (SELECT seq FROM events WHERE seq > ? ORDER BY seq LIMIT ?)",
      after,
      most,
    );
  }

  // How it is kept.

  /** A change and its place in the history are written together, or neither is. */
  private write<T>(change: () => T): T {
    return this.ctx.storage.transactionSync(change);
  }
  private all<Row extends Record<string, SqlStorageValue>>(
    query: string,
    ...values: SqlStorageValue[]
  ) {
    return this.sql.exec<Row>(query, ...values).toArray();
  }
  private first<Row extends Record<string, SqlStorageValue>>(
    query: string,
    ...values: SqlStorageValue[]
  ) {
    return this.all<Row>(query, ...values)[0];
  }
  private insert(query: string, ...values: SqlStorageValue[]): number {
    return this.sql.exec<{ id: number }>(`${query} RETURNING id`, ...values).one().id;
  }
  private record(writer: string, task: string | null, { kind, detail }: Happening): void {
    this.sql.exec(
      "INSERT INTO events (at, writer, kind, task, detail) VALUES (?, ?, ?, ?, ?)",
      Date.now(),
      writer,
      kind,
      task,
      JSON.stringify(detail),
    );
  }
  private eventsWhere(where: string, ...values: SqlStorageValue[]): Event[] {
    type Row = {
      seq: number;
      at: number;
      writer: string;
      kind: string;
      task: string | null;
      detail: string;
    };
    return this.all<Row>(`SELECT * FROM events WHERE ${where} ORDER BY seq`, ...values).map(
      (row) => {
        const event: unknown = { ...row, detail: JSON.parse(row.detail) };
        // Only `record` writes these, and it takes nothing but a `Happening`.
        return event as Event;
      },
    );
  }
  private questionsWhere(where: string, ...values: SqlStorageValue[]): Question[] {
    type Row = Omit<Question, "options" | "recommended"> & {
      options: string;
      recommended: number | null;
    };
    return this.all<Row>(`SELECT * FROM questions WHERE ${where} ORDER BY id`, ...values).map(
      ({ options, recommended, ...question }) => ({
        ...question,
        options: JSON.parse(options) as string[],
        recommended: recommended ?? undefined,
      }),
    );
  }
  private task = (id: string) => this.first<Task>("SELECT * FROM tasks WHERE id = ?", id);
  private claim = (id: number) => this.first<Claim>("SELECT * FROM claims WHERE id = ?", id);
  private question = (id: number) => this.questionsWhere("id = ?", id)[0];

  private holders(project?: string): Holder[] {
    return this.all<Omit<Holder, "touches"> & { touches: string }>(
      `SELECT claims.id AS claim, task, session, place, url, branch, touches, lastSeen
       FROM claims JOIN sessions ON sessions.id = session JOIN tasks ON tasks.id = task
       WHERE endedAt IS NULL AND project = coalesce(?, project) ORDER BY claims.id`,
      project ?? null,
    ).map((holder) => ({ ...holder, touches: JSON.parse(holder.touches) as string[] }));
  }
  private holder(task: string): Holder | undefined {
    return this.holders().find((holder) => holder.task === task);
  }
  private meet({ id, place, url }: Session): void {
    this.sql.exec(
      `INSERT INTO sessions VALUES (?, ?, ?, ?)
       ON CONFLICT (id) DO UPDATE SET place = excluded.place, url = excluded.url, lastSeen = excluded.lastSeen`,
      id,
      place,
      url ?? null,
      Date.now(),
    );
  }
  private newTask(
    writer: string,
    state: "proposed" | "ready",
    {
      project,
      parent,
      title,
      words,
    }: { project: string; parent?: string; title: string; words: string },
    quote?: string,
  ): Yes<{ task: string; state: TaskState }> | No<"noSuchProject" | "noSuchParent"> {
    if (parent !== undefined && this.task(parent)?.project !== project) return no("noSuchParent");
    const numbered = this.first<{ lastNumber: number }>(
      "UPDATE projects SET lastNumber = lastNumber + 1 WHERE id = ? RETURNING lastNumber",
      project,
    );
    if (!numbered) return no("noSuchProject");
    const id = `${project}-${numbered.lastNumber}`;
    this.sql.exec(
      "INSERT INTO tasks (id, project, parent, title, words, state) VALUES (?, ?, ?, ?, ?, ?)",
      id,
      project,
      parent ?? null,
      title,
      words,
      state,
    );
    this.record(writer, id, { kind: "taskAdded", detail: { parent, title, words, state, quote } });
    return { ok: true, task: id, state };
  }
  private setState(writer: string, { id, state }: Task, next: TaskState, quote?: string): void {
    this.sql.exec("UPDATE tasks SET state = ? WHERE id = ?", next, id);
    this.record(writer, id, {
      kind: "stateChanged",
      detail: { before: state, after: next, quote },
    });
  }
  private newDecision(
    writer: string,
    task: string,
    input: { what: string; why: string; source: Source; settles?: Settled },
  ): number {
    const { what, why, source, settles } = input;
    const question = settles && "question" in settles ? settles.question : undefined;
    const replaces =
      settles && "decision" in settles
        ? settles.decision
        : question === undefined
          ? undefined
          : (this.question(question)?.decision ?? undefined);
    const quote = source.by === "heard" ? source.quote : undefined;
    const decision = this.insert(
      "INSERT INTO decisions (task, what, why, source, quote, replaces) VALUES (?, ?, ?, ?, ?, ?)",
      task,
      what,
      why,
      source.by,
      quote ?? null,
      replaces ?? null,
    );
    this.sql.exec(
      "UPDATE questions SET decision = ?1 WHERE id = ?2 OR decision = ?3",
      decision,
      question ?? null,
      replaces ?? null,
    );
    this.record(writer, task, {
      kind: "decided",
      detail: { decision, what, why, source: source.by, quote, question, replaces },
    });
    return decision;
  }
  private endClaim(writer: string, task: string, why: string): boolean {
    const holder = this.holder(task);
    if (!holder) return false;
    this.sql.exec("UPDATE claims SET endedAt = ? WHERE id = ?", Date.now(), holder.claim);
    this.record(writer, task, { kind: "claimEnded", detail: { claim: holder.claim, why } });
    return true;
  }
  private unreadOf({ task, session, readTo }: Pick<Claim, "task" | "session" | "readTo">): Event[] {
    return this.eventsWhere(
      "task = ? AND seq > ? AND writer <> ?",
      task,
      readTo,
      writerOf(session),
    );
  }
  /** Runs what a holder does, unless the task is no longer its own. */
  private hold<What, Why extends string = never>(
    id: number,
    readTo: number | undefined,
    act: (claim: Claim) => Yes<What> | No<Why>,
  ): Held<What, Why> {
    return this.write(() => {
      const claim = this.claim(id);
      if (!claim) return no("notFound");
      if (claim.endedAt !== null) return { ...no("ended"), holder: this.holder(claim.task) };
      // Only a number that came with this task says that it was read: they are counted across all tasks.
      const isGiven =
        readTo !== undefined &&
        this.first("SELECT 1 FROM events WHERE seq = ? AND task = ?", readTo, claim.task);
      const upTo = isGiven ? Math.max(claim.readTo, readTo) : claim.readTo;
      this.sql.exec("UPDATE claims SET readTo = ? WHERE id = ?", upTo, id);
      this.sql.exec("UPDATE sessions SET lastSeen = ? WHERE id = ?", Date.now(), claim.session);
      const read = { ...claim, readTo: upTo };
      return { ...act(read), unread: this.unreadOf(read) };
    });
  }
}
