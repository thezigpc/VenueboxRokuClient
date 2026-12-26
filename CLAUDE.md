# Venuebox Roku client: project notes

Status: **v0.6.0** (built 2026-12-26). On a real Roku TV (G140X, OS 16.0.4) 0.4.2 installs, pairs, stays
connected and draws the menu (seen for 90 s). Tested only in the simulator, still to be seen on that TV:
Level 2 scenes (0.5.0; `*` > Screen test shows what a real TV has to prove) and movies (0.6.0: bar with
title and time, HDR in hello, jumps, a movie that survives a reconnect). No video has played on a real Roku yet.

The box can't encode HLS yet, so games don't show on a Roku. From box 0.54.0 / SDK 0.35.0 it sends
**native scenes** (menus, photo wall, leaderboards the TV draws from JSON; `SceneView`, `SceneTask`,
`source/scene.brs`). Video links, captions, announcements and identify work without the encoder.

A Roku channel that pairs with a Bar Games box ("Venuebox") and shows what the box sends
it: game TV pages and menus as an **HLS stream** the box encodes (Roku has no web browser),
plus the box's idle screen and status. Better than AirPlay for Rokus: no AirPlay code per
TV, one encode shared by many TVs, starts with the TV, reconnects by itself.

## The contract
`C:\CodeProjects\GameBroker\docs\NATIVE-CLIENTS.md` is the source of truth: discovery
(`_venuebox._tcp`), pairing (6-digit code shown on the TV, entered on the box's TVs page),
device token, the WebSocket control channel, `hls` delivery, native scenes. Don't invent protocol here;
ask the box session (ListAgents, name starts with `gamebroker`) to change the contract.

## Platform
- BrightScript + SceneGraph. A `Video` node plays the box's HLS URL; a simple scene shows
  pairing code, "connecting to <box>", and errors in the venue's style.
- Roku has **no web view** and channels can't ship native code: pages arrive as a stream, never HTML.
- WebSocket: none built in; ours is `src/source/websocket.brs`, over `roStreamSocket`.
- Token storage: `roRegistrySection` "venuebox" (address, id, name, token).
- Discovery: `src/source/mdns.brs` sends one question from an ordinary UDP port and the box
  answers it directly. Typing the address is the fallback.
- Sockets on a real Roku (seen on OS 16.0.4): `isConnected()` stays false on a working background
  connection, and `isReadable()` can be true with nothing to read. Wait for `isWritable()` to connect,
  and prove the box is there with a ping. `test/sim-worker.cjs` makes the simulator behave like this.
- The app prints `[venuebox] ...` on the Roku's debug console (port 8085): why a connection ended.
- `box` is a reserved word in BrightScript. Set custom text sizes with `label.font.size` in code:
  an inline `<Font>` with a system font draws nothing in the simulator.

## Layout
- `src/components/BoxTask.*`: all networking (find, pair, control channel), on its own thread.
- `src/source/order.brs`: which slide comes next; pure, every rule is checked in `test/unit.brs`.
- `src/components/PictureTask.*`: keeps an `offline` scene's pictures in `cachefs:` (20 MB). Roku may
  delete them at any time, so `SceneView` falls back to the link.
- Roku's `Effect` node (OS 16) draws a border outside its rect; `SceneView.panel` shrinks the rect.
- `src/components/ScreenTest.*`: the screen test; remove it once Level 2 is proven.
- `src/components/MainScene.*`: the screen, the player, captions, announcements, remote keys.
- Movies: `m.movie.goal` is where the player was sent; it is reported until the player gets there. Tracks
  aren't declared: showing a subtitle means changing the TV's own caption setting. Tests fake the player
  (`player*` in `test/harness.mjs`).
- Never print, store or send back a `video` link: it carries the media server's key.

## Commands
- `npm test`: runs the app in `brs-node` against GameBroker's real `VenueboxHub` on 127.0.0.1
  (`GAMEBROKER` overrides its path). Screenshots go to `test/shots/`. The simulator has no
  video decoder, so playback itself needs a real Roku. Always seed a registry address in tests:
  without one the app finds the real box on the LAN and asks it to pair.
- `npm run build`: compile check, then `out/venuebox-roku-<version>.zip`. The version is in both
  `package.json` and `src/manifest`.
- `npm run sideload -- <roku> [box address]`: installs AND starts it on that Roku (ask first).
  Password: `ROKU_PASSWORD`, or the git-ignored `rokutv-*.txt`. Never print or commit it.
- Developer mode: Home x3, Up x2, Right, Left, Right, Left, Right; set a password.

## Releases and installing from the box
- Public repo `thezigpc/VenueboxRokuClient`. A release is tag `vX.Y.Z` with
  `venuebox-roku-X.Y.Z.zip` and `venuebox-roku.json` (version, size, sha256, minBoxVersion).
  `npm test`, `npm run build` (not at the same time: the tests are timing-sensitive), then
  `gh release create vX.Y.Z out/venuebox-roku-X.Y.Z.zip out/venuebox-roku.json`.
- Box 0.55.0+ installs it on TVs (contract: "Installing the Roku app from the box"; its code is a
  port of `tools/roku-install.mjs`). It relies on the asset names and the five JSON fields: keep them.
  Each Roku needs developer mode switched on by hand once, and has one slot for a sideloaded app.
- The box starts the app with `/launch/dev?box=<ip:7210>&setup=<one-time code>`. An unpaired app
  goes to that box and sends `setup` once in `/pair/start`, which pairs it; a paired one ignores both.
- **Licence:** Roku's Developer Tools License Agreement (2026-08-28, section 4.2) allows sideloading
  only for "internal, non-public, non-commercial" testing on devices linked to the developer's own
  account. Showing it to a venue's customers needs the Streaming Store. The owner's decision is open.

## Rules
- Don't send keypresses, launches or power commands to the user's Rokus without asking
  (sideloading the dev channel counts as a launch: ask first).
- Commit and release only when the user asks. The repo is **public**: no passwords, LAN
  addresses or venue details in it.
