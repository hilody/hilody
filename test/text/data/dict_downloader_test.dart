import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/rust/api/error.dart';
import 'package:hilody/src/text/data/dict_catalog_client.dart';
import 'package:hilody/src/text/data/dict_downloader.dart';
import 'package:hilody/src/text/data/dict_storage.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

import '../../plugins/data/services_test_support.dart';

const ja = ReadingLang.ja;
const zh = ReadingLang.zh;
const url =
    'https://github.com/hilody/hilody/releases/download/dicts-v1/ja.zip';
const network = Err<FetchResult, FetchFailure>(
  FetchFailure(FetchFailureKind.network),
);

Result<FetchResult, FetchFailure> response(Uri uri, List<int> bytes) => Ok(
  FetchResult(
    bytes: Uint8List.fromList(bytes),
    finalUrl: uri,
    kind: AddressKind.public,
  ),
);

class _Fetcher extends FakeFetcher {
  _Fetcher() : super((_) async => network);
  int downloads = 0;
  String? stop;
  bool offline = false;
  @override
  Future<Result<FetchResult, FetchFailure>> getToFile(
    Uri uri,
    File file, {
    int? maxBytes,
    int? expectedSize,
    CancelToken? cancel,
    void Function(int, int?)? onProgress,
  }) async {
    downloads++;
    await file.writeAsBytes([1]);
    onProgress?.call(1, expectedSize);
    if (stop == 'zip') cancel!.cancel();
    if (offline) return network;
    return response(uri, []);
  }
}

void main() {
  late Directory data;
  late DictStorage storage;
  late DictDownloader catalog;
  late DictCatalogClient client;
  late _Fetcher fetch;
  late Map<String, Object> entry;
  late List<Object> extras;
  late List<ReadingLang> released;
  String? stop;
  String? failure;
  bool valid = true;
  bool tamper = false;
  int installs = 0;
  String json() => jsonEncode({
    'version': 1,
    'dicts': [...extras, entry],
  });
  DictDownloader open() {
    final result = DictDownloader(
      client,
      storage,
      install: (zip, dir, e, token) async {
        installs++;
        if (failure != null) {
          throw NativeError(
            kind: failure == 'checksum'
                ? NativeErrorKind.corrupt
                : NativeErrorKind.io,
            detail: failure!,
            transient: false,
          );
        }
        await dir.create();
        await File('${dir.path}/data').writeAsString('$installs');
        if (stop == 'extract') token.cancel();
        return 100;
      },
    );
    addTearDown(result.dispose);
    return result;
  }

  setUp(() async {
    data = await Directory.systemTemp.createTemp();
    released = [];
    storage = DictStorage(data, (lang) async {
      await Future<void>.delayed(Duration.zero);
      if (stop == 'publish') await catalog.cancel(lang);
      if (failure == 'release') throw const FileSystemException('busy');
      released.add(lang);
    });
    entry = {
      'language': 'ja',
      'id': 'ja-ipadic',
      'format_version': 42,
      'url': url,
      'sizeBytes': 123,
      'unpackedBytes': 100,
      'sha256': 'a' * 64,
      'licence': 'MIT',
      'other': true,
    };
    extras = [
      1,
      {'bad': true},
    ];
    stop = null;
    failure = null;
    valid = true;
    tamper = false;
    installs = 0;
    fetch = _Fetcher();
    fetch.answer = (uri) async {
      final sig = uri.path.endsWith('.sig');
      if (stop == (sig ? 'signature' : 'catalog')) await catalog.cancel(ja);
      final raw = utf8.encode(json());
      if (tamper) raw[0] ^= 1;
      return response(uri, sig ? List.filled(64, 1) : raw);
    };
    client = DictCatalogClient(
      fetcher: fetch,
      cache: storage.cache,
      formatVersion: 42,
      verify: ({required json, required sig}) async {
        if (stop == 'verify') await catalog.cancel(ja);
        return valid &&
            sig.length == 64 &&
            utf8.decode(json) ==
                jsonEncode({
                  'version': 1,
                  'dicts': [...extras, entry],
                });
      },
    );
    catalog = open();
  });
  tearDown(() async {
    await data.delete(recursive: true);
  });
  void clean() {
    expect(
      storage.root
          .listSync(recursive: true)
          .where((e) => RegExp(r'\.(tmp|new|old)$').hasMatch(e.path)),
      isEmpty,
    );
  }

  test(
    'offline startup estimates, double tap, cache and missing directory',
    () async {
      expect(
        catalog.statusOf(ja),
        const DictNotDownloaded(estimatedSizeBytes: 10000000),
      );
      expect(
        catalog.statusOf(zh),
        const DictNotDownloaded(estimatedSizeBytes: 5000000),
      );
      expect(fetch.calls, isEmpty);
      await Future.wait([catalog.download(ja), catalog.download(ja)]);
      expect(fetch.downloads, 1);
      expect(installs, 1);
      expect(
        open().statusOf(ja),
        const DictDownloaded(sizeBytes: 100, version: 'aaaaaaaa'),
      );
      await storage.current(ja)!.dir.delete(recursive: true);
      expect(
        open().statusOf(ja),
        const DictNotDownloaded(estimatedSizeBytes: 123),
      );
      expect(fetch.calls.length, 2);
    },
  );
  for (final field in [
    'format_version',
    'url',
    'id',
    'language',
    'sha256',
    'sizeBytes',
  ]) {
    test('skip invalid $field', () async {
      entry[field] = switch (field) {
        'url' => 'https://example.org/zip',
        'id' => '../evil',
        'format_version' => 43,
        'sizeBytes' => -1,
        _ => 'bad',
      };
      await catalog.download(ja);
      expect(fetch.downloads, 0);
      expect(catalog.statusOf(ja), const DictError(DictErrorKind.corrupt));
    });
  }
  for (final change in ['signature', 'byte']) {
    test('invalid $change preserves verified catalog', () async {
      await catalog.download(ja);
      final before = await storage.cache.readAsBytes();
      entry['sizeBytes'] = 999;
      valid = change != 'signature';
      tamper = change == 'byte';
      await catalog.download(ja);
      expect(catalog.statusOf(ja), const DictError(DictErrorKind.signature));
      expect(await storage.cache.readAsBytes(), before);
      expect(fetch.downloads, 1);
    });
  }
  for (final stage in ['catalog', 'signature', 'verify', 'zip', 'extract']) {
    test('cancel during $stage leaves no files', () async {
      fetch.stop = stop = stage;
      await catalog.download(ja);
      expect(catalog.statusOf(ja), isA<DictNotDownloaded>());
      expect(storage.current(ja), isNull);
      clean();
    });
  }
  test('update preserves old directory, sweep waits for release and removes crash debris', () async {
    await catalog.download(ja);
    final old = storage.current(ja)!.dir;
    entry['sha256'] = 'b' * 64;
    await catalog.download(ja);
    expect(await File('${old.path}/data').readAsString(), '1');
    expect(released, isEmpty);
    expect(storage.current(ja)!.version, 'bbbbbbbb');
    await Directory('${old.path}.tmp').create();
    await storage.archive.create();
    await open().download(zh);
    expect(released, [ja]);
    expect(old.existsSync(), isFalse);
    clean();
  });
  test('failed update, cancel and same hash recovery', () async {
    await catalog.download(ja);
    final old = storage.current(ja)!.dir;
    for (final kind in [
      DictErrorKind.checksum,
      DictErrorKind.storage,
      DictErrorKind.network,
    ]) {
      failure = kind.name;
      fetch.offline = kind == DictErrorKind.network;
      await catalog.download(ja);
      expect(catalog.statusOf(ja), DictError(kind));
      expect(await File('${old.path}/data').readAsString(), '1');
      clean();
    }
    fetch.offline = false;
    failure = null;
    stop = 'extract';
    await catalog.download(ja);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
    await storage.marker(old).create();
    final retry = open();
    expect(retry.statusOf(ja), const DictError(DictErrorKind.loadFailed));
    stop = null;
    await retry.download(ja);
    expect(storage.marker(old).existsSync(), isFalse);
    expect(await File('${old.path}/data').readAsString(), '$installs');
    expect(released, [ja]);
    await storage.marker(old).create();
    await retry.remove(ja);
    expect(released, [ja, ja]);
    expect(storage.marker(old).existsSync(), isFalse);
    expect(storage.current(ja), isNull);
    clean();
  });
  test(
    'cancel while waiting for release keeps the current installation',
    () async {
      await catalog.download(ja);
      final old = storage.current(ja)!.dir;
      stop = 'publish';
      await catalog.download(ja);
      expect(installs, 2);
      expect(await File('${old.path}/data').readAsString(), '1');
      expect(catalog.statusOf(ja), isA<DictDownloaded>());
      clean();
    },
  );

  test(
    'interrupted replacement recovers and failed removal preserves files',
    () async {
      await catalog.download(ja);
      final old = storage.current(ja)!.dir;
      await old.rename('${old.path}.old');
      final restarted = open();
      expect(restarted.statusOf(ja), isA<DictDownloaded>());
      failure = 'release';
      await restarted.remove(ja);
      expect(restarted.statusOf(ja), const DictError(DictErrorKind.storage));
      expect(await File('${old.path}/data').readAsString(), '1');
      await storage.marker(old).create();
      await old.delete(recursive: true);
      failure = null;
      await restarted.remove(ja);
      expect(storage.marker(old).existsSync(), isFalse);
      clean();
    },
  );

  test('network failure and disposal while awaiting catalog', () async {
    fetch.answer = (_) async => network;
    await catalog.download(ja);
    expect(catalog.statusOf(ja), const DictError(DictErrorKind.network));
    final started = Completer<void>();
    fetch.answer = (_) async {
      started.complete();
      return Completer<Result<FetchResult, FetchFailure>>().future;
    };
    final pending = catalog.download(ja);
    await started.future;
    catalog.dispose();
    await pending;
    expect(catalog.statusOf(ja), const DictDownloading());
    clean();
  });
}
