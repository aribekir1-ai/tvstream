# Release notes

## 2.0.0 — TVStream One

The first release of TVStream One, the universal successor of the tvOS-only TVStream 1.3.

### New

- Runs on iPhone and iPad as well as Apple TV, from one app target (tvOS 17, iOS 17, iPadOS 17).
- Touch-first layout on iPhone and iPad, in portrait and landscape; the focus-driven layout stays on Apple TV.
- Home screen with shelves: Continue Watching, Favorites, Recently Added, Recent channels.
- Separate Live TV, Movies and Series tabs, film and series pages, and a TV guide screen.
- Several playlists, switchable in Settings.
- Picture size (fit, fill, stretch) and a sleep timer in the player.
- Parental controls: PIN, locked groups and hidden groups.
- Xtream Codes accounts next to plain M3U playlist addresses.
- A new iOS app icon and a shared accent color.

### Carried over from TVStream 1.3

- M3U parsing, the startup preview and automatic playlist refresh with progress.
- Live TV, Movies and Series sections, with seasons and episodes.
- Favorites, recents, Continue Watching and watched marks.
- TV guide with now and next.
- The VLC-based player with audio and subtitle track selection and playback speed.

### Building and installing

- The project builds on GitHub Actions for both platforms on every push and produces two unsigned packages, `TVStreamOne-tvOS.ipa` and `TVStreamOne-iOS.ipa`.
- A failed build lists its unique compiler errors in a step named "COMPILE ERRORS" and always uploads the full log.
- Install the packages with a signing tool such as atvloadly (Apple TV) or AltStore / Sideloadly (iPhone, iPad). See README.md.

### Notes

- Bundle identifier: `com.example.tvstream.one`. It installs next to the original TVStream and does not replace it or share its data.
- The UI test target of the original project was not carried over.
- Playback uses VLCKit 3.6.0 (LGPL 2.1 or later) through the vlckit-spm Swift package.
