import assert from "node:assert/strict";
import { createServer } from "node:http";
import { test } from "node:test";
import { runApp, startBox, until } from "./harness.mjs";

test("started by a box: an unpaired TV goes to that box and hands back the setup code once", async () => {
  const box = await startBox();
  // In front of the real hub, to see what the app asks with.
  const asked = [];
  const door = createServer(async (req, res) => {
    const chunks = [];
    for await (const c of req) chunks.push(c);
    if (req.url === "/pair/start") asked.push(JSON.parse(Buffer.concat(chunks)));
    const r = await fetch(`http://${box.address}${req.url}`, { method: req.method, ...(chunks.length ? { body: Buffer.concat(chunks) } : {}) });
    res.writeHead(r.status).end(await r.text());
  });
  await new Promise((r) => door.listen(0, "127.0.0.1", r));
  // The remembered address leads nowhere: only the launch can take it to the box.
  const app = await runApp({ registry: { address: "127.0.0.1:9", id: "", name: "", token: "" }, launch: { box: `127.0.0.1:${door.address().port}`, setup: "one-time-code" } });
  try {
    await until("pairing with the box that started it", () => box.hub.devicesView().pending[0]);
    assert.equal(asked[0].setup, "one-time-code");
  } catch (e) {
    console.log(app.output());
    throw e;
  } finally {
    await app.stop();
    door.closeAllConnections();
    door.close();
    await box.stop();
  }
});

