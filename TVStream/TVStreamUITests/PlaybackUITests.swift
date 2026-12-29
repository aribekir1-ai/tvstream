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
        for _ in 0..<6 where !anyCardFocused() { remote.press(.down); usleep(400_000) }
        for _ in 0..<6 where !card.hasFocus { remote.press(.left); usleep(300_000) }
        for _ in 0..<6 where !card.hasFocus { remote.press(.right); usleep(300_000) }
        XCTAssertTrue(card.hasFocus, app.debugDescription)
        remote.press(.select)
        waitUntil("\(channel) plays") { status.first == "Playing" && seconds() >= 1 }
        sleep(1)
        capture("\(channel) playing")
    }

    private func anyCardFocused() -> Bool {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'channel-' AND hasFocus == true")).count > 0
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
        for _ in 0..<8 where !twice.hasFocus { remote.press(.right); usleep(300_000) }
        XCTAssertTrue(twice.hasFocus)
        remote.press(.select)
        capture("options")
        remote.press(.menu)
        waitUntil("options close", timeout: 5) { !twice.exists }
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
        XCTAssertTrue(app.buttons["channel-Movie MKV"].waitForExistence(timeout: 5))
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

    func testBrokenStreamShowsError() {
        let card = app.buttons["channel-Broken"]
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        for _ in 0..<6 where !anyCardFocused() { remote.press(.down); usleep(400_000) }
        for _ in 0..<6 where !card.hasFocus { remote.press(.right); usleep(300_000) }
        remote.press(.select)
        XCTAssertTrue(app.buttons["Try again"].waitForExistence(timeout: 40))
        capture("error")
    }

    func testSearchFiltersChannels() {
        let search = app.textFields["search"]
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        for _ in 0..<6 where !search.hasFocus { remote.press(.up); usleep(300_000) }
        for _ in 0..<4 where !search.hasFocus { remote.press(.left); usleep(300_000) }
        XCTAssertTrue(search.hasFocus, app.debugDescription)
        remote.press(.select)
        sleep(2)
        app.typeText("mkv")
        capture("search keyboard")
        remote.press(.menu)
        waitUntil("search filters", timeout: 15) {
            app.buttons["channel-Movie MKV"].exists && !app.buttons["channel-Movie MP4"].exists
        }
        capture("search results")
    }
}
