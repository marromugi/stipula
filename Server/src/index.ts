import { appFor } from "./app";

export { TaskStore } from "./store";

export default {
  fetch: (request, env, ctx) =>
    appFor(ctx.exports.TaskStore.getByName("mine"), env).fetch(request, env, ctx),
} satisfies ExportedHandler<Env>;
