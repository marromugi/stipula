import { cloudflareTest } from "@cloudflare/vitest-plugin";
import { defineConfig } from "vitest/config";

export default defineConfig({
  plugins: [
    cloudflareTest({
      config: true,
      remoteBindings: false,
      miniflare: {
        bindings: {
          DEVELOPER_APPLE_ID: "the developer",
          SESSION_SECRET: "a made-up secret for tests",
        },
      },
    }),
  ],
  test: { testTimeout: 20_000, include: ["test/**/*.test.ts"] },
});
