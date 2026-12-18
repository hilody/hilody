import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/plugins/data/install/remover.dart';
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
import 'package:hilody/src/plugins/data/store/plugin_repo_rows.dart';
import 'package:hilody/src/plugins/domain/catalog/catalog.dart';
import 'package:hilody/src/plugins/domain/install/install_result.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_id.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_result.dart';
import 'package:hilody/src/plugins/domain/skins/skin_install_rules.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package.dart';
import 'package:hilody/src/plugins/domain/skins/skin_package_reader.dart';

import '../../database/support/test_db.dart';
import '../../support/fake_document_picker.dart';
import '../fixtures/image_bytes.dart';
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
}) {
  final seekbar = <String, Object?>{
    'track': {'kind': 'flat'},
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
    'assets/thumb.json': ?lottieBytes,
    'assets/spark.png': ?emitterPng,
  });
}

class _PassDecoder implements SkinAssetDecoder {
  SkinDecodeProblem? nextProblem;
  int calls = 0;

  @override
  Future<SkinDecodeProblem?> checkPackage(SkinPackage package) async {
    calls++;
    return nextProblem;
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
  late SkinTokenStore tokens;
  late FakeFetcher fetcher;
  late FakeDocumentPicker picker;
  late _PassDecoder decoder;
  late PluginWriteQueue queue;
  late SkinHeldPackages held;
  late SkinActions actions;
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
    tokens = SkinTokenStore();
    picker = FakeDocumentPicker.inMemory();
    decoder = _PassDecoder();
    fetcher = FakeFetcher((uri) async {
      final bytes = zipsByUrl[uri];
      if (bytes == null) return failed(FetchFailureKind.badStatus);
      return served(bytes, url: uri);
    });
    final sweeper = SkinSweeper(rows, files);
    final startup = Completer<List<SkinRestoreCandidate>>();
    queue = PluginWriteQueue(
      firstJob: () async {
        startup.complete(await sweeper.findMissing() ?? const []);
        await sweeper.sweep();
      },
    );
    held = SkinHeldPackages(
      fetcher: fetcher,
      guard: RepoAddressGuard(resolver: (_) async => [publicIp()]),
      picker: picker,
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

    test('catalog size or sha256 mismatch refuses install', () async {
      final v1 = _skinZip(id: 'neon', version: 1);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1, overrideSha: 'f' * 64),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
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
      final prepSize =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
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

  group('audit guards (10-03, 10-04, 10-14, 10-09 / 10-R01)', () {
    test('10-03: incompatible / newer-schema catalog entries excluded from findSkinUpdates and updateAll', () async {
      final v1 = _skinZip(id: 'neon', version: 1);
      final v2 = _skinZip(id: 'neon', version: 2);
      final repoId = await saveRepo([
        skinEntry(id: 'neon', version: 1, zip: v1),
      ]);
      final prep =
          (await held.prepareFromRepo(repoId, 'neon').result
                  as Ok<HeldSkinPackage, dynamic>)
              .value;
      await actions.installer.install(prep.token);

      // Catalog advertises v2 with unsupported parts (`cover` only) and newer schema.
      await saveRepo([
        skinEntry(id: 'neon', version: 2, parts: const ['cover'], zip: v2),
      ]);
      expect(
        findSkinUpdates(
          live: await rows.live(),
          repos: await repoRows.all(),
          catalogs: catalogs,
        ),
        isEmpty,
      );
      final state = await actions.updateAll.run();
      expect(state.total, 0);
      expect(state.outcomes, isEmpty);
    });

    test('10-04: removal during download refuses pluginGone (never fresh install) and discards token', () async {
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

    test('10-14: concurrent install calls with same token share the in-flight result; post-completion call gets tokenExpired', () async {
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

    test('10-09 / 10-R01: restorer re-downloads missing repo skins and flags file skins without retaining package bytes', () async {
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

      final outcomes = await actions.restorer.restoreMissing();
      expect(outcomes, hasLength(2));
      final byId = {for (final o in outcomes) o.installId: o.result};
      expect(
        byId[repoRow.installId],
        isA<SkinInstalled>().having(
          (r) => r.outcome,
          'outcome',
          InstallOutcome.repaired,
        ),
      );
      expect(
        byId[fileRow.installId],
        isA<SkinInstallRefused>().having(
          (r) => r.failure,
          'failure',
          InstallFailure.needsFile,
        ),
      );
      // Repo skin is back on disk; token store holds nothing.
      expect(
        await files.exists((await rows.liveById(repoRow.installId))!),
        isTrue,
      );
      expect(tokens.length, 0);
    });
  });
}
