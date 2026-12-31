import XCTest

/// Drives the app with the remote against streams served by tools/serve-test-media.sh.
final class PlaybackUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        // Launch arguments override UserDefaults, so this sets the saved playlist and speed.
        app.launchArguments = ["-playlistURL", "http://localhost:8000/list.m3u", "-preferredRate", "1", "-startupSection", "all"]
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

    func testSlidingOnTheMiddleFineTunes() {
        app.terminate()
        app.launchArguments += ["-simulateSlide", "YES"]
        app.launch()
        open("Movie MP4")
        remote.press(.select)
        waitUntil("pause", timeout: 5) { status.first == "Paused" }
        sleep(1)
        let start = seconds()
        remote.press(.playPause)
        // 0.4 of the pad right and 0.1 back, at 30 seconds per width.
        waitUntil("slide moves target", timeout: 5) { seconds() >= start + 4 }
        XCTAssertLessThan(seconds(), start + 14)
        XCTAssertEqual(status.first, "Paused")
        capture("fine tuning")
    }

    func testHoldingAnArrowWhilePausedGlides() {
        open("Movie MP4")
        remote.press(.select)
        waitUntil("pause", timeout: 5) { status.first == "Paused" }
        let start = seconds()
        remote.press(.right, forDuration: 2)
        waitUntil("handle glides", timeout: 5) { seconds() >= start + 50 }
        XCTAssertEqual(status.first, "Paused")
        capture("gliding")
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

    func testPreviousButtonOpensPrecedingVideo() {
        open("Movie MP4")
        openPrevious("Movie MKV")
    }

    func testPreviousButtonOpensPrecedingEpisode() {
        // The playlist lists episode 2 first, so this only works by episode number.
        open("Demo Show S01E02")
        openPrevious("Demo Show S01E01")
    }

    private func openPrevious(_ title: String) {
        remote.press(.down)
        let previous = app.buttons["previous-video"]
        XCTAssertTrue(previous.waitForExistence(timeout: 5), app.debugDescription)
        capture("previous button")
        XCTAssertTrue(previous.label.contains(title), previous.label)
        sleep(1)
        for _ in 0..<3 where !previous.hasFocus {
            remote.press(.left)
            usleep(500_000)
        }
        XCTAssertTrue(previous.hasFocus, app.debugDescription)
        remote.press(.select)
        waitUntil("previous video opens", timeout: 5) { app.staticTexts[title].exists && !previous.exists }
        waitUntil("previous video plays") { status.first == "Playing" && seconds() >= 1 }
    }

    func testMP4Plays() {
        open("Movie MP4")
        XCTAssertEqual(status[1], "Video")
    }

    func testLiveTransportStreamStaysAtNormalSpeed() {
        app.terminate()
        app.launchArguments = ["-playlistURL", "http://localhost:8000/list.m3u", "-preferredRate", "2", "-startupSection", "all"]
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

    private func relaunch(playlist: String, _ arguments: String...) {
        app.terminate()
        app.launchArguments = ["-playlistURL", "http://localhost:8000/\(playlist)"] + arguments
        app.launch()
    }

    private func select(_ chip: String) { select(app.buttons[chip].firstMatch) }

    private func select(_ button: XCUIElement) {
        moveFocus(to: button)
        remote.press(.select)
    }

    /// Moves focus step by step towards a button or text field, using on-screen positions.
    private func moveFocus(to button: XCUIElement) {
        XCTAssertTrue(button.waitForExistence(timeout: 30), app.debugDescription)
        for _ in 0..<15 where !isFocused(button) {
            let focused = focusedElement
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
        XCTAssertTrue(isFocused(button), app.debugDescription)
    }

    private var focusedElement: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    /// Compares positions, because focus can be reported on a view inside a button, as in a
    /// menu button, or around it, as in a menu row.
    private func isFocused(_ element: XCUIElement) -> Bool {
        let focused = focusedElement
        guard focused.exists else { return false }
        let from: CGRect = focused.frame
        let to: CGRect = element.frame
        return abs(from.midX - to.midX) < 10 && abs(from.midY - to.midY) < 10
    }

    /// Names of the cards on screen, in reading order.
    private func shownChannels() -> [String] {
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'channel-'"))
        var cards: [(name: String, frame: CGRect)] = []
        for element in query.allElementsBoundByIndex {
            let name = String(element.identifier.dropFirst("channel-".count))
            cards.append((name: name, frame: element.frame))
        }
        cards.sort { first, second in
            // Cards in a row share a centre but not a height.
            let distance: CGFloat = first.frame.midY - second.frame.midY
            if abs(distance) > 50 { return distance < 0 }
            return first.frame.minX < second.frame.minX
        }
        return cards.map { $0.name }
    }

    func testRecentlyAddedUsesProviderDates() {
        relaunch(playlist: "get.php?username=u&password=p&type=m3u_plus", "-startupSection", "all")
        select("group-Recently Added")
        // Newest first, with one card per show for its latest episode.
        waitUntil("newest first", timeout: 15) {
            shownChannels() == ["New Channel", "Dated Series S01 E02", "New Movie", "Old Movie"]
        }
        waitUntil("lengths appear", timeout: 20) {
            app.buttons["channel-Old Movie"].label.contains("2h30m")
                && app.buttons["channel-New Movie"].label.contains("40min")
                && app.buttons["channel-Dated Series S01 E02"].label.contains("52min")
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
        relaunch(playlist: "growing.m3u", "-startupSection", "all")
        XCTAssertTrue(app.buttons["channel-Third Movie"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["channel-Fresh Movie"].exists)
        sleep(2)
        relaunch(playlist: "growing.m3u", "-startupSection", "all")
        XCTAssertTrue(app.buttons["channel-Fresh Movie"].waitForExistence(timeout: 30))
        select("group-Recently Added")
        waitUntil("only the new entry", timeout: 15) { shownChannels() == ["Fresh Movie"] }
    }

    private var updateBar: XCUIElement {
        app.descendants(matching: .any)["update-progress"].firstMatch
    }

    func testOpensSavedListWhileUpdating() {
        relaunch(playlist: "slow/reopen.m3u", "-startupSection", "all")
        XCTAssertTrue(app.buttons["channel-Movie 01"].waitForExistence(timeout: 30))
        waitUntil("first load ends", timeout: 10) { !updateBar.exists }
        sleep(3)

        // Even without the saved playlist, which tvOS can delete, the list is there at once.
        relaunch(playlist: "slow/reopen.m3u", "-startupSection", "all", "-simulatePurgedCache", "YES")
        XCTAssertTrue(app.buttons["channel-Movie 01"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(updateBar.exists, app.debugDescription)
        XCTAssertFalse(app.buttons["channel-Added Later"].exists)
        XCTAssertLessThanOrEqual(updateBar.frame.maxY, app.textFields["search"].frame.minY)
        capture("updating")
        waitUntil("update arrives", timeout: 40) { app.buttons["channel-Added Later"].exists }
        waitUntil("bar goes away", timeout: 5) { !updateBar.exists }
        capture("updated")
    }

    func testFirstLoadShowsMainScreen() {
        relaunch(playlist: "slow/always.m3u", "-startupSection", "all")
        XCTAssertTrue(app.textFields["search"].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(updateBar.exists, app.debugDescription)
        XCTAssertFalse(app.staticTexts["No playlist loaded"].exists)
        capture("first load")
        XCTAssertTrue(app.buttons["channel-Movie 01"].waitForExistence(timeout: 40))
    }

    func testVideoOpenedBeforeListIsReadHasNext() {
        relaunch(playlist: "slow/early.m3u", "-startupSection", "all")
        XCTAssertTrue(app.buttons["channel-Movie 01"].waitForExistence(timeout: 30))
        sleep(3)
        relaunch(playlist: "slow/early.m3u", "-startupSection", "all", "-simulatePurgedCache", "YES")
        let card = app.buttons["channel-Movie 01"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        focus(card)
        remote.press(.select)
        waitUntil("plays") { status.first == "Playing" && seconds() >= 1 }
        // Stays in the player when the full list arrives.
        sleep(15)
        XCTAssertTrue(player.exists)
        remote.press(.down)
        let next = app.buttons["next-video"]
        XCTAssertTrue(next.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(next.label.contains("Movie 02"), next.label)
    }

    func testStartupSectionChosenInSettings() {
        // Without the launch argument, which would override the choice.
        relaunch(playlist: "list.m3u")
        XCTAssertTrue(app.buttons["channel-Movie MKV"].waitForExistence(timeout: 30))
        select("Settings")
        let picker = app.buttons.matching(NSPredicate(
            format: "identifier == 'startup-section' OR label CONTAINS 'When the app opens'"
        )).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 10), app.debugDescription)
        capture("settings")
        select(picker)
        let movies = app.buttons.matching(NSPredicate(
            format: "label == 'Movies' AND NOT (identifier BEGINSWITH 'group-')"
        )).firstMatch
        XCTAssertTrue(movies.waitForExistence(timeout: 5), app.debugDescription)
        capture("startup choices")
        select(movies)
        sleep(2)
        capture("startup chosen")

        relaunch(playlist: "list.m3u")
        waitUntil("opens on Movies", timeout: 30) { shownChannels() == ["Movie MKV", "Movie MP4"] }
        capture("opened on Movies")
    }

    func testMissingStartupSectionOpensAll() {
        relaunch(playlist: "list.m3u", "-startupSection", "group:Gone")
        waitUntil("opens on All", timeout: 30) { shownChannels().first == "Movie MKV" && shownChannels().count > 2 }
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
        let reason = app.staticTexts["failure-reason"]
        waitUntil("reason is found", timeout: 40) { reason.label.contains("HTTP 404") }
        capture("error")
        let details = app.buttons["failure-details"]
        moveFocus(to: details)
        remote.press(.select)
        XCTAssertTrue(app.buttons["failure-close"].waitForExistence(timeout: 5), app.debugDescription)
        capture("error details")
        remote.press(.menu)
        waitUntil("details close", timeout: 5) { details.exists }
    }

    func testSearchFiltersChannels() {
        let search = app.textFields["search"]
        moveFocus(to: search)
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
