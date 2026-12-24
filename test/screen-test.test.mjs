import assert from "node:assert/strict";
import { test } from "node:test";
import { press, runApp, sleep, startBox, until } from "./harness.mjs";

test("the screen test opens from the * menu and Back closes it", async () => {
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  try {
    await box.approve();
    await until("a connection", () => box.session());
    await press("info");
    for (let i = 0; i < 3; i++) await press("down");
    await app.shot("screen-test-menu");
    await press("select");
    await sleep(2500);
    await app.shot("screen-test");
    await press("back");
    await app.shot("screen-test-closed");
    assert.ok(box.session(), "still connected");
    assert.doesNotMatch(app.output(), /CRASH|EXIT|runtime error|Interface not a member/i);
  } catch (e) {
    e.message += `\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
  }
});
