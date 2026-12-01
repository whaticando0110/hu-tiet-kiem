# Hũ tiết kiệm thông minh

**Đồ án phân tích và thiết kế ứng dụng Android để quản lý mục tiêu tiết kiệm bằng ví mô phỏng.**

Khi bỏ lỡ một kỳ góp, người dùng cần biết còn thiếu bao nhiêu, phải góp thêm bao nhiêu để kịp hạn, hoặc có thể dời hạn đến ngày nào. Hũ tiết kiệm thông minh dự báo khoản thiếu, so sánh các phương án và cho xem tác động trước khi người dùng áp dụng.

## Trình bày bản 1.9.2+12

- [PowerPoint 15 slide](docs/demo/Thuyet_trinh_Hu_Tiet_Kiem_Thong_Minh_15_slide.pptx)
- [Video demo 64 giây](docs/demo/Demo_Hu_Tiet_Kiem_AI_Tich_Hop.mp4)

Để mở video từ slide cuối, tải hai tệp vào cùng một thư mục. Để chạy lại ca Laptop, chọn **Thử sổ mẫu** trên màn **Tổng quan**, mở cảnh báo Laptop rồi chọn **AI hỗ trợ chọn**.

## Giao diện prototype

| Cảnh báo thiếu hụt | So sánh phương án |
| --- | --- |
| <img src="docs/images/laptop-shortfall.png" width="270" alt="Hũ Laptop đã góp 4 triệu đồng và dự kiến thiếu 500 nghìn đồng vào ngày hạn"> | <img src="docs/images/laptop-options.png" width="270" alt="So sánh giữ hạn với 666.667 đồng mỗi kỳ và giữ mức 500.000 đồng mỗi kỳ"> |
| Hiển thị tiến độ, số kỳ còn lại và khoản thiếu dự kiến. | Đặt mức góp và ngày hạn của hai phương án cạnh nhau. |

| Chatbot hỗ trợ chọn phương án | Xem trước thay đổi |
| --- | --- |
| <img src="docs/images/laptop-chat.png" width="270" alt="Chatbot mẫu giải thích phương án gia hạn khi người dùng muốn giữ mức góp mỗi tuần"> | <img src="docs/images/laptop-preview.png" width="270" alt="Bản xem trước gia hạn thêm một tuần với số dư hũ giữ nguyên ở 4 triệu đồng"> |
| Giải thích phương án nào phù hợp với ưu tiên người dùng. | Đối chiếu hạn, số kỳ và khoản thiếu trước khi xác nhận. |

*Bốn màn xuất từ Figma. Chatbot trong prototype sử dụng hội thoại mẫu.*

## Kịch bản hũ Laptop

Hũ đã góp **4.000.000 đ** trên mục tiêu **6.000.000 đ** và dự kiến góp **500.000 đ** mỗi thứ Hai. Ngày 16/11/2026, lịch còn bốn kỳ đến hết 07/12/2026. Sang ngày 17/11, số dư vẫn như cũ và lịch còn ba kỳ. Với mức góp hiện tại, khoản thiếu dự kiến vào ngày hạn là **500.000 đ**.

| Phương án | Mức góp mỗi kỳ | Ngày hạn | Tác động |
| --- | ---: | --- | --- |
| A. Giữ ngày hạn | 666.667 đ | 07/12/2026 | Kỳ cuối góp 666.666 đ để vừa đủ mục tiêu. |
| B. Giữ mức góp | 500.000 đ | 14/12/2026 | Dời hạn 7 ngày để có thêm một kỳ góp. |

Nếu người dùng chỉ có thể góp 500.000 đ mỗi kỳ và phải giữ hạn 07/12, bộ tính trả về khoản thiếu **500.000 đ** và báo rằng hai điều kiện chưa thể đáp ứng đồng thời. Khi người dùng xác nhận một phương án, hệ thống chỉ cập nhật kế hoạch. Số dư và lịch sử giao dịch giữ nguyên.

## Nghiệp vụ của đồ án

| Nhóm chức năng | Hành vi theo thiết kế |
| --- | --- |
| Ví mô phỏng | Nạp, chi và kiểm tra số dư khả dụng trước khi ghi giao dịch. |
| Hũ tiết kiệm | Tạo hũ theo mục tiêu, góp từ ví, rút về ví, lưu trữ và khôi phục hũ. Chuyển giữa ví và hũ giữ nguyên tổng tiền mô phỏng. |
| Lịch sử và thống kê | Tra cứu theo ví, hũ và khoảng thời gian. Hủy giao dịch được ghi bằng bút toán đảo và giữ lại bản ghi gốc. |
| Kế hoạch và nhắc góp | Tính lại theo lịch góp, mục tiêu và số dư. Thông báo mở màn góp để người dùng xem và xác nhận. |

## Cách tính kế hoạch

1. Lấy mục tiêu trừ số dư để tính số tiền còn thiếu, tối thiểu là 0 đồng.
2. Đếm đúng các ngày góp trong lịch hằng ngày hoặc hằng tuần, tính đến hết ngày hạn. Nếu đã đủ mục tiêu, mức cần góp là 0 đồng. Nếu còn thiếu mà hết kỳ, gợi ý đổi lịch hoặc gia hạn.
3. Chia số tiền còn thiếu cho số kỳ và làm tròn lên đến một đồng. Với mức góp đã chọn, lấy số tiền còn thiếu trừ tổng dự kiến góp để tính khoản thiếu vào ngày hạn.
4. Khi người dùng xác nhận thay đổi, đọc lại số dư và kế hoạch. Nếu dữ liệu đã đổi từ lúc mở bản xem trước, tính lại và yêu cầu xem lại trước khi lưu.

## Vai trò của AI

Bộ tính trên thiết bị tạo các phương án và cung cấp số tiền, ngày hạn chính thức. Chatbot nhận ưu tiên như *“Tôi có thể mua muộn hơn, nhưng mỗi tuần chỉ góp được 500.000 đ”* để giải thích vì sao phương án B phù hợp. Ứng dụng kiểm tra mã phương án do AI trả về trước khi hiển thị lời giải thích.

AI tích hợp nhận diện ưu tiên từ nút chọn hoặc mô tả tiếng Việt ngay trên thiết bị. Người dùng có thể kết nối thêm dịch vụ Gemini qua API riêng. Nếu dịch vụ không phản hồi hoặc mất mạng, app dùng lại AI tích hợp.

```mermaid
flowchart LR
    A["Số dư và lịch góp"] --> B["Bộ tính trên thiết bị"]
    B --> C["Phương án hợp lệ"]
    C --> D["Xem trước thay đổi"]
    C --> E["Chatbot giải thích"]
    E --> D
    D --> F["Người dùng xác nhận"]
    F --> G["Lưu kế hoạch"]
```

## Trạng thái

| Đã hoàn thành | Hướng triển khai |
| --- | --- |
| App Android mốc 6 có APK cài thử, kịch bản demo Laptop và bảng đối chiếu yêu cầu. | Cấu hình dịch vụ HTTPS khi cài trên điện thoại. |
| Kiểm thử bộ tính với dữ liệu Laptop và các trường hợp hết kỳ, đạt mục tiêu hoặc đổi số dư trong lúc xem trước. | Kiểm thử luồng trên thiết bị thật. |

[Bàn giao Android và kịch bản demo](docs/ban-giao-android.md)

Bản Android `1.7.0+8` thêm tài khoản, Tổng quan có cảnh báo và kỳ góp tiếp theo, tìm kiếm giao dịch và so sánh nạp/chi giữa hai kỳ. Từ **Thống kê → Tổng nạp/chi theo kỳ**, có thể mở sổ đã lọc đúng khoảng ngày và chỉ gồm các khoản với bên ngoài.

## Chạy app Android

Từ thư mục repo, với Android SDK và thiết bị hoặc máy ảo đã kết nối:

```sh
flutter pub get
flutter run
```

App dùng một ví mô phỏng lưu trên thiết bị. Nạp thử **1.000.000 đ**, tạo hũ **Laptop** với mục tiêu **6.000.000 đ**, rồi góp **400.000 đ**. Ví còn **600.000 đ** và hũ có **400.000 đ** sau khi mở lại app.

## Chạy dịch vụ tài khoản để demo

Dùng Node.js 24 và Android Debug. Chạy lần lượt từ thư mục repo trong PowerShell, rồi giữ phiên máy chủ mở:

```powershell
adb reverse tcp:8788 tcp:8788
$env:AUTH_JWT_SECRET = node -e "process.stdout.write(require('node:crypto').randomBytes(32).toString('hex'))"
node server/accounts.mjs
```

Bấm **Đăng nhập** ở màn **Tổng quan** để đăng ký hoặc đăng nhập. App Debug mặc định gọi `http://127.0.0.1:8788` qua ADB. Khi có máy chủ HTTPS, truyền địa chỉ gốc bằng `--dart-define=ACCOUNT_API_URL=https://ten-may-chu` lúc chạy hoặc build Flutter. Giữ cùng bí mật JWT và tệp SQLite của máy chủ qua các lần khởi động. Có thể chọn đường dẫn khác bằng `AUTH_DB_PATH`.

API dùng JWT ngắn hạn và lưu băm refresh token trong SQLite phía máy chủ. Hồ sơ chỉ cho phép chủ tài khoản đọc hoặc sửa. Phiên trên Android được mã hóa bằng khóa trong Android Keystore. Mỗi tài khoản có cơ sở dữ liệu ví và hũ riêng trên thiết bị. Dữ liệu khách từ bản cũ vẫn mở ở chế độ khách. Từ bản 1.8, tài khoản có thể bật đồng bộ sổ với máy chủ.

Đăng nhập và sửa hồ sơ cần máy chủ. Phiên còn hạn có thể mở sổ riêng khi mất mạng. Đăng xuất xóa phiên trên máy ngay và thu hồi phiên máy chủ nếu kết nối được. Chạy `node --test server/accounts.test.mjs server/plan_advice.test.mjs` để kiểm tra API.

### Bản 1.9.0+10

Từ **Tổng quan**, mở **Ngân sách** để quản lý danh mục, hạn mức tháng và mở các khoản chi từ thanh ngân sách. Mục **Quy tắc tiết kiệm** có chia tiền nạp theo tỷ lệ hoặc số tiền cố định, làm tròn khoản chi và lịch góp theo tuần hoặc tháng. **Thử sổ mẫu** mở một sổ có sẵn kịch bản Laptop. **Hũ nhóm** xuất hiện khi đăng nhập và cần dịch vụ tài khoản 1.9 hoạt động.

Xem [đối chiếu báo cáo cũ, rubric và Figma](docs/bo-sung-1.9.md) để chạy các kịch bản demo.

## Luồng nghiệp vụ

### Đồng bộ ví và hũ từ bản 1.8.0

Chạy dịch vụ tài khoản từ cùng phiên bản mã nguồn với app. Trên app, đăng nhập rồi mở biểu tượng đám mây trên **Tổng quan** và chọn **Bật đồng bộ**. Tùy chọn lưu theo tài khoản trên từng thiết bị. Ví khách dùng dữ liệu cục bộ. Sổ đồng bộ gồm ví, hũ, giao dịch, kế hoạch góp, ngân sách và quy tắc tiết kiệm. Giờ nhắc Android và cấu hình AI lưu theo thiết bị.

Khi mất mạng, app tiếp tục ghi SQLite. App kiểm tra khi mở lại, sau thay đổi hoặc mỗi 30 giây khi đang dùng. Khi tải được một bản mới từ máy chủ, chọn **Tải bản máy chủ** để mở bản mới. Nếu hai máy cùng sửa, app báo xung đột. Bạn có thể tiếp tục dùng sổ cục bộ hoặc tải sổ máy chủ. Trước khi thay sổ, app giữ nguyên bản cục bộ để đối chiếu trong mục **Bản giữ lại**. Sổ bên máy chủ giữ nguyên lịch sử đã xác nhận.

| API cùng dịch vụ tài khoản | Chức năng |
| --- | --- |
| `GET /v2/ledger` | Trả `revision` và dữ liệu đồng bộ của chủ phiên, gồm `book_features`. |
| `PUT /v2/ledger` | Nhận `baseRevision`, `operationId` và `book`. Máy chủ kiểm tra toàn vẹn sổ và ghi cùng biên nhận trong một transaction. |
| `GET /v1/wallet` | Đọc số dư ví và tổng tiền, tính từ sổ đã xác nhận. |
| `GET /v1/jars`, `GET /v1/jars/{id}` | Đọc danh sách hoặc chi tiết hũ thuộc chủ phiên. |
| `GET /v1/transactions` | Đọc các giao dịch của chủ phiên, mới nhất trước. |
| `GET`, `POST /v1/groups` và các tuyến con | Đọc hũ theo quyền thành viên, tạo hũ, dùng lời mời, góp từ ví và xử lý yêu cầu rút trên máy chủ. |

Các tuyến yêu cầu `Authorization: Bearer <accessToken>`. Chủ sổ lấy từ JWT hợp lệ và phiên trong cơ sở dữ liệu máy chủ. `409 revision_conflict` báo máy khách dùng phiên bản cũ. Gửi lại cùng `operationId` và dữ liệu nhận cùng kết quả. `422` báo sổ vi phạm ràng buộc, ví dụ chi vượt dư, ghi trùng yêu cầu hoặc sửa nội dung tài chính của một giao dịch đã xác nhận. Bộ đồng bộ theo phiên bản giới hạn mỗi yêu cầu ở 1 MiB. Việc hợp nhất hai nhánh và phân trang sổ lớn thuộc phần mở rộng.

Sổ 1.8 dùng `/v1/ledger`. Sau khi sổ được ghi ở 1.9, tuyến đọc/ghi đồng bộ cũ trả `426` để thiết bị dùng bản hỗ trợ cấu trúc mới. App 1.9 có thể gửi lại một yêu cầu 1.8 còn lưu trước khi đồng bộ qua v2.

Để chạy ca đồng bộ trên máy ảo dùng dịch vụ cục bộ vừa bật:

```powershell
$env:HUTIETKIEM_TEST_PACKAGE = '1'
flutter test --no-uninstall -d emulator-5554 --dart-define=BOOK_SYNC_TEST_SERVER=true integration_test/financial_sync_test.dart
Remove-Item Env:HUTIETKIEM_TEST_PACKAGE
node --test server/accounts.test.mjs server/financial_books.test.mjs server/plan_advice.test.mjs server/group_jars.test.mjs
```

### Sổ, kế hoạch và nhắc góp

Mở **Giao dịch của ví** hoặc **Giao dịch của hũ** để hủy một giao dịch. Sau khi xác nhận, sổ hiển thị cả giao dịch gốc đã hủy và bút toán đảo. Hũ đã lưu trữ xuất hiện ở cuối danh sách hũ. Mở hũ đó để xem số dư, xem giao dịch hoặc khôi phục.

Từ chi tiết hũ, mở **Kế hoạch góp** để chọn lịch, ngày hạn và mức góp. Khi có cảnh báo, chọn **Giữ hạn** hoặc **Giữ mức góp** để xem trước. **Xác nhận kế hoạch** chỉ lưu cấu hình vào SQLite. Ca Laptop dùng ngày cố định 16 và 17/11/2026, còn ứng dụng tính theo ngày trên thiết bị.

Bật **Nhắc góp** trong kế hoạch và chọn giờ. Khi chạm vào thông báo Android, app mở màn góp của đúng hũ để bạn xác nhận. Giờ gửi có thể xê dịch theo cách Android lên lịch. Mở **Giao dịch của ví** để lọc theo hũ, loại và ngày. Màn **Phân bổ tiền** tính cả số dư của hũ đã lưu trữ.

Chạy kiểm thử luồng trên một máy ảo dành cho kiểm thử. Ví dụ với PowerShell:

```powershell
$env:HUTIETKIEM_TEST_PACKAGE = '1'
flutter build apk --debug
flutter test --no-uninstall -d emulator-5554 integration_test/savings_flow_test.dart
Remove-Item Env:HUTIETKIEM_TEST_PACKAGE
```

Bước build đầu tiên làm mới APK mà Flutter đọc trước khi chạy kiểm thử. Gói kiểm thử có mã `vn.hu_tiet_kiem.test`. Tạo APK cài đặt bằng `flutter build apk --debug` sau khi bỏ biến môi trường.

Trên Windows, nếu Gradle không khởi động từ thư mục có dấu, chạy lệnh qua đường dẫn chỉ dùng ký tự ASCII, chẳng hạn ổ `subst` trỏ vào checkout.

## AI hỗ trợ kế hoạch góp

Mở **Kế hoạch góp → AI hỗ trợ chọn**. AI tích hợp chạy ngay trên Android. Chọn một ưu tiên hoặc tự mô tả bằng tiếng Việt, ví dụ “Mình có thể mua muộn hơn nhưng chỉ góp tối đa 500.000 đ mỗi tuần”. Mô hình nhận diện ý định trên thiết bị sẽ chọn từ các phương án đã tính. Khi giới hạn tiền và hạn không thể cùng đáp ứng, trợ lý hỏi người dùng điều gì có thể đổi. Hũ đang đúng tiến độ hoặc đã đạt mục tiêu cũng có nhận xét trong trợ lý.

Dịch vụ cần Node.js 22 trở lên. Đặt `GEMINI_API_KEY` trong môi trường máy chủ, rồi khởi động bằng `node server/plan_advice.mjs`. Dịch vụ mặc định lắng nghe trên `127.0.0.1:8766` và hỗ trợ `GEMINI_MODEL` để đổi model. Kiểm thử dịch vụ cục bộ bằng `node --test server/plan_advice.test.mjs`.

Để kết nối Gemini qua máy chủ hoặc API tư vấn tương thích, mở **Kế hoạch góp → AI hỗ trợ chọn → Kết nối API riêng** và lưu địa chỉ đầy đủ, ví dụ `https://ai.example.com/v1/plan-advice`. **Chỉnh API riêng → Dùng AI tích hợp** chuyển về chế độ trên thiết bị. App tự dùng AI tích hợp khi mất kết nối hoặc phản hồi từ API lỗi. Khi triển khai cho điện thoại, đặt dịch vụ sau HTTPS với kiểm soát truy cập và hạn mức phù hợp để bảo vệ chi phí API. Khóa Gemini được giữ trên máy chủ.

Để thử bản debug trên máy ảo Android hoặc thiết bị kết nối qua ADB, chạy `adb reverse tcp:8766 tcp:8766` và nhập `http://127.0.0.1:8766/v1/plan-advice`. Xóa ánh xạ bằng `adb reverse --remove tcp:8766` khi mô phỏng mất kết nối.
