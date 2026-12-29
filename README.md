<p align="center"><img src="docs/images/icon.png" width="92" alt=""></p>

<h1 align="center">TV Remote for Mac</h1>

<p align="center">A free, open-source Apple TV remote in your macOS menu bar.<br>Swipe on your trackpad, type with your keyboard, and pause with your Mac’s media keys.</p>

<p align="center">
  <a href="https://github.com/danya183521/TV-Remote/releases/download/v1.1.0/TV-Remote-1.1.0.dmg"><img src="https://img.shields.io/badge/Download_for_Mac-DMG-007AFF?style=for-the-badge&logo=apple&logoColor=white" alt="Download TV Remote for Mac (DMG)"></a>
</p>

<p align="center">
  <a href="https://github.com/danya183521/TV-Remote/releases/latest"><img src="https://img.shields.io/github/v/release/danya183521/TV-Remote" alt="Latest release"></a>
  <a href="https://github.com/danya183521/TV-Remote/releases"><img src="https://img.shields.io/github/downloads/danya183521/TV-Remote/total" alt="Release asset downloads"></a>
  <a href="https://github.com/danya183521/TV-Remote/stargazers"><img src="https://img.shields.io/github/stars/danya183521/TV-Remote?style=flat" alt="GitHub stars"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
</p>

<p align="center">macOS 14+ · Apple silicon and Intel · English and Russian<br>
<a href="#install">Install &amp; first launch</a> · <a href="#customise-the-remote">Customise the remote</a> · <a href="#pair-your-apple-tv">Pair your Apple TV</a> · <a href="#keyboard">Keyboard shortcuts</a></p>

## Pause the TV while your Mac keeps playing

Enable media keys, then open the remote and connect to your Apple TV. Press Play/Pause to control the TV while music keeps playing on your Mac. Click back into another app and the keys return to your Mac, even if the remote stays pinned.

<p align="center"><img src="docs/images/remote.png" width="270" alt="The TV Remote window: Mute, the Apple TV's name and Power on top, a large touch area, Play/Pause, Back and TV, a volume control and a row of tools"></p>

## What it does

- **A remote under the menu bar icon.** It opens like a menu and closes when you click elsewhere. Pin it to keep it on top.
- **A real touch area.** Drag with the mouse or swipe with two fingers on the trackpad to move around; the movement streams to the Apple TV as a continuous touch. Click to select, click and hold for the highlighted item's options.
- **The buttons of Apple's remote.** Mute, Power, Play/Pause, Back (hold for the Home Screen) and TV (hold for Control Center). Skip back and forward 10 seconds appear while the app that is playing supports them.
- **Volume.** Minus and plus, repeating while held. Volume and Mute need a TV, soundbar or receiver that the Apple TV controls over HDMI-CEC.
- **Typing.** When a text field gets focus on the Apple TV, a field opens in the remote and the Mac's keyboard types into it, in any layout.
- **Apps.** The grid of apps installed on the Apple TV, in the order you choose.
- **Your own layout.** Choose Classic, Compact, Horizontal or Media, or build one: right-click the menu bar icon and choose **Customize Remote…**.
- **Several Apple TVs.** Click the name at the top to switch.
- **English and Russian**, following the language of macOS.

Everything runs on your local network. There is no account, no server and no analytics. Pairing credentials are stored in the macOS Keychain.

## Customise the remote

<p align="center"><img src="docs/images/editor.png" width="800" alt="The layout editor: the catalogue on the left, the remote in the middle, the properties of the selected button on the right"></p>

Four layouts come with the app – Classic, Compact, Horizontal and Media – and you can make any number of your own.

<p align="center"><img src="docs/images/layouts.png" width="800" alt="The four built-in layouts: Classic, Compact, Horizontal and Media with a Now Playing card"></p>

- Drag buttons, widgets and the apps of your Apple TV from the catalogue onto the remote. Drag them on the remote to move or swap them, and pull their handles to resize them. The remote shows the result before you let go; Escape cancels.
- Elements snap to the middle of the remote and to each other, with yellow guides. Hold ⌘ to place them freely. The inspector on the right sets exact sizes, alignment, shape and action.
- Pull the edges of the remote itself for any width and height; everything on it adapts. The plus buttons add a row or a column.
- The touch area, the Apple TV's name and Back always stay on the remote, but can be moved and resized.
- Create, duplicate, rename and delete layouts in the menu at the top. ⌘Z and ⇧⌘Z undo and redo, ⌘S saves, Cancel discards everything since the editor was opened.
- The editor sends nothing to the Apple TV. Switch between layouts from the menu bar icon's right-click menu.

Layouts are stored on this Mac, in the app's own folder.

## Requirements

- macOS 14 Sonoma or later. Liquid Glass needs macOS 26; earlier versions get a flat dark look.
- Apple silicon or Intel.
- An Apple TV HD or Apple TV 4K with tvOS 15 or later, on the same network as the Mac.

## Install

1. Download [TV-Remote-1.1.0.dmg](https://github.com/danya183521/TV-Remote/releases/download/v1.1.0/TV-Remote-1.1.0.dmg) and open it.
2. Drag TV Remote to the Applications folder.
3. Open TV Remote from Applications. The first time, macOS refuses to open it, because the app is not notarised by Apple (see below). Open System Settings → Privacy & Security, scroll down to the message about TV Remote and click **Open Anyway**. This is needed once.

<p align="center"><img src="docs/images/installer.png" width="640" alt="The installer window: drag TV Remote to Applications"></p>

To check the download, compare its SHA-256 with the one on the [release page](https://github.com/danya183521/TV-Remote/releases/latest):

```bash
shasum -a 256 ~/Downloads/TV-Remote-1.1.0.dmg
```

### Why macOS warns about it

Notarisation needs a paid Apple Developer Program membership, which this project does not have. The download is therefore signed without a certificate ("ad hoc"): it has not been checked by Apple, and macOS cannot tell who made it. Two things follow:

- Gatekeeper blocks the first launch until you choose **Open Anyway**.
- macOS ties Keychain access to the app's signature. After you replace the app with a newer version, it asks for your login password once before the new version may read the saved pairing.

If you would rather not trust a download, build the same app from the source below.

### Build from source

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

An app you build yourself opens without the Gatekeeper warning. To also avoid the Keychain question after each rebuild, sign with your own Apple Development certificate (free with an Apple ID, created in Xcode → Settings → Accounts):

```bash
SIGN_IDENTITY="Apple Development: you@example.com (TEAMID)" scripts/build.sh
```

### Uninstall

Quit TV Remote from the gear button and move it from Applications to the Trash. To remove the saved pairing too, delete the `local.tvremote.app.credentials` items in Keychain Access.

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

To pack the built app into the installer disk image (needs [dmgbuild](https://github.com/dmgbuild/dmgbuild), `pip install dmgbuild`):

```bash
scripts/make-dmg.sh
```

The project file is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). After adding or removing a file, run `xcodegen generate` and commit the result.

| Path | Contents |
|---|---|
| `itsytv/UI/RemoteScreenView.swift` | The main screen |
| `itsytv/UI/AppController.swift` | Menu bar item, window, keyboard and focus |
| `itsytv/UI/RemoteElements.swift` | The buttons and widgets a layout can hold |
| `itsytv/Layout/` | The grid, editing, storage and undo, plain Swift with tests |
| `itsytv/Editor/` | The layout editor |
| `itsytv/Remote/` | Window placement and input routing, plain Swift with tests |
| `itsytv/Utilities/MediaKeyTap.swift` | The media key event tap |
| `itsytv/Resources/Localizable.xcstrings` | The Russian translation |
| `scripts/` | Building the app and the disk image |
| `Packages/itsytv-core/` | Discovery, pairing and the Apple TV protocols, from Itsytv |

To look at the layout without an Apple TV, run a Debug build with the environment variable `ITSYTV_PREVIEW_LAYOUT=1`. Add `ITSYTV_PREVIEW_TEMPLATE=media` (or `compact`, `horizontal`), `ITSYTV_PREVIEW_SIZE=520x520`, `ITSYTV_PREVIEW_PLAYING=1` or `ITSYTV_PREVIEW_EDITOR=1` for other layouts, sizes, sample playback and the editor.

## TV Remote and Itsytv

TV Remote is a fork of [Itsytv](https://github.com/nickustinov/itsytv-macos) by Nick Ustinov. Discovery, pairing and every command come from Itsytv and its [itsytv-core](https://github.com/nickustinov/itsytv-core) library; TV Remote adds a new main screen and keyboard handling on top.

TV Remote has its own bundle identifier (`local.tvremote.app`), preferences and Keychain service. It runs next to Itsytv and never reads Itsytv's pairings, so pair your Apple TV once more in TV Remote. Itsytv's update feed is turned off in TV Remote.

Itsytv's Now Playing card is a widget of the Media layout, and can be added to any other; its AppleScript commands, Shortcuts action and global hotkeys are still there. In AppleScript the app is called `TV Remote`.

## Known limits

- The Apple TV does not report its volume, so there is no level indicator.
- The Power button sends Itsytv's power command; what the Apple TV does with it depends on the tvOS version.
- Closing the remote ends the connection. Opening it connects again, which takes a moment.
- The download is not notarised by Apple; see [Why macOS warns about it](#why-macos-warns-about-it).
- There are no automatic updates. New versions appear on the [releases page](https://github.com/danya183521/TV-Remote/releases).

## License

MIT. See [LICENSE](LICENSE). Itsytv and itsytv-core are © 2026 Nick Ustinov; the protocol implementation in itsytv-core is informed by [pyatv](https://github.com/postlund/pyatv).

TV Remote is not affiliated with Apple. Apple TV, tvOS and Liquid Glass are trademarks of Apple Inc.
