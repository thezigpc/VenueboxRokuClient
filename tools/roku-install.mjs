// Installs a channel zip on a Roku in developer mode, over the LAN. No dependencies, so the box
// can carry this file as it is. The Roku needs developer mode switched on by hand once, with a
// password; that can't be done over the network.
//
// Installing replaces any other sideloaded channel on that Roku (there is only one slot).
import { createHash, randomBytes } from "node:crypto";
import { request } from "node:http";

const md5 = (s) => createHash("md5").update(s).digest("hex");
const USER = "rokudev";

/** One request on its own connection: Rokus close theirs, and a reused one can fail for no reason. */
function call(options, body, timeoutMs) {
  return new Promise((resolve, reject) => {
    const req = request({ ...options, agent: false, signal: AbortSignal.timeout(timeoutMs) }, (res) => {
      const chunks = [];
      res.on("data", (c) => chunks.push(c)).on("error", reject);
      res.on("end", () => resolve({ status: res.statusCode, headers: res.headers, body: Buffer.concat(chunks).toString("utf8") }));
    });
    req.on("error", reject).end(body);
  });
}

/** The Authorization header for a Digest challenge (RFC 7616, MD5, as Roku asks). */
export function digest(challenge, { method, uri, user = USER, password, cnonce = randomBytes(8).toString("hex") }) {
  const get = (k) => new RegExp(`\\b${k}="?([^",]+)"?`, "i").exec(challenge)?.[1];
  const realm = get("realm") ?? "";
  const nonce = get("nonce") ?? "";
  const qop = /\bqop="?[^"]*\bauth\b/i.test(challenge) ? "auth" : undefined;
  const nc = "00000001";
  const ha1 = md5(`${user}:${realm}:${password}`);
  const ha2 = md5(`${method}:${uri}`);
  const response = md5(qop ? `${ha1}:${nonce}:${nc}:${cnonce}:${qop}:${ha2}` : `${ha1}:${nonce}:${ha2}`);
  const opaque = get("opaque");
  return `Digest username="${user}", realm="${realm}", nonce="${nonce}", uri="${uri}", response="${response}"${qop ? `, qop=${qop}, nc=${nc}, cnonce="${cnonce}"` : ""}${opaque ? `, opaque="${opaque}"` : ""}`;
}

/**
 * Puts `zip` (a Buffer) on the Roku at `host`. Doesn't start it: call launch() for that.
 * → { ok: true, unchanged } | { ok: false, reason, message }, reason: "offline" (no answer),
 * "not-developer" (developer mode is off), "password", "refused" (the Roku rejected the zip).
 * The password is never in a message.
 */
export async function install({ host, port = 80, password, zip, timeoutMs = 60_000 }) {
  const uri = "/plugin_install";
  const form = new FormData();
  form.set("mysubmit", "Replace");
  form.set("dev_autolaunch", "0");
  form.set("archive", new Blob([zip], { type: "application/zip" }), "venuebox-roku.zip");
  const packed = new Response(form);
  const type = packed.headers.get("content-type");
  const body = Buffer.from(await packed.arrayBuffer());
  let res;
  try {
    // Ask for the challenge without the zip: the Roku may hang up on a big body it won't take.
    const first = await call({ host, port, path: uri }, undefined, 8000);
    const challenge = first.headers["www-authenticate"] ?? "";
    if (first.status !== 401 || !/^digest/i.test(challenge)) return { ok: false, reason: "not-developer", message: "This isn't a Roku in developer mode." };
    const authorization = digest(challenge, { method: "POST", uri, password });
    res = await call({ host, port, path: uri, method: "POST", headers: { authorization, "content-type": type, "content-length": body.length } }, body, timeoutMs);
  } catch (err) {
    if (err?.code === "ECONNREFUSED") return { ok: false, reason: "not-developer", message: "The Roku's installer isn't on: switch on developer mode." };
    return { ok: false, reason: "offline", message: "The Roku didn't answer." };
  }
  if (res.status === 401) return { ok: false, reason: "password", message: "The Roku refused the developer password." };
  const failure = /(Install Failure[^<'"\\]*|Compilation Failed[^<'"\\]*)/i.exec(res.body)?.[1]?.trim();
  if (failure || res.status !== 200) return { ok: false, reason: "refused", message: (failure ?? `The Roku answered ${res.status}.`).slice(0, 200) };
  if (/Identical to previous version/i.test(res.body)) return { ok: true, unchanged: true };
  if (/Install Success|Application Received/i.test(res.body)) return { ok: true, unchanged: false };
  return { ok: false, reason: "refused", message: "The Roku didn't confirm the install." };
}

/**
 * Starts the installed app and tells it which box it belongs to. `box`: "192.168.1.20:7210".
 * `setup`: a one-time code the app hands back in /pair/start, so the box can approve it by itself.
 * An app that is already paired ignores both. The Roku must allow network control (Permissive).
 */
export async function launch({ host, port = 8060, box, setup }) {
  const q = new URLSearchParams({ ...(box ? { box } : {}), ...(setup ? { setup } : {}) });
  try {
    const res = await call({ host, port, path: `/launch/dev${q.size ? `?${q}` : ""}`, method: "POST" }, undefined, 8000);
    if (res.status === 200) return { ok: true };
    return { ok: false, reason: res.status === 403 ? "ecp-blocked" : "error", message: res.status === 403 ? "The Roku doesn't allow control over the network." : `The Roku answered ${res.status}.` };
  } catch {
    return { ok: false, reason: "offline", message: "The Roku didn't answer." };
  }
}
