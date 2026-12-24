// The pure BrightScript helpers, checked against the box's own mDNS code.
import assert from "node:assert/strict";
import { cpSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { broker, runApp, SRC } from "./harness.mjs";

test("helpers: addresses, colours, mDNS and WebSocket frames", async () => {
  const { asksForUs, encodeAnswer } = await broker("venuebox/advertise.ts");
  const info = { name: "Zig's Bar", id: "abc123def456", port: 7210, addresses: ["10.1.2.3", "192.168.30.9"] };
  const dir = mkdtempSync(path.join(tmpdir(), "vb-roku-unit-"));
  try {
    for (const f of ["util", "mdns", "websocket", "scene", "order"]) cpSync(path.join(SRC, `source/${f}.brs`), path.join(dir, `source/${f}.brs`), { recursive: true });
    cpSync(path.join(SRC, "../test/unit.brs"), path.join(dir, "source/unit.brs"));
    writeFileSync(path.join(dir, "manifest"), "title=unit\nmajor_version=1\nminor_version=0\nbuild_version=0\nui_resolutions=fhd\n");
    writeFileSync(path.join(dir, "source/answer.txt"), encodeAnswer(info, 4660).toString("hex"));
    writeFileSync(path.join(dir, "source/scene.json"), JSON.stringify({ v: 1, slides: [{ seconds: 0, items: [{ type: "text", text: "Hi" }, { type: "image", url: "a.png" }, { type: "blink" }, 7, { type: "rect", w: 5, h: 5, color: "red" }] }, {}, "x"] }));
    const grid = { type: "grid", w: 400, h: 100, rows: 2, cols: 2, fill: "#112233", bold: true, cells: ["B", null, { text: "7", bold: false }] };
    const items = [{ type: "rect", w: 80, h: 50, radius: 900, color: "#fff" }, { type: "column", w: 300, items: [{ text: "One" }, { text: "" }, 5] }, grid, { type: "column", w: 300, items: [] }, { ...grid, rows: 11, cols: 10 }];
    writeFileSync(path.join(dir, "source/level2.json"), JSON.stringify({ v: 1, transition: "none", offline: { maxAge: 5 }, captions: { x: 0, y: 0, w: 599, h: 200 }, slides: [{ id: "a", overlay: false, transition: "fade", items }, { id: "a" }, { every: 5 }] }));
    const app = await runApp({ root: dir });
    const line = await app.printed(/UNIT DONE bad=\d+/);
    const out = app.output();
    assert.equal(line[0], "UNIT DONE bad=0", out);
    const query = Buffer.from(/QUERY ([0-9a-f]+)/i.exec(out)[1], "hex");
    assert.equal(asksForUs(query, info).yes, true, "the box understands our question");
    await app.stop();
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
