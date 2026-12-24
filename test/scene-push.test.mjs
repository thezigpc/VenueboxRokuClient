import assert from "node:assert/strict";
import { createServer } from "node:http";
import { test } from "node:test";
import { runApp, sleep, startBox, until } from "./harness.mjs";

test("scenes: the box's push shows a change at once, bursts are collapsed, countdowns run", async () => {
  let who = "Waiting for a buzz";
  const times = [];
  const site = createServer((req, res) => {
    times.push(Date.now());
    const items = [
      { type: "text", text: who, x: 0, y: 300, w: 1920, size: 120, bold: true, align: "center" },
      { type: "countdown", seconds: 90, x: 0, y: 520, w: 1920, size: 160, align: "center", color: "#f2b33d" },
      { type: "progress", x: 360, y: 800, w: 1200, h: 40, value: 1, to: 0, seconds: 10, color: "#f2b33d", track: "#333a55" },
    ];
    res.writeHead(200).end(JSON.stringify({ v: 1, refresh: 3600, slides: [{ items }] }));
  });
  await new Promise((r) => site.listen(0, "127.0.0.1", r));
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  try {
    await box.approve();
    await until("a connection", () => box.session());
    box.post({ type: "show", url: `http://127.0.0.1:${site.address().port}/room/ABCD/tv.json?stage=2`, kind: "scene", title: "Buzz" });
    await until("the scene", () => box.sent.some((m) => m.type === "state" && m.status === "playing"));
    await sleep(3000);
    await app.shot("push-before");
    assert.equal(times.length, 1, "refresh is an hour: only a push fetches");
    who = "Table 4 buzzed!";
    const t = Date.now();
    for (let i = 0; i < 10; i++) box.post({ type: "scene", changed: true });
    await until("the pushed fetch", () => times.length > 1);
    assert.ok(times[1] - t < 1500, `took ${times[1] - t} ms`);
    await sleep(2500);
    await app.shot("push-after");
    assert.ok(times.length <= 4, `${times.length} fetches for a burst of 10`);
    for (let i = 2; i < times.length; i++) assert.ok(times[i] - times[i - 1] > 900, "at most one a second");
    assert.ok(!/EXIT|CRASH/.test(app.output()), app.output());
  } catch (e) {
    console.log(JSON.stringify(box.sent), app.output());
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    site.close();
  }
});
