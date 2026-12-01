import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'savings_store.dart';

final _accountId = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

class AccountProfile {
  const AccountProfile(this.id, this.email, this.name);

  factory AccountProfile.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['id'] is! String ||
        !_accountId.hasMatch(value['id'] as String) ||
        value['email'] is! String ||
        value['name'] is! String) {
      throw const FormatException('Invalid profile');
    }
    return AccountProfile(
      value['id'] as String,
      value['email'] as String,
      value['name'] as String,
    );
  }

  final String id;
  final String email;
  final String name;

  Map<String, String> toJson() => {'id': id, 'email': email, 'name': name};
}

class AccountSession {
  const AccountSession({
    required this.user,
    required this.refreshToken,
    required this.expiresAt,
    required this.accessToken,
  });

  factory AccountSession.fromJson(Map<String, dynamic> data) {
    final refresh = data['refreshToken'];
    final expiry = data['expiresAt'];
    final access = data['accessToken'];
    if (refresh is! String ||
        !RegExp(r'^[\w-]{43}$').hasMatch(refresh) ||
        expiry is! int ||
        expiry <= 0 ||
        (access != null && access is! String)) {
      throw const FormatException('Invalid session');
    }
    return AccountSession(
      user: AccountProfile.fromJson(data['user']),
      refreshToken: refresh,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(expiry),
      accessToken: access as String?,
    );
  }

  final AccountProfile user;
  final String refreshToken;
  final DateTime expiresAt;
  final String? accessToken;

  bool get expired => !expiresAt.isAfter(DateTime.now());

  Map<String, Object> toStorage(String origin) => {
    'origin': origin,
    'user': user.toJson(),
    'refreshToken': refreshToken,
    'expiresAt': expiresAt.millisecondsSinceEpoch,
  };
}

class AccountFailure implements Exception {
  const AccountFailure(this.code);

  final String code;

  String get message => switch (code) {
    'incorrect_credentials' => 'Email hoặc mật khẩu chưa đúng.',
    'invalid_credentials' => 'Kiểm tra email, tên và mật khẩu từ 8 ký tự.',
    'email_in_use' => 'Email này đã được đăng ký.',
    'invalid_session' ||
    'session_required' => 'Phiên đăng nhập đã hết. Hãy đăng nhập lại.',
    'try_later' => 'Có quá nhiều lượt thử. Vui lòng đợi một phút.',
    'unconfigured' => 'Bản này chưa được cấu hình địa chỉ dịch vụ tài khoản.',
    'unavailable' => 'Không kết nối được máy chủ tài khoản. Bạn có thể tiếp tục sử dụng dữ liệu ngoại tuyến.',
    _ => 'Không hoàn tất được thao tác tài khoản. Hãy thử lại.',
  };
}

class AccountApi {
  AccountApi() : endpoint = _endpoint();

  final Uri? endpoint;
  String get origin => endpoint?.origin ?? '';

  static Uri? _endpoint() {
    const configured = String.fromEnvironment('ACCOUNT_API_URL');
    final address = configured.isNotEmpty
        ? configured
        : (kDebugMode ? 'http://127.0.0.1:8788' : '');
    final uri = Uri.tryParse(address);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/') ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return uri.scheme == 'https' ||
            (kDebugMode &&
                uri.scheme == 'http' &&
                const {'127.0.0.1', 'localhost'}.contains(uri.host))
        ? uri
        : null;
  }

  Future<AccountSession> signIn(
    String email,
    String password, {
    String? name,
  }) async {
    final route = name == null ? '/v1/auth/login' : '/v1/auth/register';
    final data = await _request(
      'POST',
      route,
      body: {'email': email, 'password': password, 'name': ?name},
    );
    return AccountSession.fromJson(data);
  }

  Future<AccountSession> refresh(AccountSession local) async {
    final data = await _request(
      'POST',
      '/v1/auth/refresh',
      body: {'refreshToken': local.refreshToken},
    );
    final next = AccountSession.fromJson(data);
    if (next.user.id != local.user.id) {
      throw const AccountFailure('invalid_session');
    }
    return next;
  }

  Future<void> logout(AccountSession local) async {
    await _request(
      'POST',
      '/v1/auth/logout',
      body: {'refreshToken': local.refreshToken},
    );
  }

  Future<BookVersion> downloadBook(String accessToken) async =>
      BookVersion.fromResponse(
        await _request('GET', '/v2/ledger', token: accessToken),
      );

  Future<int> uploadBook(String accessToken, BookUpload upload) async {
    final body = upload.toRequest();
    final version =
        (body['book'] as Map<String, dynamic>).containsKey('book_features')
        ? 2
        : 1;
    final data = await _request(
      'PUT',
      '/v$version/ledger',
      token: accessToken,
      body: body,
    );
    final revision = data['revision'];
    if (revision is! int) throw const FormatException('Invalid sync response');
    return revision;
  }

  Future<Map<String, dynamic>> groupRequest(
    AccountSession session,
    String path, {
    Map<String, Object?>? command,
  }) async {
    final refreshed = await refresh(session);
    return _request(
      command == null ? 'GET' : 'POST',
      '/v1/groups$path',
      token: refreshed.accessToken,
      body: command,
    );
  }

  Future<AccountSession> rename(AccountSession local, String name) async {
    final current = await refresh(local);
    final data = await _request(
      'PATCH',
      '/v1/profiles/${local.user.id}',
      token: current.accessToken,
      body: {'name': name},
    );
    final user = AccountProfile.fromJson(data['user']);
    if (user.id != local.user.id) throw const AccountFailure('invalid_session');
    return AccountSession(
      user: user,
      refreshToken: current.refreshToken,
      expiresAt: current.expiresAt,
      accessToken: current.accessToken,
    );
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, Object?>? body,
    String? token,
  }) async {
    final target = endpoint?.replace(path: path);
    if (target == null) throw const AccountFailure('unconfigured');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      return await (() async {
        final request = await client.openUrl(method, target);
        request.followRedirects = false;
        if (body != null) request.headers.contentType = ContentType.json;
        if (token != null) {
          request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        if (body != null) {
          final bytes = utf8.encode(jsonEncode(body));
          if (bytes.length > bookSyncRequestLimit) {
            throw const AccountFailure('body_too_large');
          }
          request.add(bytes);
        }
        final response = await request.close();
        const maxResponseBytes = bookSyncRequestLimit + 1024;
        var received = 0;
        final bounded = response.map((chunk) {
          received += chunk.length;
          if (received > maxResponseBytes) {
            throw const AccountFailure('body_too_large');
          }
          return chunk;
        });
        final json = await utf8.decoder.bind(bounded).join();
        final data = jsonDecode(json);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          final code = data is Map ? data['error'] : null;
          throw AccountFailure(code is String ? code : 'service_error');
        }
        if (data is! Map<String, dynamic>) {
          throw const FormatException('Invalid response');
        }
        return data;
      })().timeout(const Duration(seconds: 7));
    } on IOException {
      throw const AccountFailure('unavailable');
    } on TimeoutException {
      throw const AccountFailure('unavailable');
    } on FormatException {
      throw const AccountFailure('service_error');
    } finally {
      client.close(force: true);
    }
  }
}

class AccountVault {
  static const _channel = MethodChannel('vn.hu_tiet_kiem/session');

  Future<AccountSession?> read(String origin) async {
    final raw = await _channel.invokeMethod<String>('read');
    if (raw == null) return null;
    try {
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic> ||
          data['origin'] != origin ||
          origin.isEmpty) {
        return null;
      }
      return AccountSession.fromJson(data);
    } on FormatException {
      await clear();
      return null;
    }
  }

  Future<void> save(AccountSession session, String origin) => _channel
      .invokeMethod<void>('save', jsonEncode(session.toStorage(origin)));

  Future<void> clear() => _channel.invokeMethod<void>('clear');

  Future<void> activate(AccountSession? session) =>
      _channel.invokeMethod<void>('activate', {
        'owner': session?.user.id,
        'expiresAt': session?.expiresAt.millisecondsSinceEpoch,
      });
}
