import assert from "node:assert/strict";
import { test } from "node:test";
import { player, playerAt, playerSays, playerStarts, press, runApp, sleep, startBox, until } from "./harness.mjs";

test("a movie: start part-way, the remote, seeking, a reconnect and errors", async () => {
  let box = await startBox();
  const { address, dir, port } = box;
  const app = await runApp({ registry: { address, id: "", name: "Test box", token: "" } });
  const reported = () => box.sent.filter((m) => m.type === "video-state");
  const last = () => reported().at(-1);
  const link = "http://127.0.0.1:9/movie.mp4?api_key=SECRET";
  const page = { type: "show", url: "http://127.0.0.1:9/live.m3u8", kind: "hls", title: "Menu" };
  try {
    await box.approve();
    await until("a connection", () => box.session());
    assert.equal(box.session().video.seek, true);
    let tv = box.display();

    // The box starts the app, then sends the page and the movie at about the same time: the page
    // may come second, and must not end the movie.
    assert.equal((await box.hub.playVideo(tv, { url: link, title: "The Long Goodbye", mime: "video/mp4", startAt: 600 })).ok, true);
    box.post(page);
    await sleep(500);
    let st = await box.hub.videoStatus(tv);
    assert.equal(st.position, 600, "before it plays, the position is where it will start");
    await app.shot("movie-loading");
    await playerStarts(600, 6725);
    st = await box.hub.videoStatus(tv);
    assert.deepEqual([st.state, st.position, st.duration], ["playing", 600, 6725]);
    assert.equal(last().state, "playing");
    await app.shot("movie-bar");

    // Quick presses add up, even while the player still names the old place.
    player.auto = false;
    player.asked.length = 0;
    await press("right");
    await press("right");
    await press("right");
    assert.deepEqual(player.asked.filter((a) => a.startsWith("seek")), ["seek,630000", "seek,660000", "seek,690000"]);
    assert.equal((await box.hub.videoStatus(tv)).position, 690);
    playerSays("StartStream");
    playerAt(690);
    await sleep(200);
    playerAt(700);
    await until("the real position again", async () => (await box.hub.videoStatus(tv)).position === 700);
    player.auto = true;

    await press("select");
    await until("paused by the remote", () => last().state === "paused");
    await app.shot("movie-paused");
    assert.equal((await box.hub.videoControl(tv, "resume")).ok, true);
    await until("resumed by the box", () => last().state === "playing");
    assert.equal((await box.hub.videoControl(tv, { seek: 99999 })).ok, true);
    assert.equal(player.asked.findLast((a) => a.startsWith("seek")), "seek,6720000", "a jump past the end stops short of it");

    // The box restarts: the movie goes on, and the new session is told about it.
    await box.stop({ keep: true });
    await sleep(500);
    box = await startBox({ dir, port });
    await until("the app back", () => box.session(), 20_000);
    await until("told about the movie", () => last()?.state === "playing");
    tv = box.display() ?? (await until("the display", () => box.display()));
    box.post(page);
    await sleep(500);
    assert.equal((await box.hub.videoStatus(tv)).state, "playing", "the same page again leaves it playing");
    box.post({ ...page, url: "http://127.0.0.1:9/other.m3u8" });
    await until("another page ends it", () => last().state === "stopped");

    await box.hub.playVideo(tv, { url: link, title: "Broken" });
    playerSays("Failed");
    const bad = await until("the error", () => reported().find((m) => m.state === "error"));
    assert.match(bad.message, /Roku|TV|server/);
    assert.equal((await box.hub.videoStatus(tv)).state, "stopped");

    assert.equal((await box.hub.playVideo(tv, { url: link, title: "Short" })).ok, true);
    await playerStarts(0, 60);
    await press("back");
    await until("Back stops it", () => last().state === "stopped");

    assert.ok(!JSON.stringify(box.sent).includes("SECRET"));
    assert.ok(!app.output().includes("SECRET"));
    assert.doesNotMatch(app.output(), /CRASH|EXIT|runtime error|Interface not a member/i);
  } catch (e) {
    e.message += `\n--- sent\n${JSON.stringify(box.sent.slice(-8))}\n--- asked\n${player.asked.join(" ")}\n--- app output\n${app.output()}`;
    throw e;
  } finally {
    await app.stop();
    await box.stop();
  }
});
