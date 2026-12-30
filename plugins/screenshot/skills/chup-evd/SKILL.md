---
name: chup-evd
description: Chụp evidence (EVD, bằng chứng test) trên Windows bằng MCP screenshot - chụp kết quả query trong DBeaver hoặc cửa sổ ứng dụng, cắt gọn, khoanh đỏ ô cần chú ý và đối chiếu với kết quả kỳ vọng. Dùng khi người dùng nói "chụp evd", "chụp evidence", "chụp kết quả DBeaver", "khoanh đỏ", "tô đỏ ô", "capture evidence".
---

# Chụp EVD

Dùng các tool `list_windows`, `screenshot_window`, `crop_screenshot`, `highlight_screenshot` của MCP `screenshot`.

## Kết quả query trong DBeaver

1. Xác nhận kết quả đang hiện đúng là của query cần chụp. MCP chỉ chụp, không chạy query. Không tự chạy câu lệnh nào ngoài `SELECT`.
2. Gọi `screenshot_window` với `query: "dbeaver"`, `result_only: true` và `file_name` theo quy tắc bên dưới.
   - Đã biết ô cần khoanh: truyền `boxes` ngay trong lần gọi này.
   - Chưa biết: xem ảnh trước, rồi gọi `highlight_screenshot` với file `-crop`.
   - Cần thời gian chạy: thêm `with_status: true`.
3. Khoanh bằng `row` và `column`, không dùng tọa độ pixel cho bảng DBeaver.
4. Kiểm tra ảnh cuối trước khi báo:
   - Số dòng MCP báo có khớp kỳ vọng không.
   - Giá trị trong ô được khoanh có đúng kỳ vọng không.
   - Có dòng hoặc cột nào bị cắt không.
5. Kết quả sai kỳ vọng vẫn chụp, và nói rõ là NG. Không sửa dữ liệu hay query để ra kết quả đẹp.

## Cửa sổ khác (terminal, ứng dụng)

Gọi `screenshot_window` với tên ứng dụng hoặc tiêu đề cửa sổ. Chỉ cắt khi cần, rồi khoanh bằng `x`, `y`, `width`, `height`.

## Quy tắc

- Chữ thêm vào ảnh luôn là tiếng Anh, ngắn gọn, ví dụ `Expected: 40`, `OK`, `NG`.
- Chữ thêm vào không được che dữ liệu.
- Tên file: `<ticket>_<query>`, ví dụ `ABC-123_Q1`. Không có ticket thì hỏi người dùng.
- Ảnh chụp được gửi cho Claude. Nếu cửa sổ có mật khẩu hoặc dữ liệu cá nhân của khách hàng thì dừng lại và hỏi trước khi chụp.

## Khi gặp lỗi

| Lỗi | Cách xử lý |
|---|---|
| `The grid is scrolled` | Nhờ người dùng cuộn về đầu bảng rồi chụp lại |
| `No DBeaver result grid found` | Kiểm tra bảng kết quả có đang hiện không. Giao diện tối chưa được hỗ trợ: cắt bằng tọa độ |
| Cột cuối bị cắt | Nhờ người dùng thu hẹp cột, hoặc chỉ `SELECT` cột cần thiết |

## Báo kết quả

Nêu đường dẫn ảnh cuối, số dòng thực tế so với kỳ vọng, và kết luận OK hay NG.
