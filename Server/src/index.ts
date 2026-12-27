import { appFor } from "./app";
import { connectionsFor } from "./connect";

export { TaskStore } from "./store";

export default {
  fetch(request, env, ctx) {
    const store = ctx.exports.TaskStore.getByName("mine");
    const url = new URL(request.url);
    // Only one's own machine is reached without TLS.
    if (url.protocol === "http:" && url.hostname !== "localhost") {
      url.protocol = "https:";
      return Response.redirect(url.href, 308);
    }
    const connections = connectionsFor(url.origin, store, env, (other, context) =>
      appFor(store, (connection) => connections.forget(connection), env).fetch(other, env, context),
    );
    return connections.fetch(request, ctx);
  },
} satisfies ExportedHandler<Env>;
