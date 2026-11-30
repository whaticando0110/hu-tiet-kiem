import 'package:flutter_test/flutter_test.dart';
import 'package:hu_tiet_kiem/savings_plan.dart';

void main() {
  final laptop = SavingsPlan(
    deadline: DateTime(2026, 12, 7),
    amount: 500000,
    weekday: DateTime.monday,
  );

  PlanProgress laptopOn(DateTime today, {SavingsPlan? plan}) => calculatePlan(
    target: 6000000,
    balance: 4000000,
    today: today,
    plan: plan ?? laptop,
  );

  test('Laptop đếm cả kỳ 16/11 và ngày hạn, rồi bỏ kỳ đã qua', () {
    final monday = laptopOn(DateTime(2026, 11, 16, 23, 59));
    expect(monday.periods, 4);
    expect(monday.shortfall, 0);
    expect(monday.keepDeadline, isNull);
    expect(monday.keepAmount, isNull);
    final tuesday = laptopOn(DateTime(2026, 11, 17));
    expect(tuesday.periods, 3);
    expect(tuesday.remaining, 2000000);
    expect(tuesday.shortfall, 500000);
    expect(tuesday.requiredAmount, 666667);
  });

  test('Giữ hạn làm tròn mức góp và tính đúng kỳ cuối', () {
    final today = DateTime(2026, 11, 17);
    final option = laptopOn(today).keepDeadline!;
    expect(option.deadline, DateTime.utc(2026, 12, 7));
    expect(option.amount, 666667);
    expect(option.weekday, DateTime.monday);
    final result = laptopOn(today, plan: option);
    expect(result.shortfall, 0);
    expect(result.finalAmount, 666666);
  });

  test(
    'Giữ mức góp chọn đúng kỳ thứ Hai kế tiếp, không chỉ cộng ngày vào hạn',
    () {
      final today = DateTime(2026, 11, 17);
      final progress = laptopOn(
        today,
        plan: laptop.withDeadline(DateTime(2026, 12, 8)),
      );
      final option = progress.keepAmount!;
      expect(option.deadline, DateTime.utc(2026, 12, 14));
      expect(option.amount, 500000);
      expect(laptopOn(today, plan: option).periods, 4);
    },
  );

  test('Lịch hằng ngày tính qua ngày nhuận và tính cả ngày hạn', () {
    final plan = SavingsPlan(deadline: DateTime(2028, 3, 1), amount: 200);
    final progress = calculatePlan(
      target: 1000,
      balance: 100,
      today: DateTime(2028, 2, 28),
      plan: plan,
    );
    expect(progress.periods, 3);
    expect(progress.shortfall, 300);
    expect(progress.keepAmount!.deadline, DateTime.utc(2028, 3, 3));
    expect(progress.keepDeadline!.amount, 300);
  });

  test('Đã đạt mục tiêu và hết kỳ có kết quả riêng', () {
    final today = DateTime(2026, 12, 8);
    final completed = calculatePlan(
      target: 1000,
      balance: 2000,
      today: today,
      plan: laptop,
    );
    expect(completed.remaining, 0);
    expect(completed.requiredAmount, 0);
    expect(completed.shortfall, 0);
    final overdue = laptopOn(today);
    expect(overdue.periods, 0);
    expect(overdue.shortfall, 2000000);
    expect(overdue.keepDeadline, isNull);
    expect(overdue.keepAmount!.deadline, DateTime.utc(2027, 1, 4));
  });

  test('Khoản góp nhỏ không sinh ra hạn vượt phạm vi lịch', () {
    final plan = laptop.withAmount(1);
    final result = calculatePlan(
      target: 999999999999,
      balance: 0,
      today: DateTime(2026, 12, 8),
      plan: plan,
    );
    expect(result.keepDeadline, isNull);
    expect(result.keepAmount, isNull);
  });
}
