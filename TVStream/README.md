# TVStream

A native tvOS IPTV player. Point it at an M3U/M3U8 playlist URL and it lists the
channels by group and plays them with VLC.

No App Store, no paid developer account.

## What it does

- Loads an M3U or M3U8 playlist over HTTP/HTTPS
- Parses `#EXTINF` attributes: `tvg-name`, `tvg-logo`, `group-title`
- Falls back to `#EXTGRP` for the group, and to `tvg-name` when the display name is empty
- Skips `#EXTVLCOPT` and `#KODIPROP` directives
- Group filter chips plus a focus-driven channel grid
- Channel and video search that ignores accents ("cirak" finds "Çırak")
- Favorites (hold select on a channel), recently watched, and Continue Watching
- Now and next programme titles when the playlist links an XMLTV guide
- Plays the next episode automatically (`S01E02`, `Bölüm 2`, `2. Sezon 3. Bölüm`)
- Opens straight to the main screen and updates the playlist in the background, with a
  progress bar at the top
- Lets you choose in Settings which section opens first
- Marks watched videos, and lists the newest videos, series and channels in Recently Added
- English and Turkish interface; reads UTF-8 and Windows-1254 playlists
- Full-screen playback through VLC
- Finds out why a stream does not play and shows the reason, with a Details page
- Shows how long movies and episodes are (40min, 2h30m) on their cards
- Playback speed from 0.5× to 4× for videos
- Audio track and subtitle selection with language memory
- SRT to WebVTT conversion for sidecar subtitle files
- Remembers the playlist URL, the last speed, and the preferred languages

`Info.plist` sets `NSAllowsArbitraryLoads` because IPTV playlists and streams are
frequently plain `http://`. Remove it if every source you use is HTTPS.

## Playback

Streams play through [VLCKit](https://code.videolan.org/videolan/VLCKit) (LGPL-2.1),
added as the Swift package `tylerjonesio/vlckit-spm` 3.6.0. AVPlayer can't open raw
MPEG-TS, MKV or AVI, which is most of what IPTV playlists contain.

| Remote | Action |
|---|---|
| Play/Pause or click | Pause and resume |
| Left / Right | Videos: skip 10 seconds, hold to go faster. Paused: move the handle along the play bar, hold to glide. Live: change channel |
| Slide on the middle while paused | Fine-tune the position like a mouse: slowly is precise, quickly goes further |
| Circle the wheel | Move along the timeline; click to play from there, Back to cancel |
| Down, or swipe down | Previous and next video, speed, audio and subtitles |
| Up, or swipe up | Close that panel, or hide the timeline |
| Back | Close the options, then leave the player |

Speeds are 0.5×, 1×, 1.25×, 1.5×, 2×, 3× and 4×, for videos only; live channels always
play at 1×. A stream is a video if its URL has `/movie/`, `/series/` or a video file
extension, or if it reports a length, unless its URL has `/live/`. The chosen speed,
audio language and subtitle language are remembered.

`SubtitleConverter` turns SRT into WebVTT: it drops the numeric cue index, converts
`00:00:01,000` to `00:00:01.000`, normalises CRLF, and passes existing WebVTT
through untouched. Commas inside cue text are left alone.

## Layout

```
TVStream.xcodeproj/          Xcode project (objectVersion 77, Xcode 16+)
TVStream/
  TVStreamApp.swift          App entry point
  Info.plist
  Models/Channel.swift
  Models/MediaTrack.swift    Track model and language matching
  Services/M3UParser.swift   Playlist parser
  Models/ChannelSection.swift  Tabs of the main screen
  Services/PlaylistStore.swift
  Services/StartupPreview.swift  What the app shows before the playlist is read
  Services/AdditionsStore.swift  Recently Added
  Services/PlaybackModel.swift
  Services/SubtitleConverter.swift
  Views/RootView.swift
  Views/ChannelGridView.swift
  Views/UpdateBar.swift      Progress of the playlist update
  Views/PlayerView.swift
  Views/RemoteInputView.swift  Siri Remote handling
  Views/TrackPickerView.swift
  Views/SettingsView.swift
tools/verify-m3u.mjs         Parser test harness (Node)
tools/verify-speed.mjs       Playback speed harness (Node)
tools/verify-subtitles.mjs   Subtitle conversion and language matching (Node)
tools/verify-pbxproj.mjs     Project file structural check (Node)
```

## Build

Requires macOS with Xcode 16 or newer. There is no way around this step locally:
SwiftUI for tvOS needs Apple's `swiftc`, which ships only with Xcode.

```bash
open TVStream.xcodeproj
```

Select the `TVStream` scheme, pick your Apple TV as the destination, set your team
under Signing & Capabilities, then Run.

### Build without owning a Mac

`.github/workflows/build-tvstream.yml` builds the app on a GitHub-hosted macOS
runner and uploads an unsigned `TVStream.ipa`. Standard macOS runners are free and
unlimited for public repositories, and the image ships with Xcode preinstalled.

Push the repo to GitHub, then either push to `main` or run the workflow manually
from the Actions tab. The `TVStream-ipa` artifact appears on the run summary.

It also plays test streams in the Apple TV simulator (`TVStreamUITests`). The build passes `CODE_SIGNING_ALLOWED=NO` so no certificate is
needed. It also runs all four Node harnesses first and refuses to build if any fail.

Download the artifact and hand it to atvloadly, which signs it with your Apple ID
and installs it. That combination needs no Mac at any point.

### Sandbox options, ranked

| Option | Runs macOS | Cost | Verdict |
|---|---|---|---|
| GitHub Actions `macos-15` | Yes, real Apple hardware | Free for public repos | Best. Builds the `.ipa` with no Mac owned |
| Rented cloud Mac (MacinCloud, MacStadium, Scaleway) | Yes | Roughly $1/hr and up | Works, pay per hour |
| AWS EC2 `mac2.metal` | Yes | $0.65/hr, 24h minimum = $15.60 | Works, but a 10-minute build costs a full day |
| Docker | **No** | - | Containers share the host kernel; macOS is not Linux |
| `dockurr/macos` or `Docker-OSX` | Yes, via QEMU/KVM inside a container | Free | Linux host with KVM only, and violates Apple's EULA on non-Apple hardware |
| QEMU/VMware on this Windows box | Technically | Free | Same EULA problem, and far too slow for Xcode |

Docker cannot run macOS. The container images that appear to do it are wrapping a
full virtual machine, they need a Linux host with KVM, and Docker Desktop on
Windows does not expose KVM. They are also a licence violation on non-Apple
hardware, so this project does not use them.

## Install without the App Store

### Updates through atvloadly

On atvloadly's install page choose **Source**, enter
`https://github.com/aribekir1-ai/tvstream`, pick `TVStream-tvOS.ipa` and turn on
**Install updates automatically**. To publish an update, raise `MARKETING_VERSION` in the
Xcode project and push; CI creates the release once every test passes.

Direct download: <https://github.com/aribekir1-ai/tvstream/releases/latest/download/TVStream-tvOS.ipa>

### Option A - Xcode direct (needs a Mac)

With the Apple TV on the same network and paired, Run installs straight to the
device. A free Apple ID works; the app then expires after 7 days and must be
re-run from Xcode.

### Option B - atvloadly on Linux (no Mac for the install step)

atvloadly's Docker image is supported on Linux and OpenWrt only, so a Linux box is
the better host for this half. It pairs over Wi-Fi with the RemotePairing protocol,
signs with your Apple ID, and re-signs automatically before the 7-day expiry.

```bash
sudo apt-get -y install avahi-daemon
sudo systemctl restart avahi-daemon

docker run --security-opt seccomp:unconfined -d \
  --name=atvloadly --restart=always -p 5533:80 \
  -v /path/to/mount/dir:/data \
  -v /var/run/dbus:/var/run/dbus \
  -v /var/run/avahi-daemon:/var/run/avahi-daemon \
  ghcr.io/bitxeno/atvloadly:latest
```

Then open `http://<linux-host>:5533`, and on the Apple TV enable
`Settings -> Remotes and Devices -> Remote App and Devices`. Pair with the PIN,
upload the signed `.ipa`, install.

Notes: the web UI has no authentication, so keep it on a trusted LAN. Back up
`/data/keys/signing-identity.key`. Use a dedicated Apple ID rather than your
personal one. Free Apple IDs allow about 3 active sideloaded apps.

Option B still needs the `.ipa`, which still needs Xcode to produce. Linux solves
signing and installation, not compilation. Pair it with the GitHub Actions build
above and no Mac is involved anywhere.

### Option C - existing open-source players

If the goal is watching rather than owning the code, these already build for tvOS
and can be sideloaded the same way:

| Project | License | Notes |
|---|---|---|
| [OpenIPTV](https://github.com/paulocsb/open-iptv) | MIT | Xtream Codes, minimal tvOS UI |
| [WorldTV](https://github.com/HerniRG/WorldTV) | MIT | M3U/M3U8, no third-party deps |
| [HiPlayer](https://github.com/iiiyu/Apple-TV-Player) | MIT | M3U/M3U8 plus EPG |
| [Lume](https://github.com/bilipp/Lume) | AGPL-3.0 | Xtream + M3U, EPG, catch-up, DVR |

## Tests

The Node scripts in `tools/` check JavaScript copies of the parsing, speed and subtitle
rules, plus the project file. `TVStreamUITests` runs in CI: it drives the real app with
the remote against MKV, MP4 and live MPEG-TS streams from `tools/serve-test-media.sh`.

## Legal

TVStream ships no content and no playlist. Supply your own sources and make sure
you are licensed to receive them.
