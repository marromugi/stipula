import type { Connected } from "../src/connect";

/** For what has nothing to do with the agents let in. */
export const nobody: Connected = { list: () => Promise.resolve([]), end: () => Promise.resolve() };
