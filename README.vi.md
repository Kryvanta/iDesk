# iDesk

[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)](#cài-đặt)
[![Release](https://img.shields.io/github/v/release/Kryvanta/iDesk?style=flat-square)](https://github.com/Kryvanta/iDesk/releases)
[![License](https://img.shields.io/badge/License-AGPL--3.0-8B5CF6?style=flat-square)](LICENSE)

**Desktop mode cho iPhone và iPad.** Kết nối màn hình ngoài, TV hoặc laptop để dùng desktop đa cửa sổ với browser, công cụ hệ thống và IPA app sideload; iPhone làm trackpad và bàn phím.

[English](README.md) - [简体中文](README.zh-CN.md) - [Kryvanta](https://github.com/Kryvanta)

> **Thử nghiệm.** Dùng private UIKit API và yêu cầu sideload; các bản iOS mới có thể ảnh hưởng độ tương thích.

| Desktop browser | Desktop settings |
| --- | --- |
| ![iDesk desktop with browser window and widgets](docs/screenshots/desktop-browser.jpg) | ![iDesk desktop settings window](docs/screenshots/desktop-settings.jpg) |

## Tổng quan

- Desktop đa cửa sổ với workspaces, desktop browser, trình quản lý tệp có Quick Look và SSH terminal (xác thực host key theo TOFU).
- Chạy decrypted `.ipa` app trong các cửa sổ độc lập (process isolation trên iOS 18+).
- Xuất hình qua USB-C / Lightning HDMI, AirPlay hoặc Laptop Mode có bảo vệ mã PIN (H.264 stream qua Wi-Fi/USB).

## Chạy IPA App

1. Import file decrypted `.ipa` trong mục **Apps** trên iPhone.
2. Chọn **Install new apps into iDesk**, sign file IPA xuất ra bằng certificate của bạn rồi cài đè lên iDesk.

App từ App Store không load trực tiếp được; push notifications, iCloud và background tasks chưa hỗ trợ.

## Cài đặt

Yêu cầu **iOS 17+**. Tải `iDesk-<version>.ipa` tại [Releases](https://github.com/Kryvanta/iDesk/releases), sign và cài lên thiết bị.

Build từ source (Xcode 15+ và `xcodegen`):

```bash
brew install xcodegen
git clone https://github.com/Kryvanta/iDesk.git && cd iDesk
xcodegen && scripts/build-ipa.sh
```

[AGPL-3.0](LICENSE) - Kryvanta
