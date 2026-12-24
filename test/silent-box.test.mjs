import { connect, createServer } from "node:net";
import { test } from "node:test";
import { runApp, startBox, until } from "./harness.mjs";

test("a box that goes silent without hanging up is noticed", async () => {
  const box = await startBox();
  let frozen = false;
  let since = 0;
  const wire = createServer((c) => {
    if (frozen) since++;
    const up = connect(box.port, "127.0.0.1");
    c.on("data", (d) => frozen || up.write(d)).on("error", () => {}).on("close", () => up.destroy());
    up.on("data", (d) => frozen || c.write(d)).on("error", () => {});
  });
  await new Promise((r) => wire.listen(0, "127.0.0.1", r));
  const app = await runApp({ registry: { address: "127.0.0.1:9", id: "", name: "", token: "" }, launch: { box: `127.0.0.1:${wire.address().port}`, setup: box.hub.setupCode("127.0.0.1", "TV") } });
  try {
    await until("a connection", () => box.session());
    await until("the welcome", () => app.output().includes("welcome"));
    frozen = true;
    await until("a new try", () => since > 0, 35_000);
  } catch (e) {
    e.message += `\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    wire.close();
  }
});
