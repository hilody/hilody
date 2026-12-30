import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/skins/skin_services_provider.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/plugins/data/install/held_token_store.dart';
import 'package:hilody/src/plugins/data/install/package_sources.dart';
import 'package:hilody/src/plugins/data/install/remover.dart';
import 'package:hilody/src/plugins/data/install/update_downloads.dart';
import 'package:hilody/src/plugins/data/install/write_queue.dart';
import 'package:hilody/src/plugins/data/repos/catalog_cache.dart';
import 'package:hilody/src/plugins/data/repos/catalog_codec.dart';
import 'package:hilody/src/plugins/data/repos/repo_address_guard.dart';
import 'package:hilody/src/plugins/data/skins/skin_actions.dart';
import 'package:hilody/src/plugins/data/skins/skin_asset_decoder.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/data/skins/skin_held_packages.dart';
import 'package:hilody/src/plugins/data/skins/skin_installer.dart';
import 'package:hilody/src/plugins/data/skins/skin_rows.dart';
import 'package:hilody/src/plugins/data/skins/skin_sweeper.dart';
import 'package:hilody/src/plugins/data/skins/skin_update_candidates.dart';
import 'package:hilody/src/plugins/data/skins/skin_writer.dart';
import 'package:hilody/src/plugins/data/store/plugin_repo_rows.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_id.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_limits.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';
import 'package:hilody/src/plugins/domain/skins/skin_parts.dart';
import 'package:hilody/src/plugins/state/skins/installed_skin_seek_source.dart';
import 'package:hilody/src/plugins/domain/skins/skin_store_models.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/fake_document_picker.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
import '../fixtures/image_bytes.dart';
import '../fixtures/lyrics_parts.dart';
import '../fixtures/zip_builders.dart';
import 'services_test_support.dart';

// Real 1x1 RGBA PNG that decodes cleanly via ui.instantiateImageCodec.
final _realPng1x1 = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

final _validLottie = File('test/plugins/fixtures/lottie/valid_vinyl.json')
    .readAsBytesSync();

Uint8List _skinZip({
  String id = 'neon',
  int version = 1,
  String name = 'Neon',
  String author = 'hilody',
  Uint8List? thumbPng,
  Uint8List? lottieBytes,
  Uint8List? emitterPng,
  Uint8List? scenePlayedPng,
}) {
  final seekbar = <String, Object?>{
    'track': scenePlayedPng == null
        ? {'kind': 'flat'}
        : {
            'kind': 'scene',
            'rest': 'assets/rest.png',
            'played': 'assets/played.png',
            'tileWidth': 128,
          },
    if (thumbPng != null)
      'thumb': {
        'image': 'assets/thumb.png',
        'size': [24, 24],
      },
    if (lottieBytes != null)
      'thumb': {
        'lottie': 'assets/thumb.json',
        'size': [24, 24],
      },
    if (emitterPng != null)
      'emitter': {
        'image': 'assets/spark.png',
        'size': [8, 8],
        'rate': 4,
        'life': [0.5, 1.0],
        'velocity': {
          'x': [-10, 10],
          'y': [-20, -10],
        },
      },
  };
  final manifest = <String, Object?>{
    'schema': 1,
    'id': id,
    'version': version,
    'name': name,
    'author': author,
    'license': 'CC0-1.0',
    'description': 'Skin $name',
    'seekbar': seekbar,
  };
  return buildZip({
    'skin.json': utf8.encode(jsonEncode(manifest)),
    'assets/thumb.png': ?thumbPng,
    if (scenePlayedPng != null) 'assets/rest.png': _realPng1x1,
    'assets/played.png': ?scenePlayedPng,
    'assets/thumb.json': ?lottieBytes,
    'assets/spark.png': ?emitterPng,
  });
}

/// A package with a lyrics scene, beside a flat seek bar when [seekbar].
Uint8List _lyricsZip({
  int version = 1,
  bool seekbar = false,
  Uint8List? played,
  String kind = 'list',
  bool preview = false,
}) => buildZip({
  'skin.json': utf8.encode(
    jsonEncode({
      'schema': 1,
      'id': 'words',
      'version': version,
      'name': 'Words',
      'author': 'hilody',
      'license': 'CC0-1.0',
      if (seekbar)
        'seekbar': {
          'track': {'kind': 'flat'},
        },
      if (preview) 'preview': {'lyrics': 'preview/lyrics.png'},
      'lyrics': {
        'kind': kind,
        'scene': {
          'rest': 'assets/rest.png',
          'played': 'assets/played.png',
          'tileHeight': 360,
        },
      },
    }),
  ),
  'assets/rest.png': _realPng1x1,
  'assets/played.png': played ?? _realPng1x1,
  if (preview) 'preview/lyrics.png': _realPng1x1,
});

class _PassDecoder implements SkinAssetDecoder {
  SkinDecodeProblem? nextProblem;
  int calls = 0;

  @override
  Future<SkinDecodeProblem?> checkPackage(SkinPackage package) async {
    calls++;
    return nextProblem;
  }
}

class _DelayedLookupSkinRows extends SkinRows {
  _DelayedLookupSkinRows(super.db, {super.clock});

  Completer<void>? lookupEntered;
  Completer<void>? lookupGate;

  @override
  Future<SkinRow?> byId(String installId) async {
    if (lookupEntered != null && !lookupEntered!.isCompleted) {
      lookupEntered!.complete();
    }
    if (lookupGate != null) {
      await lookupGate!.future;
    }
    return super.byId(installId);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late Directory dir;
  late SkinRows rows;
  late PluginRepoRows repoRows;
  late SkinFiles files;
  late CatalogCache catalogs;
  late HeldTokenStore<HeldSkinPackage> tokens;
  late FakeFetcher fetcher;
  late FakeDocumentPicker picker;
  late _PassDecoder decoder;
  late PluginWriteQueue queue;
  late SkinHeldPackages held;
  late SkinActions actions;
  late UpdateDownloads downloads;
  late RepoAddressGuard guard;
  late Future<List<InternetAddress>> Function(String host) resolver;
  var now = 1000;

  const repoUrl = 'https://skins.example.com/skins.json';
  final zipsByUrl = <Uri, Uint8List>{};

  Future<int> saveRepo(
    List<CatalogSkinEntry> skins, {
    String url = repoUrl,
    String name = 'Hilody Skins',
  }) async {
    final stored = encodeCatalog(
      Catalog(
        name: name,
        author: 'hilody',
        entries: const [],
        skins: skins,
        dropped: 0,
      ),
    );
    final existing = await repoRows.byUrl(url);
    if (existing != null) {
      await repoRows.saveCatalog(
        existing.id,
        name: name,
        catalogJson: stored,
        addressKind: AddressKind.public,
        now: ++now,
      );
      return existing.id;
    }
    final (_, id) = await repoRows.add(
      url: url,
      name: name,
      catalogJson: stored,
      addressKind: AddressKind.public,
      now: ++now,
    );
    return id!;
  }

  CatalogSkinEntry skinEntry({
    String id = 'neon',
    int version = 1,
    int schema = 1,
    List<String> parts = const ['seekbar'],
    required Uint8List zip,
    int? overrideSize,
    String? overrideSha,
  }) {
    final url = Uri.parse('https://skins.example.com/dist/$id-v$version.zip');
    zipsByUrl[url] = zip;
    return CatalogSkinEntry(
      id: id,
      name: 'Skin $id',
      version: version,
      schema: schema,
      parts: parts,
      path: url,
      size: overrideSize ?? zip.length,
      sha256: overrideSha ?? crypto.sha256.convert(zip).toString(),
    );
  }

  setUp(() async {
    db = openTestDb();
    dir = Directory.systemTemp.createTempSync('hilody_skin_lifecycle_');
    now = 1000;
    zipsByUrl.clear();
    rows = SkinRows(db, clock: () => ++now);
    repoRows = PluginRepoRows(db);
    files = SkinFiles(dir, clock: () => ++now);
    catalogs = CatalogCache();
    tokens = HeldTokenStore();
    picker = FakeDocumentPicker.inMemory();
    decoder = _PassDecoder();
    resolver = (_) async => [publicIp()];
    fetcher = FakeFetcher((uri) async {
      final bytes = zipsByUrl[uri];
      if (bytes == null) return failed(FetchFailureKind.badStatus);
      return served(bytes, url: uri);
    });
    final sweeper = SkinSweeper(rows, files);
    final startup = Completer<List<SkinRestoreCandidate>?>();
    queue = PluginWriteQueue(
      firstJob: () async {
        startup.complete(await sweeper.findMissing());
        await sweeper.sweep();
      },
    );
    held = SkinHeldPackages(
      sources: PackageSources(
        fetcher: fetcher,
        guard: guard = RepoAddressGuard(resolver: (host) => resolver(host)),
        picker: picker,
      ),
      decoder: decoder,
      rows: rows,
      repoRows: repoRows,
      catalogs: catalogs,
      tokens: tokens,
      reader: (b) async => readSkinPackage(b),
    );
    actions = SkinActions(
      queue: queue,
      rows: rows,
      repoRows: repoRows,
      files: files,
      held: held,
      downloads: downloads = UpdateDownloads(),
      catalogs: catalogs,
      startupRestore: startup.future,
      findMissing: () => queue.run(sweeper.findMissing),
    );
    await queue.startup;
  });

  tearDown(() async {
    actions.activity.dispose();
    queue.close();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  group('install, update, repair, remove, file, Free limit', () {
    test('a package that differs is tried once from a fresh list', () async {
      final zip = _skinZip(id: 'neon', version: 1, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 2, zip: zip),
      ]);
      var refreshed = 0;
      final retrying = SkinHeldPackages(
        sources: PackageSources(fetcher: fetcher, guard: guard, picker: picker),
        decoder: decoder,
        rows: rows,
        repoRows: repoRows,
        catalogs: catalogs,
        tokens: tokens,
        reader: (b) async => readSkinPackage(b),
        refreshRepo: (_) async {
          refreshed++;
          await saveRepo([skinEntry(id: 'neon', version: 1, zip: zip)]);
          return null;
        },
      );

      final result = await retrying.prepareFromRepo(repoId, 'neon').result;

      expect((result as Ok<HeldSkinPackage, dynamic>).value.problems, isEmpty);
      expect(refreshed, 1);
      // Only the second package stays held: the first token is dropped.
      expect(tokens.length, 1);
    });

    test(
      'the services give the skin installs the repository refresh',
      () async {
        // An address literal: the guard then needs no real DNS lookup.
        const listUrl = 'https://93.184.216.34/skins.json';
        final zip = _skinZip(id: 'neon', version: 1, thumbPng: _realPng1x1);
        final repoId = await saveRepo([
          skinEntry(id: 'neon', version: 2, zip: zip),
        ], url: listUrl);
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            appPathsProvider.overrideWithValue(TestAppPaths.under(dir)),
            settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
            extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
            pluginFetcherProvider.overrideWithValue(fetcher),
          ],
        );
        addTearDown(container.dispose);
        final services = container.read(skinServicesProvider);
        await services.queue.startup;
        List<String> asked() => [for (final c in fetcher.calls) '${c.uri}'];
        const zipUrl = 'https://skins.example.com/dist/neon-v2.zip';

        await services.held.prepareFromRepo(repoId, 'neon').result;
        expect(asked(), [zipUrl, listUrl, zipUrl]);
        // The list cannot be loaded here, so it stays; not asked for again.
        await services.held.prepareFromRepo(repoId, 'neon').result;
        expect(asked(), [zipUrl, listUrl, zipUrl, zipUrl]);
      },
    );

    test('the retry shows as a download and can be cancelled', () async {
      final zip = _skinZip(id: 'neon', version: 1, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 2, zip: zip),
      ]);
      final gate = Completer<void>();
      var asked = false;
      final retrying = SkinHeldPackages(
        sources: PackageSources(fetcher: fetcher, guard: guard, picker: picker),
        decoder: decoder,
        rows: rows,
        repoRows: repoRows,
        catalogs: catalogs,
        tokens: tokens,
        reader: (b) async => readSkinPackage(b),
        refreshRepo: (_) {
          asked = true;
          return gate.future;
        },
      );
      late SkinPrepareOperation op;
      final run = downloads.track<bool>('s', (cancel) async {
        op = retrying.prepareFromRepo(repoId, 'neon');
        cancel.listen(op.cancel.cancel);
        await downloads.follow('s', op.progress, op.result);
        return false;
      }, cancelled: true);
      await until(() => asked);
      await pumpEventQueue();
      expect(downloads.running['s']!.canCancel, isTrue);
      downloads.cancel('s');
      expect(await run, isTrue);
      gate.complete();
      expect(
        ((await op.result) as Err<HeldSkinPackage, PrepareFailure>).error,
        isA<PrepareCancelled>(),
      );
    });

    test('installs from repo, updates on newer version, repairs on matching sha, refuses older or mismatched sha', () async {
      final v1 = _skinZip(id: 'neon', version: 1, thumbPng: _realPng1x1);
      final v1Alt = _skinZip(
        id: 'neon',
        version: 1,
        name: 'Neon Alt',
        thumbPng: _realPng1x1,
      );
      final v2 = _skinZip(id: 'neon', version: 2, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1),
      ]);

      final prep1 =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(isSkinInstallIdShape(prep1.installId), isTrue);
      expect(prep1.installId, startsWith('skin-'));
      expect(
        await actions.installer.install(prep1.token),
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.installed,
        ),
      );

      // Same version without repair -> refused sameVersion.
      final prepSame =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        await actions.installer.install(prepSame.token),
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.sameVersion,
        ),
      );

      // Same version WITH repair and matching sha -> repaired.
      final repaired = await actions.repairer.repair(prep1.installId);
      expect(
        repaired,
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.repaired,
        ),
      );

      // Same version with different sha -> refused sameVersion.
      await saveRepo([skinEntry(id: 'neon', version: 1, zip: v1Alt)]);
      expect(
        await actions.repairer.repair(prep1.installId),
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.sameVersion,
        ),
      );

      // Newer version -> updated.
      await saveRepo([skinEntry(id: 'neon', version: 2, zip: v2)]);
      final updated = await actions.updater.update(prep1.installId);
      expect(
        updated,
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.updated,
        ),
      );
      expect((await rows.liveById(prep1.installId))!.version, 2);

      // Older version -> refused olderVersion.
      await saveRepo([skinEntry(id: 'neon', version: 1, zip: v1)]);
      final prepOld =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        await actions.installer.install(prepOld.token),
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.olderVersion,
        ),
      );
    });

    test('catalog size or sha256 mismatch refuses install before invoking asset decode', () async {
      final v1 = _skinZip(id: 'neon', version: 1, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1, overrideSha: 'f' * 64),
      ]);
      decoder.calls = 0;
      final prep =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(decoder.calls, 0);
      expect(prep.hasProblems, isTrue);
      final res = await actions.installer.install(prep.token);
      expect(
        res,
        isA<SkinInstallRefused>()
            .having((r) => r.failure, 'failure', InstallFailure.catalogMismatch)
            .having((r) => r.catalogMismatches, 'fields', contains('sha256')),
      );

      await saveRepo([
        skinEntry(
          id: 'neon',
          version: 1,
          zip: v1,
          overrideSize: v1.length + 10,
        ),
      ]);
      decoder.calls = 0;
      final prepSize =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(decoder.calls, 0);
      final resSize = await actions.installer.install(prepSize.token);
      expect(
        resSize,
        isA<SkinInstallRefused>()
            .having((r) => r.failure, 'failure', InstallFailure.catalogMismatch)
            .having((r) => r.catalogMismatches, 'fields', contains('size')),
      );
    });

    test('install from .zip file, remove, and revive; never limited by Free cap (D4)', () async {
      for (var i = 1; i <= 3; i++) {
        final zip = _skinZip(id: 's$i', name: 'Skin $i', author: 'me');
        final doc = PickedDocument(name: 's$i.zip', handle: 'h$i');
        picker.files['h$i'] = zip;
        final prep =
            (await held.prepareFromFile(doc).result
                    as Ok<HeldSkinPackage, dynamic>)
                .value;
        expect(prep.installId, fileSkinInstallId('Skin $i', 'me'));
        final res = await actions.installer.install(prep.token);
        expect(
          res,
          isA<SkinInstalled>().having(
            (r) => r.outcome,
            'outcome',
            InstallOutcome.installed,
          ),
        );
      }
      expect(await rows.live(), hasLength(3));

      final id1 = fileSkinInstallId('Skin 1', 'me');
      final oldDir = (await rows.liveById(id1))!.packageDir!;
      expect(await actions.remover.remove(id1), RemoveResult.removed);
      expect(Directory('${dir.path}/skins/$id1/$oldDir').existsSync(), isFalse);
      expect(await rows.liveById(id1), isNull);

      // Reinstalling revives cleanly.
      final doc = const PickedDocument(name: 's1.zip', handle: 'h1');
      final prepRevive =
          (await held.prepareFromFile(doc).result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      final revived = await actions.installer.install(prepRevive.token);
      expect(
        revived,
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.revived,
        ),
      );
    });
  });

  group('download and file limits', () {
    test('a picked file over the skin cap is refused as tooLarge', () async {
      picker.files['big'] = Uint8List(maxSkinPackageBytes + 1);
      final result = await held
          .prepareFromFile(const PickedDocument(name: 'big.zip', handle: 'big'))
          .result;
      expect(
        (result as Err<HeldSkinPackage, PrepareFailure>).error,
        isA<FileUnreadable>().having(
          (f) => f.error,
          'error',
          DocumentError.tooLarge,
        ),
      );
    });

    test('a repository skin downloads under the skin package policy', () async {
      final zip = _skinZip(id: 'neon');
      final repoId = await saveRepo([skinEntry(zip: zip)]);
      await held.prepareFromRepo(repoId, 'neon').result;
      expect(fetcher.calls.single.policy, NetPolicy.skinPackage);
      expect(NetPolicy.skinPackage.maxBytes, maxSkinPackageBytes);
    });
  });

  group('SKINDEC at install (D7)', () {
    test('real FlutterSkinAssetDecoder accepts valid PNG and valid Lottie, refuses corrupt PNG naming file', () async {
      const realDecoder = FlutterSkinAssetDecoder();

      final okZip = _skinZip(id: 'okpng', thumbPng: _realPng1x1);
      final okPkg = (readSkinPackage(okZip) as Ok<SkinPackage, dynamic>).value;
      expect(await realDecoder.checkPackage(okPkg), isNull);

      // pngBytes has a valid IHDR header (passes zip reader) but empty IDAT -> fails decode!
      final badPngZip = _skinZip(id: 'badpng', thumbPng: pngBytes(16, 16));
      final badPngPkg =
          (readSkinPackage(badPngZip) as Ok<SkinPackage, dynamic>).value;
      final problem = await realDecoder.checkPackage(badPngPkg);
      expect(problem, isNotNull);
      expect(problem!.asset, 'assets/thumb.png');
      expect(problem.reason, 'decode');

      // Emitter image failure also names the emitter asset.
      final badEmitterZip = _skinZip(
        id: 'bademit',
        thumbPng: _realPng1x1,
        emitterPng: pngBytes(8, 8),
      );
      final badEmitterPkg =
          (readSkinPackage(badEmitterZip) as Ok<SkinPackage, dynamic>).value;
      final emitProblem = await realDecoder.checkPackage(badEmitterPkg);
      expect(emitProblem, isNotNull);
      expect(emitProblem!.asset, 'assets/spark.png');

      // Valid Lottie passes; failing Lottie decoder refuses naming assets/thumb.json.
      final lottieZip = _skinZip(id: 'oklot', lottieBytes: _validLottie);
      final lottiePkg =
          (readSkinPackage(lottieZip) as Ok<SkinPackage, dynamic>).value;
      expect(await realDecoder.checkPackage(lottiePkg), isNull);

      final failLottieDecoder = FlutterSkinAssetDecoder(
        lottieDecoder: (_, {timeout = Duration.zero}) async => null,
      );
      final lottieProblem = await failLottieDecoder.checkPackage(lottiePkg);
      expect(
        lottieProblem,
        const SkinDecodeProblem(asset: 'assets/thumb.json', reason: 'decode'),
      );
    });

    test('both scene pictures are decoded; a broken one is named', () async {
      const real = FlutterSkinAssetDecoder();
      Future<SkinDecodeProblem?> check(Uint8List played) => real.checkPackage(
        (readSkinPackage(
          _skinZip(id: 'scene', scenePlayedPng: played),
        ) as Ok<SkinPackage, dynamic>).value,
      );
      expect(await check(_realPng1x1), isNull);
      // A valid header with no pixel data: passes the reader, fails to decode.
      expect(
        await check(pngBytes(1, 1)),
        const SkinDecodeProblem(asset: 'assets/played.png', reason: 'decode'),
      );
    });

    test(
      'SKINDEC failure during prepare refuses install with failing asset name',
      () async {
        decoder.nextProblem = const SkinDecodeProblem(
          asset: 'assets/thumb.png',
          reason: 'decode',
        );
        final v1 = _skinZip(id: 'brokenimg', thumbPng: _realPng1x1);
        final repoId = await saveRepo([
          skinEntry(id: 'brokenimg', version: 1, zip: v1),
        ]);
        final prep =
            (await held.prepareFromRepo(repoId, 'brokenimg').result
                    as Ok<HeldSkinPackage, dynamic>)
                .value;
        final res = await actions.installer.install(prep.token);
        expect(
          res,
          isA<SkinInstallRefused>()
              .having((r) => r.failure, 'failure', InstallFailure.hasProblems)
              .having(
                (r) => r.decodeProblem,
                'decodeProblem',
                const SkinDecodeProblem(
                  asset: 'assets/thumb.png',
                  reason: 'decode',
                ),
              ),
        );
        expect(await rows.live(), isEmpty);
      },
    );
  });

  group('lifecycle invariants and batch safety', () {
    test('newer-schema with seekbar and cover-only entries are excluded while eligible updates run', () async {
      final newerV1 = _skinZip(id: 'newer', version: 1);
      final newerV2 = _skinZip(id: 'newer', version: 2);
      final coverV1 = _skinZip(id: 'coveronly', version: 1);
      final coverV2 = _skinZip(id: 'coveronly', version: 2);
      final okV1 = _skinZip(id: 'eligible', version: 1);
      final okV2 = _skinZip(id: 'eligible', version: 2);
      final repoId = await saveRepo([
        skinEntry(id: 'newer', version: 1, zip: newerV1),
        skinEntry(id: 'coveronly', version: 1, zip: coverV1),
        skinEntry(id: 'eligible', version: 1, zip: okV1),
      ]);
      for (final skinId in ['newer', 'coveronly', 'eligible']) {
        final prep =
            (await held.prepareFromRepo(repoId, skinId).result
                    as Ok<HeldSkinPackage, dynamic>)
                .value;
        expect(
          await actions.installer.install(prep.token),
          isA<SkinInstalled>(),
        );
      }

      // Catalog offers v2 for all three: schema 2 + seekbar (must fail schema
      // check alone), schema 1 + cover-only (must fail parts check alone), and
      // schema 1 + seekbar (must update).
      await saveRepo([
        skinEntry(
          id: 'newer',
          version: 2,
          schema: 2,
          parts: const ['seekbar'],
          zip: newerV2,
        ),
        skinEntry(
          id: 'coveronly',
          version: 2,
          schema: 1,
          parts: const ['cover'],
          zip: coverV2,
        ),
        skinEntry(
          id: 'eligible',
          version: 2,
          schema: 1,
          parts: const ['seekbar'],
          zip: okV2,
        ),
      ]);

      final updates = findSkinUpdates(
        live: await rows.live(),
        repos: await repoRows.all(),
        catalogs: catalogs,
      );
      expect(updates.map((u) => u.row.id).toList(), ['eligible']);

      final events = <String>[];
      final state = await actions.updateAll.run(
        onStart: (id) => events.add('start $id'),
        onDone: (id, _) => events.add('done $id'),
      );
      expect(events, [
        for (final o in state.outcomes) ...[
          'start ${o.installId}',
          'done ${o.installId}',
        ],
      ]);
      expect(state.total, 1);
      expect(state.done, 1);
      expect(state.outcomes, hasLength(1));
      expect(state.notUpdated, isEmpty);
      final outcome = state.outcomes.single;
      expect(
        outcome.result,
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.updated,
        ),
      );
      // Batch outcome retains no held package tokens or bytes.
      expect(tokens.length, 0);
      expect(actions.activity.snapshot.updateAll.outcomes, hasLength(1));

      expect(
        (await rows.liveById(repoSkinInstallId(repoUrl, 'eligible')))!.version,
        2,
      );
      expect(
        (await rows.liveById(repoSkinInstallId(repoUrl, 'newer')))!.version,
        1,
      );
      expect(
        (await rows.liveById(repoSkinInstallId(repoUrl, 'coveronly')))!.version,
        1,
      );
    });

    Future<String> installedNeonWithV2Offered() async {
      final v1 = _skinZip(id: 'neon', version: 1);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      await actions.installer.install(prep.token);
      final v2 = _skinZip(id: 'neon', version: 2);
      await saveRepo([skinEntry(id: 'neon', version: 2, zip: v2)]);
      return prep.installId;
    }

    final cancelled = isA<SkinInstallPrepareFailed>().having(
      (r) => r.failure,
      'failure',
      isA<PrepareCancelled>(),
    );

    test('cancelling a downloading skin keeps the installed version', () async {
      final installId = await installedNeonWithV2Offered();
      final gate = Completer<void>();
      final started = Completer<void>();
      fetcher.answer = (uri) async {
        if (!started.isCompleted) started.complete();
        await gate.future;
        return served(zipsByUrl[uri]!, url: uri);
      };

      final update = actions.updater.update(installId);
      await started.future;
      downloads.cancel(installId);

      expect(fetcher.cancels.last!.isCancelled, isTrue);
      expect(downloads.running, isEmpty);
      expect(await update, cancelled);
      gate.complete();
      await pumpEventQueue();
      expect((await rows.liveById(installId))!.version, 1);
      expect(tokens.length, 0);
      final again = await actions.updater.update(installId);
      expect(again, isA<SkinInstalled>());
    });

    test(
      'asked again right after a cancel, the skin gets its own run',
      () async {
        final installId = await installedNeonWithV2Offered();
        final gate = Completer<void>();
        final started = Completer<void>();
        fetcher.answer = (uri) async {
          if (!started.isCompleted) started.complete();
          await gate.future;
          return served(zipsByUrl[uri]!, url: uri);
        };
        final first = actions.updater.update(installId);
        downloads.cancel(installId);
        final second = actions.updater.update(installId);

        expect(identical(first, second), isFalse);
        expect(await first, cancelled);
        await started.future;
        await pumpEventQueue();
        // The cancelled run, still reading rows, must not write on this one.
        expect(downloads.running[installId]!.canCancel, isTrue);
        gate.complete();
        expect(await second, isA<SkinInstalled>());
        expect((await rows.liveById(installId))!.version, 2);
      },
    );

    test('a cancel before the rows are read downloads nothing', () async {
      final installId = await installedNeonWithV2Offered();
      final before = fetcher.calls.length;
      final update = actions.updater.update(installId);
      downloads.cancel(installId);

      expect(await update, cancelled);
      await pumpEventQueue();
      expect(fetcher.calls.length, before);
      expect(tokens.length, 0);
    });

    test('cancelling wins over a hanging address lookup', () async {
      final installId = await installedNeonWithV2Offered();
      for (final fails in [true, false]) {
        guard.clear();
        final lookup = Completer<List<InternetAddress>>();
        final asked = Completer<void>();
        resolver = (_) {
          if (!asked.isCompleted) asked.complete();
          return lookup.future;
        };
        final update = actions.updater.update(installId);
        await asked.future;
        downloads.cancel(installId);

        expect(downloads.running, isEmpty);
        expect(await update.timeout(const Duration(seconds: 1)), cancelled);
        fails
            ? lookup.completeError(const SocketException('no network'))
            : lookup.complete([publicIp()]);
        await pumpEventQueue();
        expect(tokens.length, 0);
        expect((await rows.liveById(installId))!.version, 1);
      }
    });

    test('removal during download refuses pluginGone (never fresh install) and discards token', () async {
      final v1 = _skinZip(id: 'neon', version: 1);
      final v2 = _skinZip(id: 'neon', version: 2);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      final installId = prep.installId;
      await actions.installer.install(prep.token);

      await saveRepo([skinEntry(id: 'neon', version: 2, zip: v2)]);
      final downloadGate = Completer<void>();
      final downloadStarted = Completer<void>();
      fetcher.answer = (uri) async {
        if (!downloadStarted.isCompleted) downloadStarted.complete();
        await downloadGate.future;
        return served(zipsByUrl[uri]!, url: uri);
      };

      final updateFuture = actions.updater.update(installId);
      await downloadStarted.future;
      // User removes skin while v2 is still downloading!
      expect(await actions.remover.remove(installId), RemoveResult.removed);
      downloadGate.complete();

      final result = await updateFuture;
      expect(
        result,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.pluginGone,
        ),
      );
      // Skin must remain removed (never reinstalled as a fresh install).
      expect(await rows.liveById(installId), isNull);
      // Token store must be empty (unconsumed token discarded).
      expect(tokens.length, 0);

      // expectId mismatch also discards the unconsumed token.
      final prep2 =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(tokens.length, 1);
      final wrong = await actions.installer.install(
        prep2.token,
        options: const SkinInstallOptions(
          expectId: 'skin-00000000000000000000000000000000',
        ),
      );
      expect(
        wrong,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.wrongPlugin,
        ),
      );
      expect(tokens.length, 0);
    });

    test(
      'removing a repository during a gated download invalidates the install',
      () async {
        final v1 = _skinZip(id: 'gone-repo', version: 1);
        final repoId = await saveRepo([
          skinEntry(id: 'gone-repo', version: 1, zip: v1),
        ]);

        final started = Completer<void>();
        final gate = Completer<void>();
        fetcher.answer = (uri) async {
          if (!started.isCompleted) started.complete();
          await gate.future;
          return served(zipsByUrl[uri]!, url: uri);
        };

        final op = held.prepareFromRepo(repoId, 'gone-repo');
        await started.future;
        expect(await repoRows.remove(repoId), isTrue);
        gate.complete();

        final prepared =
            (await op.result as Ok<HeldSkinPackage, dynamic>).value;
        final res = await actions.installer.install(prepared.token);
        expect(
          res,
          isA<SkinInstallRefused>().having(
            (r) => r.failure,
            'failure',
            InstallFailure.repoRemoved,
          ),
        );
        expect(await rows.live(), isEmpty);
        expect(await files.listFolders(), isEmpty);
      },
    );

    test('removing and re-adding the same repository URL during a gated download invalidates the install', () async {
      final v1 = _skinZip(id: 'readded', version: 1);
      final entry = skinEntry(id: 'readded', version: 1, zip: v1);
      final oldRepoId = await saveRepo([entry]);

      final started = Completer<void>();
      final gate = Completer<void>();
      fetcher.answer = (uri) async {
        if (!started.isCompleted) started.complete();
        await gate.future;
        return served(zipsByUrl[uri]!, url: uri);
      };

      final op = held.prepareFromRepo(oldRepoId, 'readded');
      await started.future;
      expect(await repoRows.remove(oldRepoId), isTrue);
      final newRepoId = await saveRepo([entry]);
      expect(newRepoId, isNot(oldRepoId));
      gate.complete();

      final prepared = (await op.result as Ok<HeldSkinPackage, dynamic>).value;
      final res = await actions.installer.install(prepared.token);
      expect(
        res,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.repoRemoved,
        ),
      );
      expect(await rows.live(), isEmpty);
      expect(await files.listFolders(), isEmpty);
    });

    test('removing and reinstalling v1 while a v2 update downloads is refused as reviewStale', () async {
      final v1 = _skinZip(id: 'revived', version: 1);
      final v2 = _skinZip(id: 'revived', version: 2);
      final repoId = await saveRepo([
        skinEntry(id: 'revived', version: 1, zip: v1),
      ]);
      final prep1 =
          (await held.prepareFromRepo(repoId, 'revived').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      final installId = prep1.installId;
      expect(
        await actions.installer.install(prep1.token),
        isA<SkinInstalled>(),
      );

      await saveRepo([skinEntry(id: 'revived', version: 2, zip: v2)]);
      final v2Url = Uri.parse('https://skins.example.com/dist/revived-v2.zip');
      final started = Completer<void>();
      final gate = Completer<void>();
      fetcher.answer = (uri) async {
        if (uri == v2Url) {
          if (!started.isCompleted) started.complete();
          await gate.future;
        }
        return served(zipsByUrl[uri]!, url: uri);
      };

      final updateFuture = actions.updater.update(installId);
      await started.future;

      // Remove v1, switch catalog back to v1, and reinstall v1 before v2 arrives.
      expect(await actions.remover.remove(installId), RemoveResult.removed);
      await saveRepo([skinEntry(id: 'revived', version: 1, zip: v1)]);
      final revivePrep =
          (await held.prepareFromRepo(repoId, 'revived').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        await actions.installer.install(revivePrep.token),
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.revived,
        ),
      );
      // Restore v2 entry so the repo check passes and the row generation check
      // alone decides the outcome.
      await saveRepo([skinEntry(id: 'revived', version: 2, zip: v2)]);
      gate.complete();

      final result = await updateFuture;
      expect(
        result,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.reviewStale,
        ),
      );
      final live = await rows.liveById(installId);
      expect(live, isNotNull);
      expect(live!.version, 1);
      expect(tokens.length, 0);
    });

    test('removing and reinstalling v1 while a repair downloads is refused as reviewStale', () async {
      final v1 = _skinZip(id: 'repaired', version: 1);
      final entry = skinEntry(id: 'repaired', version: 1, zip: v1);
      final repoId = await saveRepo([entry]);
      final prep1 =
          (await held.prepareFromRepo(repoId, 'repaired').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      final installId = prep1.installId;
      expect(
        await actions.installer.install(prep1.token),
        isA<SkinInstalled>(),
      );

      var gateFirst = true;
      final started = Completer<void>();
      final gate = Completer<void>();
      fetcher.answer = (uri) async {
        if (gateFirst) {
          gateFirst = false;
          started.complete();
          await gate.future;
        }
        return served(zipsByUrl[uri]!, url: uri);
      };

      final repairFuture = actions.repairer.repair(installId);
      await started.future;

      expect(await actions.remover.remove(installId), RemoveResult.removed);
      final revivePrep =
          (await held.prepareFromRepo(repoId, 'repaired').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        await actions.installer.install(revivePrep.token),
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.revived,
        ),
      );
      final revivedUpdatedAt = (await rows.liveById(installId))!.updatedAt;
      gate.complete();

      final result = await repairFuture;
      expect(
        result,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.reviewStale,
        ),
      );
      expect((await rows.liveById(installId))!.updatedAt, revivedUpdatedAt);
    });

    test('removing a live skin during interactive prepare refuses reviewStale instead of reviving', () async {
      final v1 = _skinZip(id: 'intrm', version: 1);
      final v2 = _skinZip(id: 'intrm', version: 2);
      final repoId = await saveRepo([
        skinEntry(id: 'intrm', version: 1, zip: v1),
      ]);
      final prep1 =
          (await held.prepareFromRepo(repoId, 'intrm').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      final installId = prep1.installId;
      expect(
        await actions.installer.install(prep1.token),
        isA<SkinInstalled>(),
      );

      await saveRepo([skinEntry(id: 'intrm', version: 2, zip: v2)]);
      final started = Completer<void>();
      final gate = Completer<void>();
      fetcher.answer = (uri) async {
        if (!started.isCompleted) started.complete();
        await gate.future;
        return served(zipsByUrl[uri]!, url: uri);
      };

      final op = held.prepareFromRepo(repoId, 'intrm');
      await started.future;
      expect(await actions.remover.remove(installId), RemoveResult.removed);
      gate.complete();

      final prepared = (await op.result as Ok<HeldSkinPackage, dynamic>).value;
      final res = await actions.installer.install(prepared.token);
      expect(
        res,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.reviewStale,
        ),
      );
      expect(await rows.liveById(installId), isNull);

      // A fresh intentional prepare over the existing tombstone revives cleanly.
      fetcher.answer = (uri) async => served(zipsByUrl[uri]!, url: uri);
      final freshPrep =
          (await held.prepareFromRepo(repoId, 'intrm').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        await actions.installer.install(freshPrep.token),
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.revived,
        ),
      );
    });

    test('cancelling during the final row lookup does not publish a token or evict existing tokens', () async {
      final delayedRows = _DelayedLookupSkinRows(db, clock: () => ++now);
      final delayedHeld = SkinHeldPackages(
        sources: PackageSources(
          fetcher: fetcher,
          guard: RepoAddressGuard(resolver: (_) async => [publicIp()]),
          picker: picker,
        ),
        decoder: decoder,
        rows: delayedRows,
        repoRows: repoRows,
        catalogs: catalogs,
        tokens: tokens,
        reader: (b) async => readSkinPackage(b),
      );

      // Fill both held token slots first.
      picker.files['t1'] = _skinZip(id: 'one', name: 'One', author: 'a');
      picker.files['t2'] = _skinZip(id: 'two', name: 'Two', author: 'a');
      picker.files['t3'] = _skinZip(id: 'three', name: 'Three', author: 'a');
      final first =
          (await delayedHeld
                      .prepareFromFile(
                        const PickedDocument(name: 'one.zip', handle: 't1'),
                      )
                      .result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      final second =
          (await delayedHeld
                      .prepareFromFile(
                        const PickedDocument(name: 'two.zip', handle: 't2'),
                      )
                      .result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(tokens.length, 2);

      // Gate the final row lookup of a 3rd prepare, cancel while awaited.
      delayedRows
        ..lookupEntered = Completer<void>()
        ..lookupGate = Completer<void>();
      final op = delayedHeld.prepareFromFile(
        const PickedDocument(name: 'three.zip', handle: 't3'),
      );
      await delayedRows.lookupEntered!.future;
      op.cancel.cancel();
      delayedRows.lookupGate!.complete();

      final result = await op.result;
      expect(
        result,
        isA<Err<HeldSkinPackage, PrepareFailure>>().having(
          (e) => e.error,
          'error',
          isA<PrepareCancelled>(),
        ),
      );
      expect(tokens.length, 2);
      expect(tokens.peek(first.token), isNotNull);
      expect(tokens.peek(second.token), isNotNull);
    });

    test('concurrent install calls with same token share the in-flight result; post-completion call gets tokenExpired', () async {
      final v1 = _skinZip(id: 'neon', version: 1);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;

      // Block the queue briefly so both install(token) calls overlap while queued.
      final blocker = Completer<void>();
      unawaited(queue.run(() => blocker.future));

      final first = actions.installer.install(prep.token);
      final second = actions.installer.install(prep.token);
      blocker.complete();

      final results = await Future.wait([first, second]);
      expect(results[0], isA<SkinInstalled>());
      expect(results[1], isA<SkinInstalled>());

      // Once completed, the spent token returns tokenExpired.
      expect(
        await actions.installer.install(prep.token),
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.tokenExpired,
        ),
      );
    });

    test('restorer re-downloads missing repo skins and flags file skins with lightweight outcomes', () async {
      final v1Repo = _skinZip(id: 'neon', version: 1);
      final v1File = _skinZip(id: 'local1', name: 'Local One', author: 'me');
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1Repo),
      ]);

      final prepRepo =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      await actions.installer.install(prepRepo.token);

      picker.files['f1'] = v1File;
      final prepFile =
          (await held
                      .prepareFromFile(
                        const PickedDocument(name: 'local1.zip', handle: 'f1'),
                      )
                      .result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      await actions.installer.install(prepFile.token);

      // Wipe both folders to simulate Android cloud backup restore.
      final repoRow = (await rows.liveById(prepRepo.installId))!;
      final fileRow = (await rows.liveById(prepFile.installId))!;
      await files.deleteFolder(repoRow.installId, repoRow.packageDir!);
      await files.deleteFolder(fileRow.installId, fileRow.packageDir!);

      final outcomes = await actions.restorer.restoreAtStartup();
      expect(outcomes, hasLength(2));
      final byId = {for (final o in outcomes) o.installId: o.result};
      expect(
        byId[repoRow.installId],
        isA<SkinInstalled>()
            .having((r) => r.installId, 'installId', repoRow.installId)
            .having((r) => r.outcome, 'outcome', InstallOutcome.repaired),
      );
      expect(
        byId[fileRow.installId],
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.needsFile,
        ),
      );
      // Repo skin is back on disk; token store holds nothing; retained activity
      // tracks only the remaining missing file skin (no package bytes).
      expect(
        await files.exists((await rows.liveById(repoRow.installId))!),
        isTrue,
      );
      expect(tokens.length, 0);
      expect(actions.activity.snapshot.missing.keys, [fileRow.installId]);
    });

    test('in-transaction check refuses and cleans folder when repo is removed during folder write', () async {
      final v1 = _skinZip(id: 'txrepo', version: 1, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(id: 'txrepo', version: 1, zip: v1),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'txrepo').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;

      final writeEntered = Completer<void>();
      final writeGate = Completer<void>();
      final gatedFiles = SkinFiles(
        dir,
        clock: () => ++now,
        writeFile: (file, bytes) async {
          if (!writeEntered.isCompleted) writeEntered.complete();
          await writeGate.future;
          await file.writeAsBytes(bytes, flush: true);
        },
      );
      final gatedInstaller = SkinInstaller(
        queue: queue,
        rows: rows,
        repoRows: repoRows,
        catalogs: catalogs,
        held: held,
        writer: SkinWriter(rows: rows, files: gatedFiles),
        activity: actions.activity,
      );

      final installFuture = gatedInstaller.install(prep.token);
      await writeEntered.future;

      // Pre-check has already passed; remove the repo while disk write is paused.
      await repoRows.remove(repoId);
      writeGate.complete();

      expect(
        await installFuture,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.repoRemoved,
        ),
      );
      expect(await gatedFiles.listFolders(), isEmpty);
      expect(await rows.byId(prep.installId), isNull);
    });

    test('in-transaction check refuses and cleans staged folder when row is removed and revived during folder write', () async {
      final v1 = _skinZip(id: 'txrow', version: 1, thumbPng: _realPng1x1);
      final v2 = _skinZip(id: 'txrow', version: 2, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(id: 'txrow', version: 1, zip: v1),
      ]);
      final prep1 =
          (await held.prepareFromRepo(repoId, 'txrow').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        await actions.installer.install(prep1.token),
        isA<SkinInstalled>(),
      );
      final original = (await rows.liveById(prep1.installId))!;

      await saveRepo([skinEntry(id: 'txrow', version: 2, zip: v2)]);
      final prep2 =
          (await held.prepareFromRepo(repoId, 'txrow').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;

      final writeEntered = Completer<void>();
      final writeGate = Completer<void>();
      final gatedFiles = SkinFiles(
        dir,
        clock: () => ++now,
        writeFile: (file, bytes) async {
          if (!writeEntered.isCompleted) writeEntered.complete();
          await writeGate.future;
          await file.writeAsBytes(bytes, flush: true);
        },
      );
      final gatedInstaller = SkinInstaller(
        queue: queue,
        rows: rows,
        repoRows: repoRows,
        catalogs: catalogs,
        held: held,
        writer: SkinWriter(rows: rows, files: gatedFiles),
        activity: actions.activity,
      );

      final installFuture = gatedInstaller.install(prep2.token);
      await writeEntered.future;

      // Remove and revive the v1 row while v2 folder write is paused.
      await rows.remove(prep1.installId);
      await rows.installOrRevive(
        prep1.installId,
        SkinDraft.fromPackage(prep1.package, packageDir: original.packageDir!),
        const SkinSource.repo(repoUrl: repoUrl),
      );
      final revived = (await rows.liveById(prep1.installId))!;
      expect(revived.updatedAt, greaterThan(original.updatedAt));
      writeGate.complete();

      expect(
        await installFuture,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.reviewStale,
        ),
      );
      // Only the original v1 folder remains; the staged v2 folder is deleted.
      final folders = await gatedFiles.listFolders();
      expect(folders.map((f) => f.key), [
        '${prep1.installId}/${original.packageDir}',
      ]);
      final after = (await rows.liveById(prep1.installId))!;
      expect(after.version, 1);
      expect(after.updatedAt, revived.updatedAt);
    });

    test('catalog refreshed to cover-only with identical id/version/size/hash during folder write is refused, consumes token, cleans folder, and keeps original row', () async {
      final v1 = _skinZip(id: 'coverflip', version: 1, thumbPng: _realPng1x1);
      final v2 = _skinZip(id: 'coverflip', version: 2, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(id: 'coverflip', version: 1, zip: v1),
      ]);
      final prep1 =
          (await held.prepareFromRepo(repoId, 'coverflip').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        await actions.installer.install(prep1.token),
        isA<SkinInstalled>(),
      );
      final original = (await rows.liveById(prep1.installId))!;

      await saveRepo([skinEntry(id: 'coverflip', version: 2, zip: v2)]);
      final prep2 =
          (await held.prepareFromRepo(repoId, 'coverflip').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;

      final writeEntered = Completer<void>();
      final writeGate = Completer<void>();
      final gatedFiles = SkinFiles(
        dir,
        clock: () => ++now,
        writeFile: (file, bytes) async {
          if (!writeEntered.isCompleted) writeEntered.complete();
          await writeGate.future;
          await file.writeAsBytes(bytes, flush: true);
        },
      );
      final gatedInstaller = SkinInstaller(
        queue: queue,
        rows: rows,
        repoRows: repoRows,
        catalogs: catalogs,
        held: held,
        writer: SkinWriter(rows: rows, files: gatedFiles),
        activity: actions.activity,
      );

      final installFuture = gatedInstaller.install(prep2.token);
      await writeEntered.future;

      // Refresh catalog to cover-only with identical id, version, schema,
      // path, size, and sha256 while the folder write is paused.
      await saveRepo([
        skinEntry(id: 'coverflip', version: 2, parts: const ['cover'], zip: v2),
      ]);
      writeGate.complete();

      expect(
        await installFuture,
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.needsNewerApp,
        ),
      );
      // Token is consumed.
      expect(tokens.peek(prep2.token), isNull);
      expect(
        await gatedInstaller.install(prep2.token),
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.tokenExpired,
        ),
      );
      // Staged v2 folder is cleaned; only original v1 folder remains.
      final folders = await gatedFiles.listFolders();
      expect(folders.map((f) => f.key), [
        '${prep1.installId}/${original.packageDir}',
      ]);
      // Original v1 row is untouched.
      final after = (await rows.liveById(prep1.installId))!;
      expect(after.version, 1);
      expect(after.packageDir, original.packageDir);
      expect(after.updatedAt, original.updatedAt);
    });

    test(
      'pre-check refuses cover-only catalog refresh before writing any folder',
      () async {
        final v1 = _skinZip(id: 'coverpre', version: 1, thumbPng: _realPng1x1);
        final repoId = await saveRepo([
          skinEntry(id: 'coverpre', version: 1, zip: v1),
        ]);
        final prep =
            (await held.prepareFromRepo(repoId, 'coverpre').result
                    as Ok<HeldSkinPackage, dynamic>)
                .value;

        await saveRepo([
          skinEntry(
            id: 'coverpre',
            version: 1,
            parts: const ['cover'],
            zip: v1,
          ),
        ]);

        var writeCalls = 0;
        final countedFiles = SkinFiles(
          dir,
          clock: () => ++now,
          writeFile: (file, bytes) async {
            writeCalls++;
            await file.writeAsBytes(bytes, flush: true);
          },
        );
        final countedInstaller = SkinInstaller(
          queue: queue,
          rows: rows,
          repoRows: repoRows,
          catalogs: catalogs,
          held: held,
          writer: SkinWriter(rows: rows, files: countedFiles),
          activity: actions.activity,
        );

        expect(
          await countedInstaller.install(prep.token),
          isA<SkinInstallRefused>().having(
            (r) => r.failure,
            'failure',
            InstallFailure.needsNewerApp,
          ),
        );
        expect(writeCalls, 0);
        expect(tokens.peek(prep.token), isNull);
        expect(await countedFiles.listFolders(), isEmpty);
        expect(await rows.byId(prep.installId), isNull);
      },
    );

    test('pre-check refuses changed but still seekbar-capable parts set with zero writes', () async {
      final v1 = _skinZip(id: 'partschg', version: 1, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(
          id: 'partschg',
          version: 1,
          parts: const ['seekbar'],
          zip: v1,
        ),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'partschg').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;

      await saveRepo([
        skinEntry(
          id: 'partschg',
          version: 1,
          parts: const ['seekbar', 'cover'],
          zip: v1,
        ),
      ]);

      var writeCalls = 0;
      final countedFiles = SkinFiles(
        dir,
        clock: () => ++now,
        writeFile: (file, bytes) async {
          writeCalls++;
          await file.writeAsBytes(bytes, flush: true);
        },
      );
      final countedInstaller = SkinInstaller(
        queue: queue,
        rows: rows,
        repoRows: repoRows,
        catalogs: catalogs,
        held: held,
        writer: SkinWriter(rows: rows, files: countedFiles),
        activity: actions.activity,
      );

      expect(
        await countedInstaller.install(prep.token),
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.reviewStale,
        ),
      );
      expect(writeCalls, 0);
      expect(tokens.peek(prep.token), isNull);
      expect(await countedFiles.listFolders(), isEmpty);
      expect(await rows.byId(prep.installId), isNull);
    });

    test('pure reorder of declared parts is accepted', () async {
      final v1 = _skinZip(id: 'partsord', version: 1, thumbPng: _realPng1x1);
      final repoId = await saveRepo([
        skinEntry(
          id: 'partsord',
          version: 1,
          parts: const ['seekbar', 'cover'],
          zip: v1,
        ),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'partsord').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;

      await saveRepo([
        skinEntry(
          id: 'partsord',
          version: 1,
          parts: const ['cover', 'seekbar'],
          zip: v1,
        ),
      ]);

      expect(await actions.installer.install(prep.token), isA<SkinInstalled>());
      expect(await rows.liveById(prep.installId), isNotNull);
    });
  });

  group('skin parts', () {
    Future<HeldSkinPackage> prepare(int repoId) async =>
        (await held.prepareFromRepo(repoId, 'words').result
                as Ok<HeldSkinPackage, dynamic>)
            .value;

    test(
      'a lyrics-only skin installs, updates, repairs and restores',
      () async {
        final v1 = _lyricsZip(preview: true);
        final repoId = await saveRepo([
          skinEntry(id: 'words', parts: const ['lyrics'], zip: v1),
        ]);
        final prep = await prepare(repoId);
        expect(
          await actions.installer.install(prep.token),
          isA<SkinInstalled>(),
        );
        var row = (await rows.liveById(prep.installId))!;
        expect(row.skinParts, ['lyrics']);
        expect(await files.readAsset(row, 'played.png'), _realPng1x1);
        expect(
          await files.readPreviewAt(
            row.installId,
            row.packageDir!,
            'preview/lyrics.png',
          ),
          _realPng1x1,
        );

        expect(
          await actions.repairer.repair(prep.installId),
          isA<SkinInstalled>(),
        );

        await saveRepo([
          skinEntry(
            id: 'words',
            version: 2,
            parts: const ['lyrics'],
            zip: _lyricsZip(version: 2),
          ),
        ]);
        expect(
          await actions.updater.update(prep.installId),
          isA<SkinInstalled>(),
        );
        row = (await rows.liveById(prep.installId))!;
        expect(row.version, 2);

        Directory('${files.root.path}/${row.installId}')
            .deleteSync(recursive: true);
        await actions.restorer.restoreAtStartup();
        expect(
          await files.exists((await rows.liveById(prep.installId))!),
          isTrue,
        );
      },
    );

    test('a lyrics-only skin is no seek bar style', () async {
      picker.files['l'] = _lyricsZip();
      final prep =
          (await held
                      .prepareFromFile(
                        const PickedDocument(name: 'words.zip', handle: 'l'),
                      )
                      .result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(await actions.installer.install(prep.token), isA<SkinInstalled>());
      final row = (await rows.liveById(prep.installId))!;
      List<InstalledSeekbarSkinRecord> recordsFor(List<String> parts) =>
          buildInstalledSeekbarSkinRecords(
            [
              InstalledSkinView(
                installId: row.installId,
                id: row.id,
                version: row.version,
                parts: parts,
                name: 'Words',
                author: '',
                description: '',
                license: '',
                size: row.size,
                origin: row.originKind,
                repoUrl: row.repoUrl,
                packageDir: row.packageDir,
                packageSha256: row.packageSha256,
                installedAt: row.installedAt,
                updatedAt: row.updatedAt,
                manifest: rows.manifestOf(row),
              ),
            ],
            updateIds: const {},
            files: files,
          );
      expect(recordsFor(row.skinParts), isEmpty);
      // A column that says seek bar over a manifest without one is broken.
      expect(
        recordsFor(['seekbar']).single.unreadableReason,
        SkinUnreadableReason.broken,
      );
    });

    test(
      'a skin installed before lyrics were drawn keeps only the seek bar',
      () async {
        final drawing = appSkinParts;
        hideLyricsPart();
        final zip = _lyricsZip(seekbar: true);
        final repoId = await saveRepo([
          skinEntry(id: 'words', parts: const ['seekbar', 'lyrics'], zip: zip),
        ]);
        final prep = await prepare(repoId);
        expect(
          await actions.installer.install(prep.token),
          isA<SkinInstalled>(),
        );

        appSkinParts = drawing;
        final row = (await rows.liveById(prep.installId))!;
        expect(rows.manifestOf(row)!.parts.keys, ['seekbar']);
        expect(row.skinParts, ['seekbar']);
      },
    );

    test('a catalog that lists lyrics the package lacks is refused', () async {
      final repoId = await saveRepo([
        skinEntry(
          id: 'neon',
          parts: const ['seekbar', 'lyrics'],
          zip: _skinZip(),
        ),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      expect(
        prep.problems.single,
        isA<SkinCatalogDiffers>().having((p) => p.fields, 'fields', ['parts']),
      );
    });

    test('a listed part of a newer kind is left out, not refused', () async {
      final repoId = await saveRepo([
        skinEntry(
          id: 'words',
          parts: const ['seekbar', 'lyrics'],
          zip: _lyricsZip(seekbar: true, kind: 'hologram'),
        ),
      ]);
      expect((await prepare(repoId)).problems, isEmpty);
    });

    test(
      'a lyrics-only catalog entry needs a newer app while hidden',
      () async {
        hideLyricsPart();
        final repoId = await saveRepo([
          skinEntry(id: 'words', parts: const ['lyrics'], zip: _lyricsZip()),
        ]);
        expect(
          await held.prepareFromRepo(repoId, 'words').result,
          isA<Err<HeldSkinPackage, PrepareFailure>>().having(
            (e) => e.error,
            'error',
            isA<EntryNeedsNewerApp>(),
          ),
        );
      },
    );

    test('a broken lyrics picture is named at install', () async {
      final pkg = (readSkinPackage(
        _lyricsZip(seekbar: true, played: pngBytes(1, 1)),
      ) as Ok<SkinPackage, dynamic>).value;
      expect(
        await const FlutterSkinAssetDecoder().checkPackage(pkg),
        const SkinDecodeProblem(asset: 'assets/played.png', reason: 'decode'),
      );
    });
  });
}
