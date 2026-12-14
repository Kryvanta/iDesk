# iDesk

[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)](#安装)
[![Release](https://img.shields.io/github/v/release/Kryvanta/iDesk?style=flat-square)](https://github.com/Kryvanta/iDesk/releases)
[![License](https://img.shields.io/badge/License-AGPL--3.0-8B5CF6?style=flat-square)](LICENSE)

**适用于 iPhone 和 iPad 的 Desktop mode.** 连接外接显示器, 电视或笔记本电脑即可使用多窗口 desktop, browser, 系统工具和 sideload IPA app, iPhone 同步作为 trackpad 和键盘.

[English](README.md) - [Tiếng Việt](README.vi.md) - [Kryvanta](https://github.com/Kryvanta)

> **实验性项目.** 基于 private UIKit API 且需要 sideload; 后续 iOS 更新可能会影响兼容性.

| Desktop browser | Desktop settings |
| --- | --- |
| ![iDesk desktop with browser window and widgets](docs/screenshots/desktop-browser.jpg) | ![iDesk desktop settings window](docs/screenshots/desktop-settings.jpg) |

## 概览

- 多窗口 desktop, 内置 workspaces, desktop browser, 带 Quick Look 的文件管理器以及 SSH terminal (支持 TOFU 主机密钥校验).
- 在独立窗口中运行 decrypted `.ipa` app (iOS 18+ 支持 process isolation).
- 支持 USB-C / Lightning HDMI, AirPlay 或 PIN 保护的 Laptop Mode (基于 Wi-Fi/USB 的 H.264 stream).

## IPA Apps

1. 在 iPhone 的 **Apps** 页面导入 decrypted `.ipa` 文件.
2. 点击 **Install new apps into iDesk**, 使用你的 signing certificate 签名导出的 IPA 并覆盖安装.

App Store 应用无法直接加载; 暂不支持 push notifications, iCloud 和 background tasks.

## 安装

需要 **iOS 17+**. 从 [Releases](https://github.com/Kryvanta/iDesk/releases) 下载 `iDesk-<version>.ipa`, 签名后安装.

从 source 构建 (Xcode 15+ 和 `xcodegen`):

```bash
brew install xcodegen
git clone https://github.com/Kryvanta/iDesk.git && cd iDesk
xcodegen && scripts/build-ipa.sh
```

[AGPL-3.0](LICENSE) - Kryvanta
