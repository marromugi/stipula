import { exports } from "cloudflare:workers";
import { expect, it } from "vitest";
import { appFor } from "../src/app";

it("is written in openapi.json as the server serves it", async () => {
  const app = appFor(exports.Ledger.getByName("openapi"), () => Promise.resolve(false));
  const served = await app.request("/openapi.json");
  await expect(`${JSON.stringify(await served.json(), undefined, 2)}\n`).toMatchFileSnapshot(
    "../openapi.json",
  );
});
