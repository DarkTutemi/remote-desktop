# Remote Desktop (RustDesk Fork)

<p align="center">
  <img src="res/logo-header.svg" alt="RustDesk - Remote Desktop"><br>
  <b>Giải pháp điều khiển máy tính từ xa mã nguồn mở viết bằng Rust & Flutter / Sciter</b>
</p>

> [!NOTE]
> Repository này được thiết lập và tùy chỉnh dựa trên mã nguồn mở [RustDesk](https://github.com/rustdesk/rustdesk), kèm hướng dẫn chi tiết cài đặt môi trường, biên dịch (build) trên Windows và sử dụng điều khiển từ xa qua máy tính / điện thoại Android.

---

## Mục lục

1. [Tính năng chính](#tính-năng-chính)
2. [Cấu trúc thư mục](#cấu-trúc-thư-mục)
3. [Yêu cầu & Cài đặt môi trường (Windows)](#yêu-cầu--cài-đặt-môi-trường-windows)
4. [Hướng dẫn Build chi tiết](#hướng-dẫn-build-chi-tiết)
   - [Cách 1: Build bản Sciter (Nhanh gọn, 1 file `.exe` độc lập)](#cách-1-build-bản-sciter-nhanh-gọn-1-file-exe-độc-lập)
   - [Cách 2: Build bản Flutter (Giao diện Desktop hiện đại)](#cách-2-build-bản-flutter-giao-diện-desktop-hiện-đại)
5. [Hướng dẫn sử dụng & Kết nối từ điện thoại Android](#hướng-dẫn-sử-dụng--kết-nối-từ-điện-thoại-android)
6. [Xử lý lỗi thường gặp](#xử-lý-lỗi-thường-gặp)
7. [Giấy phép](#giấy-phép)

---

## Tính năng chính

- **Hoạt động ngay không cần cấu hình phức tạp**: Kết nối P2P (TCP hole punching) hoặc qua Relay Server.
- **Toàn quyền kiểm soát dữ liệu**: Hỗ trợ dùng máy chủ mặc định hoặc tự triển khai `rustdesk-server` riêng.
- **Đa nền tảng**: Điều khiển giữa Windows, Linux, macOS, Android và iOS.
- **Truyền tải tệp tin, âm thanh, clipboard**: Hỗ trợ copy/paste, truyền file hai chiều, chuyển tiếp cổng (TCP tunneling).
- **Mã hóa đầu cuối**: Bảo mật kết nối bằng `libsodium`.

---

## Cấu trúc thư mục

| Thành phần | Mô tả |
|---|---|
| [`src/`](src) | Mã nguồn chính của ứng dụng Rust |
| [`src/server/`](src/server) | Xử lý dịch vụ âm thanh, clipboard, input, video và kết nối mạng |
| [`src/platform/`](src/platform) | Mã nguồn đặc thù theo từng hệ điều hành (Windows / Linux / macOS) |
| [`src/ui/`](src/ui) | Giao diện Sciter (HTML / CSS / TIScript) |
| [`src/client.rs`](src/client.rs) | Khởi tạo và quản lý phiên kết nối tới máy đích |
| [`src/rendezvous_mediator.rs`](src/rendezvous_mediator.rs) | Giao tiếp với `rustdesk-server` để định tuyến kết nối trực tiếp hoặc relay |
| [`flutter/`](flutter) | Giao diện Flutter cho Desktop và Mobile (bao gồm mã nguồn Android tại `flutter/android`) |
| [`libs/hbb_common`](libs/hbb_common) | Git submodule dùng chung với server: codec, config, TCP/UDP wrapper |
| [`libs/base`](libs/base) | Protobuf, xử lý file transfer, bàn phím và cấu hình phía client |
| [`libs/scrap`](libs/scrap) | Thu hình màn hình (screen capture) |
| [`libs/enigo`](libs/enigo) | Giả lập thao tác chuột và bàn phím đa nền tảng |
| [`libs/clipboard`](libs/clipboard) | Đồng bộ clipboard và copy/paste tệp tin |
| [`res/`](res) | Tài nguyên, icon, script đóng gói (`inline-sciter.py`, cấu hình vcpkg) |

---

## Yêu cầu & Cài đặt môi trường (Windows)

### 1. Clone mã nguồn (kèm submodule)

```powershell
git clone --recurse-submodules https://github.com/DarkTutemi/remote-desktop.git
cd remote-desktop
```

Nếu đã clone mà quên `--recurse-submodules`, chạy lệnh sau để kéo submodule:

```powershell
git submodule update --init --recursive
```

### 2. Cài đặt các công cụ bắt buộc

1. **Visual Studio 2022 Build Tools (C++)**:
   - Cài workload **Desktop development with C++** (`Microsoft.VisualStudio.Workload.VCTools`) và **ATL** (`Microsoft.VisualStudio.Component.VC.ATL`) kèm Windows SDK.
2. **Rust Toolchain (`rustup`)**:
   - Cài đặt qua `rustup-init.exe` với target `x86_64-pc-windows-msvc` (hỗ trợ `stable` hoặc `1.75.0`).
3. **LLVM / Clang (dành cho `rust-bindgen`)**:
   - Cài đặt LLVM 15.0.6 và thiết lập biến môi trường:
     ```powershell
     LIBCLANG_PATH=<đường_dẫn_LLVM>\bin
     LLVM_PATH=<đường_dẫn_LLVM>
     ```
4. **CMake, Ninja & NASM**:
   - Cài `CMake`, `Ninja`, `NASM` và thêm vào biến môi trường `PATH`.
5. **vcpkg & các thư viện codec C++**:
   - Clone và bootstrap `vcpkg` theo đúng commit baseline trong `vcpkg.json` (`9e593bb18ea69cc5095e012465dcd675a822ed0d`), đặt biến môi trường `VCPKG_ROOT=<đường_dẫn_vcpkg>`.
   - Cài đặt các thư viện tĩnh cần thiết:
     ```powershell
     vcpkg install libvpx:x64-windows-static libyuv:x64-windows-static opus:x64-windows-static aom:x64-windows-static
     ```
   - *(Tùy chọn)* Nếu muốn build với cờ `--hwcodec` (mã hóa phần cứng NVENC/QSV/AMF), cần cài thêm gói `ffmpeg` qua `vcpkg` theo `vcpkg.json`.

---

## Hướng dẫn Build chi tiết

### Cách 1: Build bản Sciter (Nhanh gọn, 1 file `.exe` độc lập)

1. **Tải `sciter.dll` (x64)** đặt vào thư mục `target\release\` (hoặc `target\debug\`):
   - Link tải: `https://raw.githubusercontent.com/c-smile/sciter-sdk/master/bin.win/x64/sciter.dll`
2. **Nhúng giao diện HTML/CSS/TIScript vào mã nguồn Rust**:
   > Quan trọng: Nếu bỏ qua bước này và thiếu `--features inline`, file `.exe` sẽ bị trắng màn hình khi chạy ngoài thư mục gốc.
   ```powershell
   python res/inline-sciter.py
   ```
3. **Biên dịch bản Release**:
   ```powershell
   cargo build --release --bin rustdesk --features inline
   ```
4. **Kết quả**:
   - File chạy nằm tại `target\release\rustdesk.exe` (cần đi kèm `sciter.dll` cùng thư mục).

---

### Cách 2: Build bản Flutter (Giao diện Desktop hiện đại)

1. **Bật Developer Mode trên Windows**:
   - Flutter Windows cần quyền tạo symlink cho plugin (`Settings -> System -> For developers -> Developer Mode: On`).
2. **Cài đặt Flutter SDK `3.24.5`**:
   - Chạy `flutter precache --windows`.
   - Tải và thay thế custom Flutter engine của RustDesk (`windows-x64-release.zip` từ `rustdesk/engine`) vào `flutter\bin\cache\artifacts\engine\windows-x64-release\`.
   - Áp dụng bản vá dropdown filter:
     ```powershell
     git -C <FLUTTER_ROOT> apply .github/patches/flutter_3.24.4_dropdown_menu_enableFilter.diff
     ```
3. **Sinh các tệp cầu nối FFI (`flutter_rust_bridge`)**:
   - Cài công cụ:
     ```powershell
     cargo install cargo-expand --version 1.0.95 --locked
     cargo install flutter_rust_bridge_codegen --version 1.80.1 --features "uuid" --locked
     ```
   - Chạy `flutter pub get` trong thư mục `flutter\`, sau đó sinh bridge:
     ```powershell
     flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart --c-output ./flutter/macos/Runner/bridge_generated.h --llvm-path <đường_dẫn_LLVM>
     ```
4. **Build đóng gói Windows**:
   ```powershell
   python build.py --portable --flutter --skip-portable-pack
   ```
   - Sản phẩm sau khi build nằm tại: `flutter\build\windows\x64\runner\Release\`.

---

## Hướng dẫn sử dụng & Kết nối từ điện thoại Android

### Trên máy tính Windows (Máy nhận điều khiển)
1. Mở `rustdesk.exe`.
2. Chờ biểu tượng trạng thái góc dưới chuyển sang màu xanh (**Ready**).
3. Ghi lại **ID** (dãy 9–10 chữ số) và **One-time password** (mật khẩu một lần) ở khung bên trái.
4. *(Khuyên dùng)* Nếu muốn điều khiển được các hộp thoại **UAC (Run as Administrator)** hoặc khi máy tính đang ở màn hình khóa, bấm nút **Install** màu hồng ở góc dưới bên trái để cài RustDesk thành dịch vụ hệ thống.

### Trên điện thoại Android (Máy điều khiển)
1. Cài ứng dụng **RustDesk** trên Google Play Store hoặc tải file `.apk` chính thức từ [RustDesk Releases](https://github.com/rustdesk/rustdesk/releases).
2. Mở ứng dụng trên điện thoại, nhập **ID** của máy tính vào ô **Enter remote ID** (viết liền không dấu cách) rồi bấm **Connect**.
3. Nhập **One-time password** hiển thị trên máy tính và bấm **OK** để bắt đầu điều khiển.

---

## Xử lý lỗi thường gặp

- **Cửa sổ ứng dụng bị trắng xóa khi mở `rustdesk.exe` (bản Sciter)**:
  - Nguyên nhân: Build thiếu `--features inline` và chưa chạy `python res/inline-sciter.py`, khiến chương trình tìm `src/ui/index.html` theo đường dẫn tương đối.
  - Khắc phục: Chạy `python res/inline-sciter.py` rồi build lại với `--features inline`.
- **Lỗi `Cannot open include file: 'libavcodec/avcodec.h'`**:
  - Nguyên nhân: Bật cờ `--hwcodec` khi `vcpkg` chưa cài gói `ffmpeg`.
  - Khắc phục: Bỏ cờ `--hwcodec` nếu chỉ dùng codec phần mềm (`libvpx`, `aom`, `opus`), hoặc cài thêm `ffmpeg` qua `vcpkg`.
- **Lỗi `Building with plugins requires symlink support` khi build Flutter**:
  - Khắc phục: Bật **Developer Mode** trong Windows Settings (`ms-settings:developers`).
- **Lỗi `ffigen` không tìm thấy `libclang.dll`**:
  - Khắc phục: Đảm bảo đã cài LLVM và truyền tham số `--llvm-path <đường_dẫn_LLVM>` khi chạy `flutter_rust_bridge_codegen`.

---

## Giấy phép

Dự án tuân theo giấy phép **AGPL-3.0** — xem chi tiết tại tệp [LICENCE](LICENCE).
