import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../foundation/async/cancel_token.dart';
import '../../../foundation/result.dart';
import '../../../platform/domain/document_picker.dart';
import '../../domain/install/prepare_result.dart';
import '../../domain/net/address_rules.dart';
import '../../domain/net/fetch_failure.dart';
import '../../domain/net/net_policy.dart';
import '../../domain/package/package_problem.dart';
import '../../domain/skins/catalog_skin_entry.dart';
import '../../domain/skins/skin_install_id.dart';
import '../../domain/skins/skin_install_result.dart';
import '../../domain/skins/skin_install_rules.dart';
import '../../domain/skins/skin_limits.dart';
import '../../domain/skins/skin_package.dart';
import '../../domain/skins/skin_package_reader.dart';
import '../install/held_token_store.dart' show heldTokenTtl, maxHeldPackages;
import '../install/package_sources.dart' show ProgressCallback, fileReadTimeout;
import '../net/fetcher.dart';
import '../repos/catalog_cache.dart';
import '../repos/repo_address_guard.dart';
import '../store/plugin_repo_rows.dart';
import 'skin_rows.dart';

final _log = Logger('skin_held');

/// Reads a skin zip off the UI isolate (up to 1 MiB).
Future<Result<SkinPackage, PackageProblem>> readSkinPackageInIsolate(
  Uint8List bytes,
) => Isolate.run(() => readSkinPackage(bytes));

typedef _Emit = void Function(PrepareProgress progress);

/// In-memory bounded store for held skin packages (10 min TTL, max 2 held).
class SkinTokenStore {
  SkinTokenStore({DateTime Function()? clock, Random? random})
    : _clock = clock ?? DateTime.now,
      _random = random ?? Random.secure();

  final DateTime Function() _clock;
  final Random _random;
  final _held = <String, ({HeldSkinPackage package, DateTime at})>{};

  String newToken() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  void put(HeldSkinPackage package) {
    _expire();
    _held[package.token] = (package: package, at: _clock());
    while (_held.length > maxHeldPackages) {
      _held.remove(_held.keys.first);
    }
  }

  HeldSkinPackage? peek(String token) {
    _expire();
    return _held[token]?.package;
  }

  HeldSkinPackage? take(String token) {
    _expire();
    return _held.remove(token)?.package;
  }

  void discard(String token) => _held.remove(token);

  int get length {
    _expire();
    return _held.length;
  }

  void _expire() {
    final now = _clock();
    _held.removeWhere((_, v) => now.difference(v.at) >= heldTokenTtl);
  }
}

/// Downloads or reads a skin `.zip`, validates its manifest/assets/previews in
/// an isolate, runs SKINDEC (D7) on every referenced image and Lottie asset,
/// verifies catalog `size` + `sha256` (for repository installs), and holds it
/// under a short-lived token. Nothing is written to disk or DB here.
class SkinHeldPackages {
  SkinHeldPackages({
    required this._fetcher,
    required this._guard,
    required this._picker,
    required this._decoder,
    required this._rows,
    required this._repoRows,
    required this._catalogs,
    SkinTokenStore? tokens,
    Future<Result<SkinPackage, PackageProblem>> Function(Uint8List)? reader,
    this._fileTimeout = fileReadTimeout,
  }) : _tokens = tokens ?? SkinTokenStore(),
       _reader = reader ?? readSkinPackageInIsolate;

  final HttpFetcher _fetcher;
  final RepoAddressGuard _guard;
  final DocumentPicker _picker;
  final SkinAssetDecoder _decoder;
  final SkinRows _rows;
  final PluginRepoRows _repoRows;
  final CatalogCache _catalogs;
  final SkinTokenStore _tokens;
  final Future<Result<SkinPackage, PackageProblem>> Function(Uint8List) _reader;
  final Duration _fileTimeout;

  HeldSkinPackage? take(String token) => _tokens.take(token);
  HeldSkinPackage? peek(String token) => _tokens.peek(token);
  void discard(String token) => _tokens.discard(token);

  SkinPrepareOperation prepareFromRepo(
    int repoId,
    String skinId, {
    SkinRowGeneration? expectedGeneration,
  }) => _operation(
    (cancel, emit) => _fromRepo(
      repoId,
      skinId,
      cancel,
      emit,
      expectedGeneration: expectedGeneration,
    ),
  );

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
    final bytes = await _readFile(doc);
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
    if (entry.needsNewerApp || !entry.hasSeekbar) {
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

    final kindResult = await _guard.kindFor(repo);
    if (kindResult case Err(:final error)) {
      return Err(_fetchFailed(error));
    }
    final kind = (kindResult as Ok<AddressKind, FetchFailure>).value;
    final got = await _fetcher.get(
      entry.path,
      NetPolicy.skinPackage,
      catalogKind: kind,
      expectedSize: entry.size,
      cancel: cancel,
      onProgress: _downloading(emit),
    );
    final Result<Uint8List, PrepareFailure> bytes = switch (got) {
      Ok(:final value) => Ok(value.bytes),
      Err(:final error) => Err(_fetchFailed(error)),
    };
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

  Future<Result<Uint8List, PrepareFailure>> _readFile(
    PickedDocument doc,
  ) async {
    if (!doc.name.toLowerCase().endsWith('.zip')) {
      return const Err(FileUnreadable(DocumentError.notAFile));
    }
    final done = Completer<Result<Uint8List, PrepareFailure>>();
    final timer = Timer(_fileTimeout, () {
      if (!done.isCompleted) done.complete(const Err(FileTimedOut()));
    });
    _picker
        .read(doc, maxBytes: maxSkinPackageBytes + 1)
        .then(
          (read) {
            if (done.isCompleted) return;
            done.complete(switch (read) {
              Ok(:final value) when value.length > maxSkinPackageBytes =>
                const Err(FileUnreadable(DocumentError.tooLarge)),
              Ok(:final value) => Ok(value),
              Err(:final error) => Err(FileUnreadable(error)),
            });
          },
          onError: (Object error) {
            _log.warning('Skin file read failed: ${error.runtimeType}');
            if (!done.isCompleted) {
              done.complete(
                const Err(FileUnreadable(DocumentError.unreadable)),
              );
            }
          },
        );
    return done.future.whenComplete(timer.cancel);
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
    _tokens.put(held);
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

  PrepareFailure _fetchFailed(FetchFailure failure) =>
      failure.kind == FetchFailureKind.cancelled
      ? const PrepareCancelled()
      : DownloadFailed(failure);
}
