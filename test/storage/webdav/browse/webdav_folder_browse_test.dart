import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/domain/cloud/remote_revision.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/data/webdav/browse/webdav_folder_browse.dart';
import 'package:hilody/src/storage/data/webdav/webdav_client.dart';
import 'package:hilody/src/storage/data/webdav/webdav_provider.dart';
import 'package:hilody/src/storage/domain/cloud/browse/browse_page.dart';
import 'package:hilody/src/storage/domain/cloud/browse/folder_cloud_browse.dart';
import 'package:hilody/src/storage/domain/cloud/browse/library_cloud_browse.dart';
import 'package:hilody/src/storage/domain/cloud/remote_entry.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';
import 'package:hilody/src/storage/domain/net/source_address.dart';
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';
import 'package:hilody/src/storage/domain/net/source_priority.dart';
import 'package:logging/logging.dart';

import '../server.dart';

T _ok<T>(Result<T, SourceError> result) => result.fold(
  (v) => v,
  (e) => fail('Unexpected error: ${e.kind} (${e.statusCode})'),
);

SourceError _err<T>(Result<T, SourceError> result) =>
    result.fold((v) => fail('Expected error, got $v'), (e) => e);

Future<WebDavClient> _serveAt(
  String basePath,
  Future<void> Function(HttpRequest) handle,
) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final address =
      (SourceAddress.parse(
            'http://127.0.0.1:${server.port}$basePath',
          ) as Ok).value
          as SourceAddress;
  final http = SourceHttpClient();
  addTearDown(() async {
    http.close();
    await server.close(force: true);
  });
  server.listen(handle);
  return WebDavClient(http, address, 'demo', 'pass');
}

final class _RecordingHttp extends Fake implements SourceHttpClient {
  final requests = <SourceRequest>[];
  final deadlines = <Duration?>[];
  late SourceStreamResponse Function(SourceRequest) handler;

  @override
  Future<Result<SourceStreamResponse, SourceNetError>> openStream(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
  }) async {
    requests.add(request);
    deadlines.add(deadline);
    return Ok(handler(request));
  }
}

void main() {
  late CancelToken cancel;

  setUp(() {
    cancel = CancelToken();
  });

  test('exposes FolderCloudBrowse only and rejects server search', () async {
    final browse = WebDavFolderBrowse(
      WebDavProvider(await serve((req) async => req.response.close())),
    );
    expect(browse, isA<FolderCloudBrowse>());
    expect(browse, isNot(isA<LibraryCloudBrowse>()));
    expect(browse.supportsServerSearch, isFalse);
    expect(
      () => browse.searchFolders('abc', cancel: cancel),
      throwsUnsupportedError,
    );
  });

  test('root null lists folders and audio sorted case-insensitively and drops junk', () async {
    var calls = 0;
    String? requestedPath;
    String? requestedDepth;
    final browse = WebDavFolderBrowse(
      WebDavProvider(
        await serve((req) async {
          calls++;
          requestedPath = req.uri.path;
          requestedDepth = req.headers.value('depth');
          req.response.statusCode = 207;
          req.response.write(
            multi(
              item('') +
                  item('zeta/') +
                  item('Alpha/') +
                  item('.hidden/') +
                  item('__MACOSX/') +
                  item('@eaDir/') +
                  item('@Recycle/') +
                  item('#snapshot/') +
                  item('System Volume Information/') +
                  item('#recycle/') +
                  item('cover.jpg') +
                  item('notes.txt') +
                  item('.DS_Store') +
                  item('track.lrc') +
                  item('video.mp4') +
                  item(
                    'dsd.dff',
                    etag: 'e3',
                    extra: '<getcontentlength>1024</getcontentlength>',
                  ) +
                  item(
                    'Zulu.mp3',
                    etag: 'e2',
                    extra: '<getcontentlength>2048</getcontentlength>',
                  ) +
                  item(
                    'beta.FLAC',
                    etag: 'e1',
                    extra:
                        '<getcontentlength>4096</getcontentlength>'
                        '<fileid>fid-1</fileid>'
                        '<getlastmodified>Fri, 11 Dec 2026 15:33:55 GMT</getlastmodified>',
                  ),
            ),
          );
          await req.response.close();
        }),
      ),
      accountUid: 'dav-1',
    );

    final page = _ok(await browse.level(null, cancel: cancel));
    expect(calls, 1);
    expect(requestedPath, '/dav/');
    expect(requestedDepth, '1');
    expect(page.nextPageToken, isNull);
    expect(page.folders.map((f) => (f.id, f.name)), [
      ('Alpha', 'Alpha'),
      ('zeta', 'zeta'),
    ]);
    expect(page.files.map((f) => (f.locator, f.relPath, f.sizeBytes)), [
      ('beta.FLAC', 'beta.FLAC', 4096),
      ('dsd.dff', 'dsd.dff', 1024),
      ('Zulu.mp3', 'Zulu.mp3', 2048),
    ]);
    expect(page.files.first.accountUid, 'dav-1');
    expect(page.files.first.serverTags, isNull);

    final expectedEntry = RemoteEntry(
      locator: 'beta.FLAC',
      name: 'beta.FLAC',
      fileId: 'fid-1',
      size: 4096,
      etag: 'e1',
      modifiedAt: HttpDate.parse('Fri, 11 Dec 2026 15:33:55 GMT'),
    );
    expect(page.files.first.revision, remoteRevision(expectedEntry));
  });

  test('decodes percent-encoded spaces and unicode hrefs', () async {
    final browse = WebDavFolderBrowse(
      WebDavProvider(
        await serve((req) async {
          req.response.statusCode = 207;
          req.response.write(
            multi(
              item('Nh%E1%BA%A1c%20Vi%E1%BB%87t/') +
                  item('Nh%E1%BA%A1c%20Vi%E1%BB%87t/Album%20M%E1%BB%9Bi/') +
                  item('Nh%E1%BA%A1c%20Vi%E1%BB%87t/1%20Ph%C3%BAt.flac'),
            ),
          );
          await req.response.close();
        }),
      ),
    );

    final page = _ok(await browse.level('Nhạc Việt', cancel: cancel));
    expect(page.folders.single.id, 'Nhạc Việt/Album Mới');
    expect(page.folders.single.name, 'Album Mới');
    expect(page.files.single.locator, 'Nhạc Việt/1 Phút.flac');
    expect(page.files.single.relPath, 'Nhạc Việt/1 Phút.flac');
  });

  test('empty folder returns empty lists with one request', () async {
    var calls = 0;
    final browse = WebDavFolderBrowse(
      WebDavProvider(
        await serve((req) async {
          calls++;
          req.response.statusCode = 207;
          req.response.write(multi(item('Empty/')));
          await req.response.close();
        }),
      ),
    );

    final page = _ok(await browse.level('Empty', cancel: cancel));
    expect(calls, 1);
    expect(page.folders, isEmpty);
    expect(page.files, isEmpty);
    expect(page.nextPageToken, isNull);
  });

  test('Nextcloud fixtures populate child counts in one request', () async {
    final withCountsXml = File(
      'test/storage/webdav/browse/fixtures/nextcloud-propfind-depth1-with-counts.xml',
    ).readAsStringSync();
    var calls = 0;
    final browse = WebDavFolderBrowse(
      WebDavProvider(
        await _serveAt('/remote.php/dav/files/spike/ExtMusic', (req) async {
          calls++;
          req.response.statusCode = 207;
          req.response.write(withCountsXml);
          await req.response.close();
        }),
      ),
    );

    final page = _ok(await browse.level(null, cancel: cancel));
    expect(calls, 1);
    expect(page.folders.single.id, 'Lib');
    expect(page.folders.single.folderCount, 0);
    expect(page.folders.single.fileCount, 3);
    expect(page.files, isEmpty);

    final musicXml = File(
      'test/storage/webdav/browse/fixtures/nextcloud-propfind-depth1-music.xml',
    ).readAsStringSync();
    final musicBrowse = WebDavFolderBrowse(
      WebDavProvider(
        await _serveAt('/remote.php/dav/files/spike/Music', (req) async {
          req.response.statusCode = 207;
          req.response.write(musicXml);
          await req.response.close();
        }),
      ),
    );
    final musicPage = _ok(await musicBrowse.level(null, cancel: cancel));
    expect(musicPage.folders.single.id, 'A');
    expect(musicPage.folders.single.folderCount, 1);
    expect(musicPage.folders.single.fileCount, 0);
    expect(musicPage.files.map((f) => f.locator), ['direct.mp3', 'moved.mp3']);
    expect(musicPage.files.first.revision, isNotNull);
  });

  for (final fixture in [
    'rclone-propfind-depth1-first3.xml',
    'apache-propfind-depth1-first3.xml',
    'nginx-dav-ext-propfind-depth1-first3.xml',
  ]) {
    test(
      '$fixture parses files with null folder counts in one request',
      () async {
        final xml = File('test/storage/webdav/browse/fixtures/$fixture')
            .readAsStringSync();
        var calls = 0;
        final browse = WebDavFolderBrowse(
          WebDavProvider(
            await _serveAt('/Ed%20Sheeran/Divide%200', (req) async {
              calls++;
              req.response.statusCode = 207;
              req.response.write(xml);
              await req.response.close();
            }),
          ),
        );

        final page = _ok(await browse.level(null, cancel: cancel));
        expect(calls, 1);
        expect(page.folders, isEmpty);
        expect(page.files.length, 2);
        expect(page.nextPageToken, isNull);
      },
    );
  }

  test(
    'rclone/apache/nginx style folder without counts returns null counts',
    () async {
      final browse = WebDavFolderBrowse(
        WebDavProvider(
          await serve((req) async {
            req.response.statusCode = 207;
            req.response.write(multi(item('') + item('Albums/')));
            await req.response.close();
          }),
        ),
      );

      final page = _ok(await browse.level(null, cancel: cancel));
      expect(page.folders.single.folderCount, isNull);
      expect(page.folders.single.fileCount, isNull);
    },
  );

  test('HTTP errors map to SourceError', () async {
    for (final (status, kind) in [
      (401, SourceErrorKind.authFailed),
      (404, SourceErrorKind.notFound),
      (500, SourceErrorKind.protocol),
    ]) {
      final browse = WebDavFolderBrowse(
        WebDavProvider(
          await serve((req) async {
            req.response.statusCode = status;
            await req.response.close();
          }),
        ),
      );
      final error = _err(await browse.level(null, cancel: cancel));
      expect((error.kind, error.statusCode), (kind, status));
    }
  });

  test('level request uses interactive priority', () async {
    final http = _RecordingHttp()
      ..handler = (_) => SourceStreamResponse(
        status: 207,
        headers: const {},
        body: Stream.value(utf8.encode(multi(item('')))),
        close: () {},
      );
    final address =
        (SourceAddress.parse('http://127.0.0.1:8080/dav') as Ok).value
            as SourceAddress;
    final browse = WebDavFolderBrowse(
      WebDavProvider(WebDavClient(http, address, 'demo', 'pass')),
    );

    _ok(await browse.level(null, cancel: cancel));
    expect(http.requests.single.priority, SourcePriority.interactive);
    expect(http.deadlines.single, cloudBrowseRequestDeadline);
  });

  test('WebDAV browse returns rateLimited promptly under 9 s deadline when server replies 503 with long Retry-After', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final limiter = HostLimiter();
    final http = SourceHttpClient(limiter: limiter);
    addTearDown(() async {
      http.close();
      await limiter.dispose();
      await server.close(force: true);
    });
    var calls = 0;
    server.listen((req) async {
      calls++;
      req.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..headers.set('retry-after', '20');
      await req.response.close();
    });

    final address =
        (SourceAddress.parse('http://127.0.0.1:${server.port}/dav') as Ok).value
            as SourceAddress;
    final browse = WebDavFolderBrowse(
      WebDavProvider(WebDavClient(http, address, 'demo', 'pass')),
      accountUid: 'dav-busy',
    );

    final first = _err(await browse.level(null, cancel: cancel));
    expect(first.kind, SourceErrorKind.rateLimited);
    expect(first.statusCode, 503);

    final watch = Stopwatch()..start();
    final second = _err(await browse.level(null, cancel: cancel));
    expect(second.kind, SourceErrorKind.rateLimited);
    expect(second.statusCode, 503);
    expect(watch.elapsedMilliseconds, lessThan(3000));
    expect(calls, 1);
  });

  test('failed WebDAV browse HTTP requests never log credentials or URLs', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    final received = <(String, String?)>[];
    var call = 0;
    server.listen((r) async {
      received.add((r.uri.toString(), r.headers.value('authorization')));
      call++;
      r.response.statusCode = call == 1 ? 500 : 401;
      await r.response.close();
    });
    final http = SourceHttpClient();
    addTearDown(() async {
      http.close();
      await server.close(force: true);
    });

    const userMarker = 'dav-user-secret-42';
    const passMarker = 'dav-pass-secret-99';
    const folderMarker = 'secret-folder-marker-55';
    final basicToken = base64.encode(utf8.encode('$userMarker:$passMarker'));

    final address =
        (SourceAddress.parse('http://127.0.0.1:$port/dav') as Ok).value
            as SourceAddress;
    final browse = WebDavFolderBrowse(
      WebDavProvider(WebDavClient(http, address, userMarker, passMarker)),
      accountUid: 'dav-log-1',
    );

    final previousLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final records = <LogRecord>[];
    final logSub = Logger.root.onRecord.listen(records.add);
    addTearDown(() async {
      await logSub.cancel();
      Logger.root.level = previousLevel;
    });

    final err500 = _err(await browse.level(folderMarker, cancel: cancel));
    expect((err500.kind, err500.statusCode), (SourceErrorKind.protocol, 500));

    final err401 = _err(await browse.level(folderMarker, cancel: cancel));
    expect((err401.kind, err401.statusCode), (SourceErrorKind.authFailed, 401));

    // Close the server so SourceHttpClient hits a real socket failure and emits
    // a log record through the capture pipeline.
    await server.close(force: true);
    final errClosed = _err(await browse.level(folderMarker, cancel: cancel));
    expect(errClosed.kind, SourceErrorKind.unreachable);

    expect(received, hasLength(2));
    expect(received.first.$1, contains(folderMarker));
    expect(received.first.$2, 'Basic $basicToken');
    expect(records, isNotEmpty);

    final forbidden = [
      userMarker,
      passMarker,
      basicToken,
      folderMarker,
      'Authorization',
      '127.0.0.1:$port',
    ];
    for (final record in records) {
      final combined =
          '${record.message} ${record.error ?? ''} ${record.stackTrace ?? ''}';
      for (final marker in forbidden) {
        expect(
          combined,
          isNot(contains(marker)),
          reason: 'Log leaked "$marker": $combined',
        );
      }
    }
  });

  test(
    'attaches matching sibling lrc and sidecar cover from Depth-1 listing',
    () async {
      final browse = WebDavFolderBrowse(
        WebDavProvider(
          await serve((req) async {
            req.response.statusCode = 207;
            req.response.write(
              multi(
                item('Gapless/') +
                    item(
                      'Gapless/Th%E1%BB%9D%20%C6%A0%20(part%201).flac',
                      etag: 'e-flac',
                      extra: '<getcontentlength>4096</getcontentlength>',
                    ) +
                    item(
                      'Gapless/Th%E1%BB%9D%20%C6%A0%20(part%201).lrc',
                      etag: 'e-lrc',
                      extra: '<getcontentlength>128</getcontentlength>',
                    ) +
                    item(
                      'Gapless/cover.jpg',
                      etag: 'e-cov',
                      extra: '<getcontentlength>2048</getcontentlength>',
                    ) +
                    item(
                      'Gapless/Track2.mp3',
                      etag: 'e-mp3',
                      extra: '<getcontentlength>1024</getcontentlength>',
                    ) +
                    item(
                      'Gapless/Track2.png',
                      etag: 'e-t2png',
                      extra: '<getcontentlength>512</getcontentlength>',
                    ) +
                    item(
                      'Gapless/Oversized.mp3',
                      etag: 'e-ov',
                      extra: '<getcontentlength>1024</getcontentlength>',
                    ) +
                    item(
                      'Gapless/Oversized.jpg',
                      etag: 'e-big',
                      extra: '<getcontentlength>40000000</getcontentlength>',
                    ),
              ),
            );
            await req.response.close();
          }),
        ),
        accountUid: 'dav-1',
      );

      final page = _ok(await browse.level('Gapless', cancel: cancel));
      final byLocator = {for (final f in page.files) f.locator: f};

      final part1 = byLocator['Gapless/Thờ Ơ (part 1).flac']!;
      expect(part1.lrcLocator, 'Gapless/Thờ Ơ (part 1).lrc');
      expect(part1.lrcRevision, isNotNull);
      expect(part1.coverLocator, 'Gapless/cover.jpg');
      expect(part1.coverRevision, isNotNull);

      final track2 = byLocator['Gapless/Track2.mp3']!;
      expect(track2.lrcLocator, isNull);
      expect(track2.coverLocator, 'Gapless/Track2.png');

      // Oversized per-track image (>32 MiB) is skipped, falling back to folder cover.jpg.
      final oversized = byLocator['Gapless/Oversized.mp3']!;
      expect(oversized.coverLocator, 'Gapless/cover.jpg');
    },
  );
}
