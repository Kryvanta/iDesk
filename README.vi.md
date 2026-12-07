# iDesk

[![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)](#cài-đặt)
[![Release](https://img.shields.io/github/v/release/Kryvanta/iDesk?style=flat-square)](https://github.com/Kryvanta/iDesk/releases)
[![License](https://img.shields.io/badge/License-AGPL--3.0-8B5CF6?style=flat-square)](LICENSE)

**Chế độ máy tính cho iPhone và iPad.** Nối với màn hình, TV hoặc laptop: màn hình lớn có desktop với cửa sổ, thanh tác vụ, trang web bản máy tính và app iOS chạy trong cửa sổ. iPhone thành trackpad và bàn phím.

[English](README.md) · [简体中文](README.zh-CN.md) - Phát triển bởi [Kryvanta](https://github.com/Kryvanta) - Xem thêm: [Olyvexis](https://github.com/Kryvanta/Olyvexis), [Mirrovex](https://github.com/Kryvanta/Mirrovex), [Trilith](https://github.com/Kryvanta/Trilith)

> **Thử nghiệm.** iDesk dùng API riêng của UIKit, cài bằng cách sideload, và bản iOS sau có thể làm hỏng vài phần.

| Trình duyệt trên desktop | Cài đặt desktop |
| --- | --- |
| ![Giao diện desktop iDesk với cửa sổ trình duyệt và widget](docs/screenshots/desktop-browser.jpg) | ![Cửa sổ Cài đặt trên desktop iDesk](docs/screenshots/desktop-settings.jpg) |

## Tính năng

- **Cửa sổ**: kéo, đổi cỡ, ghép bố cục (nửa, một phần ba, một phần tư), màn hình ảo, lưu bố cục workspace, Spotlight (`⌘ + Space`), `⌥ + Tab`.
- **Trình duyệt**: tab, trang bản máy tính, thanh dấu trang, chặn quảng cáo với danh sách riêng, chế độ đọc, dịch, trang tối.
- **App iOS từ file IPA** chạy trong cửa sổ, nhiều app cùng lúc. Cuộn hai ngón chuyển từng video trên TikTok, Reels, Shorts; chụm để thu phóng; *Tắt hẳn app* trong menu cửa sổ.
- **Tệp**: thư mục, tìm kiếm, zip, thùng rác, xem nhanh, trình soạn văn bản, trình quản lý tệp từ xa **SFTP** (`idesk://sftp`) truyền tệp qua SSH với máy tính/server, cùng kéo thả tải lên/tải về qua Laptop Mode.
- **Terminal**: Alpine Linux tích hợp hoặc SSH client có lưu danh sách SSH host hay dùng.
- **Desktop**: widget, ghi chú dán, hình nền, lịch sử clipboard (`⌘ + Shift + V`), đồng bộ clipboard hai chiều với laptop, chụp và ghi màn hình.
- **Nhập liệu**: cử chỉ trackpad, chụm để phóng to, gõ mọi ngôn ngữ (Telex, VNI...), bàn phím Bluetooth, chuột, tay cầm.
- **Cập nhật trong app**: *Cài đặt > Trợ giúp > Cập nhật* vẫn giữ các app iOS.
- **Gửi báo cáo** khi lỗi sẽ mở sẵn một issue trên GitHub.

## Nối màn hình

| Cách | Cần gì |
| --- | --- |
| Cáp | Cáp USB-C sang HDMI, hoặc bộ chuyển Lightning sang HDMI của Apple |
| AirPlay | Apple TV, TV có AirPlay hoặc máy Mac |
| Laptop | Bấm **Laptop**, quét mã QR hoặc mở địa chỉ trong trình duyệt (cùng Wi-Fi / Bonjour `iDesk._http._tcp`) với truyền hình ảnh H.264 60 fps phần cứng (WebCodecs / fMP4 MSE + dự phòng JPEG), kéo thả tệp và đồng bộ clipboard |

Ở chế độ laptop, xoay ngang iPhone thì iPhone thành màn hình luôn.

## Sử dụng

| Trên iPhone | Làm gì | Bàn phím (`⌘`) | Làm gì |
| --- | --- | --- | --- |
| Một ngón | Di chuyển con trỏ | `T` / `N` / `W` | Tab mới / cửa sổ mới, đóng |
| Chạm / chạm hai ngón | Bấm / chuột phải | `Shift + T` | Mở lại thứ vừa đóng |
| Kéo hai ngón | Cuộn | `L` / `R` | Thanh địa chỉ / tải lại |
| Chụm | Phóng to, thu nhỏ | `F` | Tìm trong trang |
| Giữ rồi kéo | Kéo hoặc đổi cỡ cửa sổ | `Space` | Spotlight |
| Ba ngón vuốt lên / xuống / chạm | App gần đây / Desktop / Quay lại | `/` | Mọi phím tắt |

## App iOS từ file IPA

1. **Thêm file IPA**: bấm **App** trên iPhone và chọn file `.ipa` đã giải mã.
2. **Xuất và ký lại**: bấm **Cài app mới vào iDesk** rồi ký file IPA xuất ra bằng ESign, Feather hoặc Scarlet.
3. **Cài đè và mở lại**: cài đè gói đã ký lên iDesk rồi mở lại iDesk; các app sẽ hiện trong menu ứng dụng.

Màn **App** trên iPhone và desktop cho biết bước hiện tại và trạng thái sẵn sàng hoặc đang chờ của từng app.

iOS chỉ chạy code nằm trong app đã cài, nên phải cài lại. App từ App Store không hiện được. Thông báo đẩy, iCloud và chạy nền không có. Các app chạy trong tiến trình iDesk dùng chung bộ nhớ của nó.

| Tình huống | Cách xử lý |
| --- | --- |
| App báo **Đang chờ** | Bấm **Cài app mới vào iDesk**, ký gói IPA xuất ra, cài đè lên iDesk rồi mở lại. |
| Báo **khác Team ID** | Nhập đúng chứng chỉ đã dùng để cài iDesk vào công cụ ký rồi ký lại. |
| Thêm IPA thất bại | Kiểm tra file `.ipa` đã giải mã và có `Payload/*.app`. Bản đã cài trước đó vẫn được giữ nguyên nếu thay thế lỗi. |

**Lỗi đã biết:** YouTube có thể báo "Không có luồng"; Facebook có thể đòi captcha; vài IPA mod làm iOS đóng iDesk. Trên iOS 18 trở lên, app iOS thứ hai chạy trong tiến trình riêng để các app không ảnh hưởng lẫn nhau; app đó có thể không thấy dữ liệu đã lưu trong tiến trình chung của iDesk. Trên iOS 17 không thể mở app iOS thứ hai.

## Cài đặt

Cần **iOS 17+**: iPhone XS / XR trở lên, hoặc iPad.

Tải `iDesk-<phiên bản>.ipa` ở [Releases](https://github.com/Kryvanta/iDesk/releases), rồi ký và cài bằng ESign, Feather hoặc Scarlet.

Tự build từ mã nguồn (Xcode 15+ và [XcodeGen](https://github.com/yonaskolb/XcodeGen)):

```bash
brew install xcodegen
git clone https://github.com/Kryvanta/iDesk.git && cd iDesk
xcodegen
scripts/build-ipa.sh      # xuất ra build/iDesk.ipa
```

## Phát triển

| Thư mục | Vai trò |
| --- | --- |
| `iDesk/App/` | Vòng đời ứng dụng và điều phối đa scene |
| `iDesk/Desktop/` | Quản lý cửa sổ, trình duyệt, tệp, widget và cài đặt |
| `iDesk/Controller/` | Trackpad trên iPhone, bàn phím và trình quản lý app |
| `iDesk/Input/` | Con trỏ, cử chỉ và bàn phím rời |
| `iDesk/Guest/` | Bộ nạp IPA và môi trường chạy app |
| `iDesk/ISH/` | Shell tích hợp |
| `GuestProcess/` | Extension tiến trình riêng để tách app |

- `scripts/sim-ipa.sh App.ipa` chuyển IPA để chạy trên Simulator.
- Bản địa hóa: `iDesk/Localizable.xcstrings`.
- Phát hành: đẩy tag `v*` (ví dụ `v0.7.0`) để GitHub Actions tự build bản release.

[AGPL-3.0](LICENSE) - Kryvanta - Chỉ nạp app bạn có quyền dùng. iDesk không liên quan tới Apple hay nhà phát triển app nào.
