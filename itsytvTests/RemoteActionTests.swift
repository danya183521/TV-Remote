import XCTest

/// What every button sends. The first group is how the remote worked before the layouts.
final class RemoteActionTests: XCTestCase {
    func testTheButtonsOfClassicSendWhatTheyAlwaysDid() {
        XCTAssertEqual(RemoteCommand.back.action(held: false), .key(.back, held: false))
        XCTAssertEqual(RemoteCommand.back.action(held: true), .key(.home, held: false))
        XCTAssertEqual(RemoteCommand.home.action(held: false), .key(.home, held: false))
        XCTAssertEqual(RemoteCommand.home.action(held: true), .key(.home, held: true))
        XCTAssertEqual(RemoteCommand.playPause.action(held: false), .key(.playPause, held: false))
        XCTAssertEqual(RemoteCommand.playPause.action(held: true), .key(.playPause, held: true))
        XCTAssertEqual(RemoteCommand.power.action(held: false), .key(.power, held: false))
        XCTAssertEqual(RemoteCommand.power.action(held: true), .key(.power, held: true))
        XCTAssertEqual(RemoteCommand.mute.action(held: false), .mute)
        XCTAssertNil(RemoteCommand.mute.action(held: true))
        XCTAssertEqual(RemoteCommand.keyboard.action(held: false), .toggleKeyboard)
        XCTAssertEqual(RemoteCommand.apps.action(held: false), .toggleApps)
        XCTAssertEqual(RemoteCommand.pin.action(held: false), .togglePin)
    }

    func testMediaCommands() {
        XCTAssertEqual(RemoteCommand.nextTrack.action(held: false), .nextTrack)
        XCTAssertEqual(RemoteCommand.previousTrack.action(held: false), .previousTrack)
        XCTAssertEqual(RemoteCommand.skipBackward.action(held: false), .skip(-10))
        XCTAssertEqual(RemoteCommand.skipForward.action(held: false, skipSeconds: 30), .skip(30))
    }

    func testOnlyNavigationAndVolumeRepeat() {
        XCTAssertEqual(Set(RemoteCommand.allCases.filter(\.repeatsWhileHeld)), [.up, .down, .left, .right, .volumeUp, .volumeDown])
    }

    func testEveryButtonDoesSomething() {
        // Settings opens a menu instead.
        for command in RemoteCommand.allCases where command != .settings {
            XCTAssertNotNil(command.action(held: false), command.rawValue)
        }
    }

    func testClassicStillHasEveryControlOfTheFixedRemote() {
        XCTAssertEqual(Set(LayoutTemplate.classic.builtInLayout.items.map(\.kind)), [
            .deviceSelector, .touchpad, .volume, .button(.mute), .button(.power), .button(.playPause), .button(.back),
            .button(.home), .button(.keyboard), .button(.apps), .button(.pin), .button(.settings),
        ])
    }

    func testTheEditorNeverTakesTheMediaKeys() {
        var capture = InputCapture(remoteHasKeyboard: true, connected: true)
        XCTAssertTrue(capture.capturesMediaKeys)
        capture.editing = true
        XCTAssertFalse(capture.capturesMediaKeys)
        XCTAssertFalse(capture.capturesKeys)
    }
}
