import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import path from "node:path";
import { test } from "node:test";
import { runApp, sleep, SRC, startBox, until } from "./harness.mjs";

const text = (t, x, y, size, more = {}) => ({ type: "text", text: t, x, y, size, ...more });
const drinks = {
  seconds: 3,
  background: "#1b1026",
  items: [
    text("Happy hour", 100, 80, 110, { bold: true, color: "#f2b33d" }),
    ...[["Old Fashioned", "$9"], ["Margarita", "$8"], ["Local draft", "$5"]].flatMap(([n, p], i) => [text(n, 100, 300 + i * 120, 64), text(p, 700, 300 + i * 120, 64, { w: 300, align: "right", bold: true })]),
    { type: "rect", x: 1080, y: 0, w: 840, h: 1080, color: "#f2b33d" },
    { type: "image", url: "photo.png", x: 1120, y: 200, w: 760, h: 570, fit: "cover" },
  ],
};
const weather = { seconds: 3, background: "#123a5a", items: [text("72°", 0, 300, 300, { w: 1920, align: "center", bold: true }), text("Clear tonight", 0, 700, 70, { w: 1920, align: "center" })] };

test("draws a native menu, moves through its slides, follows changes and survives an outage", async () => {
  let scene = { v: 1, refresh: 5, slides: [drinks, weather] };
  let up = true;
  const asked = [];
  const site = createServer((req, res) => {
    asked.push(req.url);
    if (!up) return void res.writeHead(503).end();
    if (req.url === "/menu/tv.json") return void res.writeHead(200, { "content-type": "application/json" }).end(JSON.stringify(scene));
    if (req.url === "/menu/photo.png") return void res.writeHead(200, { "content-type": "image/png" }).end(readFileSync(path.join(SRC, "images/icon_fhd.png")));
    res.writeHead(404).end();
  });
  await new Promise((r) => site.listen(0, "127.0.0.1", r));
  const url = `http://127.0.0.1:${site.address().port}/menu/tv.json`;
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  const last = () => box.sent.filter((m) => m.type === "state").at(-1);
  try {
    await box.approve();
    await until("a connection", () => box.session());
    box.post({ type: "show", url, kind: "scene", title: "Menu" });
    await until("the scene on screen", () => last()?.status === "playing" && last().showing === url);
    await app.shot("menu-1");
    assert.ok(asked.includes("/menu/photo.png"), "a relative picture link");
    await box.hub.announce(box.display(), { text: "Bingo at 9", position: "bottom", colors: { background: "#ffffff", text: "#111111" } });
    await sleep(3300);
    await app.shot("menu-2");

    up = false; // a failed refresh must leave the menu up
    const n = asked.length;
    await until("a refresh during the outage", () => asked.slice(n).includes("/menu/tv.json"));
    await sleep(300);
    assert.equal(last().status, "playing");
    scene = { v: 1, refresh: 5, slides: [{ background: "#7a1020", items: [text("Kitchen closed", 0, 440, 160, { w: 1920, align: "center", bold: true })] }] };
    up = true;
    const k = asked.length;
    await until("the changed scene", () => asked.slice(k).includes("/menu/tv.json"));
    await app.shot("menu-changed");

    await box.hub.show(box.display(), { kind: "off" });
    await until("off", () => last().status === "off");
    assert.ok(!/EXIT|CRASH|Error/.test(app.output()), app.output());
  } catch (e) {
    e.message += `\n--- sent\n${JSON.stringify(box.sent)}\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    site.close();
  }
});
