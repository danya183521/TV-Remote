import XCTest

final class MediaKeysTests: XCTestCase {
    /// `data1` as macOS builds it: key type in the high word, then state (0xA down, 0xB up) and the repeat bit.
    private func data1(_ keyType: Int, down: Bool, isRepeat: Bool = false) -> Int {
        (keyType << 16) | ((down ? 0xA : 0xB) << 8) | (isRepeat ? 1 : 0)
    }

    // MARK: Decoding

    func testItDecodesAMediaKeyPress() {
        let event = MediaKeyEvent(subtype: 8, data1: data1(16, down: true))
        XCTAssertEqual(event, MediaKeyEvent(keyType: 16, isDown: true))
        XCTAssertEqual(event?.action, .playPause)
    }

    func testItDecodesReleaseAndRepeat() {
        XCTAssertEqual(MediaKeyEvent(subtype: 8, data1: data1(0, down: false))?.isDown, false)
        XCTAssertEqual(MediaKeyEvent(subtype: 8, data1: data1(0, down: true, isRepeat: true))?.isRepeat, true)
    }

    func testOtherSystemEventsAreNotMediaKeys() {
        XCTAssertNil(MediaKeyEvent(subtype: 7, data1: data1(16, down: true)))
        XCTAssertNil(MediaKeyEvent(subtype: 8, data1: 16 << 16))
    }

    func testEveryKeyOfTheTableHasItsAction() {
        let table: [(Int, MediaKeyAction)] = [
            (0, .volumeUp), (1, .volumeDown), (7, .mute), (16, .playPause),
            (17, .nextTrack), (19, .nextTrack), (18, .previousTrack), (20, .previousTrack),
        ]
        for (keyType, action) in table {
            XCTAssertEqual(MediaKeyEvent(keyType: keyType, isDown: true).action, action, "key \(keyType)")
        }
        // Brightness, keyboard light, eject: never the remote's.
        for keyType in [2, 3, 14, 21, 22] {
            XCTAssertNil(MediaKeyEvent(keyType: keyType, isDown: true).action, "key \(keyType)")
        }
    }

    // MARK: Routing

    func testWhileCapturingAPressGoesToTheAppleTVOnly() {
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 16, isDown: true), capturing: true), .send(.playPause))
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 7, isDown: true), capturing: true), .send(.mute))
    }

    func testTheKeyUpIsHeldBackFromTheMacToo() {
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 16, isDown: false), capturing: true), .swallow)
    }

    func testWithoutCaptureTheMacKeepsItsKeys() {
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 16, isDown: true), capturing: false), .passThrough)
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 0, isDown: true), capturing: false), .passThrough)
    }

    func testKeysThatAreNotTheRemotesPassThrough() {
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 2, isDown: true), capturing: true), .passThrough)
        XCTAssertEqual(MediaKeyRouting.decide(nil, capturing: true), .passThrough)
    }

    func testAHeldVolumeKeyRepeatsButAHeldSkipIsOneSkip() {
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 0, isDown: true, isRepeat: true), capturing: true), .send(.volumeUp))
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 1, isDown: true, isRepeat: true), capturing: true), .send(.volumeDown))
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 17, isDown: true, isRepeat: true), capturing: true), .swallow)
        XCTAssertEqual(MediaKeyRouting.decide(MediaKeyEvent(keyType: 16, isDown: true, isRepeat: true), capturing: true), .swallow)
    }

    // MARK: Focus

    func testCaptureNeedsTheKeyboardAndAConnection() {
        var capture = InputCapture()
        XCTAssertFalse(capture.capturesKeys)
        capture.remoteHasKeyboard = true
        XCTAssertFalse(capture.capturesKeys, "not connected yet")
        capture.connected = true
        XCTAssertTrue(capture.capturesKeys)
        XCTAssertTrue(capture.capturesMediaKeys)
    }

    func testLosingFocusHandsTheKeysBack() {
        var capture = InputCapture(remoteHasKeyboard: true, connected: true)
        capture.remoteHasKeyboard = false
        XCTAssertFalse(capture.capturesKeys)
        XCTAssertFalse(capture.capturesMediaKeys)
    }

    func testALostConnectionHandsTheKeysBack() {
        var capture = InputCapture(remoteHasKeyboard: true, connected: true)
        capture.connected = false
        XCTAssertFalse(capture.capturesMediaKeys)
    }

    func testSleepHandsTheKeysBackUntilWake() {
        var capture = InputCapture(remoteHasKeyboard: true, connected: true)
        capture.asleep = true
        XCTAssertFalse(capture.capturesKeys)
        capture.asleep = false
        XCTAssertTrue(capture.capturesKeys)
    }

    func testTurningMediaKeysOffKeepsTheOrdinaryKeys() {
        let capture = InputCapture(remoteHasKeyboard: true, connected: true, mediaKeysEnabled: false)
        XCTAssertTrue(capture.capturesKeys)
        XCTAssertFalse(capture.capturesMediaKeys)
    }

    func testReopeningStartsFromACleanState() {
        var capture = InputCapture(remoteHasKeyboard: true, connected: true)
        capture = InputCapture()
        XCTAssertFalse(capture.capturesMediaKeys)
        capture.remoteHasKeyboard = true
        capture.connected = true
        XCTAssertTrue(capture.capturesMediaKeys)
    }
}
