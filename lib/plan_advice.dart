import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'plan_advice_intent.dart';
import 'savings_plan.dart';

const defaultPlanAdviceUrl = String.fromEnvironment('SAVINGS_ADVICE_URL');
const planAdviceMaxNote = 240;

Uri? parsePlanAdviceEndpoint(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.hasQuery ||
      uri.path.isEmpty) {
    return null;
  }
  if (uri.scheme == 'https') return uri;
  if (kDebugMode &&
      uri.scheme == 'http' &&
      (uri.host == '127.0.0.1' || uri.host == 'localhost')) {
    return uri;
  }
  return null;
}

extension PlanAdviceOption on PlanAdjustment {
  String get wireId => switch (this) {
    PlanAdjustment.keepDeadline => 'keep_deadline',
    PlanAdjustment.keepAmount => 'keep_amount',
  };
}

enum PlanAdvicePriority {
  deadline('Ưu tiên hạn', 'keep_deadline', PlanAdjustment.keepDeadline),
  amount('Ưu tiên mức góp', 'keep_amount', PlanAdjustment.keepAmount),
  both('Giữ cả hai', 'keep_both'),
  describe('Tự mô tả', 'describe');

  const PlanAdvicePriority(this.label, this.wireId, [this.requested]);

  final String label;
  final String wireId;
  final PlanAdjustment? requested;
}

class PlanAdviceResult {
  const PlanAdviceResult({
    required this.choice,
    required this.explanation,
    this.fromApi = false,
  });

  final PlanAdjustment? choice;
  final String explanation;
  final bool fromApi;
}

class PlanAdviceService {
  const PlanAdviceService();

  static final _unsafeExplanation = RegExp(
    r'[0-9$€₫]|\bvnd\b|đồng|https?:|www\.',
    caseSensitive: false,
  );

  Future<PlanAdviceResult> request({
    required Uri? endpoint,
    required PlanProgress progress,
    required PlanAdvicePriority priority,
    required String note,
  }) async {
    if (progress.remaining == 0) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Hũ đã đạt mục tiêu. Bạn có thể giữ lịch hiện tại hoặc đặt mục tiêu mới.',
      );
    }
    if (progress.shortfall == 0) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Hũ đang đúng tiến độ với mức góp hiện tại. Tiếp tục góp theo lịch để đạt mục tiêu.',
      );
    }
    final understood = priority == PlanAdvicePriority.describe
        ? interpretPlanNote(
            note,
            planYear:
                (progress.keepDeadline ?? progress.keepAmount)?.deadline.year,
          )
        : null;
    final local = _advise(progress, priority, understood);
    final requested = priority.requested;
    if (endpoint == null ||
        priority == PlanAdvicePriority.both ||
        understood?.intent == PlanIntent.both ||
        understood?.invalidLimit == true ||
        (requested != null && progress.option(requested) == null) ||
        (progress.keepDeadline == null && progress.keepAmount == null)) {
      return local;
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final data = await _fetch(
        client,
        endpoint,
        progress,
        priority,
        note,
      ).timeout(const Duration(seconds: 9));
      final code = data['optionId'];
      final explanation = data['explanation'];
      if (explanation is! String ||
          explanation.trim().isEmpty ||
          explanation.length > 220 ||
          _unsafeExplanation.hasMatch(explanation)) {
        return local;
      }
      if (code == null && data.containsKey('optionId')) {
        return PlanAdviceResult(
          choice: null,
          explanation: explanation.trim(),
          fromApi: true,
        );
      }
      for (final option in PlanAdjustment.values) {
        final plan = progress.option(option);
        if (option.wireId == code &&
            plan != null &&
            (understood == null || fitsPlanNote(plan, understood)) &&
            (requested == null || requested == option)) {
          return PlanAdviceResult(
            choice: option,
            explanation: explanation.trim(),
            fromApi: true,
          );
        }
      }
      return local;
    } on IOException {
      return local;
    } on TimeoutException {
      return local;
    } on FormatException {
      return local;
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _fetch(
    HttpClient client,
    Uri endpoint,
    PlanProgress progress,
    PlanAdvicePriority priority,
    String note,
  ) async {
    final request = await client.postUrl(endpoint);
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.write(
      jsonEncode({
        'priority': priority.wireId,
        'note': priority == PlanAdvicePriority.describe ? note.trim() : '',
        'shortfall': progress.shortfall,
        'periods': progress.periods,
        'options': [
          for (final option in PlanAdjustment.values)
            if (progress.option(option) case final plan?)
              {
                'id': option.wireId,
                'amount': plan.amount,
                'deadline': plan.deadline.toIso8601String().substring(0, 10),
              },
        ],
      }),
    );
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw const HttpException('Advice unavailable');
    }
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 8192) {
        throw const FormatException('Advice response too large');
      }
      bytes.addAll(chunk);
    }
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, Object?>) {
      throw const FormatException('Invalid advice response');
    }
    return value;
  }

  PlanAdviceResult _advise(
    PlanProgress progress,
    PlanAdvicePriority priority,
    PlanIntentMatch? understood,
  ) {
    if (priority == PlanAdvicePriority.both ||
        understood?.intent == PlanIntent.both) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Giữ cả ngày hạn và mức góp sẽ còn thiếu tiền. Hãy chọn điều bạn có thể thay đổi.',
      );
    }
    if (understood?.invalidLimit == true) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Hãy ghi lại giới hạn bằng số tiền hoặc ngày cụ thể để mình kiểm tra phương án.',
      );
    }
    final candidates = [
      for (final option in PlanAdjustment.values)
        if (progress.option(option) case final plan?)
          if (understood == null || fitsPlanNote(plan, understood)) option,
    ];
    if (candidates.isEmpty) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Chưa có phương án đáp ứng các điều kiện hiện tại. Hãy xem lại thời hạn hoặc giới hạn mức góp.',
      );
    }
    final preferred =
        priority.requested ??
        switch (understood?.intent) {
          PlanIntent.deadline => PlanAdjustment.keepDeadline,
          PlanIntent.amount => PlanAdjustment.keepAmount,
          _ => null,
        };
    if (preferred != null && !candidates.contains(preferred)) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Phương án theo ưu tiên của bạn chưa đáp ứng các điều kiện hiện tại. Hãy thử thay đổi một điều kiện.',
      );
    }
    final option =
        preferred ?? (candidates.length == 1 ? candidates.single : null);
    return switch (option) {
      PlanAdjustment.keepDeadline => const PlanAdviceResult(
        choice: PlanAdjustment.keepDeadline,
        explanation: 'Giữ ngày hạn bằng cách tăng mức góp mỗi kỳ. Bạn có thể xem mức góp mới trước khi xác nhận.',
      ),
      PlanAdjustment.keepAmount => const PlanAdviceResult(
        choice: PlanAdjustment.keepAmount,
        explanation: 'Giữ mức góp bằng cách kéo dài lịch đến kỳ đủ mục tiêu. Bạn có thể xem ngày hạn mới trước khi xác nhận.',
      ),
      null => const PlanAdviceResult(
        choice: null,
        explanation: 'Bạn muốn mua đúng ngày hay giữ số tiền góp mỗi kỳ? Chọn một ưu tiên hoặc ghi rõ điều bạn có thể thay đổi.',
      ),
    };
  }
}
