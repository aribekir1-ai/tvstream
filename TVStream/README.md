# TVStream

A native tvOS IPTV player. Point it at an M3U/M3U8 playlist URL and it lists the
channels by group and plays them with AVPlayer.

No App Store, no paid developer account.

## What it does

- Loads an M3U or M3U8 playlist over HTTP/HTTPS
- Parses `#EXTINF` attributes: `tvg-name`, `tvg-logo`, `group-title`
- Falls back to `#EXTGRP` for the group, and to `tvg-name` when the display name is empty
- Skips `#EXTVLCOPT` and `#KODIPROP` directives
- Group filter chips plus a focus-driven channel grid
- Full-screen playback through `AVPlayerViewController`
- Playback speed from 0.5× to 4× in the native transport bar
- Audio track and subtitle selection with language memory
- SRT to WebVTT conversion for sidecar subtitle files
- Remembers the playlist URL, the last speed, and the preferred languages

`Info.plist` sets `NSAllowsArbitraryLoads` because IPTV playlists and streams are
frequently plain `http://`. Remove it if every source you use is HTTPS.

## Playback speed

Speeds are 0.5×, 1×, 1.5×, 2×, 3× and 4×, exposed through
`AVPlayerViewController.speeds` so they appear in the native tvOS transport bar.
Swipe down during playback and pick a speed. A badge in the top-right corner shows
the active rate, and the choice persists across launches.

Two constraints come from AVFoundation, not from this app:

- Rates above 2× require `AVPlayerItem.canPlayFastForward`. Live HLS streams
  report `false`, so those are limited to 2× and the 3×/4× entries are withheld
  rather than shown and ignored.
- Audio is dropped above 2×. AVFoundation plays pitch-corrected audio up to 2×
  only, so 3× and 4× are effectively silent.

Any rate that is not one of the six offered values snaps to the nearest one, so
the badge can never disagree with the transport bar.

## Audio and subtitles

Tap the captions button in the top-right corner during playback to open the track
picker. It lists every audio track and every subtitle track the stream advertises,
with the language tag, `forced` and `CC` markers, and an explicit **Off** entry for
subtitles. A `CC` badge appears in the corner whenever subtitles are active.

Tracks are read from `AVMediaSelectionGroup` for the `.audible` and `.legible`
characteristics, so this covers HLS alternate audio renditions and embedded WebVTT
subtitles. `appliesMediaSelectionCriteriaAutomatically` is turned off so an explicit
choice is not overridden by the system.

The chosen audio and subtitle languages are stored and re-applied to the next
channel automatically. Matching is exact first (`en-US`), then by base language
(`en` matches `en-GB`), and tags are normalised so `en_US` and `en-US` are the same.
Choosing **Off** is remembered too, so subtitles stay off until you turn them back on.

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
  Services/PlaylistStore.swift
  Services/PlaybackModel.swift
  Services/SubtitleConverter.swift
  Views/RootView.swift
  Views/ChannelGridView.swift
  Views/PlayerView.swift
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

The workflow builds with `-target` rather than `-scheme` so it does not depend on a
shared scheme file, and passes `CODE_SIGNING_ALLOWED=NO` so no certificate is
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

## Verification status

`tools/verify-m3u.mjs` exercises the parsing rules against 12 real-world playlist
shapes and passes 12/12. `tools/verify-speed.mjs` covers the speed clamping and
labelling rules and passes 12/12. `tools/verify-subtitles.mjs` covers SRT to WebVTT
conversion and language matching and passes 17/17. `tools/verify-pbxproj.mjs`
checks the project file's structure and passes 8/8. All four run on any machine
with Node.

None of them prove the app builds or runs. That requires Xcode on macOS, which is
not available on the machine this was written on, so the Swift has never been
compiled and the UI has never been seen.

```bash
node tools/verify-m3u.mjs
node tools/verify-speed.mjs
node tools/verify-subtitles.mjs
node tools/verify-pbxproj.mjs
```

## Legal

TVStream ships no content and no playlist. Supply your own sources and make sure
you are licensed to receive them.
