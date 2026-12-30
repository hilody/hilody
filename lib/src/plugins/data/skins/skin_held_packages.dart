import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../platform/domain/document_picker.dart';
import '../../domain/install/prepare_result.dart';
import '../../domain/net/net_policy.dart';
import '../../domain/package/package_problem.dart';
import '../../domain/skins/catalog_skin_entry.dart';
import '../../domain/skins/skin_install_id.dart';
import '../../domain/skins/skin_install_result.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../../domain/skins/skin_limits.dart';
import '../../domain/skins/skin_package.dart';
import '../../domain/skins/skin_package_reader.dart';
import '../install/held_token_store.dart';
import '../install/package_sources.dart';
import '../repos/catalog_cache.dart';
import '../repos/repo_refresher.dart';
import '../store/plugin_repo_rows.dart';
import 'skin_rows.dart';

final _log = Logger('skin_held');

/// Reads a skin zip off the UI isolate (up to 1 MiB).
Future<Result<SkinPackage, PackageProblem>> readSkinPackageInIsolate(
  Uint8List bytes,
) => Isolate.run(() => readSkinPackage(bytes));

typedef _Emit = void Function(PrepareProgress progress);

/// Downloads or reads a skin `.zip`, validates its manifest/assets/previews in
/// an isolate, runs SKINDEC (D7) on every referenced image and Lottie asset,
/// verifies catalog `size` + `sha256` (for repository installs), and holds it
/// under a short-lived token. Nothing is written to disk or DB here.
class SkinHeldPackages {
  SkinHeldPackages({
    required this._sources,
    required this._decoder,
    required this._rows,
    required this._repoRows,
    required this._catalogs,
    this.refreshRepo,
    RetryGate? retryGate,
    HeldTokenStore<HeldSkinPackage>? tokens,
    Future<Result<SkinPackage, PackageProblem>> Function(Uint8List)? reader,
  }) : _retryGate = retryGate ?? RetryGate(),
       _tokens = tokens ?? HeldTokenStore(),
       _reader = reader ?? readSkinPackageInIsolate;

  final PackageSources _sources;
  final SkinAssetDecoder _decoder;
  final SkinRows _rows;
  final PluginRepoRows _repoRows;
  final CatalogCache _catalogs;
  final RetryGate _retryGate;
  final HeldTokenStore<HeldSkinPackage> _tokens;
  final Future<Result<SkinPackage, PackageProblem>> Function(Uint8List) _reader;

  /// Refreshes one repository's catalog, for a package that differs from it.
  final Future<Object?> Function(int repoId)? refreshRepo;

  HeldSkinPackage? take(String token) => _tokens.take(token);
  HeldSkinPackage? peek(String token) => _tokens.peek(token);
  void discard(String token) => _tokens.discard(token);

  /// A package that differs from its entry is tried once more from a freshly
  /// loaded list: right after a repository changed, the server may still give
  /// the old copy of one of the two.
  SkinPrepareOperation prepareFromRepo(
    int repoId,
    String skinId, {
    SkinRowGeneration? expectedGeneration,
  }) => _operation((cancel, emit) async {
    Future<Result<HeldSkinPackage, PrepareFailure>> attempt() => _fromRepo(
      repoId,
      skinId,
      cancel,
      emit,
      expectedGeneration: expectedGeneration,
    );
    final first = await attempt();
    final refresh = refreshRepo;
    if (refresh == null ||
        first is! Ok<HeldSkinPackage, PrepareFailure> ||
        !first.value.problems.any((p) => p is SkinCatalogDiffers) ||
        cancel.isCancelled ||
        !_retryGate.claim(repoId)) {
      return first;
    }
    _tokens.discard(first.value.token);
    // Still a download for the reader: the run stays cancellable.
    emit(const PrepareProgress(PrepareStage.downloading));
    try {
      await refresh(repoId);
    } on Object catch (error) {
      _log.warning('Refresh before retry failed: ${error.runtimeType}');
    }
    if (cancel.isCancelled) return const Err(PrepareCancelled());
    return attempt();
  });

  SkinPrepareOperation prepareFromFile(
    PickedDocument doc, {
    String? expectedInstallId,
    SkinRowGeneration? expectedGeneration,
  }) => _operation((cancel, emit) async {
    var capturedGen = expectedGeneration;
    if (expectedInstallId != null && capturedGen == null) {
      capturedGen = skinRowGenerationOf(await _rows.byId(expectedInstallId));
    }
    if (cancel.isCancelled) return const Err(PrepareCancelled());
    final bytes = await _sources.fromFile(doc, maxBytes: maxSkinPackageBytes);
    return _build(
      bytes,
      FileSkinSource(doc.name),
      null,
      cancel,
      emit,
      expectedInstallId: expectedInstallId,
      capturedGeneration: capturedGen,
    );
  });

  Future<Result<HeldSkinPackage, PrepareFailure>> _fromRepo(
    int repoId,
    String skinId,
    CancelToken cancel,
    _Emit emit, {
    SkinRowGeneration? expectedGeneration,
  }) async {
    final repo = await _repoRows.byId(repoId);
    if (repo == null) return const Err(EntryGone());
    final entry = _catalogs.skinEntryOf(repo, skinId);
    if (entry == null) return const Err(EntryGone());
    if (entry.needsNewerApp) {
      return const Err(EntryNeedsNewerApp());
    }
    final installId = repoSkinInstallId(repo.url, skinId);
    // Capture source and row generation BEFORE downloading so removal,
    // same-URL re-add, catalog changes, or row removal/revival during download
    // are caught atomically inside the final write transaction.
    final repoGen = RepoSourceGeneration(
      repoId: repo.id,
      repoUrl: repo.url,
      skinId: entry.id,
      version: entry.version,
      schema: entry.schema,
      parts: entry.parts,
      path: entry.path,
      size: entry.size,
      sha256: entry.sha256,
    );
    final beforeRow = await _rows.byId(installId);
    final capturedGen = expectedGeneration ?? skinRowGenerationOf(beforeRow);
    if (cancel.isCancelled) return const Err(PrepareCancelled());

    final bytes = await _sources.fromRepo(
      repo,
      entry.path,
      entry.size,
      policy: NetPolicy.skinPackage,
      cancel: cancel,
      onProgress: _downloading(emit),
    );
    return _build(
      bytes,
      RepoSkinSource(repoId: repo.id, repoUrl: repo.url, skinId: skinId),
      entry,
      cancel,
      emit,
      expectedInstallId: installId,
      capturedGeneration: capturedGen,
      capturedOrigin: beforeRow != null && beforeRow.isLive
          ? beforeRow.heldSource
          : null,
      repoGeneration: repoGen,
    );
  }

  Future<Result<HeldSkinPackage, PrepareFailure>> _build(
    Result<Uint8List, PrepareFailure> got,
    SkinHeldSource source,
    CatalogSkinEntry? entry,
    CancelToken cancel,
    _Emit emit, {
    String? expectedInstallId,
    SkinRowGeneration? capturedGeneration,
    SkinHeldSource? capturedOrigin,
    RepoSourceGeneration? repoGeneration,
  }) async {
    if (got case Err(:final error)) return Err(error);
    final bytes = (got as Ok<Uint8List, PrepareFailure>).value;
    emit(const PrepareProgress(PrepareStage.reading));
    final read = await _reader(bytes);
    if (read case Err(:final error)) return Err(PackageUnreadable(error));
    final package = (read as Ok<SkinPackage, PackageProblem>).value;
    if (cancel.isCancelled) return const Err(PrepareCancelled());

    final problems = <SkinHeldProblem>[];
    if (entry != null) {
      final diffs = skinCatalogMatches(entry, package);
      if (diffs.isNotEmpty) problems.add(SkinCatalogDiffers(diffs));
    }
    // Refuse catalog size/sha256 (or other catalog) mismatches before running
    // native asset decoding.
    if (problems.isEmpty) {
      final decodeProblem = await _decoder.checkPackage(package);
      if (decodeProblem != null) {
        problems.add(SkinDecodeFailed(decodeProblem));
      }
    }
    if (cancel.isCancelled) return const Err(PrepareCancelled());

    final installId = switch (source) {
      RepoSkinSource(:final repoUrl, :final skinId) => repoSkinInstallId(
        repoUrl,
        skinId,
      ),
      FileSkinSource() => fileSkinInstallId(
        package.manifest.name,
        package.manifest.author.isEmpty ? null : package.manifest.author,
      ),
    };
    final SkinRowGeneration rowGen;
    final SkinHeldSource? existingOrigin;
    if (capturedGeneration != null &&
        (expectedInstallId == null || expectedInstallId == installId)) {
      rowGen = capturedGeneration;
      existingOrigin = capturedOrigin;
    } else {
      final row = await _rows.byId(installId);
      // Re-check cancellation immediately after the final lookup so a
      // cancelled prepare never publishes or evicts a held token.
      if (cancel.isCancelled) return const Err(PrepareCancelled());
      rowGen = skinRowGenerationOf(row);
      existingOrigin = row != null && row.isLive ? row.heldSource : null;
    }
    if (rowGen.isLive &&
        existingOrigin != null &&
        !sameSkinOrigin(existingOrigin, source)) {
      problems.add(const SkinOtherOrigin());
    }
    if (cancel.isCancelled) return const Err(PrepareCancelled());
    final held = HeldSkinPackage(
      token: _tokens.newToken(),
      package: package,
      installId: installId,
      source: source,
      rowGeneration: rowGen,
      repoGeneration: repoGeneration,
      problems: List.unmodifiable(problems),
    );
    _tokens.put(held.token, held);
    return Ok(held);
  }

  SkinPrepareOperation _operation(
    Future<Result<HeldSkinPackage, PrepareFailure>> Function(
      CancelToken cancel,
      _Emit emit,
    )
    body,
  ) {
    final cancel = CancelToken();
    final progress = StreamController<PrepareProgress>.broadcast();
    void emit(PrepareProgress p) {
      if (!progress.isClosed) progress.add(p);
    }

    final result = () async {
      try {
        return await body(cancel, emit);
      } on Object catch (error) {
        _log.warning('Preparing a skin failed: ${error.runtimeType}');
        return const Err<HeldSkinPackage, PrepareFailure>(PrepareUnexpected());
      }
    }().whenComplete(progress.close);
    return SkinPrepareOperation(cancel, progress.stream, result);
  }

  ProgressCallback _downloading(_Emit emit) =>
      (received, total) => emit(
        PrepareProgress(PrepareStage.downloading, done: received, total: total),
      );
}
