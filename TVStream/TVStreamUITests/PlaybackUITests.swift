import XCTest

/// Drives the app with the remote against streams served by tools/serve-test-media.sh.
final class PlaybackUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // Launch arguments override UserDefaults, so this sets the saved playlist and speed.
        app.launchArguments = ["-playlistURL", "http://localhost:8000/list.m3u", "-preferredRate", "1"]
        app.launch()
    }

    private var player: XCUIElement { app.descendants(matching: .any)["player"].firstMatch }
    private var status: [String] {
        (player.value as? String ?? "").components(separatedBy: ", ")
    }

    private func seconds() -> Int {
        guard status.count == 4 else { return -1 }
        return status[2].split(separator: ":").reduce(0) { $0 * 60 + (Int($1) ?? 0) }
    }

    private func waitUntil(_ what: String, timeout: TimeInterval = 40, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return }
            usleep(250_000)
        }
        capture(what)
        XCTFail("Timed out: \(what). Player status: \(status)")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func open(_ channel: String) {
        let card = app.buttons["channel-\(channel)"]
        XCTAssertTrue(card.waitForExistence(timeout: 30), app.debugDescription)
        capture("grid")
        focus(card)
        XCTAssertTrue(card.hasFocus, app.debugDescription)
        remote.press(.select)
        waitUntil("\(channel) plays") { status.first == "Playing" && seconds() >= 1 }
        sleep(1)
        capture("\(channel) playing")
    }

    /// Moves focus step by step towards a card, using on-screen positions.
    private func focus(_ card: XCUIElement) {
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'channel-' AND hasFocus == true"))
        for _ in 0..<25 where !card.hasFocus {
            if cards.count == 0 {
                remote.press(.down)
            } else {
                let (from, to) = (cards.firstMatch.frame, card.frame)
                if to.midY > from.midY + 50 { remote.press(.down) }
                else if to.midY < from.midY - 50 { remote.press(.up) }
                else { remote.press(to.midX > from.midX ? .right : .left) }
            }
            usleep(500_000)
        }
    }

    /// Video seconds that pass per real second.
    private func measuredSpeed() -> Double {
        let (start, began) = (seconds(), Date())
        sleep(12)
        return Double(seconds() - start) / Date().timeIntervalSince(began)
    }

    func testMKVVideoSpeedSeekPauseAndBack() {
        open("Movie MKV")
        XCTAssertEqual(status[1], "Video")

        remote.press(.down)
        let twice = app.buttons["speed-2×"]
        XCTAssertTrue(twice.waitForExistence(timeout: 5))
        let next = app.buttons["next-video"]
        waitUntil("Next has focus", timeout: 5) { next.hasFocus }
        remote.press(.down)
        let normal = app.buttons["speed-1×"]
        for _ in 0..<10 where !twice.hasFocus {
            usleep(400_000)
            if twice.hasFocus { break }
            let focused = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            remote.press((focused.exists ? focused : normal).frame.midX < twice.frame.midX ? .right : .left)
        }
        XCTAssertTrue(twice.hasFocus)
        remote.press(.select)
        capture("options")
        // Up goes to the Next row, then closes the panel.
        remote.press(.up)
        waitUntil("Next has focus again", timeout: 5) { next.hasFocus }
        remote.press(.up)
        waitUntil("options close", timeout: 5) { !twice.exists }
        XCTAssertTrue(player.exists)
        waitUntil("speed is 2x", timeout: 5) { status.last == "2×" }
        let speed = measuredSpeed()
        print("MEASURED_SPEED \(speed)")
        XCTAssertGreaterThan(speed, 1.6)

        let before = seconds()
        for _ in 0..<6 { remote.press(.right) }
        waitUntil("skip forward", timeout: 10) { seconds() >= before + 55 }
        sleep(3)
        XCTAssertEqual(status.first, "Playing")
        XCTAssertGreaterThanOrEqual(seconds(), before + 55)

        remote.press(.playPause)
        waitUntil("pause", timeout: 5) { status.first == "Paused" }
        sleep(1)
        let paused = seconds()
        sleep(3)
        XCTAssertEqual(seconds(), paused)
        capture("paused")
        remote.press(.select)
        waitUntil("resume", timeout: 10) { status.first == "Playing" && seconds() > paused }

        remote.press(.menu)
        waitUntil("back to grid", timeout: 10) { !player.exists }
        XCTAssertTrue(app.buttons["group-Continue Watching"].waitForExistence(timeout: 5))

        open("Movie MKV")
        XCTAssertGreaterThan(seconds(), 50, "didn't resume")
    }

    func testScrubThenClickPlaysFromThere() {
        open("Movie MP4")
        remote.press(.select)
        waitUntil("pause", timeout: 5) { status.first == "Paused" }
        let start = seconds()
        for _ in 0..<10 { remote.press(.right) }
        waitUntil("target moves", timeout: 5) { seconds() >= start + 90 }
        XCTAssertEqual(status.first, "Paused")
        capture("scrubbing")
        let target = seconds()
        remote.press(.select)
        waitUntil("plays from target", timeout: 15) { status.first == "Playing" && seconds() > target }
        XCTAssertLessThan(seconds(), target + 15)

        remote.press(.select)
        waitUntil("pause again", timeout: 5) { status.first == "Paused" }
        let before = seconds()
        remote.press(.right)
        waitUntil("target moves again", timeout: 5) { seconds() >= before + 9 }
        remote.press(.menu)
        waitUntil("cancel returns", timeout: 5) { player.exists && seconds() <= before + 1 }
        sleep(1)
        XCTAssertTrue(player.exists, "Back left the player instead of cancelling")
    }

    func testWheelScrubsForward() {
        app.terminate()
        app.launchArguments += ["-simulateWheel", "YES"]
        app.launch()
        open("Movie MP4")
        let start = seconds()
        remote.press(.playPause)
        // Two slow clockwise turns at one minute per turn.
        waitUntil("wheel moves target", timeout: 5) { status.first == "Paused" && seconds() >= start + 90 }
        let target = seconds()
        XCTAssertLessThan(target, start + 150)
        capture("wheel")
        remote.press(.select)
        waitUntil("plays from wheel target", timeout: 15) { status.first == "Playing" && seconds() > target }
    }

    func testNextButtonOpensFollowingVideo() {
        open("Movie MKV")
        remote.press(.down)
        let next = app.buttons["next-video"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        capture("next button")
        XCTAssertTrue(next.label.contains("Movie MP4"), next.label)
        waitUntil("Next has focus", timeout: 5) { next.hasFocus }
        remote.press(.select)
        waitUntil("next video opens", timeout: 5) { app.staticTexts["Movie MP4"].exists && !next.exists }
        waitUntil("next video plays") { status.first == "Playing" && seconds() >= 1 }
    }

    func testMP4Plays() {
        open("Movie MP4")
        XCTAssertEqual(status[1], "Video")
    }

    func testLiveTransportStreamStaysAtNormalSpeed() {
        app.terminate()
        app.launchArguments = ["-playlistURL", "http://localhost:8000/list.m3u", "-preferredRate", "2"]
        app.launch()
        open("Live TS")
        XCTAssertEqual(status[1], "Live")
        XCTAssertEqual(status.last, "1×")
    }

    func testLiveShowsGuideAndSwitchesChannel() {
        XCTAssertTrue(app.buttons["channel-Live TS"].waitForExistence(timeout: 30))
        open("Live TS")
        remote.press(.right)
        waitUntil("second channel appears", timeout: 5) { app.staticTexts["Live Two"].exists }
        waitUntil("second channel plays") { status.first == "Loading" }
        waitUntil("second channel plays") { status.first == "Playing" }
        remote.press(.left)
        waitUntil("guide shows", timeout: 5) { app.staticTexts["Now: Evening News"].exists }
        capture("guide")
    }

    func testNextEpisodePlaysAutomatically() { checkNextEpisode(after: "Demo Show S01E01") }

    func testNextTurkishEpisodePlaysAutomatically() { checkNextEpisode(after: "Çırak Bölüm 1") }

    func testTurkishInterface() {
        app.terminate()
        app.launchArguments += ["-AppleLanguages", "(tr)", "-AppleLocale", "tr_TR"]
        app.launch()
        XCTAssertTrue(app.buttons["group-Tümü"].waitForExistence(timeout: 30), app.debugDescription)
        XCTAssertTrue(app.buttons["channel-Çırak Bölüm 1"].exists)
        capture("turkish")
    }

    private func checkNextEpisode(after title: String) {
        open(title)
        XCTAssertTrue(app.buttons["Play now"].waitForExistence(timeout: 30))
        capture("next episode")
        waitUntil("next episode plays") { status.first == "Playing" && seconds() >= 8 }

        remote.press(.menu)
        waitUntil("finished episode is marked watched", timeout: 10) {
            app.buttons["channel-\(title)"].value as? String == "Watched"
        }
        capture("watched")
    }

    func testMarkAsWatched() {
        let card = app.buttons["channel-Movie MP4"]
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        XCTAssertNotEqual(card.value as? String, "Watched")
        focus(card)
        remote.press(.select, forDuration: 1.5)
        let mark = app.buttons["Mark as watched"]
        XCTAssertTrue(mark.waitForExistence(timeout: 5), app.debugDescription)
        for _ in 0..<4 where !mark.hasFocus { remote.press(.down); usleep(400_000) }
        remote.press(.select)
        waitUntil("card is marked", timeout: 5) { card.value as? String == "Watched" }

        // The mark survives a relaunch.
        app.terminate()
        app.launch()
        waitUntil("mark is saved", timeout: 30) { card.exists && card.value as? String == "Watched" }
    }

    private func relaunch(playlist: String) {
        app.terminate()
        app.launchArguments = ["-playlistURL", "http://localhost:8000/\(playlist)"]
        app.launch()
    }

    private func select(_ chip: String) {
        let button = app.buttons[chip]
        XCTAssertTrue(button.waitForExistence(timeout: 30), app.debugDescription)
        for _ in 0..<15 where !button.hasFocus {
            let focused = app.buttons.matching(NSPredicate(format: "hasFocus == true")).firstMatch
            if !focused.exists {
                remote.press(.down)
            } else if focused.frame.midY < button.frame.midY - 30 {
                remote.press(.down)
            } else if focused.frame.midY > button.frame.midY + 30 {
                remote.press(.up)
            } else {
                remote.press(focused.frame.midX < button.frame.midX ? .right : .left)
            }
            usleep(500_000)
        }
        XCTAssertTrue(button.hasFocus, app.debugDescription)
        remote.press(.select)
    }

    private func shownChannels() -> [String] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'channel-'"))
            .allElementsBoundByIndex
            .map { (name: String($0.identifier.dropFirst("channel-".count)), frame: $0.frame) }
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .map(\.name)
    }

    func testRecentlyAddedUsesProviderDates() {
        relaunch(playlist: "get.php?username=u&password=p&type=m3u_plus")
        select("group-Recently Added")
        // Newest first, with one card per show for its latest episode.
        waitUntil("newest first", timeout: 15) {
            shownChannels() == ["New Channel", "Dated Series S01 E02", "New Movie", "Old Movie"]
        }
        capture("recently added")
        select("kind-Videos")
        waitUntil("only videos", timeout: 10) { shownChannels() == ["New Movie", "Old Movie"] }
        select("kind-Series")
        waitUntil("only series", timeout: 10) { shownChannels() == ["Dated Series S01 E02"] }
        select("kind-Channels")
        waitUntil("only channels", timeout: 10) { shownChannels() == ["New Channel"] }
    }

    func testRecentlyAddedNoticesNewEntries() {
        relaunch(playlist: "growing.m3u")
        XCTAssertTrue(app.buttons["channel-Third Movie"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["channel-Fresh Movie"].exists)
        sleep(2)
        relaunch(playlist: "growing.m3u")
        XCTAssertTrue(app.buttons["channel-Fresh Movie"].waitForExistence(timeout: 30))
        select("group-Recently Added")
        waitUntil("only the new entry", timeout: 15) { shownChannels() == ["Fresh Movie"] }
    }

    func testFavorite() {
        let card = app.buttons["channel-Movie MP4"]
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        focus(card)
        remote.press(.select, forDuration: 1.5)
        let add = app.buttons["Add to Favorites"]
        XCTAssertTrue(add.waitForExistence(timeout: 5), app.debugDescription)
        remote.press(.select)
        XCTAssertTrue(app.buttons["group-Favorites"].waitForExistence(timeout: 5))
        capture("favorite")
    }

    func testBrokenStreamShowsError() {
        let card = app.buttons["channel-Broken"]
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        focus(card)
        remote.press(.select)
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 40))
        capture("error")
    }

    func testSearchFiltersChannels() {
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        // The Playlist button above the search bar can have focus first.
        for _ in 0..<8 where !search.hasFocus {
            remote.press(app.buttons["Playlist"].hasFocus ? .down : .up)
            usleep(500_000)
        }
        XCTAssertTrue(search.hasFocus, app.debugDescription)
        remote.press(.select)
        sleep(2)
        app.typeText("cirak")
        capture("search keyboard")
        remote.press(.menu)
        waitUntil("search filters", timeout: 15) {
            app.buttons["channel-Çırak Bölüm 1"].exists && !app.buttons["channel-Movie MP4"].exists
        }
        capture("search results")
    }
}
