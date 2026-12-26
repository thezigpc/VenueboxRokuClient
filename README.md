# VenueboxRokuClient

A Venuebox (Bar Games box) display client for Roku. It pairs with the box and shows what the box
sends: menus, photo walls and leaderboards the TV draws itself, video links, captions and
announcements.

Status: pairing and menus work on a real Roku TV; video is tested in a simulator only. Games need the box to encode a video
stream (HLS), which isn't built yet.

## Install
Each Roku needs developer mode, switched on once with its remote: Home x3, Up x2, Right, Left,
Right, Left, Right, then choose a password. Then open `http://<roku address>` in a browser (user
`rokudev`) and upload the zip from the
[latest release](https://github.com/thezigpc/VenueboxRokuClient/releases/latest). It replaces any
other sideloaded app on that Roku.

## Develop
    npm install
    npm test          # simulator, against the box's real client code (needs a venueplay checkout)
    npm run build     # out/venuebox-roku-<version>.zip

The protocol: [NATIVE-CLIENTS.md](https://github.com/thezigpc/venueplay/blob/main/docs/NATIVE-CLIENTS.md).
The font is Inter, under the SIL Open Font License (`src/fonts/Inter-LICENSE.txt`).
