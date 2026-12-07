# iDesk

[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)](#install)
[![Release](https://img.shields.io/github/v/release/Kryvanta/iDesk?style=flat-square)](https://github.com/Kryvanta/iDesk/releases)
[![License](https://img.shields.io/badge/License-AGPL--3.0-8B5CF6?style=flat-square)](LICENSE)

**Desktop mode for iPhone and iPad.** Connect a monitor, a TV or a laptop: the big screen gets a desktop with movable windows, a taskbar, desktop websites and iOS apps in windows. The iPhone becomes the trackpad and keyboard.

[Tiếng Việt](README.vi.md) · [简体中文](README.zh-CN.md) - Developed by [Kryvanta](https://github.com/Kryvanta) - See also: [Olyvexis](https://github.com/Kryvanta/Olyvexis), [Mirrovex](https://github.com/Kryvanta/Mirrovex), [Trilith](https://github.com/Kryvanta/Trilith)

> **Experimental.** iDesk uses private UIKit APIs, is meant to be sideloaded, and a future iOS release may break parts of it.

| Desktop browser | Desktop settings |
| --- | --- |
| ![iDesk desktop with browser window and widgets](docs/screenshots/desktop-browser.jpg) | ![iDesk desktop settings window](docs/screenshots/desktop-settings.jpg) |

## Features

- **Windows**: move, resize, snap layouts (halves, thirds, quarters), workspaces, saved workspace layouts, Spotlight (`⌘ + Space`), `⌥ + Tab`.
- **Browser**: tabs, desktop sites, bookmarks bar, ad blocking with your own lists, reader view, translate, dark pages.
- **iOS apps from IPA files** in windows, several at once. Two-finger scroll flicks TikTok, Reels and Shorts one video at a time; pinch zooms; *Quit app completely* in the window menu.
- **Files**: folders, search, zip, Trash, Quick Look, a text editor, **SFTP** remote file manager (`idesk://sftp`) for transferring files with computers/servers over SSH, plus drag-and-drop web upload/download in Laptop Mode.
- **Terminal**: embedded Alpine Linux or SSH client with saved SSH host presets.
- **Desktop**: widgets, sticky notes, wallpapers, clipboard history (`⌘ + Shift + V`), two-way laptop clipboard sync, screenshots and screen recording.
- **Input**: trackpad gestures, pinch to zoom, any keyboard language (Telex, VNI, etc.), Bluetooth keyboard, mouse, game controller.
- **Updates in the app**: *Settings > Help > Update* keeps your installed iOS apps intact.
- **Send report** after a crash opens a pre-filled GitHub issue.

## Connect a display

| How | You need |
| --- | --- |
| Cable | USB-C to HDMI cable, or Apple's Lightning to HDMI adapter |
| AirPlay | Apple TV, an AirPlay TV or a Mac |
| Laptop | Tap **Laptop**, scan the QR code or open the address in a browser (same Wi-Fi / Bonjour `iDesk._http._tcp`) with hardware H.264 60 fps streaming (WebCodecs / fMP4 MSE + JPEG fallback), file drop & clipboard sync |

In laptop mode, turn the iPhone sideways and it becomes the screen itself.

## Using iDesk

| On the iPhone | Does | Keyboard (`⌘`) | Does |
| --- | --- | --- | --- |
| One finger | Move the pointer | `T` / `N` / `W` | New tab / window, close |
| Tap / two-finger tap | Click / right-click | `Shift + T` | Reopen what you closed |
| Two-finger drag | Scroll | `L` / `R` | Address bar / reload |
| Pinch | Zoom | `F` | Find in page |
| Hold, then drag | Move or resize a window | `Space` | Spotlight |
| Three fingers up / down / tap | Recent apps / Home / Back | `/` | Every shortcut |

## iOS apps from IPA files

1. **Import**: tap **Apps** on the iPhone and add decrypted `.ipa` files.
2. **Export and sign**: tap **Install new apps into iDesk** and sign the exported IPA with ESign, Feather, or Scarlet.
3. **Reinstall and reopen**: install the signed IPA over iDesk and reopen iDesk; the apps appear in the app menu.

The **Apps** screens on the iPhone and desktop show the current step and each app's ready or waiting status.

iOS only runs code inside an installed app, hence the reinstall. App Store apps cannot be loaded directly. Push notifications, iCloud and background tasks do not work. Apps running inside iDesk's process share its memory.

| Symptom | What to do |
| --- | --- |
| App stays **Waiting** | Tap **Install new apps into iDesk**, sign the exported IPA, install over iDesk, then reopen. |
| **Different Team ID** warning | Import the same signing certificate used to install iDesk into your signer, then re-sign. |
| Import fails | Verify the `.ipa` is decrypted and contains `Payload/*.app`. A failed replacement keeps the previous copy intact. |

**Known issues:** YouTube may say "No stream"; Facebook may ask for a captcha; some modded IPAs make iOS close iDesk. On iOS 18+, opening a second iOS app uses a separate process to keep guest apps from interfering with each other; that app may not see data saved in iDesk's shared process. On iOS 17, opening a second iOS app is unavailable.

## Install

Needs **iOS 17+**: iPhone XS / XR or newer, or an iPad.

Download `iDesk-<version>.ipa` from [Releases](https://github.com/Kryvanta/iDesk/releases), then sign and install it with ESign, Feather or Scarlet.

To build from source (Xcode 15+ and [XcodeGen](https://github.com/yonaskolb/XcodeGen)):

```bash
brew install xcodegen
git clone https://github.com/Kryvanta/iDesk.git && cd iDesk
xcodegen
scripts/build-ipa.sh      # writes build/iDesk.ipa
```

## Development

| Path | Role |
| --- | --- |
| `iDesk/App/` | App lifecycle and multi-scene coordination |
| `iDesk/Desktop/` | Window manager, browser, files, widgets and settings |
| `iDesk/Controller/` | iPhone trackpad, keyboard and app manager UI |
| `iDesk/Input/` | Pointer, gestures and hardware keyboard handling |
| `iDesk/Guest/` | IPA loader and guest app runtime host |
| `iDesk/ISH/` | Embedded shell runtime |
| `GuestProcess/` | Separate extension process for multi-app isolation |

- `scripts/sim-ipa.sh App.ipa` adapts an IPA to run in the Simulator.
- Localization: `iDesk/Localizable.xcstrings`.
- Releases: push a `v*` tag (for example `v0.7.0`) to trigger the GitHub Actions release build.

[AGPL-3.0](LICENSE) - Kryvanta - Only load apps you have the right to use. iDesk is not affiliated with Apple or any app developer.
