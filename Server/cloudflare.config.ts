import { defineConfig, exports } from "cf/config";
import * as entrypoint from "./src/index.ts" with { type: "cf-worker" };

export default defineConfig({
  worker: {
    name: "stipula",
    entrypoint,
    compatibilityDate: "2026-12-17",
    compatibilityFlags: ["nodejs_compat"],
    workersDev: true,
    previewUrls: false,
    exports: { Ledger: exports.durableObject({ storage: "sqlite" }) },
    // Requests hold tasks and answers, so nothing of them is logged.
    observability: {
      enabled: true,
      logs: { enabled: true, invocationLogs: false },
      traces: { enabled: false },
    },
  },
});
