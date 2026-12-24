import assert from "node:assert/strict";
import { test } from "node:test";
import { runApp, sleep, startBox, until } from "./harness.mjs";

test("an idle connection stays up", async () => {
  const box = await startBox();
  const app = await runApp({ root: process.env.APP_SRC, registry: { address: "127.0.0.1:9", id: "", name: "", token: "" }, launch: { box: box.address, setup: box.hub.setupCode("127.0.0.1", "TV") } });
  try {
    const s = await until("a connection", () => box.session());
    await sleep(28_000); // past the app's own "is the box gone?" limit
    assert.equal(box.session(), s, "still the first connection");
  } catch (e) {
    e.message += `\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
  }
});
