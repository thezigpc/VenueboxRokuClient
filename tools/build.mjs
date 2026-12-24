// Compile-checks the channel and packs it: out/venuebox-roku-<version>.zip, ready to sideload.
import { execFileSync } from "node:child_process";
import { createRequire } from "node:module";
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { rokuDeploy } from "roku-deploy";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const bsc = path.join(path.dirname(createRequire(import.meta.url).resolve("brighterscript/package.json")), "dist/cli.js");
execFileSync(process.execPath, [bsc, "--project", "bsconfig.json"], { cwd: root, stdio: "inherit" });

// package.json holds the version; the manifest must say the same.
const { version } = JSON.parse(readFileSync(path.join(root, "package.json"), "utf8"));
const manifest = Object.fromEntries(readFileSync(path.join(root, "src/manifest"), "utf8").split(/\r?\n/).filter((l) => l.includes("=")).map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1)]));
const says = `${manifest.major_version}.${manifest.minor_version}.${manifest.build_version}`;
if (says !== version) throw new Error(`package.json says ${version}, src/manifest says ${says}`);

const zip = path.join(root, `out/venuebox-roku-${version}.zip`);
await rokuDeploy.zipFolder(path.join(root, "out/staging"), zip);

// For the box, released next to the zip. Older boxes pair, but have nothing a Roku can show.
const bytes = readFileSync(zip);
const about = { version, file: path.basename(zip), size: bytes.length, sha256: createHash("sha256").update(bytes).digest("hex"), minBoxVersion: "0.54.0" };
writeFileSync(path.join(root, "out/venuebox-roku.json"), `${JSON.stringify(about, null, 2)}\n`);
console.log(`Built ${zip} (${version})`);
