import assert from "node:assert/strict";
import { createServer } from "node:net";
import { test } from "node:test";
import { runApp, sleep, until } from "./harness.mjs";

test("a paired TV ignores another box's launch", async () => {
  let home = 0;
  let stranger = 0;
  const count = (f) => createServer((c) => { f(); c.on("error", () => {}); c.destroy(); });
  const a = count(() => home++);
  const b = count(() => stranger++);
  for (const s of [a, b]) await new Promise((r) => s.listen(0, "127.0.0.1", r));
  const app = await runApp({ registry: { address: `127.0.0.1:${a.address().port}`, id: "", name: "Home", token: "kept" }, launch: { box: `127.0.0.1:${b.address().port}`, setup: "x" } });
  try {
    await until("a connection to its own box", () => home > 0);
    await sleep(2000);
    assert.equal(stranger, 0);
  } finally {
    await app.stop();
    a.close();
    b.close();
  }
});
