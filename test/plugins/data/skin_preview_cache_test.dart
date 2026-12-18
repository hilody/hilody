import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/plugins/data/install/write_queue.dart';
import 'package:hilody/src/plugins/data/repos/repo_address_guard.dart';
import 'package:hilody/src/plugins/data/repos/repo_refresher.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/data/skins/skin_preview_cache.dart';
import 'package:hilody/src/plugins/data/store/plugin_repo_rows.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';
import 'package:hilody/src/plugins/domain/package/package_limits.dart';

import '../../database/support/test_db.dart';
import '../fixtures/image_bytes.dart';
import 'services_test_support.dart';

void main() {
  late AppDatabase db;
  late Directory dataDir;
  late Directory cacheDir;
  late PluginRepoRows repoRows;
  late PluginRepoRow repo;
  late FakeFetcher fetcher;
  late RepoAddressGuard guard;
  var now = DateTime(2026);
  var resolved = [publicIp()];

  setUp(() async {
    db = openTestDb();
    dataDir = Directory.systemTemp.createTempSync('hilody_skin_prev_data_');
    cacheDir = Directory.systemTemp.createTempSync('hilody_skin_prev_cache_');
    repoRows = PluginRepoRows(db);
    now = DateTime(2026);
    resolved = [publicIp()];
    final (_, id) = await repoRows.add(
      url: 'https://skins.example.com/skins.json',
      name: 'Hilody Skins',
      catalogJson: '{"metadata":{"name":"Hilody Skins","author":"hilody"},"data":[],"skins":[]}',
      addressKind: AddressKind.public,
      now: 1,
    );
    repo = (await repoRows.byId(id!))!;
    guard = RepoAddressGuard(resolver: (_) async => resolved, clock: () => now);
    fetcher = FakeFetcher((uri) async => served(webpLossy(800, 320), url: uri));
  });

  tearDown(() async {
    await db.close();
    dataDir.deleteSync(recursive: true);
    cacheDir.deleteSync(recursive: true);
  });

  SkinPreviewCache makeCache() => SkinPreviewCache(
    fetcher: fetcher,
    guard: guard,
    files: SkinFiles(dataDir),
    cacheDir: cacheDir,
    clock: () => now,
  );

  test('downloads with NetPolicy.skinPreview + repo address kind and caches on disk', () async {
    final previewUrl = Uri.parse('https://skins.example.com/p/neon-light.webp');
    final cache1 = makeCache();

    final first = await cache1.catalogPreview(
      repo,
      previewUrl,
      sha256: 'abc',
      size: 123,
    );
    expect(first, isNotNull);
    expect(fetcher.calls, hasLength(1));
    expect(fetcher.calls.single.policy, NetPolicy.skinPreview);
    expect(fetcher.calls.single.catalogKind, AddressKind.public);
    expect(
      cache1
          .diskFileFor(repo.id, previewUrl, sha256: 'abc', size: 123)
          .existsSync(),
      isTrue,
    );

    // Fresh cache instance reads from disk without hitting the network.
    final cache2 = makeCache();
    final second = await cache2.catalogPreview(
      repo,
      previewUrl,
      sha256: 'abc',
      size: 123,
    );
    expect(second, first);
    expect(fetcher.calls, hasLength(1));

    // Changing sha256 or size busts the cache key and fetches again.
    await cache2.catalogPreview(repo, previewUrl, sha256: 'def', size: 123);
    expect(fetcher.calls, hasLength(2));
    await cache2.catalogPreview(repo, previewUrl, sha256: 'def', size: 456);
    expect(fetcher.calls, hasLength(3));
  });

  test(
    'refuses non-PNG/WebP, animated, > 2048 px, and > 100 KiB before caching',
    () async {
      final cache = makeCache();
      final cases = <String, Uint8List>{
        'jpeg': Uint8List.fromList([
          0xff,
          0xd8,
          0xff,
          0xe0,
          0,
          16,
          0x4a,
          0x46,
          0x49,
          0x46,
          0,
          1,
        ]),
        'apng': pngBytes(800, 320, animated: true),
        'anim-webp': webpExtended(800, 320, animated: true),
        'too-wide': webpLossy(2049, 320),
        'too-large': Uint8List(maxSkinPreviewBytes + 1)
          ..setAll(0, webpLossy(800, 320)),
      };
      for (final entry in cases.entries) {
        fetcher.answer = (uri) async => served(entry.value, url: uri);
        final url = Uri.parse(
          'https://skins.example.com/bad/${entry.key}.webp',
        );
        expect(
          await cache.catalogPreview(repo, url),
          isNull,
          reason: entry.key,
        );
        expect(
          cache.diskFileFor(repo.id, url).existsSync(),
          isFalse,
          reason: entry.key,
        );
      }

      // Valid static PNG also accepted (even without .png extension in URL).
      fetcher.answer = (uri) async => served(pngBytes(800, 320), url: uri);
      final noExt = Uri.parse('https://skins.example.com/preview?id=1');
      expect(await cache.catalogPreview(repo, noExt), isNotNull);
    },
  );

  test('refused repo address fails closed without fetching', () async {
    // 0.0.0.0 is classified as refused by AddressClass -> RepoAddressGuard
    // fails closed and no preview fetch runs.
    resolved = [InternetAddress('0.0.0.0')];
    final cache = makeCache();
    final url = Uri.parse('https://skins.example.com/p/neon.webp');
    expect(await cache.catalogPreview(repo, url), isNull);
    expect(fetcher.calls, isEmpty);
  });

  test('refreshAll clears memory, disk cache, and failure memos so previews re-fetch', () async {
    final previewUrl = Uri.parse('https://skins.example.com/p/neon.webp');
    final catalogUrl = Uri.parse(repo.url);
    final img1 = webpLossy(800, 320);
    final img2 = pngBytes(800, 320);
    var currentImg = img1;
    fetcher.answer = (uri) async {
      if (uri == catalogUrl) {
        return served(
          utf8.encode(
            '{"metadata":{"name":"Hilody Skins","author":"hilody"},"data":[],"skins":[]}',
          ),
          url: uri,
        );
      }
      return served(currentImg, url: uri);
    };

    final cache = makeCache();
    final queue = PluginWriteQueue(firstJob: () async {});
    addTearDown(queue.close);
    final refresher = RepoRefresher(
      rows: repoRows,
      fetcher: fetcher,
      queue: queue,
      guard: guard,
    );
    refresher.addOnRefreshedAll(() => cache.onRefreshAll());

    expect(await cache.catalogPreview(repo, previewUrl), img1);
    expect(cache.diskFileFor(repo.id, previewUrl).existsSync(), isTrue);

    currentImg = img2;
    await refresher.refreshAll();
    // Wait a microtask for async disk delete to settle.
    await Future<void>.delayed(Duration.zero);

    final refreshed = await cache.catalogPreview(repo, previewUrl);
    expect(refreshed, img2);
  });
}
