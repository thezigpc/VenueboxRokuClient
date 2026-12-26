// Runs the app in the brs-node simulator against the box's real client code (GameBroker's
// VenueboxHub), on 127.0.0.1. Nothing here touches a real box or a real Roku.
import { createRequire } from "node:module";
import { existsSync, readFileSync, mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { Worker } from "node:worker_threads";
import { tsImport } from "tsx/esm/api";

const here = path.dirname(fileURLToPath(import.meta.url));
export const SRC = path.join(here, "../src");
const GAMEBROKER = process.env.GAMEBROKER ?? "C:/CodeProjects/GameBroker";
const brs = createRequire(import.meta.url)("brs-node");

export const broker = (file) => tsImport(pathToFileURL(path.join(GAMEBROKER, "apps/broker/src", file)).href, import.meta.url);
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
export async function until(what, check, ms = 10_000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(50)) {
    const v = await check();
    if (v) return v;
  }
  throw new Error(`timed out waiting for ${what}`);
}

// brs-node has no way to press a remote key from outside, but the memory it reads them from
// passes through here on its way to the simulator's thread.
let shared;
const post = Worker.prototype.postMessage;
Worker.prototype.postMessage = function (msg, ...rest) {
  if (msg instanceof SharedArrayBuffer) shared = new Int32Array(msg);
  return post.call(this, msg, ...rest);
};
const KEYS = { back: 0, up: 2, down: 3, left: 4, right: 5, select: 6, info: 10 };
/** Presses and lets go of a key on the remote ("info" is the * key). */
export async function press(key) {
  const { KEY, MOD } = brs.DataType;
  if (!shared) throw new Error("harness.mjs: brs-node changed; its key memory wasn't seen");
  Atomics.store(shared, MOD, 0);
  Atomics.store(shared, KEY, KEYS[key]);
  await sleep(150);
  Atomics.store(shared, MOD, 100);
  Atomics.store(shared, KEY, KEYS[key] + 100);
  await sleep(250);
}

// The simulator has no decoder. This plays the player's part: it hears what the app asks of the
// Video node, and answers with the events and positions a player would give.
export const player = { asked: [], auto: true };
const store = (name, v) => Atomics.store(shared, brs.DataType[name], v);
export const playerSays = (event) => store("VDO", brs.MediaEvent[event]);
export const playerAt = (secs) => store("VPS", secs);
function hearPlayer(command) {
  if (command.startsWith("rect")) return;
  player.asked.push(command);
  if (!player.auto) return;
  const [what, value] = command.split(",");
  if (what === "seek") setTimeout(() => (playerSays("StartStream"), playerAt(Number(value) / 1000)), 300);
  if (what === "pause") playerSays("Paused");
  if (what === "resume") playerSays("Resumed");
}
/** The player starts, at `secs` of a video this long. */
export async function playerStarts(secs, long) {
  store("VDR", long);
  playerSays("StartStream");
  await sleep(200);
  playerAt(secs);
  await sleep(200);
}

const DEV = "venueboxtest";
/** Starts an app folder. `registry`: the "venuebox" section to begin with. One app per process. */
export async function runApp({ root = SRC, registry = {}, launch = {} } = {}) {
  let out = "";
  let frame;
  brs.subscribeHost("test", (event, data) => {
    if (event === "message" && typeof data === "string" && data.startsWith("video,")) hearPlayer(data.slice(6));
    else if (event === "message" && typeof data === "string") out += data.replace(/^[a-z]+,/, "") + "\n";
    else if (event === "frame") frame = data;
    else if (event === "stdout" || event === "stderr" || event === "error") out += String(data) + "\n";
  });
  const fonts = readFileSync(path.join(here, "../node_modules/brs-node/assets/common.zip"));
  const device = { developerId: DEV, friendlyName: "Bar Roku", displayMode: "1080p", assets: fonts.buffer.slice(fonts.byteOffset, fonts.byteOffset + fonts.byteLength), registry: new Map(Object.entries(registry).map(([k, v]) => [`${DEV}.venuebox.${k}`, v])) };
  const payload = await brs.createPayloadFromFiles([], device, new Map(Object.entries(launch)), root);
  payload.extensions = [brs.SupportedExtension?.SceneGraph ?? "brs-scenegraph"];
  payload.device.extensions = new Map([["brs-scenegraph", "brs-sg.node.js"]]);
  const done = brs.executeApp(payload, { workerEntry: path.join(here, "sim-worker.cjs") }).then((r) => (out += `EXIT ${r?.exitReason}\n`), (e) => (out += `CRASH ${e?.stack ?? e}\n`));
  return {
    output: () => out,
    printed: (re) => until(re, () => re.exec(out)).catch((e) => { throw new Error(`${e.message}\n--- output\n${out}`); }),
    /** Saves the current picture as test/shots/<name>.png. */
    async shot(name) {
      await sleep(700);
      if (!frame) return undefined;
      const { createCanvas, ImageData } = createRequire(import.meta.resolve("brs-node"))("canvas");
      const c = createCanvas(frame.width, frame.height);
      c.getContext("2d").putImageData(new ImageData(new Uint8ClampedArray(frame.data), frame.width, frame.height), 0, 0);
      mkdirSync(path.join(here, "shots"), { recursive: true });
      const file = path.join(here, "shots", `${name}.png`);
      writeFileSync(file, c.toBuffer("image/png"));
      return file;
    },
    async stop() {
      await brs.terminateApp(undefined, 1500);
      await done;
      brs.unsubscribeHost("test");
    },
  };
}

/** The box's real hub, with everything the client sends recorded in `sent`. */
export async function startBox({ deps = {}, port = 0, dir = mkdtempSync(path.join(tmpdir(), "vb-roku-box-")) } = {}) {
  const [{ VenueboxHub }, { DeviceStore, Pairings }, common] = await Promise.all([broker("venuebox/hub.ts"), broker("venuebox/devices.ts"), broker("../../../packages/common/src/index.ts")]);
  const displays = new Map();
  const hub = new VenueboxHub({
    devices: new DeviceStore(new common.JsonStore(path.join(dir, "devices.json"), { devices: [] })),
    pairings: new Pairings(),
    log: common.createLogger("test", "error"),
    boxName: () => "Test box",
    displaysChanged: async (found, removed) => {
      for (const d of found) displays.set(d.id, d);
      for (const id of removed) displays.delete(id);
    },
    reconnected: () => {},
    ...deps,
  });
  const sent = [];
  const onMessage = hub.onMessage.bind(hub);
  hub.onMessage = (s, msg) => {
    sent.push(msg);
    onMessage(s, msg);
  };
  const server = hub.listen(port, "127.0.0.1");
  await new Promise((r) => server.once("listening", r));
  return {
    hub, sent, displays, dir,
    address: `127.0.0.1:${server.address().port}`,
    port: server.address().port,
    session: () => [...hub.sessions.values()][0],
    display: () => [...displays.values()][0],
    post: (msg) => hub.post([...hub.sessions.values()][0], { screen: "main", ...msg }),
    /** Types the code the client is showing, as staff would. */
    async approve() {
      const p = await until("a pairing request", () => hub.devicesView().pending[0]);
      return hub.approve(p.code);
    },
    async stop({ keep = false } = {}) {
      hub.close();
      server.closeAllConnections();
      await new Promise((r) => server.close(r));
      if (!keep && existsSync(dir)) rmSync(dir, { recursive: true, force: true });
    },
  };
}
