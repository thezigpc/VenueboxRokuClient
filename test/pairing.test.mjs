import assert from "node:assert/strict";
import { test } from "node:test";
import { runApp, startBox, until } from "./harness.mjs";

test("pairs with a code, says hello, and pairs again after being removed", async () => {
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  try {
    await until("a pairing request", () => box.hub.devicesView().pending[0]);
    await app.shot("pairing");
    const dev = await box.approve();
    assert.equal(dev.name, "Bar Roku");
    const s = await until("a connection", () => box.session());
    assert.deepEqual(s.deliveries, ["hls", "scene"]);
    assert.equal(s.captions && s.announcements && s.announcementsOverVideo, true);
    assert.ok(s.video.containers.includes("hls") && s.video.video.includes("h264"));
    assert.equal(box.display().name, "Bar Roku");
    await app.shot("connected");

    await box.hub.revoke(dev.id);
    await until("a new pairing request", () => box.hub.devicesView().pending[0]);
  } catch (e) {
    e.message += `\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
  }
});
