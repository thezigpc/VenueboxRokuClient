// The whole path with GameBroker's own code: the hub sends the scene, the gateway serves the app's
// page, the QR pictures and the idle screen, and the SDK lays out the table.
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { test } from "node:test";
import { broker, runApp, startBox, until } from "./harness.mjs";

test("real box: an SDK table, its change, the idle screen with QR codes, and a page with no scene", async () => {
  const [sdk, { createGateway }, common] = await Promise.all([broker("../../../packages/sdk/src/index.ts"), broker("../../gateway/src/server.ts"), broker("../../../packages/common/src/index.ts")]);
  const asked = [];
  let top = "Sam";
  const doc = () => ({ v: 1, refresh: 3600, slides: sdk.sceneTable({ title: "Trivia league", columns: [{ label: "#", width: 1 }, { label: "Team", width: 6 }, { label: "Pts", width: 2, align: "right" }], rows: [["1", top, "42"], ["2", "The Quizzards", "39"], ["3", "Bar Flies", "31"]] }) });
  const site = createServer((req, res) => {
    asked.push({ url: req.url, screen: req.headers["x-bargames-screen"], raw: req.headers.cookie });
    const d = doc();
    const tag = sdk.sceneEtag(d);
    if (req.headers["if-none-match"] === tag) return void res.writeHead(304).end();
    res.writeHead(200, { etag: tag, "content-type": "application/json" }).end(JSON.stringify(sdk.sceneForWire(d)));
  });
  await new Promise((r) => site.listen(0, "127.0.0.1", r));
  const venue = { name: "Kava Bar", theme: sdk.DEFAULT_THEME, wifi: { ssid: "KavaGuest", password: "secret" }, playUrl: "https://play.example.com", countdown: { id: "c", label: "Trivia starts in", endsAt: new Date(Date.now() + 90_000).toISOString() } };
  const cfg = {
    boxVersion: "0.54.0", domain: "example.com", venue,
    routes: [
      { host: "play.example.com", kind: "game", gameId: "league", target: `http://127.0.0.1:${site.address().port}`, enabled: true, injectTheme: false, path: "/league" },
      { host: "play.example.com", kind: "hub", enabled: true, injectTheme: false },
    ],
    access: { pinEnabled: true, pin: "4321", whitelist: [], autoVenueIp: true, venueCidrs: [], adminRemote: false },
    screenKey: common.screenKey("broker-token"), contexts: {}, hub: { games: [] }, setupRequired: false, adminUrl: "https://play.example.com/admin",
  };
  const gw = createGateway({ config: () => cfg, detectedCidrs: () => [], secret: "s", coreToken: "t", log: common.createLogger("t", "error") });
  await gw.listenAll({ tunnel: 0, direct: 0, secure: 0 }, "127.0.0.1");
  const port = gw.direct.address().port;
  const box = await startBox({ deps: { screenKey: common.screenKey("broker-token"), lanPort: port, lanAddress: () => "192.168.1.20" } });
  // The hub never hands out a loopback address, so point its LAN address at this PC.
  const post = box.hub.post.bind(box.hub);
  const shows = [];
  box.hub.post = (s, msg) => {
    const m = JSON.parse(JSON.stringify(msg).replaceAll("192.168.1.20", "127.0.0.1"));
    if (m.type === "show") shows.push(m);
    post(s, m);
  };
  const app = await runApp({ registry: { address: box.address, id: "", name: "Kava Bar", token: "" } });
  const playing = (end) => until(`${end} on screen`, () => { const s = box.sent.filter((m) => m.type === "state").at(-1); return s?.status === "playing" && s.showing.endsWith(end); });
  try {
    await box.approve();
    await until("a connection", () => box.session());
    const tv = box.display();
    assert.deepEqual((await box.hub.capabilities(tv)).delivery, ["scene"]);
    const scene = { host: "play.example.com", path: "/league/tv.json?tv=1", app: "league" };
    assert.equal((await box.hub.show(tv, { kind: "url", url: "https://play.example.com/league/tv", title: "League", scene })).ok, true);
    await playing("/league/tv.json?tv=1");
    assert.equal(asked[0].url, "/tv.json?tv=1", "through the gateway, prefix stripped, query kept");
    const { value } = shows[0].cookie;
    assert.match(asked[0].screen ?? "", /^venuebox:.+:main$/, "the gateway accepted our cookie and told the app which TV asks");
    await app.shot("real-table");
    top = "Alex";
    const n = asked.length;
    assert.equal(box.hub.sceneChanged("league"), 1);
    await until("the push to fetch", () => asked.length > n, 3000);
    await app.shot("real-table-changed");

    assert.equal((await box.hub.show(tv, { kind: "url", url: "https://play.example.com/bingo" })).ok, false, "no scene: staff are told");
    assert.equal((await box.hub.show(tv, { kind: "idle", url: "data:text/html,idle", scene: { host: "play.example.com", path: sdk.SCENE_IDLE_PATH } })).ok, true);
    await playing(sdk.SCENE_IDLE_PATH);
    await app.shot("real-idle");
    assert.ok(!app.output().includes(value) && !JSON.stringify(box.sent).includes(value), "the cookie stays private");
    assert.ok(!/EXIT|CRASH|\[sg\] Error/.test(app.output()), app.output());
  } catch (e) {
    console.log(JSON.stringify({ asked: asked.map((a) => a.url), sent: box.sent, shows: shows.map((s) => s.url) }), app.output());
    throw e;
  } finally {
    await app.stop();
    await box.stop();
    site.close();
    await gw.close?.();
  }
});
