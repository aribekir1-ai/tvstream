# TVStream One

TVStream One is a universal IPTV player for Apple TV, iPhone and iPad, built from a single SwiftUI target. It is the modern, all-in-one successor of the original tvOS-only TVStream app, which lives next to this folder and is left untouched.

You bring your own playlist: the app ships with no channels and no content.

## Features

- One app for Apple TV, iPhone and iPad (tvOS 17 / iOS 17 / iPadOS 17), with a layout adapted to the remote on TV and to touch on phone and tablet.
- M3U / M3U8 playlists and Xtream Codes accounts, with a quick startup preview while the full list loads.
- Live TV, Movies and Series sections, with series grouped into seasons and episodes.
- Search across everything, tolerant of accents and Turkish characters.
- Favorites, recently watched and Continue Watching with saved positions and watched marks.
- TV guide (XMLTV) with now and next information.
- Parental controls: a PIN, locked groups that show only after the PIN is entered, and hidden groups.
- VLC-based player: almost every stream format, audio and subtitle track selection, playback speed, picture size (fit, fill, stretch), a sleep timer, and automatic play of the next episode.
- Film and episode lengths on the cards (40min, 2h30m), from the playlist, the provider or the video itself.
- While a video is paused on Apple TV, the arrows move along the play bar (hold to glide) and sliding on the middle of the remote fine-tunes like a mouse.
- When a stream doesn't play, the app asks the server why and shows the reason (ended subscription, too many devices, missing file, DRM, unknown format, slow server…), with a Details page of technical facts. User names and passwords are hidden there.
- Previous and Next buttons in the player: the neighbouring episode, or else the neighbouring video.
- Several playlists side by side: switch, edit or remove them in Settings.
- Turkish and English interface.
- Automatic playlist refresh with visible progress.

## Build with GitHub Actions

No Mac is needed. The repository builds itself on GitHub's macOS runners.

1. Push this folder (the one containing `TVStreamOne.xcodeproj`) as the root of a GitHub repository.
2. Open the **Actions** tab. The **Build** workflow starts on every push; you can also start it by hand with **Run workflow**.
3. One job runs. It builds tvOS, then iOS, and uploads the artifact `TVStreamOne-ipa` with `TVStreamOne-tvOS.ipa` and `TVStreamOne-iOS.ipa` (both unsigned).
4. If a build fails, the step prints every unique `error:` line and repeats them as notices on the run page, so you do not have to read the whole log. The full logs are in the `screens-and-logs` artifact.

The workflow runs:

```
xcodebuild -project TVStreamOne.xcodeproj -scheme TVStreamOne -configuration Release \
  -destination "generic/platform=tvOS" -derivedDataPath build/dd \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  -skipPackagePluginValidation
```

(and the same with `generic/platform=iOS`), then zips `Payload/TVStreamOne.app` into the `.ipa`.

The two `.ipa` files are also pushed to the branch `tvstream-one-builds`, where they can be downloaded without opening the run.

GitHub's Mac runners are sometimes busy: a job can wait 15 to 20 minutes and then be cancelled with "The job was not acquired by Runner". Start it again with **Re-run all jobs**.

### Simulator check

After the two builds, the same job builds the app for the iOS and tvOS simulators, starts `tools/demo-server.mjs`, opens the welcome screen, every tab and the player, and fails if the app stops running. The pictures are uploaded in the `screens-and-logs` artifact and pushed to the branches `tvstream-one-screens-iOS` / `tvstream-one-screens-tvOS`.

### Build on a Mac

Open `TVStreamOne.xcodeproj` in Xcode 16 or newer, pick an Apple TV, iPhone or iPad destination, set your own team under Signing & Capabilities, and run.

## Install the unsigned .ipa

The `.ipa` files from GitHub Actions are not signed, so they must be signed with your own Apple ID while they are installed. Any sideloading tool that re-signs works.

**Apple TV**, for example with [atvloadly](https://github.com/bitxeno/atvloadly):

1. Run atvloadly on a computer or NAS in the same network as the Apple TV (it is distributed as a Docker image).
2. On the Apple TV open Settings > Remotes and Devices > Remote App and Devices, then pair the Apple TV from the atvloadly web page.
3. Sign in with your Apple ID in atvloadly, upload `TVStreamOne-tvOS.ipa` and install it.
4. With a free Apple ID the app expires after 7 days; atvloadly can refresh it automatically.

**iPhone and iPad**: use a signing tool such as AltStore, SideStore or Sideloadly with `TVStreamOne-iOS.ipa`. The same 7-day rule applies to free Apple IDs. After installing, trust your developer certificate under Settings > General > VPN & Device Management.

Download the artifact from GitHub first; GitHub wraps it in a `.zip`, so unzip it to get the `.ipa`.

## Project layout

```
TVStreamOne.xcodeproj/        one multiplatform app target, one shared scheme
TVStreamOne/                  sources (a synchronized folder: every file in it is compiled)
  Info.plist                  shared by tvOS and iOS
  Assets.xcassets/            AppIcon (tvOS brand assets), AppIconPhone (iOS), AccentColor
  Localizable.xcstrings       translations
  Models/                     channels, sections, episodes, tracks
  Services/                   playlist loading and parsing, library, guide, playback
  Views/                      screens, the player, shared components
docs/CONTRACT.md              how the app is split into areas, and the interfaces between them
docs/screens/                 pictures of every screen from the simulator check
tools/                        checks that run without a Mac (Node.js and Python)
.github/workflows/build.yml   the GitHub Actions job: both unsigned .ipa files, then a run in both simulators
```

New Swift files only need to be placed inside `TVStreamOne/`; the project file does not list sources one by one.

## Tools

All tools run on any machine with Node.js 18 or newer (and Python 3 for the icon):

| Command | What it checks |
| --- | --- |
| `node tools/verify-pbxproj.mjs` | The Xcode project: IDs, one multiplatform target, settings, icons, Info.plist, scheme |
| `node tools/check-swift.mjs` | Swift sources: empty files, unbalanced brackets, duplicate top-level types |
| `node tools/verify-m3u.mjs` | The M3U parsing rules |
| `node tools/verify-subtitles.mjs` | SRT to WebVTT conversion and subtitle language matching |
| `node tools/verify-speed.mjs` | Playback speed steps and labels |
| `python tools/make-icon.py` | Regenerates the iOS app icon |
| `node tools/extract-strings.mjs TVStreamOne --missing TVStreamOne/Localizable.xcstrings` | Lists interface strings that have no translation yet |
| `node tools/demo-server.mjs` | Serves a made-up playlist and TV guide on port 8000, for trying the app in a simulator |

The first two also run at the start of every GitHub Actions build.

## Licenses

Playback uses [VLCKit](https://code.videolan.org/videolan/VLCKit) through the Swift package [vlckit-spm](https://github.com/tylerjonesio/vlckit-spm) (version 3.6.0, prebuilt for iOS, tvOS and macOS). VLCKit and libVLC are licensed under the GNU Lesser General Public License, version 2.1 or later. The library is linked as a separate binary framework and is not modified; its source code is available from VideoLAN. If you redistribute a build of this app you must keep this notice, pass on the LGPL terms for VLCKit, and allow recipients to replace the VLCKit framework with their own build.

TVStream One is a player only. You are responsible for the playlists and streams you use with it.
