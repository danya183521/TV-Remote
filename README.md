<p align="center"><img src="docs/images/icon.png" width="128" alt="TV Remote icon"></p>

# TV Remote for Mac

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-brightgreen.svg)](https://www.apple.com/macos/)
[![Swift 5.10](https://img.shields.io/badge/swift-5.10-orange.svg)](https://swift.org)

An Apple TV remote in the Mac menu bar that looks and works like the Apple TV Remote on iPhone. Click the icon, swipe on the touch area, press Space to pause. The Mac's own media keys can control the Apple TV too, and only the Apple TV.

TV Remote is a fork of [Itsytv](https://github.com/nickustinov/itsytv-macos) by Nick Ustinov. Discovery, pairing and every command come from Itsytv and its [itsytv-core](https://github.com/nickustinov/itsytv-core) library; TV Remote adds a new main screen and keyboard handling on top.

<p align="center"><img src="docs/images/remote.png" width="340" alt="The TV Remote window: Mute, the Apple TV's name and Power on top, a large touch area, Play/Pause, Back and TV, a volume control and a row of tools"></p>

## What it does

- **A remote under the menu bar icon.** It opens like a menu and closes when you click elsewhere. Pin it to keep it on top.
- **A real touch area.** Drag with the mouse or swipe with two fingers on the trackpad to move around; the movement streams to the Apple TV as a continuous touch. Click to select, click and hold for the highlighted item's options.
- **The buttons of Apple's remote.** Mute, Power, Play/Pause, Back (hold for the Home Screen) and TV (hold for Control Center). Skip back and forward 10 seconds appear while the app that is playing supports them.
- **Volume.** Minus and plus, repeating while held. Volume and Mute need a TV, soundbar or receiver that the Apple TV controls over HDMI-CEC.
- **Typing.** When a text field gets focus on the Apple TV, a field opens in the remote and the Mac's keyboard types into it, in any layout.
- **Apps.** The grid of apps installed on the Apple TV, in the order you choose.
- **Several Apple TVs.** Click the name at the top to switch.
- English and Russian.

Everything runs on your local network. There is no account, no server and no analytics. Pairing credentials are stored in the macOS Keychain.

## Requirements

- macOS 14 Sonoma or later. Liquid Glass needs macOS 26; earlier versions get a flat dark look.
- Apple silicon or Intel.
- An Apple TV HD or Apple TV 4K with tvOS 15 or later, on the same network as the Mac.

## Install

There is no prebuilt download yet: build the app from source, which takes a few minutes.

You need Xcode 16 or later. Nothing else: the Xcode project is in the repository, itsytv-core is in `Packages/`, and Xcode fetches the remaining Swift packages by itself.

```bash
git clone https://github.com/danya183521/TV-Remote.git
```

```bash
cd TV-Remote
```

```bash
scripts/build.sh
```

```bash
cp -R "dist/TV Remote.app" /Applications/
```

The build is signed to run on your Mac only. macOS ties Keychain access to the signature, so after every rebuild it asks for your login password before the app may read the saved pairing. To avoid that, sign with your own Apple Development certificate (free with an Apple ID, created in Xcode → Settings → Accounts):

```bash
SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" scripts/build.sh
```

## Pair your Apple TV

1. Open TV Remote and allow local network access when macOS asks.
2. Click the remote icon in the menu bar and choose your Apple TV.
3. Enter the four-digit PIN shown on the TV.

From then on a click on the icon opens the remote and connects.

## Keyboard

The keys go to the Apple TV only while the remote's window has the keyboard and the Apple TV is connected. Click anywhere else and they are the Mac's again.

| Key | Action |
|---|---|
| Arrow keys | Move around |
| Return | Select |
| Escape | Back, hold for the Home Screen |
| Delete | TV, hold for Control Center |
| Space | Play or pause |
| = and − | Volume up and down |
| ⇧⌘M | Mute |
| ⌘K | Type in a text field on the Apple TV |
| ⌘F | Search the apps |
| ⌘W | Close the remote |

Change any of them under the gear button → **Keyboard shortcuts…**

### Media keys

With **Mac media keys control Apple TV** on (the default), these keys go to the Apple TV, and nothing on the Mac plays, pauses or changes volume:

| Key | Action |
|---|---|
| ⏯ (F8) | Play or pause |
| ⏮ and ⏭ (F7 and F9) | Previous and next video or track |
| Mute, volume down and up (F10 to F12) | The volume of the TV or audio system |

macOS only lets an app hold a media key back with Accessibility access. Choose **Allow media keys…** under the gear button, then turn TV Remote on in System Settings → Privacy & Security → Accessibility. Without it the media keys stay with the Mac, and everything else works as before. TV Remote listens for them only while its window has the keyboard.

If you use F1, F2, etc. as standard function keys, a plain F8 stays an ordinary key; press Fn-F8 for the media function.

What ⏮ and ⏭ do is up to the app on the Apple TV: some skip to the next video, some ignore them.

## Build and test

Open `itsytv.xcodeproj` in Xcode, or use the command line:

```bash
xcodebuild -project itsytv.xcodeproj -scheme itsytv -destination 'platform=macOS' test
```

```bash
swift test --package-path Packages/itsytv-core
```

The project file is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). After adding or removing a file, run `xcodegen generate` and commit the result.

| Path | Contents |
|---|---|
| `itsytv/UI/RemoteScreenView.swift` | The main screen |
| `itsytv/UI/AppController.swift` | Menu bar item, window, keyboard and focus |
| `itsytv/Remote/` | Window placement and input routing, plain Swift with tests |
| `itsytv/Utilities/MediaKeyTap.swift` | The media key event tap |
| `Packages/itsytv-core/` | Discovery, pairing and the Apple TV protocols, from Itsytv |

To look at the layout without an Apple TV, run a Debug build with the environment variable `ITSYTV_PREVIEW_LAYOUT=1`.

## TV Remote and Itsytv

TV Remote has its own bundle identifier (`local.tvremote.app`), preferences and Keychain service. It runs next to Itsytv and never reads Itsytv's pairings, so pair your Apple TV once more in TV Remote. Itsytv's update feed is turned off in TV Remote.

Itsytv's Now Playing card is not on the main screen; its AppleScript commands, Shortcuts action and global hotkeys are still there. In AppleScript the app is called `TV Remote`.

## Known limits

- The Apple TV does not report its volume, so there is no level indicator.
- The Power button sends Itsytv's power command; what the Apple TV does with it depends on the tvOS version.
- Closing the remote ends the connection. Opening it connects again, which takes a moment.
- Some text in the welcome and keyboard shortcut windows still says Itsytv and is in English only.

## License

MIT. See [LICENSE](LICENSE). Itsytv and itsytv-core are © 2026 Nick Ustinov; the protocol implementation in itsytv-core is informed by [pyatv](https://github.com/postlund/pyatv).

TV Remote is not affiliated with Apple. Apple TV, tvOS and Liquid Glass are trademarks of Apple Inc.
