import { env, exports } from "cloudflare:workers";
import { expect, it } from "vitest";
import { appFor } from "../src/app";
import written from "../openapi.json";
import { nobody } from "./connected";

it("is written in openapi.json as the server serves it", async () => {
  const app = appFor(exports.TaskStore.getByName("openapi"), nobody, env);
  const served = await app.request("/openapi.json");
  await expect(`${JSON.stringify(await served.json(), undefined, 2)}\n`).toMatchFileSnapshot(
    "../openapi.json",
  );
});

it("speaks of nothing as null, which Swift can't tell from what isn't there", () => {
  expect(JSON.stringify(written)).not.toContain('"null"');
});
