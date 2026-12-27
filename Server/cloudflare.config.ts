import { bindings, defineConfig, exports } from "cf/config";
import * as entrypoint from "./src/index.ts" with { type: "cf-worker" };

export default defineConfig({
  worker: {
    name: "stipula",
    entrypoint,
    compatibilityDate: "2026-12-17",
    workersDev: true,
    previewUrls: false,
    exports: { TaskStore: exports.durableObject({ storage: "sqlite" }) },
    env: {
      APPLE_CLIENT_ID: bindings.text<string>("com.marromugi.stipula"),
      // Nobody gets in until it is set: the first deploy, which needs a value, gives it "not set yet". Whoever is refused is told their own.
      DEVELOPER_APPLE_ID: bindings.secret(),
      SESSION_SECRET: bindings.secret(),
    },
    // Requests hold tasks and answers, so nothing of them is logged.
    observability: {
      enabled: true,
      logs: { enabled: true, invocationLogs: false },
      traces: { enabled: false },
    },
  },
});
