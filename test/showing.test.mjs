import assert from "node:assert/strict";
import { createServer } from "node:http";
import { test } from "node:test";
import { runApp, startBox, until } from "./harness.mjs";

test("shows, video links, captions, announcements and identify", async () => {
  // A stream server that only counts requests: the simulator has no real decoder.
  const asked = [];
  const media = createServer((req, res) => {
    asked.push(req.url);
    res.writeHead(404).end();
  });
  await new Promise((r) => media.listen(0, "127.0.0.1", r));
  const link = `http://127.0.0.1:${media.address().port}`;
  const box = await startBox();
  const app = await runApp({ registry: { address: box.address, id: "", name: "Test box", token: "" } });
  const states = () => box.sent.filter((m) => m.type === "state");
  try {
    await box.approve();
    await until("a connection", () => box.session());
    const tv = box.display();

    // Boxes before 0.54 send a Roku web pages. The app must say it can't, not fail silently.
    box.post({ type: "show", kind: "native-url", url: "http://box.test/bingo/table", title: "Bingo" });
    const no = await until("a state for the web page", () => states().find((m) => m.showing === "http://box.test/bingo/table"));
    assert.equal(no.status, "error");
    await app.shot("web-page");
    box.post({ type: "show", kind: "native-url", url: "data:text/html,<h1>secret long page</h1>" });
    await until("the idle state", () => states().find((m) => m.showing === "idle screen"));

    // The stream the box will send once it can encode.
    box.post({ type: "show", url: `${link}/live.m3u8`, kind: "hls", title: "Bingo" });
    await until("a state for the stream", () => states().find((m) => m.showing.endsWith("/live.m3u8")));

    // A movie, with both bars asked for: the announcement goes over it, captions don't.
    const play = await box.hub.playVideo(tv, { url: `${link}/movie.mp4?api_key=SECRET`, title: "Movie", mime: "video/mp4", startAt: 5 });
    assert.equal(play.ok, true, JSON.stringify(play));
    assert.equal(await box.hub.announce(tv, { text: "Bingo starts in 10 minutes", position: "bottom", colors: { background: "#f2b33d", text: "#111111" } }, { video: true }), undefined);
    await app.shot("movie-announcement");
    const st = await box.hub.videoStatus(tv);
    assert.ok(["playing", "stopped", "error"].includes(st.state), JSON.stringify(st));
    if (st.state === "playing") {
      assert.equal((await box.hub.videoControl(tv, "pause")).ok, true);
      assert.equal((await box.hub.videoControl(tv, { seek: 60 })).ok, true);
    }
    assert.equal((await box.hub.videoControl(tv, "stop")).ok, true);
    await until("the player to report stopped", () => box.sent.find((m) => m.type === "video-state" && ["stopped", "error"].includes(m.state)));
    assert.equal((await box.hub.videoStatus(tv)).state, "stopped");
    assert.equal((await box.hub.videoControl(tv, "pause")).ok, false, "nothing to pause now");

    assert.equal(await box.hub.caption(tv, { lines: ["B 12", "O 71"], partial: "N 4" }), undefined);
    await app.shot("captions");
    assert.equal(await box.hub.preview(tv), undefined, "answers that it has no picture");
    await box.hub.show(tv, { kind: "off" });
    await until("off", () => states().find((m) => m.status === "off"));
    box.post({ type: "identify", label: "Bar Roku" });
    await app.shot("identify");

    assert.ok(!JSON.stringify(box.sent).includes("SECRET"), "the link's key never comes back");
    assert.ok(!app.output().includes("SECRET"), "or gets printed");
    assert.ok(!/EXIT|CRASH|Runtime Error/i.test(app.output()), app.output());
  } catch (e) {
    e.message += `\n--- sent\n${JSON.stringify(box.sent, null, 1)}\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    media.close();
  }
});
