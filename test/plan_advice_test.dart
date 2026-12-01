import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/plan_advice.dart';
import 'package:hu_tiet_kiem/savings_plan.dart';

void main() {
  final schedule = SavingsPlan(
    deadline: DateTime(2026, 12, 7),
    amount: 500000,
    weekday: DateTime.monday,
  );
  PlanProgress progress({int balance = 4000000}) => calculatePlan(
    target: 6000000,
    balance: balance,
    today: DateTime(2026, 11, 17),
    plan: schedule,
  );

  Future<PlanAdviceResult> describe(String note) =>
      const PlanAdviceService().request(
        endpoint: null,
        progress: progress(),
        priority: PlanAdvicePriority.describe,
        note: note,
      );

  test('AI tích hợp hiểu ưu tiên giữ mức góp kèm giới hạn tiền', () async {
    final result = await describe(
      'Tôi có thể mua laptop muộn hơn nhưng chỉ góp tối đa 500.000 đ mỗi tuần.',
    );
    expect(result.choice, PlanAdjustment.keepAmount);
    expect(result.fromApi, isFalse);
  });

  test('AI tích hợp hiểu ưu tiên ngày hạn ở câu không dấu', () async {
    final result = await describe('Toi phai kip ngay da hen, co the gop them.');
    expect(result.choice, PlanAdjustment.keepDeadline);
  });

  test('AI tích hợp dùng giới hạn ngày để loại phương án trễ', () async {
    final result = await describe('Chậm nhất 07/12/2026.');
    expect(result.choice, PlanAdjustment.keepDeadline);
  });

  test('AI tích hợp giữ cả hai giới hạn và không đoán khi chưa rõ', () async {
    for (final text in [
      'Tối đa 500k mỗi tuần và chậm nhất 07/12/2026.',
      'Tôi muốn giữ nguyên cả ngày hạn lẫn mức góp.',
      'Tối đa 499 nghìn mỗi tuần.',
      'Chậm nhất 31/02/2026.',
      'Chiều nay trời mưa khá lớn.',
    ]) {
      expect((await describe(text)).choice, isNull, reason: text);
    }
  });

  test('Trợ lý có phản hồi khi hũ đúng tiến độ hoặc đã đạt', () async {
    for (final (balance, status) in [
      (4500000, 'đúng tiến độ'),
      (6000000, 'đã đạt mục tiêu'),
    ]) {
      final result = await const PlanAdviceService().request(
        endpoint: null,
        progress: progress(balance: balance),
        priority: PlanAdvicePriority.amount,
        note: '',
      );
      expect(result.choice, isNull);
      expect(result.explanation, contains(status));
    }
  });

  test('API lỗi, phản hồi không hợp lệ hoặc vượt giới hạn đều dùng AI tích hợp', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      await request.drain<void>();
      if (request.uri.path == '/error') {
        request.response.statusCode = HttpStatus.serviceUnavailable;
      } else {
        request.response.write(switch (request.uri.path) {
          '/malformed' => 'not json',
          _ =>
            '{"optionId":"keep_deadline","explanation":"Giữ hạn và góp thêm."}',
        });
      }
      await request.response.close();
    });
    for (final path in ['/error', '/malformed', '/exceeds-limit']) {
      final result = await const PlanAdviceService().request(
        endpoint: Uri.parse('http://127.0.0.1:${server.port}$path'),
        progress: progress(),
        priority: PlanAdvicePriority.describe,
        note: 'Có thể mua muộn hơn, tối đa 500.000 đ mỗi tuần.',
      );
      expect(result.choice, PlanAdjustment.keepAmount, reason: path);
      expect(result.fromApi, isFalse, reason: path);
    }
  });
}
