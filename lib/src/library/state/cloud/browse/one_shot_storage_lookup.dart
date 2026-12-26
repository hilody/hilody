import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/cloud/browse/account_browse_runner.dart';
import '../cloud_account_states_impl.dart';
import '../cloud_accounts_providers.dart';

/// Shared one-shot, non-retrying, cancellation- and disposal-safe helper for
/// resolving `cloudStorageProvider(uid)` without leaking container
/// subscriptions or triggering Riverpod retry backoffs.
///
/// Calls without a caller [CancelToken] (such as background cover-import
/// resolution) get a bounded [defaultTimeout] timer sharing the same cleanup.
final class OneShotStorageLookup {
  OneShotStorageLookup(
    this._ref, {
    this.defaultTimeout = AccountBrowseRunner.defaultTimeout,
    this._createTimer = Timer.new,
  }) {
    _ref.onDispose(_dispose);
  }

  final Ref _ref;
  final Duration defaultTimeout;
  final Timer Function(Duration duration, void Function() callback)
  _createTimer;
  bool _disposed = false;
  final _aborts = <void Function()>{};

  /// Resolves the storage of [uid] and borrows it while [body] runs.
  Future<T> use<T>(
    String uid,
    Future<T> Function(StorageProvider storage) body, {
    CancelToken? cancel,
  }) async {
    void Function()? end;
    try {
      final storage = await resolve(
        uid,
        cancel: cancel,
        // In the listener: the storage is given back once nobody listens.
        onValue: (storage) => end = _borrow(storage),
      );
      return await body(storage);
    } finally {
      end?.call();
    }
  }

  // Without connections nothing was opened (a test that overrides the storage).
  void Function() _borrow(StorageProvider storage) =>
      _ref.exists(cloudServicesProvider)
      ? _ref.read(cloudServicesProvider).connections.borrow(storage)
      : () {};

  Future<StorageProvider> resolve(
    String uid, {
    CancelToken? cancel,
    Duration? timeout,
    void Function(StorageProvider storage)? onValue,
  }) async {
    if (_disposed || (cancel?.isCancelled ?? false)) {
      throw const SourceError(SourceErrorKind.cancelled);
    }

    final effectiveTimeout =
        timeout ?? (cancel == null ? defaultTimeout : null);
    final done = Completer<StorageProvider>();
    ProviderSubscription<AsyncValue<StorageProvider>>? sub;
    void Function()? removeCancel;
    Timer? timer;

    late final void Function() abort;

    void cleanup() {
      _aborts.remove(abort);
      timer?.cancel();
      timer = null;
      removeCancel?.call();
      removeCancel = null;
      final current = sub;
      sub = null;
      current?.close();
    }

    abort = () {
      if (!done.isCompleted) {
        done.completeError(const SourceError(SourceErrorKind.cancelled));
      }
      cleanup();
    };

    _aborts.add(abort);
    if (cancel != null) {
      removeCancel = cancel.listen(abort);
    }
    if (effectiveTimeout != null) {
      timer = _createTimer(effectiveTimeout, () {
        if (!done.isCompleted) {
          done.completeError(const SourceError(SourceErrorKind.timeout));
        }
        cleanup();
      });
    }

    if (_disposed || (cancel?.isCancelled ?? false)) {
      abort();
      return done.future;
    }
    if (done.isCompleted) {
      cleanup();
      return done.future;
    }

    try {
      var isInitial = true;
      sub = _ref.container.listen<AsyncValue<StorageProvider>>(
        cloudStorageProvider(uid),
        (_, next) {
          final initial = isInitial;
          isInitial = false;
          if (done.isCompleted) return;
          if (next.isLoading) {
            if (!initial && next.hasError && next.retrying) {
              done.completeError(next.error!, next.stackTrace);
              cleanup();
            }
            return;
          }
          if (next.hasError) {
            done.completeError(next.error!, next.stackTrace);
            cleanup();
          } else if (next.hasValue) {
            try {
              onValue?.call(next.requireValue);
              done.complete(next.requireValue);
            } on SourceError catch (e, s) {
              done.completeError(e, s);
            }
            cleanup();
          }
        },
        fireImmediately: true,
      );
      if (done.isCompleted) {
        cleanup();
      }
      return await done.future;
    } finally {
      cleanup();
    }
  }

  void _dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final abort in _aborts.toList()) {
      abort();
    }
    _aborts.clear();
  }
}
