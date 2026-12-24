import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createServer } from "node:http";
import path from "node:path";
import { test } from "node:test";
import { runApp, SRC, startBox, until } from "./harness.mjs";

test("scenes: cookie only to its own origin, ETag, and problems reported", async () => {
  const png = readFileSync(path.join(SRC, "images/icon_hd.png"));
  const mine = [];
  const other = [];
  let elsewhere = "";
  const serve = (log) => createServer((req, res) => {
    log.push({ url: req.url, cookie: req.headers.cookie, match: req.headers["if-none-match"] });
    if (req.url.endsWith(".png")) return void res.writeHead(200, { "content-type": "image/png" }).end(png);
    if (req.url === "/new.json") return void res.writeHead(200).end(JSON.stringify({ v: 2, slides: [{}] }));
    if (req.url === "/bad.json") return void res.writeHead(200).end("<html>");
    if (req.url !== "/tv.json") return void res.writeHead(404).end();
    if (req.headers["if-none-match"] === '"one"') return void res.writeHead(304).end();
    res.writeHead(200, { etag: '"one"' }).end(JSON.stringify({ v: 1, refresh: 5, slides: [{ items: [{ type: "image", url: "a.png", w: 100, h: 100 }, { type: "image", url: `${elsewhere}/b.png`, x: 200, w: 100, h: 100 }] }] }));
  });
  const site = serve(mine);
  const cdn = serve(other);
  for (const s of [site, cdn]) await new Promise((r) => s.listen(0, "127.0.0.1", r));
  elsewhere = `http://127.0.0.1:${cdn.address().port}`;
  const base = `http://127.0.0.1:${site.address().port}`;
  const cookie = (value) => ({ url: `${base}/tv.json`, name: "bg_screen", value, path: "/", httpOnly: true, secure: false, sameSite: "Lax", expires: 4e9 });
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  const last = () => box.sent.filter((m) => m.type === "state").at(-1);
  try {
    await box.approve();
    await until("a connection", () => box.session());
    for (const [file, why] of [["new.json", /newer Venuebox app/], ["bad.json", /can't be read/], ["gone.json", /didn't send/]]) {
      box.post({ type: "show", url: `${base}/${file}`, kind: "scene", title: "Menu" });
      await until(`an error for ${file}`, () => last()?.showing.endsWith(file) && last().status === "error" && why.test(last().detail));
    }
    box.post({ type: "show", url: `${base}/tv.json`, kind: "scene", title: "Menu", cookie: cookie("SECRET1") });
    await until("the scene", () => last().showing.endsWith("/tv.json") && last().status === "playing");
    assert.equal(mine.find((r) => r.url === "/tv.json").cookie, "bg_screen=SECRET1");
    assert.equal(mine.find((r) => r.url === "/a.png").cookie, "bg_screen=SECRET1");
    assert.ok(other.length, "the other origin's picture was fetched");
    assert.ok(other.every((r) => !r.cookie), "without the cookie");
    box.post({ type: "cookie", cookie: cookie("SECRET2") });
    const again = await until("a conditional refresh", () => mine.find((r) => r.match === '"one"'));
    assert.equal(again.cookie, "bg_screen=SECRET2");
    assert.equal(last().status, "playing");
    assert.ok(!/SECRET/.test(JSON.stringify(box.sent) + app.output()), "the cookie is never printed or sent back");
    assert.ok(!/EXIT|CRASH/.test(app.output()), app.output());
  } catch (e) {
    console.log(JSON.stringify({ mine, other }), app.output());
    e.message += `\n--- requests\n${JSON.stringify({ mine, other })}\n--- sent\n${JSON.stringify(box.sent)}\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    site.close();
    cdn.close();
  }
});
