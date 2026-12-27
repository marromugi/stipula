import { cloudflareTest } from "@cloudflare/vitest-plugin";
import { defineConfig } from "vitest/config";

export default defineConfig({
  plugins: [cloudflareTest({ config: true, remoteBindings: false })],
  test: { testTimeout: 20_000, include: ["test/**/*.test.ts"] },
});
