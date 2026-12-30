# evd-tools

Plugin Claude Code để chụp evidence (EVD) trên Windows: chụp cửa sổ hoặc kết quả DBeaver, tự cắt đúng bảng kết quả, khoanh đỏ ô cần chú ý.

## Yêu cầu

- Windows 10/11
- Node.js 18 trở lên (`node --version`)
- Claude Code

## Cài đặt

```bash
claude plugin marketplace add https://github.com/dntrieunguyen/evd-tools.git
```

```bash
claude plugin install screenshot@evd-tools
```

Mở session Claude Code mới để dùng.

## Cách dùng

Mở kết quả query trong DBeaver, rồi nhắn cho Claude:

> Chụp evd ABC-123 Q1 trên DBeaver, khoanh cột 3. Kỳ vọng 8 dòng, mỗi dòng 40.

Ảnh lưu ở `claude-screenshots` trong thư mục người dùng. Đổi chỗ lưu bằng biến môi trường `SCREENSHOT_DIR`.

| File | Nội dung |
|---|---|
| `<tên>.png` | Cả cửa sổ |
| `<tên>-crop.png` | Chỉ bảng kết quả |
| `<tên>-crop-marked.png` | Bảng kết quả có khoanh đỏ |

## Bảo mật

- Ảnh chụp được **gửi cho Claude**. Không chụp cửa sổ có mật khẩu hoặc dữ liệu khách hàng khi chưa được phép.
- MCP chỉ chụp và xử lý ảnh. Nó không click, không gõ phím, không chạy query.
- MCP gọi `capture.ps1` bằng PowerShell với `-ExecutionPolicy Bypass`. Đọc `src/server.js` và `src/capture.ps1` trước khi cài. Máy có chính sách chặt có thể chặn bước này.

## Giới hạn

- Tự tìm bảng chỉ hỗ trợ DBeaver giao diện sáng, màn hình 100%. Giao diện tối và màn hình 125-150% chưa được thử trên máy thật.
- Bảng phải cuộn về đầu. Cuộn ngang chưa được phát hiện, nên hãy cuộn về bên trái trước khi chụp.
- Không chụp được ứng dụng chạy bằng quyền administrator.

## Cập nhật

```bash
claude plugin marketplace update evd-tools
```

```bash
claude plugin update screenshot@evd-tools
```

## Phát triển

Sửa code trong `src`, không sửa trực tiếp trong `plugins/screenshot/server`.

```bash
cd src && npm install && npm run build && npm test
```

Khi phát hành, tăng `version` trong `plugins/screenshot/.claude-plugin/plugin.json`.
