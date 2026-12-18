import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/data/repos/repo_address_guard.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/data/skins/skin_preview_cache.dart';
import 'package:hilody/src/plugins/data/store/plugin_repo_rows.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';
import 'package:hilody/src/plugins/domain/package/package_limits.dart';
import 'package:hilody/src/plugins/state/plugin_services_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/skins/skin_services_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';
import '../../support/test_app_paths.dart';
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

  test('production refreshAll wiring clears failure memos without wiping cached previews', () async {
    final tmp = Directory.systemTemp.createTempSync('hilody_skin_prev_prod_');
    addTearDown(() => tmp.deleteSync(recursive: true));

    const ipRepoUrl = 'https://93.184.216.34/skins.json';
    final cachedUrl = Uri.parse('https://93.184.216.34/p/cached.webp');
    final retryUrl = Uri.parse('https://93.184.216.34/p/retry.webp');
    final imgCached = webpLossy(800, 320);
    final imgRetried = pngBytes(800, 320);
    var failRetry = true;
    final prodFetcher = FakeFetcher((uri) async {
      if (uri == Uri.parse(ipRepoUrl)) {
        return served(
          utf8.encode(
            '{"metadata":{"name":"Hilody Skins","author":"hilody"},"data":[],"skins":[]}',
          ),
          url: uri,
        );
      }
      if (uri == cachedUrl) return served(imgCached, url: uri);
      if (uri == retryUrl) {
        if (failRetry) return failed(FetchFailureKind.network);
        return served(imgRetried, url: uri);
      }
      return failed(FetchFailureKind.badStatus);
    });

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.under(tmp)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
        pluginFetcherProvider.overrideWithValue(prodFetcher),
        pluginClockProvider.overrideWithValue(() => now.millisecondsSinceEpoch),
      ],
    );
    addTearDown(container.dispose);

    final (_, prodRepoId) = await repoRows.add(
      url: ipRepoUrl,
      name: 'Hilody Skins',
      catalogJson: '{"metadata":{"name":"Hilody Skins","author":"hilody"},"data":[],"skins":[]}',
      addressKind: AddressKind.public,
      now: 1,
    );
    final prodRepo = (await repoRows.byId(prodRepoId!))!;

    final previews = container.read(skinServicesProvider).previews;
    final refresher = container.read(pluginServicesProvider).refresher;

    // 1. Seed a valid cached preview (memory + disk).
    expect(
      await previews.catalogPreview(
        prodRepo,
        cachedUrl,
        sha256: 'a' * 64,
        size: 1000,
      ),
      imgCached,
    );
    final cachedDisk = previews.diskFileFor(
      prodRepo.id,
      cachedUrl,
      sha256: 'a' * 64,
      size: 1000,
    );
    expect(cachedDisk.existsSync(), isTrue);

    // 2. Seed a failure memo; immediate second call must be memoized (no fetch).
    expect(
      await previews.catalogPreview(
        prodRepo,
        retryUrl,
        sha256: 'b' * 64,
        size: 1000,
      ),
      isNull,
    );
    final callsAfterFailure = prodFetcher.calls.length;
    expect(
      await previews.catalogPreview(
        prodRepo,
        retryUrl,
        sha256: 'b' * 64,
        size: 1000,
      ),
      isNull,
    );
    expect(prodFetcher.calls.length, callsAfterFailure);

    // 3. Production refreshAll clears failure memos while keeping valid cache.
    failRetry = false;
    await refresher.refreshAll();

    // Valid preview is NOT wiped on disk or re-fetched for the same sha/size.
    expect(cachedDisk.existsSync(), isTrue);
    final callsBeforeCachedRead = prodFetcher.calls.length;
    expect(
      await previews.catalogPreview(
        prodRepo,
        cachedUrl,
        sha256: 'a' * 64,
        size: 1000,
      ),
      imgCached,
    );
    expect(prodFetcher.calls.length, callsBeforeCachedRead);

    // Previously failed preview retries immediately and succeeds.
    expect(
      await previews.catalogPreview(
        prodRepo,
        retryUrl,
        sha256: 'b' * 64,
        size: 1000,
      ),
      imgRetried,
    );
  });

  test('refuses symlinked preview cache root and preserves outside sentinel', () async {
    final outside = Directory('${cacheDir.path}/outside_previews')
      ..createSync();
    final sentinel = File('${outside.path}/keep.txt')
      ..writeAsStringSync('keep');
    Link('${cacheDir.path}/skin-previews').createSync(outside.path);

    final cache = makeCache();
    final url = Uri.parse('https://skins.example.com/p/sym.webp');
    // Fetch returns bytes in memory but must not write into the symlink target.
    expect(
      await cache.catalogPreview(repo, url, sha256: 'c' * 64, size: 10),
      isNotNull,
    );
    expect(outside.listSync().map((e) => e.path), [sentinel.path]);

    // Fresh cache refuses reading from the symlinked directory.
    final fresh = makeCache();
    final hashFile = fresh.diskFileFor(
      repo.id,
      url,
      sha256: 'c' * 64,
      size: 10,
    );
    File('${outside.path}/${hashFile.uri.pathSegments.last}')
        .writeAsBytesSync(webpLossy(800, 320));
    fetcher.answer = (u) async => failed(FetchFailureKind.network);
    expect(
      await fresh.catalogPreview(repo, url, sha256: 'c' * 64, size: 10),
      isNull,
    );
    expect(await fresh.pruneStaleTempFiles(), 0);
    expect(sentinel.existsSync(), isTrue);
  });

  test('prunes stale owned temp preview files under the writer lock', () async {
    final cache = makeCache();
    cache.cacheRoot.createSync(recursive: true);
    final staleTmp = File('${cache.cacheRoot.path}/${'a' * 32}.img.tmp-999')
      ..writeAsBytesSync([1, 2, 3]);
    final validImg = File('${cache.cacheRoot.path}/${'b' * 32}.img')
      ..writeAsBytesSync(webpLossy(800, 320));
    final unrelated = File('${cache.cacheRoot.path}/notes.txt')
      ..writeAsStringSync('keep');

    expect(await cache.pruneStaleTempFiles(), 1);
    expect(staleTmp.existsSync(), isFalse);
    expect(validImg.existsSync(), isTrue);
    expect(unrelated.existsSync(), isTrue);
  });
}
