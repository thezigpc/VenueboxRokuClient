// Installs the built zip on a Roku in developer mode and STARTS it on that TV. Replaces
// any other sideloaded channel. The password: ROKU_PASSWORD, or the git-ignored rokutv-*.txt.
//   npm run sideload -- <roku address> [box address]
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { install, launch } from "./roku-install.mjs";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const [host, box] = process.argv.slice(2);
const file = readdirSync(root).find((f) => /^rokutv-.*\.txt$/.test(f));
const password = process.env.ROKU_PASSWORD ?? (file && readFileSync(path.join(root, file), "utf8").trim());
if (!host || !password) {
  console.error("Usage: npm run sideload -- <roku address> [box address]   (npm run build first)");
  process.exit(1);
}
const { version } = JSON.parse(readFileSync(path.join(root, "package.json"), "utf8"));
const put = await install({ host, password, zip: readFileSync(path.join(root, `out/venuebox-roku-${version}.zip`)) });
console.log("install:", put);
if (put.ok) console.log("launch:", await launch({ host, box }));
process.exitCode = put.ok ? 0 : 1;
