import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/data/cloud/browse/browse_cover_cache.dart';
import 'package:kanaru/src/library/data/cloud/browse/browse_for.dart';
import 'package:kanaru/src/library/data/cloud/browse/browse_session_cache.dart';
import 'package:kanaru/src/library/domain/cloud/browse/browse_result.dart';
import 'package:kanaru/src/library/domain/cloud/browse/browse_search_filter.dart';
import 'package:kanaru/src/library/domain/cloud/library_folder_cover.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/storage/data/net/host_limiter.dart';
import 'package:kanaru/src/storage/data/net/source_http_client.dart';
import 'package:kanaru/src/storage/data/subsonic/browse/subsonic_library_browse.dart';
import 'package:kanaru/src/storage/data/subsonic/subsonic_client.dart';
import 'package:kanaru/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:kanaru/src/storage/data/webdav/browse/webdav_folder_browse.dart';
import 'package:kanaru/src/storage/data/webdav/webdav_client.dart';
import 'package:kanaru/src/storage/data/webdav/webdav_provider.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/cloud_cards.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/folder_cloud_browse.dart';
import 'package:kanaru/src/storage/domain/cloud/browse/library_cloud_browse.dart';
import 'package:kanaru/src/storage/domain/cloud/cloud_folder.dart';
import 'package:kanaru/src/storage/domain/cloud/connection_result.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';
import 'package:kanaru/src/storage/domain/cloud/storage_provider.dart';
import 'package:kanaru/src/storage/domain/net/source_address.dart';
import 'package:kanaru/src/storage/domain/net/source_http_types.dart';
import 'package:kanaru/src/storage/domain/net/source_priority.dart';

import '../../../storage/subsonic/browse/fake_cloud_browse.dart';

final class _UnsupportedProvider implements StorageProvider {
  @override
  Future<Result<ConnectionResult, SourceError>> connect({
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<CloudFolderPage, SourceError>> browseFolders(
    String? folderId, {
    String? pageToken,
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) => throw UnimplementedError();

  @override
  Future<Result<String?, SourceError>> fetchLyrics(
    String locator, {
    required CancelToken cancel,
  }) => throw UnimplementedError();
}

void main() {
  group('BrowseSessionCache', () {
    test('evicts least recently used entry on the 65th key per kind', () {
      final cache = BrowseSessionCache();
      for (var i = 1; i <= 64; i++) {
        cache.put('library', 'u1', 'call-$i', 'val-$i');
      }
      expect(cache.lengthOf('library'), 64);

      // Promote call-1 to MRU so call-2 becomes LRU.
      expect(cache.get<String>('library', 'u1', 'call-1'), 'val-1');

      // 65th insert evicts call-2, keeps call-1.
      cache.put('library', 'u1', 'call-65', 'val-65');
      expect(cache.lengthOf('library'), 64);
      expect(cache.get<String>('library', 'u1', 'call-2'), isNull);
      expect(cache.get<String>('library', 'u1', 'call-1'), 'val-1');
      expect(cache.get<String>('library', 'u1', 'call-65'), 'val-65');

      // Another kind has its own independent 64-key budget.
      cache.put('folder', 'u1', 'level:root', 'folder-val');
      expect(cache.lengthOf('library'), 64);
      expect(cache.lengthOf('folder'), 1);
    });

    test('invalidate drops only the targeted (uid, call) key', () {
      final cache = BrowseSessionCache();
      cache.put('library', 'u1', 'albums:', 'a');
      cache.put('library', 'u2', 'albums:', 'b');

      cache.invalidate('library', 'u1', 'albums:');
      expect(cache.get<String>('library', 'u1', 'albums:'), isNull);
      expect(cache.get<String>('library', 'u2', 'albums:'), 'b');
    });
  });

  group('BrowseCoverCache', () {
    test('null or blank coverRef makes 0 requests', () async {
      var requests = 0;
      final browse = FakeCloudBrowse(
        onCover: (_, _, _) async {
          requests++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
        },
      );
      final cache = BrowseCoverCache();

      expect(
        await cache.fetch(
          uid: 'u1',
          coverRef: null,
          cardPx: 120,
          browse: browse,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(
        await cache.fetch(
          uid: 'u1',
          coverRef: '   ',
          cardPx: 120,
          browse: browse,
          cancel: CancelToken(),
        ),
        isNull,
      );
      expect(requests, 0);
    });

    test('non-image responses (null, XML, JSON) are remembered so second call makes 0 requests', () async {
      final counts = <String, int>{};
      final browse = FakeCloudBrowse(
        onCover: (ref, _, _) async {
          counts[ref] = (counts[ref] ?? 0) + 1;
          return switch (ref) {
            'null-ref' => const Ok(null),
            'xml-ref' => Ok(Uint8List.fromList(utf8.encode('<error/>'))),
            'json-ref' => Ok(
              Uint8List.fromList(utf8.encode('  {"status":"failed"}')),
            ),
            _ => Ok(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])),
          };
        },
      );
      final cache = BrowseCoverCache();

      for (final ref in ['null-ref', 'xml-ref', 'json-ref']) {
        expect(
          await cache.fetch(
            uid: 'u1',
            coverRef: ref,
            cardPx: 120,
            browse: browse,
            cancel: CancelToken(),
          ),
          isNull,
        );
        expect(
          await cache.fetch(
            uid: 'u1',
            coverRef: ref,
            cardPx: 200,
            browse: browse,
            cancel: CancelToken(),
          ),
          isNull,
        );
        expect(counts[ref], 1, reason: 'second fetch for $ref must be skipped');
      }
    });

    test('rounds 2x card px up to 300 or 600', () async {
      expect(browseCoverSize(64), 300);
      expect(browseCoverSize(150), 300);
      expect(browseCoverSize(150.5), 600);
      expect(browseCoverSize(240), 600);
      expect(browseCoverSize(400), 600);

      final requestedSizes = <int?>[];
      final browse = FakeCloudBrowse(
        onCover: (_, size, _) async {
          requestedSizes.add(size);
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
        },
      );
      final cache = BrowseCoverCache();

      await cache.fetch(
        uid: 'u1',
        coverRef: 'c1',
        cardPx: 140,
        browse: browse,
        cancel: CancelToken(),
      );
      await cache.fetch(
        uid: 'u1',
        coverRef: 'c1',
        cardPx: 160,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(requestedSizes, [300, 600]);
    });

    test('evicts LRU image past 200 entries', () async {
      var requests = 0;
      final browse = FakeCloudBrowse(
        onCover: (ref, _, _) async {
          requests++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, requests & 0xFF]));
        },
      );
      final cache = BrowseCoverCache();

      for (var i = 1; i <= 200; i++) {
        await cache.fetch(
          uid: 'u1',
          coverRef: 'c-$i',
          cardPx: 100,
          browse: browse,
          cancel: CancelToken(),
        );
      }
      expect(cache.length, 200);
      expect(requests, 200);

      // Hit c-1 to promote it to MRU so c-2 is LRU.
      await cache.fetch(
        uid: 'u1',
        coverRef: 'c-1',
        cardPx: 100,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(requests, 200);

      // 201st entry evicts c-2.
      await cache.fetch(
        uid: 'u1',
        coverRef: 'c-201',
        cardPx: 100,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(cache.length, 200);
      expect(requests, 201);

      // c-1 is still cached (0 new requests).
      await cache.fetch(
        uid: 'u1',
        coverRef: 'c-1',
        cardPx: 100,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(requests, 201);

      // c-2 was evicted and must re-fetch.
      await cache.fetch(
        uid: 'u1',
        coverRef: 'c-2',
        cardPx: 100,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(requests, 202);
    });

    test('fetches on metered networks and skips only when offline', () async {
      var network = NetworkCostLevel.metered;
      var requests = 0;
      final browse = FakeCloudBrowse(
        onCover: (_, _, _) async {
          requests++;
          return Ok(Uint8List.fromList([0xFF, 0xD8, 0xFF]));
        },
      );
      final cache = BrowseCoverCache(networkCost: () => network);

      // Metered network still fetches interactive browse covers.
      final meteredBytes = await cache.fetch(
        uid: 'u1',
        coverRef: 'c-metered',
        cardPx: 100,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(meteredBytes, isNotNull);
      expect(requests, 1);

      // Offline skips without poisoning the no-cover set.
      network = NetworkCostLevel.offline;
      final offlineBytes = await cache.fetch(
        uid: 'u1',
        coverRef: 'c-offline',
        cardPx: 100,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(offlineBytes, isNull);
      expect(requests, 1);

      // Once back online, c-offline can fetch.
      network = NetworkCostLevel.unmetered;
      final onlineBytes = await cache.fetch(
        uid: 'u1',
        coverRef: 'c-offline',
        cardPx: 100,
        browse: browse,
        cancel: CancelToken(),
      );
      expect(onlineBytes, isNotNull);
      expect(requests, 2);
    });
  });

  group('browseFor', () {
    late SourceHttpClient http;

    setUp(() {
      http = SourceHttpClient(limiter: HostLimiter());
    });

    tearDown(() => http.close());

    test('returns right capability carrying the accountUid', () {
      final address = (SourceAddress.parse(
        'https://music.example.com',
      ) as Ok<SourceAddress, SourceAddressError>).value;
      final subsonic = SubsonicProvider(
        SubsonicClient.login(http, address, 'alice', 'secret'),
      );
      final webdav = WebDavProvider(
        WebDavClient(http, address, 'alice', 'secret'),
      );

      final subBrowse = browseFor(subsonic, 'sub-uid-1');
      expect(subBrowse, isA<LibraryCloudBrowse>());
      expect(subBrowse, isA<SubsonicLibraryBrowse>());
      expect((subBrowse as SubsonicLibraryBrowse).accountUid, 'sub-uid-1');

      final davBrowse = browseFor(webdav, 'dav-uid-1');
      expect(davBrowse, isA<FolderCloudBrowse>());
      expect(davBrowse, isA<WebDavFolderBrowse>());
      expect((davBrowse as WebDavFolderBrowse).accountUid, 'dav-uid-1');

      expect(browseFor(_UnsupportedProvider(), 'other-uid'), isNull);
      expect(() => browseFor(subsonic, ''), throwsArgumentError);
    });
  });

  group('filterListedFolderEntries', () {
    test('filters folders and files case- and diacritic-insensitively', () {
      final folders = [
        BrowsedFolder(
          folder: const CloudFolder(id: 'f1', name: 'Nhạc Việt Nam'),
          cover: NoCover(),
        ),
        BrowsedFolder(
          folder: const CloudFolder(id: 'f2', name: 'Classical'),
          cover: NoCover(),
        ),
        BrowsedFolder(
          folder: const CloudFolder(id: 'f1', name: 'Nhạc Việt Nam'),
          cover: NoCover(),
        ),
      ];
      final files = [
        BrowsedFile(
          item: const CloudSongItem(
            accountUid: 'dav-1',
            locator: 'f1/01.flac',
            relPath: 'f1/01.flac',
          ),
          title: 'Đêm Trắng',
          hasReadTags: true,
        ),
        BrowsedFile(
          item: const CloudSongItem(
            accountUid: 'dav-1',
            locator: 'f2/Violin Concerto.flac',
            relPath: 'f2/Violin Concerto.flac',
          ),
          title: 'Violin Concerto',
        ),
      ];

      final vietHits = filterListedFolderEntries(
        folders: folders,
        files: files,
        query: 'nhac viet',
      );
      expect(vietHits.folders.map((f) => f.folder.id), ['f1']);
      expect(vietHits.files, isEmpty);

      final songHits = filterListedFolderEntries(
        folders: folders,
        files: files,
        query: 'DEM TRANG',
      );
      expect(songHits.folders, isEmpty);
      expect(songHits.files.map((f) => f.item.locator), ['f1/01.flac']);

      final emptyHits = filterListedFolderEntries(
        folders: folders,
        files: files,
        query: '   ',
      );
      expect(emptyHits.folders, isEmpty);
      expect(emptyHits.files, isEmpty);
    });
  });
}
