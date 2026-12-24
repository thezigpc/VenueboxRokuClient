import assert from "node:assert/strict";
import { test } from "node:test";
import { runApp, sleep, startBox, until } from "./harness.mjs";

test("comes back by itself after the box restarts, without pairing again", async () => {
  let box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  try {
    const dev = await box.approve();
    await until("a connection", () => box.session());
    await box.stop({ keep: true });
    await sleep(2500);
    await app.shot("offline");
    box = await startBox({ port: box.port, dir: box.dir });
    const s = await until("a reconnection", () => box.session(), 25_000);
    assert.equal(s.device.id, dev.id);
    // A message bigger than one socket read, with non-ASCII text.
    const page = "data:text/html," + "é".repeat(60_000);
    box.post({ type: "show", url: page, kind: "native-url", title: "Idle" });
    await until("the big message", () => box.sent.find((m) => m.type === "state" && m.showing === "idle screen"));
  } catch (e) {
    e.message += `\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
  }
});
