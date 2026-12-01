# Hũ Tiết Kiệm 1.9.0+10

Đối chiếu bản phân tích FR01–FR09, bản Word báo cáo lần 2 trong thư mục nộp bài, bản PDF yêu cầu báo cáo lần 2 và thang điểm chung IS26A. Đối chiếu Figma gồm tám wireframe chính, năm khung lưu trữ và luồng Laptop với bốn màn cùng hộp xác nhận.

| Nội dung đối chiếu | Vị trí và hành vi trên app |
| --- | --- |
| FR01 và FR03 · Ví, góp và rút | Biểu mẫu hiển thị ngày ghi sổ của thiết bị và số dư dự kiến. Chi tiết hũ có số góp nhanh 40.000, 100.000 và 200.000 đ khi số dư cho phép. Ngày do hệ thống ghi theo BR08 của bản phân tích. |
| FR02 · Tạo và sửa hũ | Sau khi nhập mục tiêu, ngày hạn và khoản góp ban đầu, biểu mẫu tạo hũ hiển thị gợi ý theo ngày. Chi tiết hũ hiển thị ba giao dịch gần đây và mở được sổ của hũ. |
| FR04 và FR05 · Bút toán đảo, lưu trữ | Sổ giữ giao dịch gốc và bút toán đảo. Danh sách hũ lưu trữ có số hũ và tổng số dư. Chi tiết xem được lịch sử, lý do, ngày lưu trữ và có bước xác nhận khôi phục. |
| FR06 và FR09 · Luồng Laptop | Giữ hạn và Giữ mức góp có bản xem trước, cùng phương án AI hoặc gợi ý trên máy. Sau khi lưu, app xác nhận ngày hạn và mức góp đã áp dụng. |
| FR07 · Lịch sử và thống kê | Tổng quan hiển thị tiết kiệm ròng của tháng. Thống kê nạp/chi theo kỳ mở đúng giao dịch đã lọc. Thanh ngân sách mở các khoản chi theo danh mục và tháng. Bút toán đảo điều chỉnh số chi theo ngày ghi bút toán. |
| FR08 · Nhắc góp | Lịch nhắc Android mở biểu mẫu góp để xác nhận. Quy tắc tự góp mới được bật riêng và xử lý khi mở hoặc quay lại app đúng ngày. |
| Rubric 3.1.2 · Danh mục và cấu hình | Có thêm, đọc, đổi tên và xóa danh mục chưa được dùng. Danh mục đã có giao dịch tiếp tục liên kết với lịch sử. Có thể bỏ hạn mức tháng mà vẫn giữ danh mục. |
| Rubric 3.1.3 và 3.2.2 · Nghiệp vụ và phiên | Nạp, chi, góp/rút, chỉnh ghi chú, tìm và lọc, hủy bằng bút toán đảo, lưu trữ hũ. Phiên mã hóa bằng khóa Android Keystore và lưu bằng AtomicFile. Rubric nêu SharedPreferences cho phần trình bày về phiên. |

[Wireframe chính](https://www.figma.com/design/UpZh8K9OpbAmUNPhFxabHD/Hu-Thong-Minh?node-id=21-2) · [Lưu trữ hũ](https://www.figma.com/design/UpZh8K9OpbAmUNPhFxabHD/Hu-Thong-Minh?node-id=146-236) · [Prototype Laptop](https://www.figma.com/proto/UpZh8K9OpbAmUNPhFxabHD/H%C5%A9-Th%C3%B4ng-Minh---Nh%C3%B3m-3?node-id=186-98&page-id=21%3A2&starting-point-node-id=186%3A98)

## Demo từng phần

1. Mở **Tổng quan → Thử sổ mẫu**. Ví có 1.650.000 đ, hũ Laptop có 4.000.000 đ và hũ Dự phòng có 1.000.000 đ. Mở **Ngân sách → Học tập** để xem đã chi 350.000 đ trên hạn mức 500.000 đ. Chạm thanh tiến độ để mở giao dịch mua sách. Nút **Thoát sổ mẫu** đưa về sổ ban đầu.
2. Vào **Quy tắc tiết kiệm → Chia tiền khi nạp** và đặt 30% vào Laptop, 20% vào Dự phòng. Khi nạp 2.000.000 đ, bật áp dụng và xem trước 600.000 đ vào Laptop, 400.000 đ vào Dự phòng, 1.000.000 đ ở ví. Bước ghi nạp và các bút toán góp dùng cùng transaction SQLite. Đích lưu trữ cần được khôi phục hoặc gỡ khỏi quy tắc trước khi áp dụng lại.
3. Đặt **Làm tròn khoản chi** đến 10.000 đ và chọn hũ đích. Khoản chi 37.000 đ khi bật làm tròn sẽ xem trước thêm 3.000 đ vào hũ. Đặt **Góp định kỳ** theo thứ trong tuần hoặc ngày tháng. Chọn ngày 31 sẽ dùng ngày cuối tháng khi tháng ngắn hơn. Mỗi hũ được ghi tối đa một kỳ mỗi ngày. Tự góp xử lý kỳ hôm nay khi mở app, bỏ qua các kỳ đã lỡ và giới hạn khoản góp ở số tiền còn thiếu. Tài khoản đăng nhập cần bật và hoàn thành đồng bộ để tự góp. Xác nhận thủ công dùng SQLite.
4. Bật máy chủ tài khoản rồi đăng nhập bằng hai tài khoản thử. Chủ hũ vào **Hũ nhóm → Tạo hũ nhóm** và chia sẻ mã mời. Thành viên nhập mã, bật đồng bộ sổ cá nhân rồi góp từ ví. Thành viên gửi yêu cầu rút và chủ hũ chọn duyệt hoặc từ chối. Khi duyệt, tiền về ví cá nhân của người gửi yêu cầu. Thu hồi quyền xoay vòng mã mời. Giao dịch hũ nhóm cần kết nối máy chủ. Khi có bản ví mới, app tự tải nếu sổ cục bộ sạch, hoặc báo xung đột để người dùng xử lý.

## Kết quả kiểm thử

| Phạm vi | Kết quả |
| --- | --- |
| Android API 37, chế độ máy bay và Wi-Fi tắt | 15/15 ca hồi quy và 7/7 ca bổ sung. Bao gồm Laptop offline, phân bổ khoản nạp, làm tròn và thiếu số dư, chống ghi trùng, lịch ngày 31, sổ mẫu, hạn mức và giao dịch theo danh mục. |
| Android API 37 với dịch vụ giả lập cục bộ | 4/4 ca. Kiểm tra cách bật đồng bộ, mất phản hồi rồi gửi lại, xung đột giữa hai bản sổ, đồng bộ hạn mức và tạo hũ nhóm có mã mời. |
| Máy chủ Node.js 24 | 8/8 ca. Kiểm tra chủ sổ, thành viên và người ngoài hũ nhóm, quyền duyệt, hai lượt duyệt đồng thời và thu hồi quyền. |
| Bộ tính Flutter | 6/6 ca. Bộ tính cảnh báo, ngày hạn và số kỳ góp. |
| TC33 và TC34 của bản phân tích | Migration lỗi giữ phiên bản và giao dịch cũ. Trên lượt chạy máy ảo này, đọc lịch sử 1.000 giao dịch mất 32 ms và đọc tổng quan mất 4 ms. Đây là thời gian truy vấn trong bài kiểm thử. |

## Phạm vi đối chiếu còn mở

- Wireframe đăng nhập dùng trường số điện thoại. App dùng email, mật khẩu và JWT. Sổ mẫu đã được thêm để xem luồng Laptop ngay trong chế độ khách.
- Bản Word đã đóng gói ghi phiên bản 1.7.0+8 và mô tả API sổ là phần mở rộng. Bản 1.9 đã có API sổ riêng và hũ nhóm. Minh chứng, sơ đồ quyền hũ nhóm và phiên bản trong Word cần cập nhật khi đóng gói lại báo cáo.
- Kiểm tra giao nhận thông báo trên điện thoại thật khi khóa màn hình vẫn là một ca nghiệm thu riêng. Bản demo dùng ví mô phỏng.
