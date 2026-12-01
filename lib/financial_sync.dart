import 'dart:async';

import 'package:flutter/foundation.dart';

import 'account_session.dart';
import 'savings_store.dart';

enum BookStatus {
  disabled,
  checking,
  synced,
  offline,
  remote,
  conflict,
  rejected,
}

class BookSync extends ValueNotifier<BookStatus> {
  BookSync(this.store, this.api, this.session, {required this.onDownloaded})
    : super(BookStatus.disabled) {
    store.onBookChanged = _onLocalChange;
  }

  final SavingsStore store;
  final AccountApi api;
  final AccountSession session;
  final VoidCallback onDownloaded;
  bool enabled = false;
  bool _disposed = false;
  Future<void>? _inProgress;
  Timer? _retry;
  Timer? _debounce;
  bool _editedDuringSync = false;
  BookVersion? _remote;

  Future<void> start() async {
    enabled = await store.bookSyncEnabled();
    if (_disposed) return;
    resume();
  }

  void resume() {
    if (_disposed || !enabled) return;
    _retry ??= Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(sync()),
    );
    unawaited(sync());
  }

  void pause() {
    _retry?.cancel();
    _retry = null;
    _debounce?.cancel();
  }

  Future<void> enable() async {
    await store.enableBookSync();
    if (_disposed) return;
    enabled = true;
    resume();
  }

  Future<void> disable() async {
    pause();
    enabled = false;
    await store.disableBookSync();
    _status(BookStatus.disabled);
  }

  void _onLocalChange() {
    if (!enabled || _disposed) return;
    _editedDuringSync = true;
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 600),
      () => unawaited(sync()),
    );
  }

  void _status(BookStatus status) {
    if (!_disposed) value = status;
  }

  Future<void> sync() {
    if (!enabled || _disposed) return Future.value();
    return _inProgress ??= _run().whenComplete(() {
      _inProgress = null;
      if (_editedDuringSync && !_disposed && enabled) _onLocalChange();
    });
  }

  Future<void> _run() async {
    _editedDuringSync = false;
    try {
      _status(BookStatus.checking);
      final upload = await store.queueBookUpload();
      if (_disposed || !enabled) return;
      final current = await api.refresh(session);
      if (_disposed || !enabled) return;
      final token = current.accessToken;
      if (token == null) throw const AccountFailure('invalid_session');
      if (upload != null) {
        try {
          final revision = await api.uploadBook(token, upload);
          if (_disposed) return;
          await store.acknowledgeBookUpload(upload, revision);
        } on AccountFailure catch (error) {
          if (error.code != 'revision_conflict') rethrow;
        }
      }
      if (_disposed || !enabled) return;
      final remote = await api.downloadBook(token);
      if (_disposed || !enabled) return;
      final local = await store.readBookSync();
      if (_disposed || !enabled) return;
      if (remote.revision < local.base.revision) {
        _status(BookStatus.rejected);
        return;
      }
      _remote = remote;
      if (remote.revision > local.base.revision) {
        _status(
          local.current == local.base.snapshot && local.pending == null
              ? BookStatus.remote
              : BookStatus.conflict,
        );
      } else if (local.pending != null) {
        _status(BookStatus.conflict);
      } else {
        _status(BookStatus.synced);
      }
    } on AccountFailure catch (error) {
      if (!enabled) return;
      _status(
        error.code == 'unavailable' || error.code == 'unconfigured'
            ? BookStatus.offline
            : BookStatus.rejected,
      );
    } catch (_) {
      if (!enabled) return;
      _status(BookStatus.rejected);
    }
  }

  Future<bool> download(
    BookVersion remote,
    BookSyncState reviewed, {
    required bool keepDraft,
  }) async {
    if (_disposed ||
        !enabled ||
        _remote?.revision != remote.revision ||
        _remote?.snapshot != remote.snapshot) {
      return false;
    }
    final updated = await store.downloadBook(
      remote,
      reviewed,
      keepDraft: keepDraft,
    );
    if (updated && !_disposed) {
      _status(BookStatus.synced);
      onDownloaded();
    }
    return updated;
  }

  BookVersion? get remote => _remote;

  @override
  void dispose() {
    _disposed = true;
    store.onBookChanged = null;
    pause();
    super.dispose();
  }
}
