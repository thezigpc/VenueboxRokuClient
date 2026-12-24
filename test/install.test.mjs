import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { rokuDeploy } from "roku-deploy";
import { digest, install, launch } from "../tools/roku-install.mjs";

test("digest: the RFC 2617 example", () => {
  const h = digest('Digest realm="testrealm@host.com", qop="auth,auth-int", nonce="dcd98b7102dd2f0e8b11d0f600bfb0c093", opaque="5ccc069c403ebaf9f0171e9517f40e41"', { method: "GET", uri: "/dir/index.html", user: "Mufasa", password: "Circle Of Life", cnonce: "0a4f113b" });
  assert.match(h, /response="6629fae49393a05397450978507c4ef1"/);
});

test("installs like roku-deploy does, and names each way it can fail", async () => {
  const zip = Buffer.from("PK\x03\x04 pretend channel");
  const got = [];
  let say = "Install Success.";
  const challenge = 'Digest qop="auth", realm="rokudev", nonce="1734567890"';
  const roku = createServer((req, res) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c)).on("end", () => {
      if (req.url.startsWith("/launch/")) {
        got.push(req.url);
        return void res.writeHead(200).end();
      }
      const a = req.headers.authorization ?? "";
      const cnonce = /cnonce="([^"]+)/.exec(a)?.[1];
      const want = cnonce && /response="[^"]+"/.exec(digest(challenge, { method: req.method, uri: "/plugin_install", password: "right", cnonce }))[0];
      if (!cnonce || !a.includes(want)) return void res.writeHead(401, { "www-authenticate": challenge }).end();
      const body = Buffer.concat(chunks);
      got.push({ zip: body.includes(zip), replace: /name="mysubmit"\r\n\r\nReplace/.test(body.toString("latin1")) });
      res.writeHead(200).end(`<html>${say}</html>`);
    });
  });
  await new Promise((r) => roku.listen(0, "127.0.0.1", r));
  const port = roku.address().port;
  const at = { host: "127.0.0.1", port, zip };
  const dir = mkdtempSync(path.join(tmpdir(), "vb-roku-zip-"));
  try {
    writeFileSync(path.join(dir, "a.zip"), zip);
    await rokuDeploy.publish({ host: "127.0.0.1", packagePort: port, password: "right", outDir: dir, outFile: "a.zip" });
    assert.deepEqual(got.pop(), { zip: true, replace: true }, "the stand-in accepts the known-good tool");
    assert.deepEqual(await install({ ...at, password: "right" }), { ok: true, unchanged: false });
    assert.deepEqual(got.pop(), { zip: true, replace: true });
    say = "Application Received: Identical to previous version -- not replacing.";
    assert.deepEqual(await install({ ...at, password: "right" }), { ok: true, unchanged: true });
    say = "Install Failure: Compilation Failed.";
    assert.equal((await install({ ...at, password: "right" })).reason, "refused");
    const wrong = await install({ ...at, password: "hunter2" });
    assert.equal(wrong.reason, "password");
    assert.ok(!JSON.stringify(wrong).includes("hunter2"));
    assert.deepEqual(await launch({ host: "127.0.0.1", port, box: "10.0.0.5:7210", setup: "abc" }), { ok: true });
    assert.equal(got.pop(), "/launch/dev?box=10.0.0.5%3A7210&setup=abc");
  } finally {
    rmSync(dir, { recursive: true, force: true });
    roku.closeAllConnections();
    await new Promise((r) => roku.close(r));
  }
  assert.equal((await install({ ...at, password: "right" })).reason, "not-developer", "nothing listens there now");
});
