import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ReminderNotifications {
  ReminderNotifications() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'reminderTapped') _taps.add(null);
    });
  }

  static const _channel = MethodChannel('vn.hu_tiet_kiem/reminders');
  final _taps = StreamController<void>.broadcast();

  Stream<void> get taps => _taps.stream;

  Future<int?> takeLaunch() => _call<int>('takeLaunch');

  Future<bool> allowed() async => await _call<bool>('allowed') ?? false;

  Future<bool> requestPermission() async =>
      await _call<bool>('requestPermission') ?? false;

  Future<void> openSettings() async => _call<void>('openSettings');

  bool syncFailed = false;

  Future<void> sync([int? jarId, String? owner]) async {
    syncFailed =
        await _call<bool>('sync', {'jarId': jarId, 'owner': owner}) != true;
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      debugPrint('Lỗi thông báo $method: ${error.code}');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    unawaited(_taps.close());
  }
}
