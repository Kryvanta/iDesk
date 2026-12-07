# iDesk

[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)](#安装)
[![Release](https://img.shields.io/github/v/release/Kryvanta/iDesk?style=flat-square)](https://github.com/Kryvanta/iDesk/releases)
[![License](https://img.shields.io/badge/License-AGPL--3.0-8B5CF6?style=flat-square)](LICENSE)

**适用于 iPhone 和 iPad 的桌面模式。** 连接显示器、电视或笔记本电脑：大屏幕将显示包含可移动窗口、任务栏、桌面版网页和窗口化 iOS 应用的桌面环境，而 iPhone 则变成触控板和键盘。

[English](README.md) · [Tiếng Việt](README.vi.md) - 由 [Kryvanta](https://github.com/Kryvanta) 开发 - 另见：[Olyvexis](https://github.com/Kryvanta/Olyvexis), [Mirrovex](https://github.com/Kryvanta/Mirrovex), [Trilith](https://github.com/Kryvanta/Trilith)

> **实验性项目。** iDesk 使用私有 UIKit API，需通过侧载安装，未来的 iOS 版本可能会破坏其部分功能。

| 桌面浏览器 | 桌面设置 |
| --- | --- |
| ![带有浏览器窗口和小组件的 iDesk 桌面](docs/screenshots/desktop-browser.jpg) | ![iDesk 桌面设置窗口](docs/screenshots/desktop-settings.jpg) |

## 功能特性

- **窗口管理**：移动、调整大小、分屏贴靠布局（二分屏、三分屏、四分屏）、多工作区、保存的工作区布局、聚焦搜索（`⌘ + Space`）、`⌥ + Tab` 切换。
- **浏览器**：多标签页、桌面版网站、书签栏、支持自定义列表的广告拦截、阅读视图、网页翻译、深色网页。
- **通过 IPA 文件运行 iOS 应用**：在窗口中运行，支持同时打开多个应用。在 TikTok、Reels 和 Shorts 中双指滚动可逐条切换视频；双指捏合可缩放；窗口菜单提供*彻底退出应用*。
- **文件管理**：文件夹、搜索、ZIP 压缩、废纸篓、快速查看、文本编辑器、通过 SSH 与电脑或服务器传输文件的 **SFTP** 远程文件管理器（`idesk://sftp`），以及笔记本模式下的网页端拖放上传/下载。
- **终端**：内置 Alpine Linux 或支持已保存主机配置的 SSH 客户端。
- **桌面环境**：小组件、便笺、壁纸、剪贴板历史（`⌘ + Shift + V`）、与笔记本电脑双向同步剪贴板、屏幕截图和屏幕录制。
- **输入支持**：触控板手势、双指捏合缩放、支持任意输入法语言（包括中文输入法、Telex、VNI 等）、蓝牙键盘、鼠标和游戏手柄。
- **应用内更新**：*设置 > 帮助 > 更新* 会在更新后保留已安装的 iOS 应用。
- **发送报告**：发生崩溃后可打开已预填信息的新建 GitHub Issue 页面。

## 连接显示器

| 方式 | 所需条件 |
| --- | --- |
| 有线连接 | USB-C 转 HDMI 线缆，或 Apple 闪电转数字影音转换器 |
| 隔空播放 | Apple TV、支持隔空播放的电视或 Mac |
| 笔记本电脑 | 轻点**笔记本**，扫描二维码或在同 Wi-Fi 下的浏览器中打开地址（支持 Bonjour `iDesk._http._tcp`），支持硬件 H.264 60 fps 传输（WebCodecs / fMP4 MSE + JPEG 备用）、文件拖放和剪贴板同步 |

在笔记本模式下，将 iPhone 横屏放置即可直接将手机用作桌面屏幕。

## 使用方法

| 在 iPhone 上 | 功能 | 键盘快捷键 (`⌘`) | 功能 |
| --- | --- | --- | --- |
| 单指移动 | 移动指针 | `T` / `N` / `W` | 新建标签页 / 新建窗口 / 关闭 |
| 轻点 / 双指轻点 | 点击 / 右键点击 | `Shift + T` | 重新打开刚关闭的项目 |
| 双指拖动 | 滚动 | `L` / `R` | 地址栏 / 重新加载 |
| 双指捏合 | 缩放 | `F` | 在页面中查找 |
| 长按并拖动 | 移动或调整窗口大小 | `Space` | 聚焦搜索 |
| 三指上滑 / 下滑 / 轻点 | 最近应用 / 主屏幕 / 返回 | `/` | 查看所有快捷键 |

## 通过 IPA 文件运行 iOS 应用

1. **导入**：在 iPhone 上轻点**应用**并添加已解密的 `.ipa` 文件。
2. **导出并签名**：轻点**将新应用安装到 iDesk**，并使用 ESign、Feather 或 Scarlet 为导出的 IPA 签名。
3. **覆盖安装并重新打开**：将签名后的 IPA 覆盖安装到 iDesk 上并重新打开 iDesk；应用即会出现在应用菜单中。

iPhone 和桌面上的**应用**页面会显示当前步骤以及每个应用的就绪或等待状态。

iOS 仅允许运行已安装应用内部的代码，因此需要重新打包安装。无法直接加载 App Store 应用。推送通知、iCloud 和后台任务无法使用。运行在 iDesk 进程中的应用共享其内存。

| 情况 | 处理方法 |
| --- | --- |
| 应用保持**等待中**状态 | 轻点**将新应用安装到 iDesk**，为导出的 IPA 签名，覆盖安装到 iDesk 后重新打开。 |
| 提示 **Team ID 不同** | 将安装 iDesk 时所用的同一签名证书导入您的签名工具，然后重新签名。 |
| 导入失败 | 检查 `.ipa` 是否已解密且包含 `Payload/*.app`。替换失败时会保留原有副本。 |

**已知问题：** YouTube 可能会提示“无视频流”；Facebook 登录时可能会要求人机验证；部分修改版 IPA 可能导致 iOS 关闭 iDesk。在 iOS 18 及更高版本上，打开第二个 iOS 应用会使用独立进程以防止应用之间互相干扰，该应用可能无法读取保存在 iDesk 共享进程中的数据。在 iOS 17 上无法打开第二个 iOS 应用。

## 安装

需要 **iOS 17+**：iPhone XS / XR 或更新机型，或 iPad。

从 [Releases](https://github.com/Kryvanta/iDesk/releases) 下载 `iDesk-<版本>.ipa`，然后使用 ESign、Feather 或 Scarlet 签名并安装。

从源码构建（需要 Xcode 15+ 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)）：

```bash
brew install xcodegen
git clone https://github.com/Kryvanta/iDesk.git && cd iDesk
xcodegen
scripts/build-ipa.sh      # 输出至 build/iDesk.ipa
```

## 开发信息

| 路径 | 职责 |
| --- | --- |
| `iDesk/App/` | 应用生命周期与多场景协调 |
| `iDesk/Desktop/` | 窗口管理器、浏览器、文件、小组件与设置 |
| `iDesk/Controller/` | iPhone 触控板、键盘与应用管理界面 |
| `iDesk/Input/` | 指针、手势与外接键盘输入处理 |
| `iDesk/Guest/` | IPA 加载器与附加应用运行时宿主 |
| `iDesk/ISH/` | 内置 shell 运行时 |
| `GuestProcess/` | 用于多应用隔离的独立扩展进程 |

- `scripts/sim-ipa.sh App.ipa` 可转换 IPA 以便在模拟器中运行。
- 本地化：`iDesk/Localizable.xcstrings`。
- 发布：推送 `v*` 标签（例如 `v0.7.0`）即可触发 GitHub Actions 自动构建发布版本。

[AGPL-3.0](LICENSE) - Kryvanta - 请仅加载您有权使用的应用。iDesk 与 Apple 或任何应用开发者均无关联。
