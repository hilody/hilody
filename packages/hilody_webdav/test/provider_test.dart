import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_webdav/src/testing/server.dart';
import 'package:hilody_webdav/src/webdav_provider.dart';
import 'package:hilody_webdav/src/webdav_source.dart';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:logging/logging.dart';

T unwrap<T>(Result<T, SourceError> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final error) => throw error,
};

class State implements ScanBranchState {
  bool safe = true;
  @override
  Future<ScanNode?> readNode(String key) async =>
      ScanNode(key: key, gen: 1, etag: 'abc');
  @override
  Future<bool> retainPresentTree(String key, int gen) async => safe;
  @override
  Future<List<String>?> listedChildren(String key, int gen) async =>
      key == '' ? ['B'] : null;
}

ScanCursor cursor({bool tree = true, String key = '', String etag = 'old'}) =>
    ScanCursor(
      caps: ScanCapabilities(
        listingMode: ListingMode.propfindInfinity,
        changeSignal: tree ? ChangeSignal.treeEtag : ChangeSignal.none,
        moveKey: tree ? MoveKey.fileId : MoveKey.sizeEtag,
        childCounts: tree,
        gzip: false,
        rangeReads: true,
      ),
      folders: {
        key: FolderCursor(gen: 1, fullAt: DateTime.utc(2025), rootEtag: etag),
      },
    );

void main() {
  final cancel = CancelToken();
  final scope = LibraryFolders(['']);
  test('a cancelled listing never certifies its folder', () async {
    final token = CancelToken();
    final provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        final res = req.response..statusCode = 207;
        res.write('<multistatus>${item("")}');
        for (var i = 0; i < 600; i++) {
          res.write(item('$i.mp3'));
        }
        // Left open: the listing can only end by the cancel.
        await res.flush();
      }, idle: const Duration(seconds: 30)),
    );
    final batches = <ScanBatch>[];
    Future<void> list() async {
      await for (final batch in provider.listAll(
        scope,
        resume: cursor(tree: false),
        state: State(),
        cancel: token,
      )) {
        batches.add(batch);
        token.cancel();
      }
    }

    await expectLater(
      list(),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    expect(batches, isNotEmpty);
    expect(batches.map((b) => b.completeScope), everyElement(isNull));
  });
  test('rclone infinity streams 55k allprop files across albums', () async {
    final provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        expect(req.headers.value('depth'), 'infinity');
        final res = req.response..statusCode = 207;
        res.write('<multistatus>${item("")}');
        final extra =
            '<displayname>${"track" * 40}</displayname><getcontenttype>audio/mpeg</getcontenttype><supportedlock>${"<lockentry><lockscope><exclusive/></lockscope><locktype><write/></locktype></lockentry>" * 3}</supportedlock>';
        for (var i = 0; i < 55000; i++) {
          res.write(item('album${i ~/ 100}/$i.mp3', extra: extra));
          if (i % 500 == 0) await res.flush();
        }
        res.write('</multistatus>');
        await res.close();
      }, idle: const Duration(seconds: 30)),
    );
    var files = 0, completed = 0;
    await for (final page in provider.listChanges(
      scope,
      cursor(tree: false),
      state: State(),
      cancel: cancel,
    )) {
      files += page.entries.length;
      if (page.completeScope != null) completed++;
    }
    expect(files, 55000);
    expect(completed, 1);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'oversized infinity value logs once and retries with depth one',
    () async {
      final logs = <String>[];
      final sub = Logger('WebDav').onRecord.listen((e) => logs.add(e.message));
      addTearDown(sub.cancel);
      final depths = <String>[];
      final p = WebDavProvider(
        await serve(addTearDown, (req) async {
          final depth = req.headers.value('depth')!;
          depths.add(depth);
          req.response.statusCode = 207;
          req.response.write(
            multi(
              item('') +
                  item(
                    'ok.mp3',
                    extra: depth == '1' ? '' : '<x>${"a" * 65537}</x>',
                  ),
            ),
          );
          await req.response.close();
        }),
      );
      final pages = await p
          .listChanges(
            scope,
            cursor(tree: false),
            state: State(),
            cancel: cancel,
          )
          .toList();
      expect(depths, ['infinity', '1']);
      expect(pages.last.completeScope!.keys, {''});
      expect(pages.first.entries.single.locator, 'ok.mp3');
      expect(logs, ['listing_limit']);
    },
  );

  test('optional infinity and empty range errors allow connecting', () async {
    final p = WebDavProvider(
      await serve(addTearDown, (req) async {
        final depth = req.headers.value('depth');
        req.response.statusCode = depth == 'infinity'
            ? 507
            : depth == null
            ? 416
            : 207;
        if (depth == '0' || depth == '1') {
          req.response.write(
            multi(
              item('') +
                  (depth == '1'
                      ? item(
                          'empty.mp3',
                          extra: '<getcontentlength>0</getcontentlength>',
                        )
                      : ''),
            ),
          );
        }
        await req.response.close();
      }),
    );
    unwrap(await p.connect(cancel: cancel));
    final caps = unwrap(await p.probe('', cancel: cancel)).caps;
    expect(caps.listingMode, ListingMode.propfindDepth1);
    expect(caps.rangeReads, false);
  });

  test('lyrics decode Latin-1 and both UTF-16 byte orders', () async {
    for (final bytes in [
      [233],
      [255, 254, 233, 0],
      [254, 255, 0, 233],
    ]) {
      final p = WebDavProvider(
        await serve(addTearDown, (req) async {
          req.response.add(bytes);
          await req.response.close();
        }),
      );
      expect(unwrap(await p.fetchLyrics('x.lrc', cancel: cancel)), 'é');
    }
  });

  test('authentication errors and WebDav logs omit secrets', () async {
    final logs = <String>[];
    final sub = Logger('WebDav').onRecord
        .listen((e) => logs.add('${e.message} ${e.error}'));
    addTearDown(sub.cancel);
    final p = WebDavProvider(
      await serve(addTearDown, (req) async {
        req.response.statusCode = 401;
        req.response.write(req.headers.value('authorization'));
        await req.response.close();
      }),
    );
    final result = await p.connect(cancel: cancel);
    final error = (result as Err).error as SourceError;
    expect(error.kind, SourceErrorKind.authFailed);
    expect(
      [...logs, error.toString()].join(),
      isNot(
        contains(
          RegExp('pass|Basic|${base64.encode(utf8.encode("demo:pass"))}'),
        ),
      ),
    );
  });
  test('opens with a password or stored auth, refuses neither', () {
    final http = SourceHttpClient();
    addTearDown(http.close);
    Object make(String? password, Map<String, Object?>? auth) =>
        const WebDavSource().open(
          CloudOpenRequest(
            http: http,
            root: 'https://example.test',
            user: 'u',
            password: password,
            storedAuth: auth,
          ),
        );
    final refused = throwsA(
      isA<SourceError>().having(
        (e) => e.kind,
        'kind',
        SourceErrorKind.authFailed,
      ),
    );
    expect(() => make(null, null), refused);
    expect(() => make(null, {}), refused);
    expect(() => make(null, {'password': 1}), refused);
    expect(make(null, {'password': 'x'}), isA<WebDavProvider>());
    expect(make('x', null), isA<WebDavProvider>());
  });
  for (final (status, challenge, kind) in [
    (401, 'Digest realm="x"', SourceErrorKind.authUnsupported),
    (401, 'Basic', SourceErrorKind.authFailed),
    (200, '', SourceErrorKind.notThisProtocol),
  ]) {
    test('connect maps $status $challenge', () async {
      final provider = WebDavProvider(
        await serve(addTearDown, (req) async {
          await req.drain<void>();
          req.response.statusCode = status;
          req.response.headers.set('www-authenticate', challenge);
          await req.response.close();
        }),
      );
      final result = await provider.connect(cancel: cancel);
      expect(((result as Err).error as SourceError).kind, kind);
    });
  }
  test('probe file uses Depth 0 and preserves not found', () async {
    final provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        expect(req.method, 'PROPFIND');
        expect(req.headers.value('depth'), '0');
        expect(req.uri.path, '/dav/t.mp3');
        req.response.statusCode = 404;
        await req.response.close();
      }),
    );
    final result = await provider.probe('t.mp3', cancel: cancel);
    expect(
      ((result as Err).error as SourceError).kind,
      SourceErrorKind.notFound,
    );
  });
  test('folders, credentials, range and BOM lyrics', () async {
    final provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        final res = req.response;
        if (req.method == 'PROPFIND') {
          res.statusCode = 207;
          final depth = req.headers.value('depth');
          res.write(
            multi(
              item(
                    '',
                    extra: '<contained-file-count>1</contained-file-count>',
                  ) +
                  (depth == '0'
                      ? ''
                      : item('Z/') +
                            item(
                              'A/',
                              extra: '<contained-file-count>3</contained-file-count>',
                            ) +
                            item('a.mp3')),
            ),
          );
        } else if (req.uri.path.endsWith('lrc')) {
          res.add([239, 187, 191, ...utf8.encode('nhạc')]);
        } else {
          expect(req.headers.value('accept-encoding'), 'identity');
          if (req.headers.value('range') == 'bytes=3-5') {
            res.statusCode = 206;
          }
          res.write('abc');
        }
        await res.close();
      }),
    );
    expect(unwrap((await provider.connect(cancel: cancel))).auth, {
      'password': 'pass',
    });
    final page = unwrap((await provider.browseFolders(null, cancel: cancel)));
    expect(page.folders.first.id, 'A');
    expect(page.folders.first.fileCount, 3);
    expect(page.folders.length, 2);
    expect(page.nextPageToken, isNull);
    expect(
      unwrap((await provider.fetchLyrics('a.lrc', cancel: cancel))),
      'nhạc',
    );
    final range = unwrap(
      (await provider.openRange(
        'a.mp3',
        start: 3,
        endInclusive: 5,
        cancel: cancel,
      )),
    );
    expect(range.status, 206);
    range.close();
  });
  test('full walks all directories, changes skip only certified branches, resume reconstructs children', () async {
    final calls = <String>[];
    final sidecars = <String>[];
    final provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        final depth = req.headers.value('depth');
        calls.add('$depth ${req.uri.path}');
        req.response.statusCode = 207;
        final root = req.uri.path == '/dav/';
        req.response.write(
          multi(
            root
                ? item('') +
                      (depth == '0'
                          ? ''
                          : item('B/') +
                                item('.hidden/') +
                                item('a.lrc') +
                                item('a.mp3', extra: '<fileid>9</fileid>'))
                : item('B/') + item('B/t.mp3'),
          ),
        );
        await req.response.close();
      }),
      sidecar: (entry) => sidecars.add(entry.locator),
    );
    final state = State();
    await provider
        .listAll(LibraryFolders([]), state: state, cancel: cancel)
        .drain<void>();
    expect(calls, isEmpty);
    await provider
        .listChanges(
          scope,
          cursor(etag: 'abc'),
          state: state,
          cancel: cancel,
        )
        .drain<void>();
    expect(calls, ['0 /dav/']);
    calls.clear();
    final batches = await provider
        .listChanges(scope, cursor(), state: state, cancel: cancel)
        .toList();
    expect(calls, ['0 /dav/', '1 /dav/']);
    expect(batches.first.entries.single.fileId, '9');
    expect(sidecars, ['a.lrc']);
    expect(batches.last.cursor!.folders['']!.rootEtag, 'abc');
    calls.clear();
    state.safe = false;
    await provider
        .listChanges(scope, cursor(), state: state, cancel: cancel)
        .drain<void>();
    expect(calls.last, '1 /dav/B');
    calls.clear();
    state.safe = true;
    final full = await provider
        .listAll(
          scope,
          resume: ScanCursor(caps: cursor().caps, folders: {}),
          state: state,
          cancel: cancel,
        )
        .toList();
    expect(calls, ['1 /dav/', '1 /dav/B']);
    expect(full.expand((b) => b.entries).map((e) => e.locator), [
      'a.mp3',
      'B/t.mp3',
    ]);
    calls.clear();
    await provider
        .listAll(scope, resume: cursor(), state: state, cancel: cancel)
        .drain<void>();
    expect(calls, ['1 /dav/B']);
  });
  for (final n in [10000, 20000, -1]) {
    test('infinity $n only completes after a clean bounded document', () async {
      var attempts = 0;
      final provider = WebDavProvider(
        await serve(addTearDown, (req) async {
          expect(
            req.headers.value('depth'),
            n == 20000 && attempts++ > 0 ? '1' : 'infinity',
          );
          req.response.statusCode = 207;
          req.response.write('<multistatus>${item("")}');
          for (var i = 0; i < (n < 0 ? 300 : n); i++) {
            req.response.write(item('$i.mp3'));
          }
          if (n > 0) req.response.write('</multistatus>');
          await req.response.close();
        }),
      );
      var complete = 0, count = 0;
      final future = provider
          .listChanges(
            scope,
            cursor(tree: false),
            state: State(),
            cancel: cancel,
          )
          .forEach((batch) {
            count += batch.entries.length;
            if (batch.completeScope != null) {
              complete++;
              expect(count, n);
            }
          });
      if (n < 0) {
        await expectLater(future, throwsA(isA<SourceError>()));
      } else {
        await future;
      }
      if (n == 20000) expect(attempts, 2);
      expect(complete, n == 10000 ? 1 : 0);
      expect(count, greaterThan(0));
    });
  }

  test('one probe per root with missing limited to the absent root', () async {
    final requests = <String>[];
    final provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        requests.add('${req.headers.value("depth")} ${req.uri.path}');
        final absent = req.uri.path.endsWith('gone');
        req.response.statusCode = absent ? 404 : 207;
        if (!absent) req.response.write(multi(item('ok/')));
        await req.response.close();
      }),
    );
    final original = cursor(etag: 'abc');
    final previous = ScanCursor(
      caps: original.caps,
      folders: {
        for (final k in ['ok', 'gone', 'removed']) k: original.folders['']!,
      },
    );
    final batches = await provider
        .listChanges(
          LibraryFolders(['ok', 'gone']),
          previous,
          state: State(),
          cancel: cancel,
        )
        .toList();
    expect(requests, ['0 /dav/ok', '0 /dav/gone']);
    expect(batches.single.completeScope!.keys, {'gone'});
    expect(batches.single.cursor!.folders.keys, ['ok']);
  });

  test('only an explicitly rebased root permits a parent path', () async {
    final provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        expect(req.uri.path, '/other');
        req.response.statusCode = 207;
        req.response.write(
          multi(
            item('other/').replaceAll('/dav/', '/') +
                item('other/K/').replaceAll('/dav/', '/') +
                item('x/'),
          ),
        );
        await req.response.close();
      }),
    );
    final result = unwrap(
      await provider.browseFolders('../other', cancel: cancel),
    );
    expect(result.folders.single.id, '../other/K');
  });
  test(
    'a different resource returning 404 cannot remove the requested root',
    () async {
      final provider = WebDavProvider(
        await serve(addTearDown, (req) async {
          req.response.statusCode = 207;
          req.response.write(
            multi(
              '<response><href>/dav/another</href><status>HTTP/1.1 404 Not Found</status></response>',
            ),
          );
          await req.response.close();
        }),
      );
      final result = await provider.probe('saved', cancel: cancel);
      expect(
        ((result as Err).error as SourceError).kind,
        SourceErrorKind.protocol,
      );
    },
  );
}
