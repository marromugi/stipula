import { appFor } from "./app";

export { Ledger } from "./ledger";

export default {
  fetch: (request, env, ctx) =>
    appFor(ctx.exports.Ledger.getByName("mine"), env).fetch(request, env, ctx),
} satisfies ExportedHandler<Env>;
