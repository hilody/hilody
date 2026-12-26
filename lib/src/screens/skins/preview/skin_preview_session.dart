import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../../../foundation/result.dart';
import '../../../playback/state/seek_skin_providers.dart' as playback_skin;
import '../../../plugins/domain/install/prepare_result.dart';
import '../../../plugins/domain/skins/skin_install_result.dart';
import '../../../plugins/domain/skins/skin_package.dart';
import '../../../plugins/state/skins/skin_ops.dart';
import '../state/skin_install_and_use_provider.dart';
import 'skin_preview_target.dart';

/// Outcome reported back to `SkinPreviewPage` when an async prepare finishes
/// with a user-facing dialog problem.
sealed class SkinPrepareDialogEvent {
  const SkinPrepareDialogEvent();
}

final class SkinPrepareFailureEvent extends SkinPrepareDialogEvent {
  const SkinPrepareFailureEvent(this.error);
  final PrepareFailure error;
}

final class SkinPrepareHeldProblemEvent extends SkinPrepareDialogEvent {
  const SkinPrepareHeldProblemEvent(this.held);
  final HeldSkinPackage held;
}

/// Owns the held-package download/prepare/install lifecycle and cached decode
/// key for `SkinPreviewPage`.
class SkinPreviewSession extends ChangeNotifier {
  SkinPreviewSession({
    required this.target,
    required this.ops,
    required this.onPrepareDialog,
  });

  final SkinPreviewTarget target;
  final SkinOps ops;
  final Future<void> Function(SkinPrepareDialogEvent event) onPrepareDialog;

  bool _disposed = false;
  SkinPrepareOperation? _prepareOp;
  StreamSubscription<PrepareProgress>? _progressSub;
  PrepareProgress? _progress;
  HeldSkinPackage? _held;
  SkinPackage? _previewPackage;
  String? _previewInstallId;
  String? _consumedToken;
  String? _installedIdAfterInstall;
  bool _preparing = false;
  bool _downloadFailed = false;
  bool _busyAction = false;

  playback_skin.HeldSkinPackage? _decodedHeldKey;
  Object? _decodedSource;
  double _decodedHeldDpr = 1;

  String? get installedIdAfterInstall => _installedIdAfterInstall;
  SkinPackage? get previewPackage => _held?.package ?? _previewPackage;
  String? get previewInstallId => _held?.installId ?? _previewInstallId;
  bool get preparing => _preparing;
  PrepareProgress? get progress => _progress;
  bool get downloadFailed => _downloadFailed;
  bool get busyAction => _busyAction;
  bool get canInstall => _held != null || _previewPackage != null;

  bool get needsPrepare {
    if (_installedIdAfterInstall != null) return false;
    return switch (target) {
      InstalledSkinPreviewTarget() => false,
      CatalogSkinPreviewTarget(:final item) => item.installed == null,
      FileSkinPreviewTarget() => true,
    };
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _clearHeld({bool discard = true}) {
    final previous = _held;
    if (discard && previous != null && previous.token != _consumedToken) {
      ops.discard(previous.token);
    }
    _held = null;
    _decodedHeldKey = null;
    _decodedSource = null;
  }

  void startPrepare({
    SkinPrepareOperation? overrideOp,
    Future<void> Function()? onReadyInstall,
  }) {
    _stopPrepare();
    _progress = null;
    _clearHeld();
    _previewPackage = null;
    _previewInstallId = null;

    final op =
        overrideOp ??
        switch (target) {
          CatalogSkinPreviewTarget(:final item)
              when item.sourceRepoId != null =>
            ops.prepareRepo(item.sourceRepoId!, item.id),
          FileSkinPreviewTarget(:final document) => ops.prepareFile(document),
          _ => null,
        };
    if (op == null) {
      _preparing = false;
      _downloadFailed = true;
      _notify();
      return;
    }
    _prepareOp = op;
    _preparing = true;
    _downloadFailed = false;
    _progressSub = op.progress.listen((progress) {
      _progress = progress;
      _notify();
    });
    _notify();
    unawaited(_awaitPrepare(op, onReadyInstall: onReadyInstall));
  }

  Future<void> _awaitPrepare(
    SkinPrepareOperation op, {
    Future<void> Function()? onReadyInstall,
  }) async {
    final result = await op.result;
    if (_disposed || !identical(_prepareOp, op)) {
      if (result case Ok(:final value)) ops.discard(value.token);
      return;
    }
    switch (result) {
      case Err(:final error):
        if (error is PrepareCancelled) return;
        _preparing = false;
        _notify();
        await onPrepareDialog(SkinPrepareFailureEvent(error));
      case Ok(:final value):
        if (value.problems.isNotEmpty) {
          _preparing = false;
          _notify();
          await onPrepareDialog(SkinPrepareHeldProblemEvent(value));
          return;
        }
        _held = value;
        _previewPackage = value.package;
        _previewInstallId = value.installId;
        _preparing = false;
        _downloadFailed = false;
        _notify();
        if (onReadyInstall != null) unawaited(onReadyInstall());
    }
  }

  /// Stops the running preparation; its answer is dropped. Called on the way
  /// out, before the close animation ends and [dispose] runs.
  void cancelPrepare() {
    _stopPrepare();
    _prepareOp = null;
  }

  void _stopPrepare() {
    _progressSub?.cancel();
    _progressSub = null;
    _prepareOp?.cancel.cancel();
  }

  void markDownloadFailed() {
    _downloadFailed = true;
    _notify();
  }

  void discardHeld(String token) => ops.discard(token);

  SkinPrepareOperation prepareAfterRefresh(HeldSkinPackage held) =>
      ops.prepareAfterRefresh(held);

  Future<(SkinInstallAndUseOutcome, String?)?> installHeld({
    required Future<SkinInstallAndUseOutcome> Function(String token)
    installAndUse,
    required Future<void> Function() onReadyInstall,
  }) async {
    if (_busyAction || _preparing) return null;
    final held = _held;
    if (held == null) {
      startPrepare(onReadyInstall: onReadyInstall);
      return null;
    }
    _busyAction = true;
    _consumedToken = held.token;
    _notify();
    try {
      final outcome = await installAndUse(held.token);
      if (_disposed) return null;
      switch (outcome.result) {
        case SkinInstalled(:final installId):
          _installedIdAfterInstall = installId;
          return (outcome, held.package.manifest.name);
        case SkinInstallRefused():
          // The installer spends the token on refusal too; clear `_held` so a
          // second tap prepares a fresh package instead of hitting tokenExpired.
          _clearHeld(discard: false);
          return (outcome, null);
        case SkinInstallPrepareFailed():
          _clearHeld(discard: false);
          _downloadFailed = true;
          return (outcome, null);
      }
    } catch (_) {
      if (!_disposed) _clearHeld(discard: false);
      rethrow;
    } finally {
      _busyAction = false;
      _notify();
    }
  }

  Future<void> runBusy(Future<void> Function() action) async {
    if (_busyAction) return;
    _busyAction = true;
    _notify();
    try {
      await action();
    } finally {
      _busyAction = false;
      _notify();
    }
  }

  playback_skin.HeldSkinPackage? decodeKeyFor(double dpr) {
    final package = previewPackage;
    final spec = package?.manifest.seekbar;
    if (package == null || spec == null) return null;
    final sourceKey = _held?.token ?? package;
    final norm = playback_skin.normalizeSkinDpr(dpr);
    if (_decodedHeldKey != null &&
        _decodedSource == sourceKey &&
        _decodedHeldDpr == norm) {
      return _decodedHeldKey!;
    }
    _decodedSource = sourceKey;
    _decodedHeldDpr = norm;
    return _decodedHeldKey = playback_skin.HeldSkinPackage(
      spec: spec,
      assets: package.assets,
      dpr: norm,
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _stopPrepare();
    _clearHeld();
    super.dispose();
  }
}
