import 'dart:math';

DateTime civilDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);
final lastPlanDay = DateTime.utc(9999, 12, 31);

class SavingsPlan {
  SavingsPlan({required DateTime deadline, required this.amount, this.weekday})
    : deadline = civilDay(deadline);

  final DateTime deadline;
  final int amount;
  final int? weekday;

  bool get isWeekly => weekday != null;

  DateTime firstScheduledDay(DateTime from) {
    final start = civilDay(from);
    final scheduledWeekday = weekday;
    return scheduledWeekday == null
        ? start
        : start.add(Duration(days: (scheduledWeekday - start.weekday) % 7));
  }

  SavingsPlan withAmount(int newAmount) =>
      SavingsPlan(deadline: deadline, amount: newAmount, weekday: weekday);

  SavingsPlan withDeadline(DateTime newDeadline) =>
      SavingsPlan(deadline: newDeadline, amount: amount, weekday: weekday);

  @override
  bool operator ==(Object other) =>
      other is SavingsPlan &&
      other.deadline == deadline &&
      other.amount == amount &&
      other.weekday == weekday;

  @override
  int get hashCode => Object.hash(deadline, amount, weekday);
}

class PlanSnapshot {
  PlanSnapshot({
    required this.jarId,
    required this.target,
    required this.balance,
    required this.archived,
    required this.plan,
    this.reminder,
    required DateTime today,
  }) : today = civilDay(today);

  final int jarId;
  final int target;
  final int balance;
  final bool archived;
  final SavingsPlan? plan;
  final ReminderSettings? reminder;
  final DateTime today;

  bool matches(PlanSnapshot other) =>
      jarId == other.jarId &&
      target == other.target &&
      balance == other.balance &&
      archived == other.archived &&
      plan == other.plan &&
      today == other.today;
}

class ReminderSettings {
  const ReminderSettings({required this.enabled, required this.minuteOfDay});

  final bool enabled;
  final int minuteOfDay;
}

class PlanChanged implements Exception {
  const PlanChanged(this.current);

  final PlanSnapshot current;
}

enum PlanAdjustment {
  keepDeadline('Giữ hạn'),
  keepAmount('Giữ mức góp');

  const PlanAdjustment(this.label);

  final String label;
}

class PlanProgress {
  const PlanProgress({
    required this.remaining,
    required this.periods,
    required this.shortfall,
    required this.requiredAmount,
    required this.finalAmount,
    required this.keepDeadline,
    required this.keepAmount,
  });

  final int remaining;
  final int periods;
  final int shortfall;
  final int? requiredAmount;
  final int? finalAmount;
  final SavingsPlan? keepDeadline;
  final SavingsPlan? keepAmount;

  SavingsPlan? option(PlanAdjustment adjustment) => switch (adjustment) {
    PlanAdjustment.keepDeadline => keepDeadline,
    PlanAdjustment.keepAmount => keepAmount,
  };
}

PlanProgress calculatePlan({
  required int target,
  required int balance,
  required DateTime today,
  required SavingsPlan plan,
}) {
  final step = plan.isWeekly ? 7 : 1;
  final first = plan.firstScheduledDay(today);
  final days = plan.deadline.difference(first).inDays;
  final periods = days < 0 ? 0 : days ~/ step + 1;
  final remaining = max(0, target - balance);
  final periodsNeeded = _divideUp(remaining, plan.amount);
  final shortfall = max(0, remaining - periods * plan.amount);
  final requiredAmount = remaining == 0
      ? 0
      : (periods == 0 ? null : _divideUp(remaining, periods));
  final daysAvailable = lastPlanDay.difference(first).inDays;
  final canExtend =
      shortfall > 0 &&
      daysAvailable >= 0 &&
      periodsNeeded - 1 <= daysAvailable ~/ step;
  return PlanProgress(
    remaining: remaining,
    periods: periods,
    shortfall: shortfall,
    requiredAmount: requiredAmount,
    finalAmount: remaining > 0 && shortfall == 0
        ? remaining - (periodsNeeded - 1) * plan.amount
        : null,
    keepDeadline: shortfall > 0 && requiredAmount != null
        ? plan.withAmount(requiredAmount)
        : null,
    keepAmount: canExtend
        ? plan.withDeadline(
            first.add(Duration(days: (periodsNeeded - 1) * step)),
          )
        : null,
  );
}

int _divideUp(int amount, int divisor) =>
    amount == 0 ? 0 : (amount - 1) ~/ divisor + 1;

int suggestedDailyContribution(
  int target,
  int initial,
  DateTime from,
  DateTime deadline,
) => _divideUp(
  max(0, target - initial),
  max(1, civilDay(deadline).difference(civilDay(from)).inDays + 1),
);
