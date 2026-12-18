import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../platform/domain/document_picker.dart';
import '../../data/install/remover.dart';
import '../../data/skins/skin_actions.dart';
import '../../data/skins/skin_activity.dart';
import '../../data/skins/skin_held_packages.dart';
import '../../domain/install/prepare_result.dart';
import '../../domain/install/repo_results.dart';
import '../../domain/net/address_rules.dart';
import '../../domain/net/fetch_failure.dart';
import '../../domain/skins/skin_install_result.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../plugin_services_provider.dart';
import 'skin_services_provider.dart';
import 'skin_store_providers.dart';

// Screens read these data-layer result types through this file so `screens/`
// never imports `plugins/data/`.
export '../../data/install/remover.dart' show RemoveResult;
export '../../data/skins/skin_activity.dart'
    show SkinActivitySnapshot, SkinUpdateAllState, SkinUpdateOutcome;

final _log = Logger('skin_store_ops');

/// Official Hilody skins catalog URL offered in the empty skin store and in
/// the empty Repositories page when opened from the skin store (D3).
const String hilodySkinsRepoUrl =
    'https://raw.githubusercontent.com/hilody/hilody-skins/main/skins.json';

/// True when [repoUrl] points to the official Hilody skins repository (whose
/// cards and Preview panel omit the "Từ {repo}" attribution).
bool isHilodySkinRepo(String? repoUrl) =>
    repoUrl != null && repoUrl.trim().toLowerCase() == hilodySkinsRepoUrl;

/// Maps a repository refresh [RepoError] to the matching [PrepareFailure] kind
/// (mirroring `catalog_fetch.dart`'s `FetchFailure -> RepoError` mapping).
PrepareFailure prepareFailureOfRepoError(RepoError error) => switch (error) {
  RepoError.cancelled => const PrepareCancelled(),
  RepoError.timeout => const DownloadFailed(
    FetchFailure(FetchFailureKind.timeout),
  ),
  RepoError.tooLarge => const DownloadFailed(
    FetchFailure(FetchFailureKind.tooLarge),
  ),
  RepoError.badStatus => const DownloadFailed(
    FetchFailure(FetchFailureKind.badStatus),
  ),
  RepoError.invalidUrl => const DownloadFailed(
    FetchFailure(FetchFailureKind.invalidUrl),
  ),
  RepoError.needsHttps => const DownloadFailed(
    FetchFailure(
      FetchFailureKind.blockedAddress,
      reason: AddressProblem.publicNeedsHttps,
    ),
  ),
  RepoError.blocked => const DownloadFailed(
    FetchFailure(FetchFailureKind.blockedAddress),
  ),
  RepoError.network => const DownloadFailed(
    FetchFailure(FetchFailureKind.network),
  ),
  RepoError.notACatalog ||
  RepoError.duplicate ||
  RepoError.storageFailed => const PrepareUnexpected(),
};

/// What the skin store and Xem thử screens do to packages and installed skins.
/// Screens depend on this interface only; tests replace it. No method throws.
abstract interface class SkinOps {
  /// Runs once per open of the skin store: refreshes stale repositories.
  Future<void> onOpen();

  /// Downloads and validates a catalog skin into memory (size cap, sha256,
  /// `skin.json` reader, SKINDEC).
  SkinPrepareOperation prepareRepo(int repoId, String skinId);

  /// Reads and validates a picked `.zip` skin file into memory.
  SkinPrepareOperation prepareFile(PickedDocument doc);

  /// Refreshes the repository of a mismatching [held] package, then prepares
  /// the entry again.
  SkinPrepareOperation prepareAfterRefresh(HeldSkinPackage held);

  /// Drops the held skin package under [token] when leaving Xem thử without
  /// installing.
  void discard(String token);

  /// Installs the exact held bytes under [token].
  Future<SkinInstallResult> install(String token);

  /// Updates an installed repository skin in place.
  Future<SkinInstallResult> update(String installId);

  /// Updates every eligible installed skin one by one.
  Future<SkinUpdateAllState> updateAll();

  /// Removes an installed skin.
  Future<RemoveResult> remove(String installId);

  /// Reads one referenced asset file of an installed skin package folder.
  Future<Uint8List?> readInstalledAsset(
    String installId,
    String packageDir,
    String name,
  );
}

class _ServiceSkinOps implements SkinOps {
  _ServiceSkinOps(this._ref);

  final Ref _ref;

  SkinActions get _actions => _ref.read(skinActionsProvider);
  SkinHeldPackages get _held => _ref.read(skinServicesProvider).held;

  @override
  Future<void> onOpen() async {
    try {
      await _ref.read(pluginServicesProvider).refresher.refreshStale();
    } on Object catch (error) {
      _log.warning('Skin store open refresh failed: ${error.runtimeType}');
    }
  }

  @override
  SkinPrepareOperation prepareRepo(int repoId, String skinId) =>
      _held.prepareFromRepo(repoId, skinId);

  @override
  SkinPrepareOperation prepareFile(PickedDocument doc) =>
      _held.prepareFromFile(doc);

  @override
  SkinPrepareOperation prepareAfterRefresh(HeldSkinPackage held) {
    final source = held.source;
    if (source is! RepoSkinSource || source.repoId == null) {
      return _failedPrepare(const EntryGone());
    }
    final cancel = CancelToken();
    final progress = StreamController<PrepareProgress>.broadcast();
    final repoId = source.repoId!;
    final skinId = source.skinId;
    final result = () async {
      try {
        final refreshed = await _ref
            .read(pluginServicesProvider)
            .refresher
            .refresh(repoId);
        if (cancel.isCancelled) {
          return const Err<HeldSkinPackage, PrepareFailure>(PrepareCancelled());
        }
        if (refreshed == null) {
          return const Err<HeldSkinPackage, PrepareFailure>(EntryGone());
        }
        if (refreshed.error case final error?) {
          return Err<HeldSkinPackage, PrepareFailure>(
            prepareFailureOfRepoError(error),
          );
        }
        final op = _held.prepareFromRepo(repoId, skinId);
        final unlisten = cancel.listen(op.cancel.cancel);
        final sub = op.progress.listen((p) {
          if (!progress.isClosed) progress.add(p);
        });
        try {
          return await op.result;
        } finally {
          unlisten();
          await sub.cancel();
        }
      } on Object catch (error) {
        _log.warning('Skin refresh-and-retry failed: ${error.runtimeType}');
        return const Err<HeldSkinPackage, PrepareFailure>(PrepareUnexpected());
      }
    }().whenComplete(progress.close);
    return SkinPrepareOperation(cancel, progress.stream, result);
  }

  @override
  void discard(String token) => _held.discard(token);

  @override
  Future<SkinInstallResult> install(String token) =>
      _actions.installer.install(token);

  @override
  Future<SkinInstallResult> update(String installId) =>
      _actions.updater.update(installId);

  @override
  Future<SkinUpdateAllState> updateAll() => _actions.updateAll.run();

  @override
  Future<RemoveResult> remove(String installId) =>
      _actions.remover.remove(installId);

  @override
  Future<Uint8List?> readInstalledAsset(
    String installId,
    String packageDir,
    String name,
  ) => _ref.read(skinFilesProvider).readAssetAt(installId, packageDir, name);

  SkinPrepareOperation _failedPrepare(PrepareFailure failure) =>
      SkinPrepareOperation(
        CancelToken(),
        const Stream.empty(),
        Future.value(Err(failure)),
      );
}

final skinOpsProvider = Provider<SkinOps>(_ServiceSkinOps.new);
