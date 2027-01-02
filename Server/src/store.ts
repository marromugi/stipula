import { DurableObject } from "cloudflare:workers";
import { MIGRATIONS } from "./schema";

export type ProjectLook = {
  icon: string;
  color: "red" | "orange" | "yellow" | "green" | "cyan" | "blue" | "purple" | "pink";
};
export type Project = { id: string; name: string; look?: ProjectLook };
export type Kind = "add" | "fix" | "polish" | "study";
export type TaskState = "proposed" | "ready" | "done" | "dropped";
export type Task = {
  id: string;
  project: string;
  parent: string | null;
  title: string;
  words: string;
  version: number;
  state: TaskState;
  kind: Kind | null;
};
/** An agent that asks to be let in. Only `domain` is checked: the name is what it says of itself. */
export type Asking = {
  id: string;
  name: string;
  domain: string | null;
  /** Where the access is sent. */
  host: string;
};
export type Connection = Asking & { allowedAt: number; lastUsed: number };
export type AskingWithCode = Asking & {
  /** Shown on both screens, so that the developer lets in the one they are looking at. */
  code: string;
  askedAt: number;
};
type TaskInput = {
  project: string;
  parent?: string;
  title: string;
  words: string;
  /** Tasks that have to end first. */
  waitsFor?: string[];
  kind?: Kind;
};
export type Session = { id: string; place: string; url?: string };
export type Holder = {
  claim: number;
  task: string;
  session: string;
  place: string;
  url: string | null;
  branch: string | null;
  branchUrl: string | null;
  touches: string[];
  lastSeen: number;
};
/** What a task can't go on without: the end of another task, or a moment. A question without an answer holds it up as well. */
export type WaitOn = { task: string } | { until: number };
export type Wait = {
  id: number;
  task: string;
  onTask: string | null;
  until: number | null;
  why: string;
  writer: string;
  /** The task it is on was dropped, so nothing will end it: someone has to say whether it is still needed. */
  isBroken: boolean;
};
/**
 * Where a session works, as far as it knows. What it leaves out stays as it was.
 * `branchUrl` is the page of the branch, there once the branch is on the remote.
 */
export type Place = { branch?: string; branchUrl?: string; touches?: string[] };
/**
 * Whose choice something is. `heard` is the developer's, as a session heard it in conversation, kept with their words
 * and with what the session had put to them, as a yes alone says nothing.
 */
export type Source =
  | { by: "developer" }
  | { by: "session" }
  | { by: "heard"; quote: string; proposal?: string };
/** What a new choice answers or overturns. Agreements and decisions are numbered together. A question's answer is overturned through either. */
export type Settled = { question: number } | { decision: number };
type Chosen = { id: number; task: string; what: string; why: string; replaces: number | null };
/** What a session chose by itself. */
export type Decision = Chosen & { source: "session" };
/** What the developer chose: with a session in conversation, or as the answer to its question. It outweighs every decision. */
export type Agreement = Chosen & {
  source: "developer" | "heard";
  quote: string | null;
  proposal: string | null;
  /** The developer allowed something. There only when they did. */
  isPermission?: true;
  /** Who they agreed on it with. */
  session?: { id: string; place: string; url: string | null };
};
export type Ask = {
  words: string;
  options: string[];
  /** Which of `options` the session would take. */
  recommended?: number;
  /** An approval is for what spends money or can't be undone. */
  kind: "direction" | "approval";
  /** Which of `options` allows it. */
  permits?: number;
};
export type Question = Ask & { id: number; task: string; decision: number | null };
type Written = { title: string; words: string };
type Happening =
  | { kind: "projectAdded"; detail: { id: string; name: string } }
  | { kind: "taskAdded"; detail: Written & { state: TaskState; parent?: string; quote?: string } }
  | { kind: "taskEdited"; detail: { before: Written; after: Written } }
  | { kind: "stateChanged"; detail: { before: TaskState; after: TaskState; quote?: string } }
  | { kind: "claimed"; detail: { claim: number; touches: string[] } & Place }
  | { kind: "moved"; detail: { claim: number; touches: string[] } & Place }
  | { kind: "overlapped"; detail: { with: string; touches: string[] } }
  | { kind: "waitAdded"; detail: { wait: number; onTask?: string; until?: number; why: string } }
  | { kind: "targetEnded"; detail: { wait: number; onTask: string; how: "done" | "dropped" } }
  | { kind: "waitRemoved"; detail: { wait: number; why: string } }
  | { kind: "claimEnded"; detail: { claim: number; why: string } }
  | { kind: "noted"; detail: { note: string; needs?: string } }
  | { kind: "asked"; detail: Ask & { question: number } }
  | {
      kind: "decided";
      detail: {
        decision: number;
        what: string;
        why: string;
        source: Source["by"];
        quote?: string;
        proposal?: string;
        question?: number;
        replaces?: number;
        isPermission?: true;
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
/** What a session writes down as chosen, by itself or by the developer. */
type Choice = {
  what: string;
  why: string;
  source: Exclude<Source, { by: "developer" }>;
  settles?: Settled;
  isPermission?: boolean;
};
type ChoiceRefused = "notOfThisTask" | "answeredAlready" | "replacedAlready" | "developersToAnswer";
type WaitRefused = "notFound" | "overAlready" | "circular";
type Claim = {
  id: number;
  task: string;
  session: string;
  branch: string | null;
  branchUrl: string | null;
  touches: string;
  readTo: number;
  endedAt: number | null;
};
type Started = { claim: number; task: Task; overlaps: Holder[]; unread: Event[] };

const ASKING_MILLISECONDS = 10 * 60 * 1000;
/** An access nobody uses ends by itself. */
export const IDLE_MILLISECONDS = 90 * 24 * 60 * 60 * 1000;
const MOST_ASKING = 20;
const DEVELOPER = "developer";
const isOver = ({ state }: Task) => state === "done" || state === "dropped";
const isWithin = (path: string, folder: string) => asFolder(path).startsWith(asFolder(folder));
/** Whether one of two paths is the other, or holds it. */
const meets = (one: string, other: string) => isWithin(one, other) || isWithin(other, one);
const asFolder = (path: string) =>
  path
    .split("/")
    .filter((part) => part !== "" && part !== ".")
    .map((part) => `${part}/`)
    .join("");
const touchesOf = ({ touches }: Pick<Claim, "touches">) => JSON.parse(touches) as string[];
/** A page is of one branch, so it does not stay when the branch is another. */
const branchAfter = (
  before: Pick<Claim, "branch" | "branchUrl">,
  { branch = before.branch ?? undefined, branchUrl }: Place,
): Place => {
  const isAnother = before.branch !== null && branch !== before.branch;
  return {
    branch,
    branchUrl: branchUrl ?? (isAnother ? undefined : (before.branchUrl ?? undefined)),
  };
};
/** What was written along with an option stands under it. */
const isPermitted = ({ options, permits }: Ask, answer: string) => {
  const option = permits === undefined ? undefined : options[permits];
  return option !== undefined && (answer === option || answer.startsWith(`${option}\n`));
};
const writerOf = (session: string) => `session:${session}`;

/** The one place where tasks, who is on them, what was decided, and everything that happened are kept. */
export class TaskStore extends DurableObject {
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

  // What the developer does.

  /** `session` is the one that adds it, when the developer does not do it themselves. */
  addProject(id: string, name: string, session?: string): Yes | No<"taken"> {
    return this.write(() => {
      if (this.first("SELECT 1 FROM projects WHERE id = ?", id)) return no("taken");
      this.sql.exec("INSERT INTO projects (id, name) VALUES (?, ?)", id, name);
      const writer = session === undefined ? DEVELOPER : writerOf(session);
      this.record(writer, null, { kind: "projectAdded", detail: { id, name } });
      return { ok: true };
    });
  }
  /** Only how it looks, so the history does not say it. */
  setLook(id: string, { icon, color }: ProjectLook): Yes | No<"notFound"> {
    const set = this.all(
      "UPDATE projects SET icon = ?, color = ? WHERE id = ? RETURNING id",
      icon,
      color,
      id,
    );
    return set.length > 0 ? { ok: true } : no("notFound");
  }
  addTask(input: TaskInput) {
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
  addWait(task: string, on: WaitOn, why: string): Yes<{ wait: number }> | No<WaitRefused | "over"> {
    return this.write(() => {
      const waiting = this.task(task);
      if (!waiting) return no("notFound");
      if (isOver(waiting)) return no("over");
      return this.newWait(DEVELOPER, task, on, why);
    });
  }
  removeWait(wait: number): Yes | No<"notFound"> {
    return this.write(() => {
      const found = this.waitsWhere("waits.id = ?", wait)[0];
      if (!found) return no("notFound");
      this.endWait(DEVELOPER, found, "removed by the developer");
      return { ok: true };
    });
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
          isPermission: isPermitted(asked, what),
        }),
      };
    });
  }

  /** Who asks can be anyone, so only the last few are kept, and each for a short while. */
  askToConnect({ id, name, domain, host }: Asking): { code: string } {
    return this.write(() => {
      this.sql.exec(
        "DELETE FROM asking WHERE state = 'waiting' AND rowid NOT IN (SELECT rowid FROM asking WHERE state = 'waiting' ORDER BY rowid DESC LIMIT ?)",
        MOST_ASKING - 1,
      );
      const used = new Set(this.listAsking().map((other) => other.code));
      let code: string;
      do
        code = String(crypto.getRandomValues(new Uint32Array(1))[0])
          .slice(-4)
          .padStart(4, "0");
      while (used.has(code));
      this.sql.exec(
        "INSERT INTO asking (id, name, domain, host, code, askedAt) VALUES (?, ?, ?, ?, ?, ?)",
        id,
        name,
        domain,
        host,
        code,
        Date.now(),
      );
      return { code };
    });
  }
  listAsking(): AskingWithCode[] {
    this.forgetAsking();
    return this.all<AskingWithCode>(
      "SELECT id, name, domain, host, code, askedAt FROM asking WHERE state = 'waiting' ORDER BY rowid",
    );
  }
  settleAsking(id: string, state: "allowed" | "refused"): Yes | No<"notFound"> {
    this.forgetAsking();
    const settled = this.all(
      "UPDATE asking SET state = ? WHERE id = ? AND state = 'waiting' RETURNING id",
      state,
      id,
    );
    return settled.length > 0 ? { ok: true } : no("notFound");
  }
  askingState(id: string): "waiting" | "allowed" | "refused" | "gone" {
    this.forgetAsking();
    type Row = { state: "waiting" | "allowed" | "refused" };
    return this.first<Row>("SELECT state FROM asking WHERE id = ?", id)?.state ?? "gone";
  }
  /** Lets in the one the developer allowed, as it was shown to them. An allowance counts once. */
  letIn(asking: string): Yes<{ connection: string }> | No<"notAllowed"> {
    return this.write(() => {
      this.forgetAsking();
      const allowed = this.first<Asking>(
        "DELETE FROM asking WHERE id = ? AND state = 'allowed' RETURNING id, name, domain, host",
        asking,
      );
      if (!allowed) return no("notAllowed");
      const connection = crypto.randomUUID();
      this.sql.exec(
        "INSERT INTO connections (id, name, domain, host, allowedAt, lastUsed) VALUES (?1, ?2, ?3, ?4, ?5, ?5)",
        connection,
        allowed.name,
        allowed.domain,
        allowed.host,
        Date.now(),
      );
      return { ok: true, connection };
    });
  }
  listConnections(): Connection[] {
    this.sql.exec("DELETE FROM connections WHERE lastUsed <= ?", Date.now() - IDLE_MILLISECONDS);
    return this.all<Connection>("SELECT * FROM connections ORDER BY rowid");
  }
  /** Asked for each request an agent makes, so that an access that was ended is over at once. */
  useConnection(id: string): boolean {
    const now = Date.now();
    const used = this.all(
      "UPDATE connections SET lastUsed = ? WHERE id = ? AND lastUsed > ? RETURNING id",
      now,
      id,
      now - IDLE_MILLISECONDS,
    );
    return used.length > 0;
  }
  endConnection(id: string): Yes | No<"notFound"> {
    return this.all("DELETE FROM connections WHERE id = ? RETURNING id", id).length > 0
      ? { ok: true }
      : no("notFound");
  }

  // What a session does.

  /** With the developer's words, it is what they asked for; without them, it waits for their yes, unless it is part of a task they accepted. */
  proposeTask(session: string, { quote, ...input }: TaskInput & { quote?: string }) {
    return this.write(() => {
      const parent = input.parent === undefined ? undefined : this.task(input.parent);
      const isWanted = quote !== undefined || parent?.state === "ready";
      return this.newTask(writerOf(session), isWanted ? "ready" : "proposed", input, quote);
    });
  }
  /** Finds the oldest task that can start and takes it at once, so that sessions that ask together get different ones. */
  nextTask(session: Session, project?: string): Yes<Started> | No<"nothing"> {
    return this.write(() => {
      this.meet(session);
      const next = this.listTasks(project).find(({ isStartable }) => isStartable);
      const task = next && this.task(next.id);
      return task ? this.start(session, task, {}) : no("nothing");
    });
  }
  /**
   * `takeOver` names the claim that is not coming back, so that whoever took it over since stays, and says why.
   * What it doesn't say of where it works is as it was for the one before.
   * A task with an open question or a broken wait can be taken by name, as someone has to write down what they heard or find another way.
   */
  claimTask(
    session: Session,
    {
      task: id,
      takeOver,
      ...place
    }: Place & { task: string; takeOver?: { claim: number; why: string } },
  ):
    | Yes<Started>
    | No<"notFound" | "notReady">
    | (No<"waiting"> & { waits: Wait[] })
    | (No<"taken"> & { holder: Holder }) {
    return this.write(() => {
      this.meet(session);
      const task = this.task(id);
      if (!task) return no("notFound");
      if (task.state !== "ready") return no("notReady");
      const holder = this.holder(id);
      if (holder && holder.claim !== takeOver?.claim) return { ...no("taken"), holder };
      if (holder && takeOver) {
        this.endClaim(writerOf(session.id), id, takeOver.why);
        const { touches = holder.touches } = place;
        return this.start(session, task, { ...branchAfter(holder, place), touches });
      }
      const waits = this.waitsOf(id);
      if (waits.some(({ isBroken }) => !isBroken)) return { ...no("waiting"), waits };
      return this.start(session, task, place);
    });
  }
  /** `overlaps` comes when it says where it works. */
  checkIn(
    claim: number,
    readTo?: number,
    { note, needs, ...place }: Place & { note?: string; needs?: string } = {},
  ): Held<{ overlaps?: Holder[] }> {
    return this.hold(claim, readTo, (held): Yes<{ overlaps?: Holder[] }> => {
      const { id, task, session } = held;
      if (note !== undefined)
        this.record(writerOf(session), task, { kind: "noted", detail: { note, needs } });
      if (Object.values(place).every((said) => said === undefined)) return { ok: true };
      const { branch, branchUrl } = branchAfter(held, place);
      const touches = place.touches ?? touchesOf(held);
      this.sql.exec(
        "UPDATE claims SET branch = ?, branchUrl = ?, touches = ? WHERE id = ?",
        branch ?? null,
        branchUrl ?? null,
        JSON.stringify(touches),
        id,
      );
      this.record(writerOf(session), task, {
        kind: "moved",
        detail: { claim: id, branch, branchUrl, touches },
      });
      return { ok: true, overlaps: this.meetOthers(session, task, touches, touchesOf(held)) };
    });
  }
  /** What a session finds it needs first. It can stay on the task meanwhile, or let go of it. */
  waitFor(
    claim: number,
    on: WaitOn,
    why: string,
    readTo?: number,
  ): Held<{ wait: number }, WaitRefused> {
    return this.hold(claim, readTo, ({ task, session }) =>
      this.newWait(writerOf(session), task, on, why),
    );
  }
  stopWaiting(
    claim: number,
    wait: number,
    why: string,
    readTo?: number,
  ): Held<unknown, "notOfThisTask" | "overAlready" | "developersToRemove"> {
    return this.hold(claim, readTo, ({ task, session }) => {
      const written = this.first<{ task: string }>("SELECT task FROM waits WHERE id = ?", wait);
      if (written?.task !== task) return no("notOfThisTask");
      const found = this.waitsWhere("waits.id = ?", wait)[0];
      if (!found) return no("overAlready");
      if (found.writer === DEVELOPER) return no("developersToRemove");
      this.endWait(writerOf(session), found, why);
      return { ok: true };
    });
  }
  ask(claim: number, ask: Ask, readTo?: number): Held<{ question: number }> {
    return this.hold(claim, readTo, ({ task, session }) => {
      const question = this.insert(
        "INSERT INTO questions (task, words, options, recommended, kind, permits) VALUES (?, ?, ?, ?, ?, ?)",
        task,
        ask.words,
        JSON.stringify(ask.options),
        ask.recommended ?? null,
        ask.kind,
        ask.permits ?? null,
      );
      this.record(writerOf(session), task, { kind: "asked", detail: { question, ...ask } });
      return { ok: true, question };
    });
  }
  decide(
    claim: number,
    choice: Choice,
    readTo?: number,
  ): Held<{ decision: number }, ChoiceRefused> {
    return this.hold(claim, readTo, ({ task, session }) => this.choose(session, task, choice));
  }
  /** For what the developer said about a task that nobody holds. It can wait for others, and then can't be taken. */
  agree(
    session: Session,
    id: string,
    choice: Choice & { source: { by: "heard" } },
  ):
    | Yes<{ decision: number }>
    | No<"notFound" | "over" | ChoiceRefused>
    | (No<"taken"> & { holder: Holder }) {
    return this.write(() => {
      const task = this.task(id);
      if (!task) return no("notFound");
      if (isOver(task)) return no("over");
      const holder = this.holder(id);
      if (holder) return { ...no("taken"), holder };
      this.meet(session);
      return this.choose(session.id, id, choice);
    });
  }
  /** Not done while anything is unread, unanswered or waited for: the work may not be what is wanted any more. */
  endTask(
    claim: number,
    outcome: "done" | "released",
    summary: string,
    readTo?: number,
  ): Held<unknown, "unread" | "unanswered" | "waiting"> {
    return this.hold(claim, readTo, (held) => {
      const task = this.task(held.task);
      if (!task) throw new Error(`Claim ${claim} is on ${held.task}, which was never written`);
      if (outcome === "done") {
        if (this.unreadOf(held).length > 0) return no("unread");
        if (this.isAsked(task.id)) return no("unanswered");
        if (this.waitsOf(task.id).length > 0) return no("waiting");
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
    type Row = {
      id: string;
      name: string;
      icon: string | null;
      color: ProjectLook["color"] | null;
    };
    return this.all<Row>("SELECT id, name, icon, color FROM projects ORDER BY rowid").map(
      ({ icon, color, ...project }) =>
        icon === null || color === null ? project : { ...project, look: { icon, color } },
    );
  }
  /** `isStartable` is worked out each time and never kept, so that it can't be out of date. */
  listTasks(
    project?: string,
  ): (Task & { holder?: Holder; isAsked: boolean; waits: Wait[]; isStartable: boolean })[] {
    const holders = new Map(this.holders().map((holder) => [holder.task, holder]));
    const asked = new Set(this.openQuestions().map(({ task }) => task));
    const waits = Map.groupBy(this.waitsWhere("true"), ({ task }) => task);
    return this.all<Task>(
      "SELECT * FROM tasks WHERE state IN ('proposed', 'ready') AND project = coalesce(?, project) ORDER BY rowid",
      project ?? null,
    ).map((task) => {
      const holder = holders.get(task.id);
      const isAsked = asked.has(task.id);
      const open = waits.get(task.id) ?? [];
      const isStartable = task.state === "ready" && !holder && !isAsked && open.length === 0;
      return { ...task, holder, isAsked, waits: open, isStartable };
    });
  }
  readTask(id: string) {
    const task = this.task(id);
    if (!task) return undefined;
    const history = this.eventsWhere("task = ?", id);
    return {
      task,
      holder: this.holder(id),
      waits: this.waitsOf(id),
      ...this.standing(id, history),
      questions: this.questionsWhere("task = ?", id),
      history,
    };
  }
  openQuestions(): Question[] {
    return this.questionsWhere(
      "decision IS NULL AND (SELECT state FROM tasks WHERE id = task) IN ('proposed', 'ready')",
    );
  }
  /** Everything that was done to the projects and their tasks, but for how a project looks. */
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
    type Row = Omit<Question, "options" | "recommended" | "permits"> & {
      options: string;
      recommended: number | null;
      permits: number | null;
    };
    return this.all<Row>(`SELECT * FROM questions WHERE ${where} ORDER BY id`, ...values).map(
      ({ options, recommended, permits, ...question }) => ({
        ...question,
        options: JSON.parse(options) as string[],
        recommended: recommended ?? undefined,
        permits: permits ?? undefined,
      }),
    );
  }
  private forgetAsking(): void {
    this.sql.exec("DELETE FROM asking WHERE askedAt <= ?", Date.now() - ASKING_MILLISECONDS);
  }
  private task = (id: string) => this.first<Task>("SELECT * FROM tasks WHERE id = ?", id);
  private claim = (id: number) => this.first<Claim>("SELECT * FROM claims WHERE id = ?", id);
  private question = (id: number) => this.questionsWhere("id = ?", id)[0];

  private waitsOf = (task: string) => this.waitsWhere("waits.task = ?", task);
  private isAsked = (task: string) =>
    this.first("SELECT 1 FROM questions WHERE task = ? AND decision IS NULL", task) !== undefined;

  /** Those that still hold their task up. */
  private waitsWhere(where: string, ...values: SqlStorageValue[]): Wait[] {
    type Row = Omit<Wait, "isBroken"> & { isBroken: number };
    return this.all<Row>(
      `SELECT waits.*, coalesce(state = 'dropped', 0) AS isBroken
       FROM waits LEFT JOIN tasks ON tasks.id = onTask
       WHERE ${where} AND coalesce(state <> 'done', until > ${Date.now()}) ORDER BY waits.id`,
      ...values,
    ).map((wait) => ({ ...wait, isBroken: wait.isBroken === 1 }));
  }
  private newWait(
    writer: string,
    task: string,
    on: WaitOn,
    why: string,
  ): Yes<{ wait: number }> | No<WaitRefused> {
    if ("task" in on) {
      const other = this.task(on.task);
      if (!other) return no("notFound");
      if (isOver(other)) return no("overAlready");
      if (this.needs(on.task, task)) return no("circular");
    } else if (on.until <= Date.now()) return no("overAlready");
    const onTask = "task" in on ? on.task : undefined;
    const until = "until" in on ? on.until : undefined;
    const wait = this.insert(
      "INSERT INTO waits (task, onTask, until, why, writer) VALUES (?, ?, ?, ?, ?)",
      task,
      onTask ?? null,
      until ?? null,
      why,
      writer,
    );
    this.record(writer, task, { kind: "waitAdded", detail: { wait, onTask, until, why } });
    return { ok: true, wait };
  }
  private endWait(writer: string, { id, task }: Wait, why: string): void {
    this.sql.exec("DELETE FROM waits WHERE id = ?", id);
    this.record(writer, task, { kind: "waitRemoved", detail: { wait: id, why } });
  }
  /** Whether `task` is `other`, or waits for it through however many. */
  private needs(task: string, other: string): boolean {
    return (
      this.first(
        `WITH RECURSIVE needed (id) AS (
           SELECT ? UNION SELECT onTask FROM needed JOIN tasks ON tasks.id = needed.id JOIN waits ON waits.task = needed.id
           WHERE onTask IS NOT NULL AND state IN ('proposed', 'ready')
         ) SELECT 1 FROM needed WHERE id = ?`,
        task,
        other,
      ) !== undefined
    );
  }

  /** All that others did on the task is unread to begin with, as nobody knows what the holder before had read. */
  private start(
    session: Session,
    task: Task,
    { branch, branchUrl, touches = [] }: Place,
  ): Yes<Started> {
    const claim = this.insert(
      "INSERT INTO claims (task, session, branch, branchUrl, touches) VALUES (?, ?, ?, ?, ?)",
      task.id,
      session.id,
      branch ?? null,
      branchUrl ?? null,
      JSON.stringify(touches),
    );
    this.record(writerOf(session.id), task.id, {
      kind: "claimed",
      detail: { claim, branch, branchUrl, touches },
    });
    const overlaps = this.meetOthers(session.id, task.id, touches);
    const unread = this.unreadOf({ task: task.id, session: session.id, readTo: 0 });
    return { ok: true, claim, task, overlaps, unread };
  }
  /** Who else in the project is at work on the same paths. They are told as well, of each path that is new to them. */
  private meetOthers(
    session: string,
    id: string,
    touches: string[],
    before: string[] = [],
  ): Holder[] {
    const news = touches.filter((path) => !before.some((known) => isWithin(path, known)));
    return this.holders(this.task(id)?.project)
      .filter((other) => other.session !== session)
      .flatMap(({ touches: theirs, ...other }) => {
        const shared = theirs.filter((path) => touches.some((mine) => meets(path, mine)));
        if (shared.length === 0) return [];
        const told = news.filter((path) => theirs.some((one) => meets(path, one)));
        if (told.length > 0)
          this.record(writerOf(session), other.task, {
            kind: "overlapped",
            detail: { with: id, touches: told },
          });
        return [{ ...other, touches: shared }];
      });
  }
  private holders(project?: string): Holder[] {
    return this.all<Omit<Holder, "touches"> & { touches: string }>(
      `SELECT claims.id AS claim, task, session, place, url, branch, branchUrl, touches, lastSeen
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
    { project, parent, title, words, waitsFor = [], kind }: TaskInput,
    quote?: string,
  ): Yes<{ task: string; state: TaskState }> | No<"noSuchProject" | "noSuchParent" | "noSuchTask"> {
    if (waitsFor.some((other) => (this.task(other)?.state ?? "dropped") === "dropped"))
      return no("noSuchTask");
    if (parent !== undefined && this.task(parent)?.project !== project) return no("noSuchParent");
    const numbered = this.first<{ lastNumber: number }>(
      "UPDATE projects SET lastNumber = lastNumber + 1 WHERE id = ? RETURNING lastNumber",
      project,
    );
    if (!numbered) return no("noSuchProject");
    const id = `${project}-${numbered.lastNumber}`;
    this.sql.exec(
      "INSERT INTO tasks (id, project, parent, title, words, state, kind) VALUES (?, ?, ?, ?, ?, ?, ?)",
      id,
      project,
      parent ?? null,
      title,
      words,
      state,
      kind ?? null,
    );
    this.record(writer, id, { kind: "taskAdded", detail: { parent, title, words, state, quote } });
    // One that is done already holds nothing up.
    for (const other of new Set(waitsFor)) this.newWait(writer, id, { task: other }, "");
    return { ok: true, task: id, state };
  }
  private setState(writer: string, { id, state }: Task, next: TaskState, quote?: string): void {
    this.sql.exec("UPDATE tasks SET state = ? WHERE id = ?", next, id);
    this.record(writer, id, {
      kind: "stateChanged",
      detail: { before: state, after: next, quote },
    });
    if (next !== "done" && next !== "dropped") return;
    const waiting = this.all<{ wait: number; task: string }>(
      "SELECT waits.id AS wait, task FROM waits JOIN tasks ON tasks.id = task WHERE onTask = ? AND state IN ('proposed', 'ready') ORDER BY waits.id",
      id,
    );
    for (const { wait, task } of waiting)
      this.record(writer, task, { kind: "targetEnded", detail: { wait, onTask: id, how: next } });
  }
  /** What was chosen on a task and not overturned since. */
  private standing(
    task: string,
    history: Event[],
  ): { agreements: Agreement[]; decisions: Decision[] } {
    type Row = Chosen &
      Pick<Agreement, "quote" | "proposal"> & { source: Source["by"]; allows: number };
    const agreements: Agreement[] = [];
    const decisions: Decision[] = [];
    for (const { source, quote, proposal, allows, ...chosen } of this.all<Row>(
      "SELECT * FROM decisions WHERE task = ?1 AND id NOT IN (SELECT replaces FROM decisions WHERE replaces IS NOT NULL) ORDER BY id",
      task,
    )) {
      if (source === "session") decisions.push({ ...chosen, source });
      else {
        const isPermission = allows ? { isPermission: true as const } : {};
        const session = this.agreedWith(chosen.id, history);
        agreements.push({ ...chosen, source, quote, proposal, ...isPermission, session });
      }
    }
    return { agreements, decisions };
  }
  /** The session that wrote an agreement down, or that asked the question it answers. */
  private agreedWith(agreement: number, history: Event[]): Agreement["session"] {
    const made = history.find(
      (event) => event.kind === "decided" && event.detail.decision === agreement,
    );
    if (made?.kind !== "decided") return undefined;
    const { question } = made.detail;
    const asked = history.find(
      (event) => event.kind === "asked" && event.detail.question === question,
    );
    const writer = made.writer === DEVELOPER ? asked?.writer : made.writer;
    return this.first<{ id: string; place: string; url: string | null }>(
      "SELECT id, place, url FROM sessions WHERE ? = 'session:' || id",
      writer ?? null,
    );
  }
  private choose(
    session: string,
    task: string,
    choice: Choice,
  ): Yes<{ decision: number }> | No<ChoiceRefused> {
    const { settles, source } = choice;
    const isGuess = source.by === "session";
    if (settles && "question" in settles) {
      const question = this.question(settles.question);
      if (question?.task !== task) return no("notOfThisTask");
      if (question.decision !== null) return no("answeredAlready");
      if (isGuess) return no("developersToAnswer");
    }
    if (settles && "decision" in settles) {
      const old = this.first<Pick<Decision, "id" | "task" | "source">>(
        "SELECT id, task, source FROM decisions WHERE id = ?",
        settles.decision,
      );
      if (old?.task !== task) return no("notOfThisTask");
      if (this.first("SELECT 1 FROM decisions WHERE replaces = ?", old.id))
        return no("replacedAlready");
      if (old.source !== "session" && isGuess) return no("developersToAnswer");
    }
    return { ok: true, decision: this.newDecision(writerOf(session), task, choice) };
  }
  private newDecision(
    writer: string,
    task: string,
    input: { what: string; why: string; source: Source; settles?: Settled; isPermission?: boolean },
  ): number {
    const { what, why, source, settles } = input;
    const isPermission = input.isPermission ? true : undefined;
    const question = settles && "question" in settles ? settles.question : undefined;
    const replaces =
      settles && "decision" in settles
        ? settles.decision
        : question === undefined
          ? undefined
          : (this.question(question)?.decision ?? undefined);
    const { quote, proposal } =
      source.by === "heard" ? source : { quote: undefined, proposal: undefined };
    const decision = this.insert(
      "INSERT INTO decisions (task, what, why, source, quote, proposal, replaces, allows) VALUES (?, ?, ?, ?, ?, ?, ?, ?)",
      task,
      what,
      why,
      source.by,
      quote ?? null,
      proposal ?? null,
      replaces ?? null,
      isPermission ? 1 : 0,
    );
    this.sql.exec(
      "UPDATE questions SET decision = ?1 WHERE id = ?2 OR decision = ?3",
      decision,
      question ?? null,
      replaces ?? null,
    );
    // An answer that is overturned as a decision still answers its question.
    const answers = this.questionsWhere("decision = ?", decision)[0]?.id;
    this.record(writer, task, {
      kind: "decided",
      detail: {
        decision,
        what,
        why,
        source: source.by,
        quote,
        proposal,
        question: answers,
        replaces,
        isPermission,
      },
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
