import 'dart:async';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../../domain/cloud/browse/browse_result.dart';

final _log = Logger('cloud.browse');

/// The token of one call of the runner. [ended] completes when the call itself
/// has returned, so that what was borrowed for it can be given back.
final class BrowseCallToken extends CancelToken {
  final _ended = Completer<void>();
  Future<void> get ended => _ended.future;
}

/// Runs cloud browse calls against the single viewed account with a 10-second
/// timeout, offline short-circuit, auth-failure reporting and cancellation on
/// account switches.
final class AccountBrowseRunner {
  AccountBrowseRunner({
    required this._networkCost,
    required this._isNeedsLogin,
    required this._reportAuthFailed,
    this._reportReachable,
    this.timeout = defaultTimeout,
    this._createTimer = Timer.new,
  });

  static const Duration defaultTimeout = Duration(seconds: 10);

  final NetworkCostLevel Function() _networkCost;
  final bool Function(String uid) _isNeedsLogin;
  final void Function(String uid) _reportAuthFailed;
  final void Function(String uid)? _reportReachable;
  final Duration timeout;
  final Timer Function(Duration duration, void Function() callback)
  _createTimer;

  String? _viewedUid;
  CancelToken? _viewedToken;
  int _generation = 0;
  bool _disposed = false;

  /// The account currently being browsed, if any.
  String? get viewedUid => _viewedUid;

  /// Monotonically increasing generation bumped on every viewed-account change
  /// and on disposal, preventing A → B → A transitions from reviving stale
  /// requests.
  int get generation => _generation;

  /// Whether this runner has been disposed and rejects all further calls.
  bool get isDisposed => _disposed;

  /// Whether the device currently reports an offline network state.
  bool get isOffline => _networkCost() == NetworkCostLevel.offline;

  /// Whether [uid] is currently flagged as needing re-authentication.
  bool isNeedsLogin(String uid) => _isNeedsLogin(uid);

  /// Returns the current account generation when [uid] is the active viewed
  /// account on a live runner, or null otherwise.
  int? activeGenerationFor(String uid) =>
      (!_disposed && _viewedUid == uid) ? _generation : null;

  /// True when [uid] is still the active viewed account at [generation] and
  /// this runner has not been disposed.
  bool isActive(String uid, int generation) =>
      !_disposed && _viewedUid == uid && _generation == generation;

  /// Rechecks cancellation, active account/generation, login state, and
  /// (when [requireOnline] is true) network availability immediately before
  /// dispatching an adapter call.
  ///
  /// Returns null when the call may proceed, or the [SourceError] to
  /// short-circuit with.
  SourceError? checkBeforeDispatch(
    String uid,
    int generation,
    CancelToken token, {
    bool requireOnline = true,
  }) {
    if (token.isCancelled || !isActive(uid, generation)) {
      return const SourceError(SourceErrorKind.cancelled);
    }
    if (_isNeedsLogin(uid)) {
      return const SourceError(SourceErrorKind.authFailed);
    }
    if (requireOnline && isOffline) {
      return const SourceError(SourceErrorKind.offline);
    }
    return null;
  }

  /// Switches the viewed account, cancelling any in-flight browse calls for
  /// the previously viewed account.
  ///
  /// Only the viewed-account binding should call this; services never switch
  /// the runner's selection on behalf of callers.
  void setViewedAccount(String? uid) {
    if (_disposed || _viewedUid == uid) return;
    _generation++;
    _viewedToken?.cancel();
    _viewedUid = uid;
    _viewedToken = uid == null ? null : CancelToken();
  }

  /// Executes [call] for [uid] under the viewed-account lifecycle.
  ///
  /// Rejects mismatched accounts, null selection, disposed runners, and stale
  /// [expectedGeneration] values before invoking [call]. Set [requireOnline] to
  /// false only for operations that can complete locally without network
  /// access after bounded adapter resolution. For mixed local and remote
  /// operations, [reachedServer] identifies successful network responses.
  Future<BrowseResult<T>> run<T>(
    String uid,
    Future<Result<T, SourceError>> Function(CancelToken cancel) call, {
    required CancelToken cancel,
    int? expectedGeneration,
    bool requireOnline = true,
    bool Function(T value)? reachedServer,
  }) async {
    if (cancel.isCancelled || _disposed || _viewedUid != uid) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final gen = _generation;
    if (expectedGeneration != null && gen != expectedGeneration) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final accountToken = _viewedToken;
    if (accountToken == null || accountToken.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }

    if (_isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }
    if (requireOnline && isOffline) {
      return const BrowseOffline();
    }

    final effective = BrowseCallToken();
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
      if (effective.isCancelled || !isActive(uid, gen)) {
        done.complete(
          const BrowseFailure(SourceError(SourceErrorKind.cancelled)),
        );
        return;
      }
      if (error.kind == SourceErrorKind.offline) {
        done.complete(const BrowseOffline());
        return;
      }
      if (error.kind == SourceErrorKind.authFailed && !_isNeedsLogin(uid)) {
        _reportAuthFailed(uid);
      }
      done.complete(BrowseFailure(error));
    }

    unawaited(
      Future<void>.sync(() async {
        try {
          final result = await call(effective);
          if (done.isCompleted) return;
          if (effective.isCancelled || !isActive(uid, gen)) {
            done.complete(
              const BrowseFailure(SourceError(SourceErrorKind.cancelled)),
            );
            return;
          }
          switch (result) {
            case Ok(:final value):
              if (reachedServer?.call(value) ?? requireOnline) {
                _reportReachable?.call(uid);
              }
              done.complete(BrowseItems(value));
            case Err(:final error):
              handleError(error);
          }
        } on SourceError catch (error) {
          handleError(error);
        } catch (error, stack) {
          if (!done.isCompleted) {
            if (effective.isCancelled || !isActive(uid, gen)) {
              done.complete(
                const BrowseFailure(SourceError(SourceErrorKind.cancelled)),
              );
            } else {
              done.completeError(error, stack);
            }
          }
        } finally {
          effective._ended.complete();
        }
      }),
    );

    try {
      final result = await done.future;
      // Kind and pause only: a source's message may name a chat or a song.
      if (result case BrowseFailure(:final error)
          when error.kind != SourceErrorKind.cancelled) {
        _log.warning(
          'browse failed: ${error.kind.name}, '
          'wait ${error.retryAfter?.inSeconds ?? '-'} s',
        );
      }
      return result;
    } finally {
      timer.cancel();
      removeCaller();
      removeAccount();
    }
  }

  /// Cancels any in-flight calls owned by this runner and permanently disables
  /// further calls.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _viewedToken?.cancel();
    _viewedToken = null;
    _viewedUid = null;
  }
}
