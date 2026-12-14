# iDesk

[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)](#install)
[![Release](https://img.shields.io/github/v/release/Kryvanta/iDesk?style=flat-square)](https://github.com/Kryvanta/iDesk/releases)
[![License](https://img.shields.io/badge/License-AGPL--3.0-8B5CF6?style=flat-square)](LICENSE)

**Desktop mode for iPhone and iPad.** Connect a monitor, TV, or laptop for a windowed desktop with browser, tools, and sideloaded IPA apps while your iPhone works as a trackpad and keyboard.

[Tiếng Việt](README.vi.md) - [简体中文](README.zh-CN.md) - [Kryvanta](https://github.com/Kryvanta)

> **Experimental.** Uses private UIKit APIs and requires sideloading; iOS updates may affect compatibility.

| Desktop browser | Desktop settings |
| --- | --- |
| ![iDesk desktop with browser window and widgets](docs/screenshots/desktop-browser.jpg) | ![iDesk desktop settings window](docs/screenshots/desktop-settings.jpg) |

## Highlights

- Windowed desktop with workspaces, desktop browser, file manager with Quick Look, and SSH terminal (with TOFU host-key verification).
- Run decrypted `.ipa` apps in movable windows (process isolation on iOS 18+).
- Output over USB-C / Lightning HDMI, AirPlay, or PIN-protected Laptop Mode (H.264 stream over Wi-Fi/USB).

## IPA Apps

1. Import decrypted `.ipa` files in **Apps** on iPhone.
2. Tap **Install new apps into iDesk**, sign the exported IPA with your certificate, and install it over iDesk.

App Store apps cannot be loaded directly; push notifications, iCloud, and background tasks are unsupported.

## Install

Requires **iOS 17+**. Download `iDesk-<version>.ipa` from [Releases](https://github.com/Kryvanta/iDesk/releases), sign, and install.

Build from source (Xcode 15+ and `xcodegen`):

```bash
brew install xcodegen
git clone https://github.com/Kryvanta/iDesk.git && cd iDesk
xcodegen && scripts/build-ipa.sh
```

[AGPL-3.0](LICENSE) - Kryvanta
