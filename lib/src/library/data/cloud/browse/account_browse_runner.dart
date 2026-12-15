import 'dart:async';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../platform/domain/network_cost.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/cloud/browse/browse_result.dart';

/// Runs cloud browse calls against the single viewed account with a 10-second
/// timeout, offline short-circuit, auth-failure reporting and cancellation on
/// account switches.
final class AccountBrowseRunner {
  AccountBrowseRunner({
    required this._networkCost,
    required this._isNeedsLogin,
    required this._reportAuthFailed,
    this.timeout = defaultTimeout,
    this._createTimer = Timer.new,
  });

  static const Duration defaultTimeout = Duration(seconds: 10);

  final NetworkCostLevel Function() _networkCost;
  final bool Function(String uid) _isNeedsLogin;
  final void Function(String uid) _reportAuthFailed;
  final Duration timeout;
  final Timer Function(Duration duration, void Function() callback)
  _createTimer;

  String? _viewedUid;
  CancelToken? _viewedToken;

  /// The account currently being browsed, if any.
  String? get viewedUid => _viewedUid;

  /// Whether [uid] is currently flagged as needing re-authentication.
  bool isNeedsLogin(String uid) => _isNeedsLogin(uid);

  /// Switches the viewed account, cancelling any in-flight browse calls for
  /// the previously viewed account.
  void setViewedAccount(String? uid) {
    if (_viewedUid == uid) return;
    _viewedToken?.cancel();
    _viewedUid = uid;
    _viewedToken = uid == null ? null : CancelToken();
  }

  /// Executes [call] for [uid] under the viewed-account lifecycle.
  Future<BrowseResult<T>> run<T>(
    String uid,
    Future<Result<T, SourceError>> Function(CancelToken cancel) call, {
    required CancelToken cancel,
  }) async {
    if (cancel.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }

    if (_viewedUid != uid) {
      setViewedAccount(uid);
    }
    final accountToken = _viewedToken!;

    if (_isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }
    if (_networkCost() == NetworkCostLevel.offline) {
      return const BrowseOffline();
    }

    final effective = CancelToken();
    final done = Completer<BrowseResult<T>>();

    void onCancelled() {
      effective.cancel();
      if (!done.isCompleted) {
        done.complete(
          const BrowseFailure(SourceError(SourceErrorKind.cancelled)),
        );
      }
    }

    final removeCaller = cancel.listen(onCancelled);
    final removeAccount = accountToken.listen(onCancelled);

    final timer = _createTimer(timeout, () {
      effective.cancel();
      if (!done.isCompleted) {
        done.complete(
          const BrowseFailure(SourceError(SourceErrorKind.timeout)),
        );
      }
    });

    void handleError(SourceError error) {
      if (done.isCompleted) return;
      if (error.kind == SourceErrorKind.offline) {
        done.complete(const BrowseOffline());
        return;
      }
      if (error.kind == SourceErrorKind.authFailed) {
        _reportAuthFailed(uid);
      }
      done.complete(BrowseFailure(error));
    }

    unawaited(
      Future<void>.sync(() async {
        try {
          final result = await call(effective);
          if (done.isCompleted) return;
          switch (result) {
            case Ok(:final value):
              done.complete(BrowseItems(value));
            case Err(:final error):
              handleError(error);
          }
        } on SourceError catch (error) {
          handleError(error);
        } catch (error, stack) {
          if (!done.isCompleted) {
            done.completeError(error, stack);
          }
        }
      }),
    );

    try {
      return await done.future;
    } finally {
      timer.cancel();
      removeCaller();
      removeAccount();
    }
  }

  /// Cancels any in-flight calls owned by this runner.
  void dispose() {
    _viewedToken?.cancel();
    _viewedToken = null;
    _viewedUid = null;
  }
}
