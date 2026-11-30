import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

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
    this.fromAi = false,
  });

  final PlanAdjustment? choice;
  final String explanation;
  final bool fromAi;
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
    if (priority == PlanAdvicePriority.both) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Kế hoạch hiện tại dự kiến thiếu. Hãy chọn giữ hạn hoặc giữ mức góp để thay đổi một điều kiện.',
      );
    }
    final requested = priority.requested;
    if (requested != null && progress.option(requested) == null) {
      return _unavailable(progress, priority);
    }
    if (endpoint == null) return _unavailable(progress, priority);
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
        return _unavailable(progress, priority);
      }
      if (code == null && data.containsKey('optionId')) {
        return PlanAdviceResult(
          choice: null,
          explanation: explanation.trim(),
          fromAi: true,
        );
      }
      for (final option in PlanAdjustment.values) {
        if (option.wireId == code &&
            progress.option(option) != null &&
            (requested == null || requested == option)) {
          return PlanAdviceResult(
            choice: option,
            explanation: explanation.trim(),
            fromAi: true,
          );
        }
      }
      return _unavailable(progress, priority);
    } on IOException {
      return _unavailable(progress, priority);
    } on TimeoutException {
      return _unavailable(progress, priority);
    } on FormatException {
      return _unavailable(progress, priority);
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

  PlanAdviceResult _unavailable(
    PlanProgress progress,
    PlanAdvicePriority priority,
  ) {
    final option = priority.requested;
    if (option != null && progress.option(option) == null) {
      return const PlanAdviceResult(
        choice: null,
        explanation: 'Ưu tiên này không có phương án khả dụng. Hãy xem các phương án hiện có hoặc đổi điều kiện.',
      );
    }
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
        explanation: 'Chọn một ưu tiên nhanh để nhận gợi ý từ app, hoặc quay lại và tự xem các phương án.',
      ),
    };
  }
}
