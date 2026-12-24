// A scene with `offline`: pictures come from the TV's own copy while the box is away, a slide
// whose required picture is missing is passed over, and the scene comes down at maxAge.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import path from "node:path";
import { test } from "node:test";
import { runApp, sleep, SRC, startBox, until } from "./harness.mjs";

const slide = (id, url, more = {}) => ({ id, seconds: 3, items: [{ type: "text", text: `Slide ${id}`, x: 100, y: 100, size: 90 }, { type: "image", url, x: 700, y: 300, w: 500, h: 500, ...more }] });

test("offline: slides stay whole, then come down when too old, and come back", async () => {
  const png = readFileSync(path.join(SRC, "images/icon_fhd.png"));
  const doc = { v: 1, refresh: 5, transition: "none", offline: { maxAge: 60 }, slides: [slide("a", "a.png?v=1"), slide("gone", "missing.png", { required: true }), slide("b", "b.png?v=1", { required: true })] };
  let up = true;
  const asked = [];
  const site = createServer((req, res) => {
    asked.push(req.url);
    if (!up) return void req.socket.destroy();
    if (req.url === "/tv.json") return req.headers["if-none-match"] === '"1"' ? void res.writeHead(304).end() : void res.writeHead(200, { etag: '"1"' }).end(JSON.stringify(doc));
    if (/^\/[ab]\.png/.test(req.url)) return void res.writeHead(200, { "content-type": "image/png" }).end(png);
    res.writeHead(404).end();
  });
  await new Promise((r) => site.listen(0, "127.0.0.1", r));
  const url = `http://127.0.0.1:${site.address().port}/tv.json`;
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  const last = () => box.sent.filter((m) => m.type === "state").at(-1);
  try {
    await box.approve();
    await until("a connection", () => box.session());
    box.post({ type: "show", url, kind: "scene", title: "Menu" });
    await until("the scene", () => last()?.status === "playing");
    await sleep(8000); // both pictures are kept by now, and slides built since use the copies
    up = false;
    const downAt = Date.now();
    const n = asked.length;
    await sleep(9000);
    const during = asked.slice(n).filter((u) => /^\/[ab]\.png/.test(u));
    assert.deepEqual(during, [], "kept pictures aren't asked for again");
    await app.shot("offline-1");
    await sleep(2300);
    await app.shot("offline-2");
    assert.equal(last().status, "playing");
    await until("the scene to come down", () => last().status === "error", 70_000);
    const stayed = (Date.now() - downAt) / 1000;
    assert.ok(stayed > 50 && stayed < 68, `it stayed ${stayed} s`);
    assert.match(last().detail, /too long/);
    await app.shot("offline-too-old");
    up = true;
    await until("the scene back", () => last().status === "playing", 20_000);
    assert.doesNotMatch(app.output(), /CRASH|EXIT|Error/);
  } catch (e) {
    e.message += `\n--- asked\n${asked.join(" ")}\n--- sent\n${JSON.stringify(box.sent)}\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    site.close();
  }
});
