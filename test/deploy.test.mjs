import assert from "node:assert/strict";
import { test } from "node:test";
import { runApp, startBox, until } from "./harness.mjs";

test("started by a box: an unpaired TV goes to that box and its setup code pairs it, with nobody typing", async () => {
  const box = await startBox();
  const setup = box.hub.setupCode("127.0.0.1", "Left TV");
  // The remembered address leads nowhere: only the launch can take it to the box.
  const app = await runApp({ registry: { address: "127.0.0.1:9", id: "", name: "", token: "" }, launch: { box: box.address, setup } });
  try {
    await until("a paired connection", () => box.session());
    assert.equal(box.hub.devicesView().pending.length, 0);
    assert.match(box.display().name, /Left TV/);
  } catch (e) {
    console.log(app.output());
    throw e;
  } finally {
    await app.stop();
    await box.stop();
  }
});
