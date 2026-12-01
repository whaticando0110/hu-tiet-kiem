import 'dart:math';

import 'savings_plan.dart';

enum PlanIntent { deadline, amount, both }

typedef PlanIntentMatch = ({
  PlanIntent? intent,
  int? maxAmount,
  DateTime? latestDeadline,
  bool invalidLimit,
});

const _examples = {
  PlanIntent.deadline: [
    'ưu tiên giữ hạn và có thể tăng mức góp',
    'tôi phải kịp ngày đã hẹn',
    'không thể lùi ngày mua',
    'hạn chót cố định',
    'cần mua đúng hạn dù góp thêm',
    'phải đủ tiền đúng ngày',
    'muốn mua sớm có thể góp nhiều hơn',
    'tôi muốn giữ ngày hạn',
  ],
  PlanIntent.amount: [
    'ưu tiên giữ mức góp và có thể dời hạn',
    'không muốn tăng số tiền góp mỗi kỳ',
    'tôi có thể mua muộn hơn',
    'chỉ góp được tối đa mỗi tuần',
    'ngân sách mỗi kỳ có hạn',
    'giữ nguyên mức góp chờ lâu hơn cũng được',
    'không thể góp nhiều hơn mỗi tháng',
    'có thể dời ngày để giữ mức góp',
    'tôi chấp nhận dời hạn thêm một tuần',
  ],
  PlanIntent.both: [
    'giữ cả hai',
    'giữ nguyên cả ngày hạn lẫn mức góp',
    'không thể tăng tiền góp cũng không thể dời hạn',
    'phải giữ hạn và giữ mức góp',
    'không đổi hạn và không tăng mức góp',
    'tôi muốn vừa giữ hạn vừa giữ mức góp',
  ],
};

const _vowels = [
  ('àáạảãâầấậẩẫăằắặẳẵ', 'a'),
  ('èéẹẻẽêềếệểễ', 'e'),
  ('ìíịỉĩ', 'i'),
  ('òóọỏõôồốộổỗơờớợởỡ', 'o'),
  ('ùúụủũưừứựửữ', 'u'),
  ('ỳýỵỷỹ', 'y'),
  ('đ', 'd'),
];

String _normalize(String text) {
  var normalized = text.toLowerCase();
  for (final (letters, ascii) in _vowels) {
    normalized = normalized.replaceAll(RegExp('[$letters]'), ascii);
  }
  return normalized
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'[^a-z0-9 /.,-]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

Map<String, double> _features(String text) {
  final words = RegExp(r'[a-z]+')
      .allMatches(text)
      .map((match) => match.group(0)!)
      .toList(growable: false);
  return {
    for (final word in words) word: 1,
    for (var i = 1; i < words.length; i++) '${words[i - 1]} ${words[i]}': 2,
    for (var i = 2; i < words.length; i++)
      '${words[i - 2]} ${words[i - 1]} ${words[i]}': 2.5,
  };
}

final _model = [
  for (final entry in _examples.entries)
    for (final example in entry.value)
      (intent: entry.key, vector: _features(_normalize(example))),
];

double _length(Map<String, double> vector) =>
    sqrt(vector.values.fold(0.0, (sum, value) => sum + value * value));

PlanIntent? _classify(String text) {
  final input = _features(text);
  final inputLength = _length(input);
  if (inputLength == 0) return null;

  final scores = <PlanIntent, double>{};
  for (final sample in _model) {
    var dot = 0.0;
    for (final feature in sample.vector.entries) {
      dot += feature.value * (input[feature.key] ?? 0);
    }
    final score = dot / (inputLength * _length(sample.vector));
    scores[sample.intent] = max(scores[sample.intent] ?? 0, score);
  }
  final ranked = scores.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (ranked[0].value < .24 || ranked[0].value - ranked[1].value < .035) {
    return null;
  }
  return ranked[0].key;
}

final _amountPattern = RegExp(
  r'\b(?:toi da|khong qua|khong vuot(?: qua)?|cao nhat|chi gop(?: duoc)?|moi ky chi co) '
  r'(?:la )?(\d{1,3}(?:[., ]\d{3})+|\d+(?:[,.]\d{1,2})?)\s*'
  r'(trieu|nghin|ngan|vnd|dong|d|k)?\b(?![/.,]\d)',
);
final _datePattern = RegExp(
  r'\b(truoc|cham nhat|muon nhat|han chot|khong muon hon|khong tre hon) (?:ngay )?'
  r'(\d{1,2})/(\d{1,2})(?:/(\d{4}))?\b',
);

PlanIntentMatch interpretPlanNote(String note, {int? planYear}) {
  final text = _normalize(note);
  int? maxAmount;
  DateTime? latestDeadline;
  var invalidLimit = false;
  for (final match in _amountPattern.allMatches(text)) {
    final raw = match[1]!;
    final unit = match[2];
    if (unit == null &&
        RegExp(r'^\s*(?:ky|tuan|thang|ngay|nam)\b')
            .hasMatch(text.substring(match.end))) {
      continue;
    }
    final scale = switch (unit) {
      'trieu' => 1000000,
      'nghin' || 'ngan' || 'k' => 1000,
      _ => 1,
    };
    final decimal = scale > 1 && RegExp(r'^\d+[.,]\d{1,2}$').hasMatch(raw);
    final value = decimal
        ? double.tryParse(raw.replaceAll(',', '.'))
        : (RegExp(r'[.,]\d{1,2}$').hasMatch(raw)
              ? null
              : int.tryParse(raw.replaceAll(RegExp(r'[., ]'), '')));
    final amount = value == null ? null : value * scale;
    if (amount == null || amount < 0 || amount > 999999999999) {
      invalidLimit = true;
      continue;
    }
    final limit = amount.round();
    maxAmount = maxAmount == null ? limit : min(maxAmount, limit);
  }
  for (final match in _datePattern.allMatches(text)) {
    final day = int.parse(match[2]!);
    final month = int.parse(match[3]!);
    final year = int.tryParse(match[4] ?? '') ?? planYear;
    if (year == null || year < 1) {
      invalidLimit = true;
      continue;
    }
    final date = DateTime.utc(year, month, day);
    if (date.day != day || date.month != month) {
      invalidLimit = true;
      continue;
    }
    final limit = match[1] == 'truoc'
        ? date.subtract(const Duration(days: 1))
        : date;
    if (latestDeadline == null || limit.isBefore(latestDeadline)) {
      latestDeadline = limit;
    }
  }
  return (
    intent: _classify(text),
    maxAmount: maxAmount,
    latestDeadline: latestDeadline,
    invalidLimit: invalidLimit,
  );
}

bool fitsPlanNote(SavingsPlan plan, PlanIntentMatch note) =>
    !note.invalidLimit &&
    (note.maxAmount == null || plan.amount <= note.maxAmount!) &&
    (note.latestDeadline == null ||
        !plan.deadline.isAfter(note.latestDeadline!));
