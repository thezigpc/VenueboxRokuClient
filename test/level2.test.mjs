// Level 2 scenes (GameBroker/docs/NATIVE-CLIENTS.md): the new items, the slide order on a
// running app, captions in the scene's own box, and what the app says about its TV.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import path from "node:path";
import { test } from "node:test";
import { runApp, sleep, SRC, startBox, until } from "./harness.mjs";

const board = Array.from({ length: 80 }, (_, i) => (i % 16 === 0 ? { text: "BINGO"[i / 16], fill: "#f2b33d", color: "#000000", bold: true } : i === 7 ? null : String(Math.floor(i / 16) * 15 + (i % 16))));
const everything = {
  id: "all", seconds: 60, items: [
    { type: "rect", x: 60, y: 40, w: 300, h: 200, color: "#ff0000", colorTo: "#0000ff", radius: 24, border: { color: "#ffffff", width: 8 } },
    { type: "rect", x: 400, y: 40, w: 200, h: 200, color: "#f2b33d", radius: 999 },
    { type: "rect", x: 640, y: 40, w: 300, h: 200, color: "#1b1026", border: { color: "#f2b33d", width: 4 } },
    { type: "image", url: "a.png", x: 980, y: 40, w: 300, h: 200, fit: "cover", radius: 40, required: true },
    { type: "clock", time: 68450, x: 1320, y: 40, w: 540, size: 110, bold: true },
    { type: "column", x: 1320, y: 200, w: 540, gap: 6, items: [{ text: "One line", size: 44, bold: true, lines: 2 }, { text: "right under it", size: 28 }, { text: "A longer title that needs two whole lines", size: 44, bold: true, lines: 2 }, { text: "still right under it", size: 28 }] },
    { type: "column", x: 640, y: 270, w: 500, h: 70, items: [{ text: "Fits", size: 44 }, { text: "MUST NOT SHOW", size: 44 }] },
    { type: "grid", x: 60, y: 560, w: 1800, h: 330, rows: 5, cols: 16, gap: 6, size: 34, fill: "#ffffff24", radius: 8, cells: board },
  ],
};
const page = (id, text, more = {}) => ({ id, seconds: 3, items: [{ type: "text", text, x: 0, y: 440, w: 1920, size: 160, align: "center" }], ...more });

test("level 2: items, order, captions box and the TV's facts", async () => {
  let doc = { v: 1, refresh: 3600, change: "fade", captions: { x: 160, y: 920, w: 1600, h: 140 }, overlay: [{ type: "text", text: "OVERLAY", x: 60, y: 480, size: 40 }], slides: [everything] };
  let fetches = 0;
  const site = createServer((req, res) => {
    if (req.url.endsWith("a.png")) return void res.writeHead(200, { "content-type": "image/png" }).end(readFileSync(path.join(SRC, "images/icon_fhd.png")));
    if (!req.url.endsWith("tv.json")) return void res.writeHead(404).end();
    fetches++;
    res.writeHead(200).end(JSON.stringify(doc));
  });
  await new Promise((r) => site.listen(0, "127.0.0.1", r));
  const url = `http://127.0.0.1:${site.address().port}/tv.json`;
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  const last = () => box.sent.filter((m) => m.type === "state").at(-1);
  const change = async (next) => {
    const n = fetches;
    doc = next;
    box.post({ type: "scene", changed: true });
    await until("the changed document", () => fetches > n);
  };
  try {
    await box.approve();
    await until("a connection", () => box.session());
    const hello = await until("the box to know this TV", () => box.session()?.device.sceneLevel && box.session().device);
    assert.equal(hello.sceneLevel, 2);
    assert.equal(hello.effects, true);
    assert.equal(hello.screensaver, 0);
    box.post({ type: "show", url, kind: "scene", title: "Menu" });
    await until("the scene", () => last()?.status === "playing");
    await app.shot("level2-items");
    box.post({ type: "caption", lines: ["The first line of what was said", "and the second one"] });
    await app.shot("level2-captions");
    await box.hub.announce(box.display(), { text: "Bingo at 9", position: "bottom", colors: { background: "#ffffff", text: "#111111" } });
    box.post({ type: "caption", lines: ["The first line of what was said", "and the second one"] });
    await app.shot("level2-both");

    // A photo that must come up next, once, over a slide without the overlay.
    await change({ ...doc, captions: undefined, slides: [page("a", "A"), page("b", "B", { overlay: false }), page("c", "C")] });
    await app.shot("level2-order-a");
    await change({ ...doc, slides: [...doc.slides, page("x", "NEXT", { next: true })] });
    await sleep(3000);
    await app.shot("level2-order-next");
    await sleep(2300);
    await app.shot("level2-order-b");
    assert.equal(last().status, "playing");
    assert.doesNotMatch(app.output(), /CRASH|EXIT|Error/);
  } catch (e) {
    e.message += `\n--- sent\n${JSON.stringify(box.sent)}\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    site.close();
  }
});
