export { Ledger } from "./ledger";

export default {
  /** Nothing can be reached from outside yet. */
  fetch: () => new Response(null, { status: 404 }),
} satisfies ExportedHandler;
