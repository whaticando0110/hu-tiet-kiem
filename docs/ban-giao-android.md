# Bàn giao Android mốc 6

Bản `1.5.0+6` dùng ví mô phỏng và lưu dữ liệu bằng SQLite. Tệp `build/hu-tiet-kiem-moc-6-debug.apk` dùng cho cài thử và trình diễn. Hãy cài đè khi điện thoại đã có APK của các mốc trước được ký bằng cùng khóa debug.

## Bổ sung trong bản 1.6.0

- **FR01 và FR03.** Biểu mẫu nạp, chi, góp và rút có ghi chú và số dư dự kiến. Lịch sử cho sửa ghi chú của bản ghi.
- **FR02.** Khi tạo hũ, chọn biểu tượng, màu, ngày hạn và khoản góp ban đầu. App xem trước số dư ví, lưu hũ, giao dịch và kế hoạch hằng ngày trong một giao dịch SQLite rồi mở chi tiết hũ. Dùng **Sửa tên và biểu tượng** để cập nhật tên, biểu tượng hoặc màu. Màn sửa mục tiêu cho xem tác động lên kế hoạch.
- **FR04.** Nhập lý do và xem số dư dự kiến khi hủy giao dịch. Lịch sử hiển thị lý do cùng giao dịch gốc và bút toán đảo, với lối mở bản ghi liên quan.
- **FR05.** Khi lưu trữ, chọn lý do. Nếu chọn **Lý do khác**, nhập mô tả. Chi tiết hũ hiển thị lý do và ngày lưu trữ. Khôi phục hũ xóa thông tin lưu trữ hiện tại.
- **FR07.** Mở **Phân bổ tiền → Tổng nạp/chi theo kỳ**, chọn tháng này, tháng trước hoặc khoảng ngày. Bút toán đảo giảm khoản nạp hoặc chi tương ứng trong ngày hủy, nên một kỳ có thể hiển thị tổng âm. Chuyển tiền nội bộ giữa ví và hũ được loại khỏi cả hai tổng.
- **FR08.** Khi Android báo lỗi đồng bộ lịch nhắc, app giữ thiết lập đã lưu và cho thử đồng bộ lại từ màn kế hoạch.

APK cài thử là `build/hu-tiet-kiem-fr01-fr09-debug.apk`. Cài đè lên bản cũ cùng chữ ký để SQLite tự nâng lên schema 6. Những hũ đã lưu trữ từ trước tiếp tục hiện trạng thái lưu trữ và hiển thị **Chưa có lý do lưu trữ**.

Bộ hồi quy **14/14** ca đã qua trên máy ảo Android API 37. Các ca kiểm tra gồm lý do lưu trữ và khôi phục, nạp và chuyển nội bộ, góp ban đầu nguyên tử, sửa giao diện hũ, xem giao dịch đảo và tổng nạp/chi theo thời điểm ghi sổ. Bộ kiểm thử dịch vụ AI sử dụng phản hồi mô phỏng.

Cài đè từ `1.5.0` lên `1.6.0` đã giữ nguyên dữ liệu cũ ở cả sáu bảng. SQLite nâng từ schema 5 lên schema 6 và qua kiểm tra toàn vẹn cùng khóa ngoại.

## Đối chiếu báo cáo tại mốc 6

| Mã | Luồng đã có trong APK | Chi tiết cần bổ sung hoặc kiểm tra thêm |
| --- | --- | --- |
| FR01 | Nạp, chi và kiểm tra số dư khả dụng. | |
| FR02 | Tạo hũ, sửa mục tiêu và chỉnh hạn trong **Kế hoạch góp**. | Báo cáo còn mô tả sửa tên/biểu tượng, góp ngay trong lúc tạo hũ và tự tạo kế hoạch mặc định. |
| FR03 | Góp/rút giữa ví và hũ, kiểm tra số dư và chống ghi trùng. | |
| FR04 | Hủy bằng bút toán đảo, giữ bản gốc và chỉ đảo một lần. | Báo cáo còn mô tả lưu lý do khi hủy. |
| FR05 | Lưu trữ, khóa góp/rút, giữ số dư/lịch sử và khôi phục. | Báo cáo còn mô tả chọn và lưu lý do lưu trữ. |
| FR06 | Lịch ngày/tuần, dự báo thiếu, hai phương án, xem trước và xác nhận. | |
| FR07 | Lọc theo tài khoản, loại và ngày. Màn phân bổ hiển thị tổng và phần của từng tài khoản. | Báo cáo còn mô tả tổng nạp/chi theo kỳ. |
| FR08 | Nhắc góp theo kế hoạch, kiểm tra quyền và mở biểu mẫu khi chạm thông báo. | Cần thử giao nhận thông báo trên điện thoại thật khi khóa màn hình. |
| FR09 | Gemini hỗ trợ chọn phương án. Gợi ý trên thiết bị tiếp tục hoạt động khi mất mạng. | Cần cấu hình dịch vụ HTTPS để dùng Gemini trên điện thoại. |

## Kết quả kiểm thử ngày 30/11/2026

| Hạng mục | Kết quả quan sát |
| --- | --- |
| Xác minh APK | Android package `vn.hu_tiet_kiem`, version `1.5.0+6`, ABI `arm64-v8a`, `armeabi-v7a` và `x86_64`. `apksigner` xác minh chữ ký debug. |
| Cài mới mốc 6 | Gỡ app thử trên máy ảo dành riêng cho kiểm thử rồi cài APK bàn giao. App mở với ví **0 đ**, SQLite schema 5 và chưa có hũ, giao dịch, kế hoạch, nhắc góp hay cấu hình AI. |
| Cài đè mốc 4 → mốc 6 | Đã tạo Laptop, nạp tiền, góp, đặt kế hoạch và bật nhắc qua giao diện mốc 4. Sau `adb install -r`, SQLite nâng schema từ 4 lên 5. So sánh từng hàng ở `accounts`, `savings_jars`, `ledger_events`, `savings_plans` và `reminders` cho kết quả giống trước khi cài đè. `PRAGMA integrity_check` trả `ok` và kiểm tra khóa ngoại không có lỗi. |
| Demo Laptop trên APK mốc 6 | Máy ảo Android API 37 ở chế độ máy bay, Wi-Fi tắt và không có mạng mặc định. Hai phương án hiển thị đúng. Gợi ý trên thiết bị dẫn tới bản xem trước dời hạn từ **14/12** tới **21/12**. SQLite giữ hạn cũ khi đang xem trước và cập nhật sau xác nhận. Hai giao dịch ban đầu được giữ nguyên. |
| Thông báo Android trên APK mốc 6 | Đưa app về nền và đưa đồng hồ của máy ảo thử nghiệm đến gần giờ đã lưu **19:00**. Android giao thông báo theo lịch. Chạm thông báo mở biểu mẫu góp của Laptop, điền sẵn **500.000 đ**. Thoát biểu mẫu rồi đối chiếu sổ, vẫn có đúng hai giao dịch. |
| Hồi quy Android | **12/12** ca đạt qua `flutter test --no-uninstall` với gói `vn.hu_tiet_kiem.test`. Trước và sau lượt chạy, Android đều báo không có mạng mặc định. APK bàn giao vẫn có trên máy ảo sau khi chạy hồi quy. |
| Kiểm thử Dart và dịch vụ AI | `dart analyze --fatal-infos` sạch. **6/6** ca bộ tính và **5/5** ca dịch vụ mô phỏng đạt, gồm hai ưu tiên, ràng buộc mâu thuẫn và phản hồi không hợp lệ. Kết quả Gemini thật với dữ liệu Laptop đã được xác minh ở mốc 5. |

APK đã kiểm tra có SHA-256 `99240050BE38AC5AE6743F1021BA0217A29BDFC9B8FA553294C7457117DF3752`. Ảnh minh chứng được lưu trong `build/kiem-thu-moc-6/` của workspace.

## Kịch bản Laptop

Dùng ví trống trên thiết bị demo hoặc máy ảo dành riêng cho kiểm thử. Toàn bộ số tiền trong kịch bản là dữ liệu mô phỏng.

1. Nạp ví **6.000.000 đ**. Tạo hũ **Laptop** với mục tiêu **6.000.000 đ** rồi góp **4.000.000 đ** từ ví. Ví còn **2.000.000 đ**. Trong **Phân bổ tiền**, tổng là **6.000.000 đ**, ví chiếm **33,3%**, hũ Laptop chiếm **66,7%**.
2. Mở **Kế hoạch góp**. Chọn lịch **Hằng tuần** vào đúng thứ của ngày hiện tại trên thiết bị, ngày hạn sau đúng **14 ngày**, và mức góp **500.000 đ**. Xem trước rồi xác nhận. Ví dụ nếu thiết bị đang ở thứ Hai **30/11/2026**, chọn thứ Hai và hạn **14/12/2026**. Kế hoạch còn ba kỳ, gồm cả hôm nay, và dự kiến thiếu **500.000 đ**.
3. So sánh **Giữ hạn** và **Giữ mức góp**. Giữ hạn nâng mức góp lên **666.667 đ/kỳ**, kỳ cuối **666.666 đ**. Giữ mức góp dời hạn thêm một tuần để có kỳ thứ tư. Với ví dụ trên, hạn mới là **21/12/2026**.
4. Mở **AI hỗ trợ chọn**. Nếu đã cấu hình dịch vụ, chọn **Tự mô tả** và nhập *“Tôi có thể mua muộn hơn nhưng mỗi tuần chỉ góp được 500.000 đ”*. App đưa gợi ý **Giữ mức góp** nếu AI hiểu đúng ưu tiên. Để trình diễn khi mất mạng, chọn nhanh **Ưu tiên mức góp → Nhận gợi ý**. Cả hai đường đều nối đến **Xem trước phương án**.
5. Quay lại một lần để thấy ngày hạn cũ vẫn còn. Mở lại bản xem trước và bấm **Xác nhận kế hoạch**. Hạn được dời thêm một tuần. Ví vẫn còn **2.000.000 đ**, hũ vẫn có **4.000.000 đ** và lịch sử vẫn có hai giao dịch.

Ca tự động dùng ngày 16 và 17/11/2026 để mô phỏng thời điểm một kỳ trôi qua. Quy tắc chọn hạn theo ngày thiết bị ở trên giúp lặp lại phần trình diễn mà không đổi đồng hồ.

## Bài kiểm thử trên điện thoại thật

Thử cài mới trên một điện thoại thử nghiệm có Android 7.0 trở lên. Nếu đã có bản cũ với dữ liệu, giữ bản đó để kiểm tra cài đè. Ghi lại phiên bản Android và phiên bản APK.

1. Mở app sau cài mới, kiểm tra ví trống và thử một khoản nạp mô phỏng. Đóng hẳn và mở lại để kiểm tra số dư đã lưu.
2. Với bản cũ có hũ, kế hoạch và lịch sử, cài đè APK mốc 6. Đối chiếu số dư, số giao dịch, hạn, mức góp và giờ nhắc.
3. Đặt một lịch ngày có giờ nhắc sắp tới và cho phép thông báo nếu Android hỏi. Đưa app về nền hoặc khóa màn hình. Khi nhắc xuất hiện, chạm để mở đúng hũ rồi thoát biểu mẫu. Kiểm tra lịch sử giao dịch giữ nguyên. Thời điểm hiển thị có thể xê dịch tùy cách Android lập lịch.
4. Bật chế độ máy bay, tắt Wi-Fi và thử lại bước xem trước, xác nhận trong kịch bản Laptop.
