# TVStream One — build contract

A new universal app (Apple TV + iPhone + iPad, ONE target) that lives next to the original tvOS app.

- Project root: `this folder`
- Sources: `TVStreamOne/TVStreamOne/` — a file-system-synchronized group: every file placed there is compiled. New files need no project edits.
- Original app, for reference only, never modify: `../TVStream` (its `Views/ChannelGridView.swift`, `RootView.swift`, `SettingsView.swift` show the proven tvOS patterns).
- The original Models/, Services/, PlayerView, RemoteInputView, TrackPickerView, UpdateBar are already copied into the new sources. They are known to compile for tvOS. Reuse them; change them only if you own them.

## Hard rules

1. The app is written on a machine without a Swift compiler and compiled on GitHub Actions. So: conservative, plain SwiftUI; no clever generics; no API you are not sure exists on BOTH tvOS 17 and iOS 17. A boring screen that compiles beats a fancy one that doesn't.
2. Edit ONLY the files your area owns (table below). Need something another area lacks? Write a private helper in your own file and mention it in your report.
3. Call other areas ONLY through the signatures in this contract, exactly as written (names, labels, types). If you own a type, implement its contract signatures exactly; extra members are fine.
4. Swift 5 language mode, tvOS 17.0 / iOS 17.0. State classes are `@MainActor final class X: ObservableObject` with `@Published` (no `@Observable` macro). No third-party packages besides `VLCKitSPM` (player only).
5. Platform guards. tvOS-only: `.focusSection()`, `.buttonStyle(.card)`, `.onExitCommand`, `.onMoveCommand`, `.onPlayPauseCommand`, UIPress handling, GameController remote code. iOS-only (NOT on tvOS): `Slider`, `Stepper`, `DatePicker`, `DragGesture`, `.swipeActions`, `.refreshable`, `.navigationBarTitleDisplayMode`, `.listStyle(.insetGrouped)`, `.statusBarHidden`, `ToolbarItem(placement: .topBarTrailing/.topBarLeading)`, `UIColor.systemBackground` and the other `system*Background` colors, `.presentationDetents`, `ShareLink`, `.keyboardType(.numberPad)`, `UIPasteboard`, `.hoverEffect`. Use `#if os(tvOS)` / `#if os(iOS)` or the helpers in `Support/Platform.swift`. Colors: use `Color.black`, `.primary`, `.secondary`, `.white.opacity(..)`, materials (`.ultraThinMaterial`, `.regularMaterial`).
6. Every user-visible string is plain English in `Text("…")`, `Label("…", …)`, `Button("…")` or `String(localized: "…")`. Interpolation is fine (`Text("Season \(n)")`). A later agent adds Turkish.
7. Big data: playlists hold 100 000+ entries. Never filter/sort/group the whole playlist on the main thread or inside `body`; use `Task.detached` + `.task(id:)` and keep the result in `@State`. Grids are `LazyVGrid`/`LazyHStack`.
8. Keep each file complete and self-consistent at all times; never leave a half-written file.
9. Accessibility identifiers: cards `channel-<name>`, show cards `show-<title>`, chips `group-<title>`, tabs `tab-<rawValue>`.
10. Comments: short, plain words, only where the code isn't obvious.

## File ownership (paths under `TVStreamOne/TVStreamOne/` unless they start with `/`)

| Area | Owns |
|---|---|
| A Foundation | `TVStreamOneApp.swift`, `Support/Platform.swift`, `Support/Navigation.swift`, `Models/PlaylistProfile.swift`, `Services/ProfileStore.swift`, `Services/AppSettings.swift`, `Services/ParentalControl.swift`, edits to `Services/PlaylistStore.swift`, `Services/LibraryStore.swift` |
| B Catalog | `Models/Show.swift`, `Services/Catalog.swift`, `Services/XtreamInfo.swift`, edits to `Services/XtreamAccount.swift` |
| C Shell | `Views/RootView.swift`, `Views/Routes.swift`, `Views/Home/*`, `Views/Components/*` (incl. existing `UpdateBar.swift`) |
| D Live | `Views/Live/*`, edits to `Services/GuideStore.swift` |
| E Library | `Views/Movies/*`, `Views/Series/*`, `Views/Detail/*` |
| F Settings | `Views/Search/*`, `Views/Settings/*` |
| G Player | `Views/Player/*`, edits to `Services/PlaybackModel.swift`, `Services/WheelTracker.swift` |
| H Project | `/TVStreamOne.xcodeproj/**`, `Info.plist`, `Assets.xcassets/**`, `/.github/**`, `/tools/**`, `/README.md`, `/RELEASE_NOTES.md`, `/.gitignore` |
| L Localization (later stage) | `Localizable.xcstrings` |

Untouched shared files (read-only for everyone): `Models/Channel.swift` (`Channel`, `StreamHint`), `ChannelKind.swift`, `ChannelSection.swift`, `Episode.swift`, `MediaTrack.swift`, `StableKey.swift`, `TurkishText.swift` (`String.folded`), `Services/AdditionsStore.swift`, `M3UParser.swift`, `PlaylistDownload.swift`, `Sections.swift`, `StartupPreview.swift`, `SubtitleConverter.swift`.

## Environment objects (injected once in `TVStreamOneApp`, available everywhere incl. sheets and covers)

`PlaylistStore`, `LibraryStore`, `AdditionsStore`, `GuideStore`, `ProfileStore`, `AppSettings`, `ParentalControl`, `Catalog`, `PlayerCoordinator`. Read them with `@EnvironmentObject private var name: Type`.

## Existing APIs you may call (already in the copied code)

```swift
// PlaylistStore
var channels: [Channel]; var groups: [String]; var revision: Int; var isLoading: Bool
var errorMessage: String?; var playlistURL: String /* settable */; let progress: UpdateProgress
var preview: StartupPreview /* .channels: [Channel] */; var guideURL: URL?; var shownURL: String
var hasContent: Bool; var hasNewAddress: Bool
func load() async; func loadAtLaunch() async; func refreshIfStale() async
func channels(withIDs ids: [String]) -> [Channel]
// LibraryStore
var favorites: [String]; var recents: [String]; var continueWatching: [String]; var revision: Int   // channel ids
func isFavorite(_ channel: Channel) -> Bool; func toggleFavorite(_ channel: Channel)
func progress(for channel: Channel) -> LibraryStore.Progress?   // .position, .duration (ms), .fraction
func isWatched(_ channel: Channel) -> Bool; func setWatched(_ channel: Channel, _ isWatched: Bool)
func finish(_ channel: Channel); func addRecent(_ channel: Channel)
func saveProgress(_ channel: Channel, position: Int, duration: Int); func clearProgress(_ channel: Channel)
// AdditionsStore
var items: [AdditionsStore.Item] /* .channel .kind .date, newest first */; var dates: [String: Date] /* by channel.id */
var revision: Int; var isComplete: Bool
func update(channels: [Channel], playlistURL: String) async
// GuideStore
func load(url: URL?, channels: [Channel]) async
func nowAndNext(for channel: Channel, at date: Date = Date()) -> (now: Programme?, next: Programme?)   // Programme: title, start, end
// Other
ChannelKind(channel) -> .video | .series | .channel ;  StreamHint(url:) -> .live | .video | .unknown
Episode(title:)?  // .show .season .number .isExplicit ;  Episode.showKey(_:) ; Episode.next(after:in:)
"text".folded ; UpdateBar(progress: store.progress, isUpdating: store.isLoading)
```

## New APIs — implement and call EXACTLY like this

### A Foundation

```swift
// Support/Platform.swift
enum Platform {
    static var isTV: Bool { get }      // #if os(tvOS)
    static var isPad: Bool { get }     // UIDevice idiom == .pad
    static var isPhone: Bool { get }
}
enum Theme {
    static var screenPadding: CGFloat { get }    // 60 tv, 20 pad, 16 phone
    static var gridSpacing: CGFloat { get }      // 40 tv, 16 others
    static var posterWidth: CGFloat { get }      // 220 tv, 150 pad, 108 phone   (2:3 cards)
    static var landscapeWidth: CGFloat { get }   // 300 tv, 220 pad, 160 phone   (16:9 cards)
    static var cornerRadius: CGFloat { get }
    static var posterColumns: [GridItem] { get }     // adaptive(minimum: posterWidth)
    static var landscapeColumns: [GridItem] { get }  // adaptive(minimum: landscapeWidth)
}
extension View {
    func tvFocusSection() -> some View                              // .focusSection() on tvOS, self elsewhere
    func cardButtonStyle() -> some View                             // .buttonStyle(.card) on tvOS, .buttonStyle(.plain) elsewhere
    func onExit(perform action: @escaping () -> Void) -> some View  // .onExitCommand on tvOS, self elsewhere
    func screenPadding() -> some View                               // horizontal Theme.screenPadding
    func inlineTitle() -> some View                                 // .navigationBarTitleDisplayMode(.inline) on iOS, self on tvOS
}

// Support/Navigation.swift
enum Route: Hashable {
    case movie(Channel)   // film page
    case show(Show)       // series page
    case guide            // TV guide
}
@MainActor final class PlayerCoordinator: ObservableObject {
    struct Request: Identifiable { let id: UUID; let channel: Channel; let siblings: [Channel] }
    @Published var request: Request?
    func play(_ channel: Channel, siblings: [Channel] = [])   // opens the full-screen player
}

// Models/PlaylistProfile.swift
struct PlaylistProfile: Identifiable, Codable, Hashable {
    enum Source: Codable, Hashable {
        case url(String)
        case xtream(server: String, username: String, password: String)
    }
    var id: UUID
    var name: String
    var source: Source
    init(id: UUID = UUID(), name: String, source: Source)
    var playlistURL: String { get }   // xtream: "<server>/get.php?username=<u>&password=<p>&type=m3u_plus&output=ts", percent-encoded, server gets "http://" if it has no scheme and loses a trailing "/"
}

// Services/ProfileStore.swift  (profiles saved as JSON in UserDefaults key "profiles", active id in "activeProfile")
@MainActor final class ProfileStore: ObservableObject {
    @Published private(set) var profiles: [PlaylistProfile]
    @Published private(set) var activeID: UUID?
    var active: PlaylistProfile? { get }
    init()   // no saved profiles but a non-empty UserDefaults "playlistURL" (old app / launch argument) -> becomes the first profile
    func syncAtLaunch(with store: PlaylistStore) async               // point the store at the active profile if its address is empty, then store.loadAtLaunch()
    func add(_ profile: PlaylistProfile, in store: PlaylistStore) async       // append, make active, load
    func update(_ profile: PlaylistProfile, in store: PlaylistStore) async    // replace by id; reload if it is the active one
    func remove(_ profile: PlaylistProfile, in store: PlaylistStore) async    // delete; activate another one or store.clear()
    func activate(_ profile: PlaylistProfile, in store: PlaylistStore) async  // switch and load
}

// Services/PlaylistStore.swift — add:
func clear()   // forget channels, groups, preview, error; isLoading = false; playlistURL = ""; revision += 1
// and make refreshIfStale() use UserDefaults integer "refreshMinutes" (default 30) instead of the fixed 30 min.

// Services/LibraryStore.swift — add:
func clearHistory()     // recents + resume positions
func clearWatched()
func clearFavorites()

// Services/AppSettings.swift  (every property saved to UserDefaults in didSet, loaded in init)
@MainActor final class AppSettings: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable { case home, live, movies, series, search, settings
        var id: String { get }; var title: String { get } /* localized */; var icon: String { get } /* SF Symbol */ }
    enum SortOrder: String, CaseIterable, Identifiable { case playlist, name, newest; var id: String { get }; var title: String { get } }
    enum AspectMode: String, CaseIterable, Identifiable { case fit, fill, stretch; var id: String { get }; var title: String { get } }
    enum Accent: String, CaseIterable, Identifiable { case blue, purple, pink, red, orange, green, teal
        var id: String { get }; var title: String { get }; var color: Color { get } }
    static let skipChoices = [5, 10, 15, 30]              // seconds
    static let refreshChoices = [15, 30, 60, 180, 720]    // minutes
    @Published var startupTab: Tab              // "startupTab", default .home
    @Published var autoplayNextEpisode: Bool    // default true
    @Published var skipInterval: Int            // default 10
    @Published var hideWatched: Bool            // default false
    @Published var movieSort: SortOrder         // default .playlist
    @Published var seriesSort: SortOrder        // default .playlist
    @Published var refreshMinutes: Int          // key "refreshMinutes", default 30
    @Published var preferredAudioLanguage: String      // key "preferredAudioLanguage" (PlaybackModel reads it), "" = automatic
    @Published var preferredSubtitleLanguage: String   // key "preferredSubtitleLanguage", "" = automatic, "off" = off
    @Published var aspectMode: AspectMode       // default .fit
    @Published var accent: Accent               // default .blue
    init()
}

// Services/ParentalControl.swift  (PIN stored as SHA-256 hex in UserDefaults; groups as string arrays)
@MainActor final class ParentalControl: ObservableObject {
    @Published private(set) var hasPIN: Bool
    @Published private(set) var isUnlocked: Bool            // false at launch
    @Published private(set) var lockedGroups: Set<String>   // shown only after the PIN is entered
    @Published private(set) var hiddenGroups: Set<String>   // never shown
    @Published private(set) var revision: Int               // bumps whenever excludedGroups may have changed
    var excludedGroups: Set<String> { get }                 // hidden ∪ (locked, while hasPIN && !isUnlocked)
    func setPIN(_ pin: String)                              // 4 digits
    func removePIN()
    @discardableResult func unlock(with pin: String) -> Bool
    func check(_ pin: String) -> Bool                       // compares without unlocking
    func lock()
    func setLocked(_ locked: Bool, group: String)
    func setHidden(_ hidden: Bool, group: String)
}
```

`TVStreamOneApp`: `@StateObject` for all nine objects, `WindowGroup { RootView().environmentObject(…)×9 }`.

### B Catalog

```swift
// Models/Show.swift
struct ShowEpisode: Identifiable, Hashable { let channel: Channel; let season: Int; let number: Int; var id: String { get } /* channel.id */ }
struct Show: Identifiable, Hashable {          // == and hash use `id` only (cheap)
    let id: String                 // show key
    let title: String              // display title without the episode part
    let group: String
    let logo: URL?
    let episodes: [ShowEpisode]    // by season, then number
    var seasons: [Int] { get }
    func episodes(inSeason season: Int) -> [ShowEpisode]
}

// Services/Catalog.swift
@MainActor final class Catalog: ObservableObject {
    struct Snapshot: Sendable {
        var all: [Channel] = []          // every visible entry, playlist order
        var live: [Channel] = []
        var movies: [Channel] = []
        var shows: [Show] = []
        var liveGroups: [String] = []    // sorted, no duplicates
        var movieGroups: [String] = []
        var showGroups: [String] = []
    }
    struct SearchResults: Sendable { var live: [Channel] = []; var movies: [Channel] = []; var shows: [Show] = []; var isEmpty: Bool { get } }
    @Published private(set) var snapshot: Snapshot
    @Published private(set) var revision: Int
    @Published private(set) var isBuilding: Bool
    init()
    func rebuild(channels: [Channel], excluding groups: Set<String>) async   // work off the main thread; newest call wins
    func channel(withID id: String) -> Channel?                 // visible entries only
    func channels(withIDs ids: [String]) -> [Channel]           // keeps the order of ids, skips unknown/hidden
    func show(containing channel: Channel) -> Show?
    nonisolated static func search(_ query: String, in snapshot: Snapshot, limit: Int = 60) -> SearchResults   // every word must be in the folded name/title
    nonisolated static func sorted(_ channels: [Channel], by order: AppSettings.SortOrder, dates: [String: Date]) -> [Channel]
    nonisolated static func sorted(_ shows: [Show], by order: AppSettings.SortOrder, dates: [String: Date]) -> [Show]
}

// Services/XtreamInfo.swift — extra details from providers with an Xtream Codes API (get.php links). nil on any failure.
struct MediaInfo: Equatable, Sendable {
    var plot: String?; var genre: String?; var cast: String?; var director: String?
    var rating: String?; var year: String?; var duration: String?; var cover: URL?; var backdrop: URL?
}
enum XtreamInfo {
    static func movie(_ channel: Channel, playlistURL: String) async -> MediaInfo?   // player_api.php?action=get_vod_info&vod_id=<stream id = file name of the link>
    static func show(_ show: Show, playlistURL: String) async -> MediaInfo?          // action=get_series, entry whose Episode.showKey(name) == show.id
}
```

Rules: `ChannelKind(channel)` decides the kind (`.channel` → live, `.video` → movies, `.series` → shows). A series entry whose title has no episode number becomes a one-episode show. Cache results of XtreamInfo in memory (small dictionary / actor).

### C Shell — `Views/RootView.swift`, `Views/Routes.swift`, `Views/Home/HomeView.swift`, `Views/Components/*`

```swift
struct RootView: View { init() }
struct HomeView: View { init() }
extension View { func appRoutes() -> some View }   // navigationDestination(for: Route.self): .movie → MovieDetailView(channel:), .show → ShowDetailView(show:), .guide → GuideView()

enum CardStyle { case poster, landscape }   // 2:3 for films and shows, 16:9 for channels
struct MediaCard: View {                    // pure look, no behaviour
    init(title: String, imageURL: URL?, caption: String? = nil, progress: Double? = nil,
         isWatched: Bool = false, isFavorite: Bool = false, style: CardStyle = .poster)
}
/// A card for any playlist entry that does the right thing when chosen:
/// live channel → plays it with `siblings` for channel up/down; film → its page; episode → its show's page.
/// Adds the long-press menu (favorite, watched, start over). Reads the stores from the environment.
struct ChannelTile: View { init(channel: Channel, siblings: [Channel] = [], style: CardStyle? = nil, caption: String? = nil) }
struct ShowTile: View { init(show: Show) }      // pushes Route.show
struct ShelfRow<Item: Identifiable, Content: View>: View {   // titled horizontal lazy row
    init(_ title: String, icon: String? = nil, items: [Item], @ViewBuilder content: @escaping (Item) -> Content)
}
struct ChipBar: View { init(items: [String], selection: Binding<String?>, allTitle: String = String(localized: "All")) }  // horizontal chips; nil = all
struct EmptyState: View { init(icon: String, title: String, message: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil) }
```

RootView duties: `TabView(selection:)` over `AppSettings.Tab.allCases` (first tab = `settings.startupTab`), each tab its own `NavigationStack { … .appRoutes() }` → `HomeView()`, `LiveView()`, `MoviesView()`, `SeriesView()`, `SearchView()`, `SettingsView()`. When `profiles.profiles.isEmpty && !store.hasContent` show `WelcomeView()` instead. Tasks: launch → `await profiles.syncAtLaunch(with: store)`; `.task(id: store.revision)` → `additions.update(channels:playlistURL: store.shownURL)` and `guide.load(url: store.guideURL, channels: store.channels)`; on `store.revision` / `parental.revision` change → `catalog.rebuild(channels: store.channels.isEmpty ? store.preview.channels : store.channels, excluding: parental.excludedGroups)`; scene active → `store.refreshIfStale()`; scene background → `parental.lock()`. `.fullScreenCover(item: $player.request) { PlayerView(channel: $0.channel, siblings: $0.siblings) }`. `.tint(settings.accent.color)`. Keep `.modifier(StartupPreviewSaver())`.

HomeView: `UpdateBar` on top; hero for the latest Continue Watching item (Resume button → `player.play`); shelves: Continue Watching, Favorites, Recently Added, Recent channels, then a few Live / Movies / Series picks. All ids go through `catalog.channels(withIDs:)` so hidden groups never show. Friendly empty state while loading and when the playlist failed (with Try again → `store.load()`).

### D Live — `Views/Live/LiveView.swift`, `Views/Live/GuideView.swift`, `Services/GuideStore.swift`

```swift
struct LiveView: View { init() }
struct GuideView: View { init() }
// GuideStore additions (keep everything that exists; widen the kept window from 12 h to 24 h):
var hasGuide: Bool { get }
func programmes(for channel: Channel, from date: Date = Date()) -> [Programme]   // current + later ones, in order
```

LiveView: `ChipBar` of `catalog.snapshot.liveGroups`, favorites-only toggle, grid of `ChannelTile(channel:siblings:style: .landscape, caption: now-playing title)`, button/link to `Route.guide` when `guide.hasGuide`. GuideView: per channel a row with logo, name, "now" with time range + progress, the next three programmes; choosing the row plays the channel; group chips on top.

### E Library — `Views/Movies/MoviesView.swift`, `Views/Series/SeriesView.swift`, `Views/Series/ShowDetailView.swift`, `Views/Detail/MovieDetailView.swift`

```swift
struct MoviesView: View { init() }
struct SeriesView: View { init() }
struct MovieDetailView: View { init(channel: Channel) }
struct ShowDetailView: View { init(show: Show) }
```

MoviesView / SeriesView: group chips, sort menu (`settings.movieSort` / `settings.seriesSort`, dates from `additions.dates`), hide-watched toggle (`settings.hideWatched`), lazy poster grid (`ChannelTile(style: .poster)` / `ShowTile`). MovieDetailView: poster/backdrop, title, details from `XtreamInfo.movie(channel, playlistURL: store.shownURL)`, Play / Resume, Start from the beginning, Favorite, Watched, "More like this" shelf from the same group. ShowDetailView: header with details from `XtreamInfo.show`, big "Play next episode" button (first in-progress or unwatched episode), season picker, episode rows with progress/watched marks, "Mark season as watched". Playing an episode: `player.play(episode.channel, siblings: show.episodes.map(\.channel))`.

### F Settings — `Views/Search/SearchView.swift`, `Views/Settings/*`

```swift
struct SearchView: View { init() }
struct SettingsView: View { init() }
struct WelcomeView: View { init() }   // first run: what the app does + "Add playlist"
struct PlaylistEditorView: View { init(profile: PlaylistProfile?, onSave: @escaping (PlaylistProfile) -> Void) }   // link OR Xtream login (server, username, password)
struct PINEntryView: View { init(title: String, onSubmit: @escaping (String) -> Bool, onCancel: @escaping () -> Void) }  // 4 digits, on-screen number pad made of Buttons (works with the remote)
```

SearchView: `.searchable`, debounce ~300 ms, `Catalog.search` in `Task.detached`, sections Channels / Movies / Series, empty and no-result states. SettingsView (Form/List, works with remote and touch): Playlists (list, add, edit, delete with confirmation, switch active, entry count, last error, Refresh now, refresh interval); Start on (tab); Playback (autoplay next episode, skip interval, preferred audio language, preferred subtitle language incl. Off); Appearance (accent color); Library (hide watched); Parental controls (set / change / remove PIN, lock/unlock now, pick locked groups and hidden groups from `store.groups`; changing anything while a PIN exists needs the PIN first); Data (clear history / watched marks / favorites, each with confirmation); About (version from the bundle).

### G Player — `Views/Player/*`, `Services/PlaybackModel.swift`

```swift
struct PlayerView: View { init(channel: Channel, siblings: [Channel]) }
// PlaybackModel additions:
@Published private(set) var sleepRemaining: Int?      // seconds, nil = no timer
func setSleepTimer(minutes: Int?)                     // pauses playback when it runs out
func apply(aspect: AppSettings.AspectMode)            // also re-applied after each stream opens
```

Keep all current tvOS behaviour (remote, wheel scrubbing, speed, tracks, next episode countdown, resume, live reconnect, channel switching). Changes: drop `previewOf`; presented in a `fullScreenCover`, so "Back" = `dismiss()`; wrap `RemoteInputView` use and file contents in `#if os(tvOS)`; skip step = `settings.skipInterval`; the next-episode countdown only when `settings.autoplayNextEpisode`; the options panel gains Aspect (fit / fill / stretch, saved to `settings.aspectMode`) and Sleep timer (Off, 15, 30, 60, 90 min). iOS: a touch overlay (`TouchControlsView.swift`): tap toggles controls; close button; title; big play/pause; skip back/forward; `Slider` scrubber with time labels for films; previous/next channel for live; LIVE badge + now/next from the guide; options button opening the options as a sheet; controls auto-hide after 4 s. VLC hints: fit = `videoAspectRatio = nil`, `videoCropGeometry = nil`; fill = crop geometry set to the drawable's ratio (e.g. "16:9"); stretch = aspect ratio set to the drawable's ratio. Both properties are C strings: `value.withCString { player.videoAspectRatio = UnsafeMutablePointer(mutating: $0) }`.

### H Project

Single multiplatform app target `TVStreamOne` (product name "TVStream One", bundle id `com.example.tvstream.one`, version 2.0.0, build 1): `SDKROOT = auto`, `SUPPORTED_PLATFORMS = "appletvos appletvsimulator iphoneos iphonesimulator"`, `TARGETED_DEVICE_FAMILY = "1,2,3"`, `TVOS_DEPLOYMENT_TARGET = 17.0`, `IPHONEOS_DEPLOYMENT_TARGET = 17.0`, `SWIFT_VERSION = 5.0`, synchronized root group `TVStreamOne` with `Info.plist` as membership exception, Swift package `https://github.com/tylerjonesio/vlckit-spm` product `VLCKitSPM` (same version rule as the original project), shared scheme `TVStreamOne`. No test targets.
