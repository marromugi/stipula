import { z } from "@hono/zod-openapi";

// What the iPhone and the server agree on. openapi.json is written from here and the routes in app.ts with `pnpm openapi`, and the iPhone's code from that.
// Nothing is null: what isn't there is left out, as Swift's coders don't tell the two apart.

const line = z.string().trim().min(1).max(300);
const text = z.string().trim().min(1).max(20_000);
const Count = z.int().min(0);
const Moment = Count.openapi({ format: "int64", description: "Milliseconds since 1970" });

/** What the server refuses, for the app to say in its own words. */
export const Problem = z
  .object({
    code: z.enum([
      "invalid",
      "signedOut",
      "notFound",
      "taken",
      "over",
      "changedSince",
      "notProposed",
      "notHeld",
      "overAlready",
      "circular",
      "tooLarge",
      "broken",
    ]),
  })
  .openapi("Problem");
export type Problem = z.infer<typeof Problem>;

export const SignInInput = z
  .object({
    identityToken: z
      .string()
      .min(1)
      .max(8000)
      .openapi({ description: "The identity token from Sign in with Apple" }),
    nonce: z
      .string()
      .min(16)
      .max(200)
      .openapi({ description: "The value whose SHA-256, in hex, was given to Apple" }),
  })
  .openapi("SignInInput");
export const SignedIn = z
  .object({ token: z.string().openapi({ description: "The bearer token of every other request" }) })
  .openapi("SignedIn");

export const NotYours = z
  .object({
    code: z.literal("notYours"),
    person: z
      .string()
      .openapi({
        description: "Who Apple says this is, for the developer to set as DEVELOPER_APPLE_ID",
      }),
  })
  .openapi("NotYours");

export const ProjectId = z
  .string()
  .regex(/^[a-z][a-z0-9]{0,19}$/)
  .openapi({ description: "Stands before the number of each of its tasks", example: "app" });
export const TaskId = z
  .string()
  .regex(/^[a-z][a-z0-9]{0,19}-[1-9]\d{0,8}$/)
  .openapi({ example: "app-1" });
export const ProjectLook = z
  .object({
    icon: z
      .string()
      .regex(/^[a-z][a-z0-9-]{0,39}$/)
      .openapi({ description: "The name of an image in the app", example: "leaf" }),
    color: z.enum(["red", "orange", "yellow", "green", "cyan", "blue", "purple", "pink"]),
  })
  .openapi("ProjectLook", { description: "What tells a project from the others at a glance" });
const project = { id: ProjectId, name: line };
export const ProjectInput = z.object(project).openapi("ProjectInput");
const Project = z.object({ ...project, look: ProjectLook.optional() }).openapi("Project");
export const Projects = z.object({ projects: z.array(Project) }).openapi("Projects");

const TaskState = z.enum(["proposed", "ready", "done", "dropped"]).openapi("TaskState");
const Kind = z
  .enum(["add", "fix", "polish", "study"])
  .openapi("Kind", { description: "What sort of work it is, as the session that wrote it says" });
const Task = z
  .object({
    id: z.string(),
    project: z.string(),
    parent: z.string().optional(),
    title: z.string(),
    words: z.string(),
    version: Count,
    state: TaskState,
    kind: Kind.optional(),
  })
  .openapi("Task");
const BranchUrl = z
  .string()
  .openapi({ description: "The page of `branch`, there once it is on the remote" });
const Holder = z
  .object({
    claim: Count,
    task: z.string(),
    session: z.string(),
    place: z.string(),
    url: z.string().optional(),
    branch: z.string().optional(),
    branchUrl: BranchUrl.optional(),
    touches: z.array(z.string()).openapi({ description: "The paths it said it would change" }),
    lastSeen: Moment,
  })
  .openapi("Holder", { description: "The session at work on a task" });
const Wait = z
  .object({
    id: Count,
    task: z.string(),
    onTask: z.string().optional(),
    until: Moment.optional(),
    why: z.string(),
    writer: z.string(),
    isBroken: z
      .boolean()
      .openapi({
        description: "The task it is on was dropped: remove the wait, or drop this task as well",
      }),
  })
  .openapi("Wait", { description: "Either `onTask` or `until` is there" });
export const WaitId = z.coerce.number().int().positive();
export const WaitInput = z.object({ onTask: TaskId, why: text.optional() }).openapi("WaitInput");
export const WaitAdded = z.object({ wait: Count }).openapi("WaitAdded");
const OpenTask = z
  .object({
    task: Task,
    holder: Holder.optional(),
    isAsked: z.boolean(),
    waits: z.array(Wait).openapi({ description: "Those that still hold it up" }),
    isStartable: z
      .boolean()
      .openapi({ description: "Ready, with no holder, no open question and nothing to wait for" }),
  })
  .openapi("OpenTask");
export const OpenTasks = z.object({ tasks: z.array(OpenTask) }).openapi("OpenTasks");

export const TaskInput = z
  .object({
    project: ProjectId,
    parent: TaskId.optional(),
    title: line,
    words: text,
    waitsFor: z
      .array(TaskId)
      .max(50)
      .optional()
      .openapi({ description: "Tasks that have to end first" }),
  })
  .openapi("TaskInput");
export const TaskAdded = z.object({ task: z.string() }).openapi("TaskAdded");
export const TaskEdit = z
  .object({
    version: Count.openapi({ description: "Of the task as it was on the screen" }),
    title: line,
    words: text,
  })
  .openapi("TaskEdit");

const Source = z
  .enum(["developer", "heard", "session"])
  .openapi("Source", { description: "`heard` was said to a session, whose quote holds the words" });
const isPermission = z
  .boolean()
  .optional()
  .openapi({ description: "The developer allowed something. There only when they did" });
const proposal = z
  .string()
  .optional()
  .openapi({ description: "What the session had put to the developer, which the quote answers" });
const chosen = {
  id: Count,
  task: z.string(),
  what: z.string(),
  why: z.string(),
  source: Source,
  replaces: Count.optional(),
};
const Decision = z
  .object(chosen)
  .openapi("Decision", { description: "What a session chose by itself" });
const Agreement = z
  .object({
    ...chosen,
    quote: z.string().optional(),
    proposal,
    isPermission,
    session: z
      .object({ id: z.string(), place: z.string(), url: z.string().optional() })
      .optional()
      .openapi({ description: "Who they agreed on it with" }),
  })
  .openapi("Agreement", {
    description: "What the developer chose, with a session or as the answer to its question",
  });

const asked = {
  words: z.string(),
  options: z.array(z.string()),
  recommended: Count.optional().openapi({ description: "Which of `options`, from 0" }),
  kind: z
    .enum(["direction", "approval"])
    .openapi({ description: "`approval` is for what spends money or can't be undone" }),
  permits: Count.optional().openapi({ description: "Which of `options` allows it, from 0" }),
};
const Question = z
  .object({ id: Count, task: z.string(), ...asked, decision: Count.optional() })
  .openapi("Question");
export const Questions = z.object({ questions: z.array(Question) }).openapi("Questions");
export const QuestionId = z.coerce.number().int().positive();
export const AnswerInput = z
  .object({
    what: text,
    standing: Count.optional().openapi({
      description: "The decision that already answers the question on the screen, if any",
    }),
  })
  .openapi("AnswerInput");
export const Answered = z.object({ decision: Count }).openapi("Answered");

const Asking = z
  .object({
    id: z.string(),
    name: z.string().openapi({ description: "What it says of itself, which nobody has checked" }),
    domain: z.string().optional().openapi({ description: "Where it is published, checked" }),
    host: z.string().openapi({ description: "Where the access is sent" }),
    code: z.string().openapi({ description: "The same as on the page that asks" }),
    askedAt: Moment,
  })
  .openapi("Asking", { description: "An agent that asks to be let in" });
const Connection = z
  .object({
    id: z.string(),
    name: z.string(),
    domain: z.string().optional(),
    host: z.string(),
    allowedAt: Moment,
    lastUsed: Moment,
  })
  .openapi("Connection", { description: "An agent that was let in" });
export const Connections = z
  .object({ asking: z.array(Asking), allowed: z.array(Connection) })
  .openapi("Connections");
export const ConnectionId = z.string().min(1).max(200);

const Written = z.object({ title: z.string(), words: z.string() }).openapi("Written");
const event = <Kind extends string, Detail extends z.ZodRawShape>(kind: Kind, detail: Detail) =>
  z
    .object({
      kind: z.literal(kind),
      seq: Count,
      at: Moment,
      writer: z
        .string()
        .openapi({ description: "`developer`, or a session's id after `session:`" }),
      task: z.string().optional(),
      detail: z.object(detail),
    })
    .openapi(`${kind[0]?.toUpperCase()}${kind.slice(1)}Event`);
const place = {
  claim: Count,
  branch: z.string().optional(),
  branchUrl: BranchUrl.optional(),
  touches: z.array(z.string()),
};
const Event = z
  .discriminatedUnion("kind", [
    event("projectAdded", { id: z.string(), name: z.string() }),
    event("taskAdded", {
      ...Written.shape,
      state: TaskState,
      parent: z.string().optional(),
      quote: z.string().optional(),
    }),
    event("taskEdited", { before: Written, after: Written }),
    event("stateChanged", { before: TaskState, after: TaskState, quote: z.string().optional() }),
    event("claimed", place),
    event("moved", place),
    event("overlapped", {
      with: z.string().openapi({ description: "The task of the session that came" }),
      touches: z.array(z.string()).openapi({ description: "Its paths" }),
    }),
    event("waitAdded", {
      wait: Count,
      onTask: z.string().optional(),
      until: Moment.optional(),
      why: z.string(),
    }),
    event("targetEnded", { wait: Count, onTask: z.string(), how: z.enum(["done", "dropped"]) }),
    event("waitRemoved", { wait: Count, why: z.string() }),
    event("claimEnded", { claim: Count, why: z.string() }),
    event("noted", {
      note: z.string(),
      needs: z
        .string()
        .optional()
        .openapi({
          description:
            "What the developer has to do themselves. It is over with the next note, or when the session lets go",
        }),
    }),
    event("asked", { question: Count, ...asked }),
    event("decided", {
      decision: Count,
      what: z.string(),
      why: z.string(),
      source: Source,
      quote: z.string().optional(),
      proposal,
      question: Count.optional(),
      replaces: Count.optional(),
      isPermission,
    }),
  ])
  .openapi("Event");
export const TaskReading = z
  .object({
    task: Task,
    holder: Holder.optional(),
    waits: z.array(Wait).openapi({ description: "Those that still hold it up" }),
    agreements: z
      .array(Agreement)
      .openapi({ description: "Those that stand. They outweigh every decision" }),
    decisions: z.array(Decision).openapi({ description: "Those that stand" }),
    questions: z.array(Question),
    history: z.array(Event),
  })
  .openapi("TaskReading");
export const HistoryPart = z.object({
  after: z.coerce
    .number()
    .int()
    .min(0)
    .default(0)
    .openapi({
      type: "integer",
      minimum: 0,
      default: 0,
      description: "The last `seq` read before",
    }),
});
export const History = z
  .object({ events: z.array(Event), isComplete: z.boolean() })
  .openapi("History", { description: "Up to 1000 events. Ask again after the last for the rest" });
