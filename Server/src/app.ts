import { createRoute, OpenAPIHono } from "@hono/zod-openapi";
import type { Context } from "hono";
import { bodyLimit } from "hono/body-limit";
import { createMiddleware } from "hono/factory";
import { HTTPException } from "hono/http-exception";
import { routePath } from "hono/route";
import { z } from "zod";
import {
  Answered,
  AnswerInput,
  History,
  HistoryPart,
  NotYours,
  OpenTasks,
  Problem,
  Project,
  ProjectId,
  Projects,
  QuestionId,
  Questions,
  SignedIn,
  SignInInput,
  TaskAdded,
  TaskEdit,
  TaskId,
  TaskInput,
  TaskReading,
} from "./contract";
import type { Ledger } from "./ledger";
import { isSession, personFromApple, sessionToken } from "./signin";

const LARGEST_BODY = 256 * 1024;
const MOST_EVENTS = 1000;

const problem = (code: Problem["code"]): Problem => ({ code });
const refuse = (c: Context, why: Problem["code"]) =>
  why === "notFound" ? c.json(problem(why), 404) : c.json(problem(why), 409);
type Present<Value> = Value extends null
  ? undefined
  : Value extends (infer Item)[]
    ? Present<Item>[]
    : Value extends object
      ? { [Name in keyof Value]: Present<Value[Name]> }
      : Value;
/** What the ledger holds as null is left out of what the app reads. */
const present = <Value>(value: Value) =>
  JSON.parse(
    JSON.stringify(value, (_, inner: unknown) => (inner === null ? undefined : inner)),
  ) as Present<Value>;
const problemResponse = (description: string) => ({
  description,
  content: { "application/json": { schema: Problem } },
});
const json = <T extends z.ZodType>(description: string, schema: T) => ({
  description,
  content: { "application/json": { schema } },
});
const body = <T extends z.ZodType>(schema: T) => ({
  body: { required: true, content: { "application/json": { schema } } },
});
const done = { description: "Done" };
const always = {
  400: problemResponse("The request does not match this document"),
  401: problemResponse("Sign in again"),
  413: problemResponse("The request is over 256 KiB"),
  500: problemResponse("The server failed"),
};
const notFound = { 404: problemResponse("No such thing") };
const conflict = (description: string) => ({ 409: problemResponse(description) });
const onTask = { params: z.object({ task: TaskId }) };
const security = [{ session: [] }];

/** What the developer does, from the iPhone. */
export function appFor(
  ledger: DurableObjectStub<Ledger>,
  {
    APPLE_CLIENT_ID,
    DEVELOPER_APPLE_ID,
    SESSION_SECRET,
  }: Pick<Env, "APPLE_CLIENT_ID" | "DEVELOPER_APPLE_ID" | "SESSION_SECRET">,
) {
  const app = new OpenAPIHono({
    defaultHook: (result, c) => (result.success ? undefined : c.json(problem("invalid"), 400)),
  });
  app.onError((error, c) => {
    if (error instanceof HTTPException && error.status === 400)
      return c.json(problem("invalid"), 400);
    // The message may hold what a task says, so only the kind of error is logged.
    console.error(
      JSON.stringify({ event: "request_failed", path: routePath(c), error: error.name }),
    );
    return c.json(problem("broken"), 500);
  });
  app.notFound((c) => c.json(problem("notFound"), 404));
  app.doc31("/openapi.json", { openapi: "3.1.0", info: { title: "stipula", version: "1.0.0" } });
  app.openAPIRegistry.registerComponent("securitySchemes", "session", {
    type: "http",
    scheme: "bearer",
  });
  app.use(
    "/v1/*",
    // The library passes over a body of another type, or of none, as if it were empty.
    createMiddleware(async (c, next) => {
      const type = c.req.header("content-type")?.split(";")[0]?.trim().toLowerCase();
      if (type !== undefined && type !== "application/json") return c.json(problem("invalid"), 400);
      if (type === undefined) {
        const headers = new Headers(c.req.raw.headers);
        headers.set("content-type", "application/json");
        c.req.raw = new Request(c.req.raw, { headers });
      }
      return next();
    }),
    bodyLimit({ maxSize: LARGEST_BODY, onError: (c) => c.json(problem("tooLarge"), 413) }),
  );

  app.openapi(
    createRoute({
      method: "post",
      path: "/v1/sessions",
      operationId: "signIn",
      request: body(SignInInput),
      responses: {
        200: json("Signed in", SignedIn),
        ...always,
        401: problemResponse("Apple did not vouch for this token"),
        403: json("Someone other than the developer", NotYours),
      },
    }),
    async (c) => {
      const { identityToken, nonce } = c.req.valid("json");
      const person = await personFromApple(identityToken, nonce, APPLE_CLIENT_ID);
      if (!person) return c.json(problem("signedOut"), 401);
      if (person !== DEVELOPER_APPLE_ID) return c.json({ code: "notYours" as const, person }, 403);
      return c.json({ token: await sessionToken(SESSION_SECRET) }, 200);
    },
  );
  // Everything below is the developer's alone.
  app.use(
    "/v1/*",
    createMiddleware(async (c, next) => {
      const token = c.req.header("authorization")?.match(/^Bearer (.+)$/)?.[1];
      return token && (await isSession(token, SESSION_SECRET))
        ? next()
        : c.json(problem("signedOut"), 401);
    }),
  );

  app.openapi(
    createRoute({
      method: "get",
      path: "/v1/projects",
      operationId: "listProjects",
      security,
      responses: { 200: json("In the order they were added", Projects), ...always },
    }),
    async (c) => c.json({ projects: await ledger.listProjects() }, 200),
  );
  app.openapi(
    createRoute({
      method: "post",
      path: "/v1/projects",
      operationId: "addProject",
      security,
      request: body(Project),
      responses: { 204: done, ...always, ...conflict("`taken`: another project has this id") },
    }),
    async (c) => {
      const { id, name } = c.req.valid("json");
      const added = await ledger.addProject(id, name);
      return added.ok ? c.body(null, 204) : c.json(problem(added.why), 409);
    },
  );
  app.openapi(
    createRoute({
      method: "get",
      path: "/v1/tasks",
      operationId: "listTasks",
      security,
      request: { query: z.object({ project: ProjectId.optional() }) },
      responses: { 200: json("The open tasks, oldest first", OpenTasks), ...always },
    }),
    async (c) => {
      const tasks = await ledger.listTasks(c.req.valid("query").project);
      return c.json(
        {
          tasks: present(tasks).map(({ holder, isAsked, ...task }) => ({ task, holder, isAsked })),
        },
        200,
      );
    },
  );
  app.openapi(
    createRoute({
      method: "post",
      path: "/v1/tasks",
      operationId: "addTask",
      security,
      request: body(TaskInput),
      responses: {
        201: json("Ready to be started", TaskAdded),
        ...always,
        404: problemResponse("No such project, or no such parent in it"),
      },
    }),
    async (c) => {
      const added = await ledger.addTask(c.req.valid("json"));
      return added.ok ? c.json({ task: added.task }, 201) : c.json(problem("notFound"), 404);
    },
  );
  app.openapi(
    createRoute({
      method: "get",
      path: "/v1/tasks/{task}",
      operationId: "readTask",
      security,
      request: onTask,
      responses: { 200: json("All there is on a task", TaskReading), ...always, ...notFound },
    }),
    async (c) => {
      const reading = await ledger.readTask(c.req.valid("param").task);
      return reading ? c.json(present(reading), 200) : c.json(problem("notFound"), 404);
    },
  );
  app.openapi(
    createRoute({
      method: "put",
      path: "/v1/tasks/{task}",
      operationId: "editTask",
      security,
      request: { ...onTask, ...body(TaskEdit) },
      responses: {
        204: done,
        ...always,
        ...notFound,
        ...conflict("`changedSince`: it is not the version given any more. `over`: it has ended"),
      },
    }),
    async (c) => {
      const { version, ...words } = c.req.valid("json");
      const edited = await ledger.editTask(c.req.valid("param").task, version, words);
      return edited.ok ? c.body(null, 204) : refuse(c, edited.why);
    },
  );
  app.openapi(
    createRoute({
      method: "post",
      path: "/v1/tasks/{task}/accept",
      operationId: "acceptTask",
      security,
      request: onTask,
      responses: {
        204: done,
        ...always,
        ...notFound,
        ...conflict("`notProposed`: it doesn't wait for a yes"),
      },
    }),
    async (c) => {
      const accepted = await ledger.acceptTask(c.req.valid("param").task);
      return accepted.ok ? c.body(null, 204) : refuse(c, accepted.why);
    },
  );
  app.openapi(
    createRoute({
      method: "post",
      path: "/v1/tasks/{task}/drop",
      operationId: "dropTask",
      description: "Ends the task undone. Whoever is on it is taken off.",
      security,
      request: onTask,
      responses: { 204: done, ...always, ...notFound, ...conflict("`over`: it has ended") },
    }),
    async (c) => {
      const dropped = await ledger.dropTask(c.req.valid("param").task);
      return dropped.ok ? c.body(null, 204) : refuse(c, dropped.why);
    },
  );
  app.openapi(
    createRoute({
      method: "post",
      path: "/v1/tasks/{task}/release",
      operationId: "releaseTask",
      description: "Takes the session off the task, for another to start on it.",
      security,
      request: onTask,
      responses: { 204: done, ...always, ...conflict("`notHeld`: no session is on it") },
    }),
    async (c) => {
      const released = await ledger.releaseTask(c.req.valid("param").task);
      return released.ok ? c.body(null, 204) : c.json(problem(released.why), 409);
    },
  );
  app.openapi(
    createRoute({
      method: "get",
      path: "/v1/questions",
      operationId: "listQuestions",
      security,
      responses: { 200: json("Those that wait for an answer, oldest first", Questions), ...always },
    }),
    async (c) => c.json({ questions: present(await ledger.openQuestions()) }, 200),
  );
  app.openapi(
    createRoute({
      method: "put",
      path: "/v1/questions/{question}/answer",
      operationId: "answerQuestion",
      security,
      request: { params: z.object({ question: QuestionId }), ...body(AnswerInput) },
      responses: {
        200: json("Kept as a decision", Answered),
        ...always,
        ...notFound,
        ...conflict("`changedSince`: it was answered since. `over`: its task has ended"),
      },
    }),
    async (c) => {
      const { what, standing } = c.req.valid("json");
      const answered = await ledger.answer(c.req.valid("param").question, what, standing);
      if (answered.ok) return c.json({ decision: answered.decision }, 200);
      return refuse(c, answered.why);
    },
  );
  app.openapi(
    createRoute({
      method: "get",
      path: "/v1/history",
      operationId: "readHistory",
      security,
      request: { query: HistoryPart },
      responses: { 200: json("All that happened, in order", History), ...always },
    }),
    async (c) => {
      const events = await ledger.history(c.req.valid("query").after, MOST_EVENTS + 1);
      return c.json(
        { events: present(events.slice(0, MOST_EVENTS)), isComplete: events.length <= MOST_EVENTS },
        200,
      );
    },
  );
  return app;
}
