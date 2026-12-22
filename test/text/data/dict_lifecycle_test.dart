import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/text/data/dict_catalog_client.dart';
import 'package:hilody/src/text/data/dict_downloader.dart';
import 'package:hilody/src/text/data/dict_engine.dart';
import 'package:hilody/src/text/data/dict_storage.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

import '../../plugins/data/services_test_support.dart';

/// The catalog and the engine together over real files: they share the
/// `.loading` markers.
const ja = ReadingLang.ja;

class _Fetch extends FakeFetcher {
  _Fetch()
    : super(
        (_) async => const Err<FetchResult, FetchFailure>(
          FetchFailure(FetchFailureKind.network),
        ),
      );
  Duration transfer = Duration.zero;

  @override
  Future<Result<FetchResult, FetchFailure>> getToFile(
    Uri uri,
    File file, {
    int? maxBytes,
    int? expectedSize,
    CancelToken? cancel,
    void Function(int, int?)? onProgress,
  }) async {
    await file.writeAsBytes([1]);
    // reuse-ok: test-real-sleep: simulated-latency: a download that other calls overlap
    await Future<void>.delayed(transfer);
    return Ok(
      FetchResult(bytes: Uint8List(0), finalUrl: uri, kind: AddressKind.public),
    );
  }
}

class _Client extends DictCatalogClient {
  _Client(DictStorage storage)
    : super(fetcher: _Fetch(), cache: storage.cache, formatVersion: () => 3);

  @override
  Future<Map<ReadingLang, DictEntry>> refresh(CancelToken token) async => {
    ja: (
      id: 'ja-dict',
      language: ja,
      url: Uri.parse('https://example.test/x'),
      sizeBytes: 1,
      unpackedBytes: 1,
      sha256: 'a' * 64,
      licence: '',
    ),
  };
}

/// Behaves like the Rust engine on the marker file.
class _Native {
  String? mapped;
  bool fails = false;
  Duration loadTime = const Duration(milliseconds: 20);

  Future<void> load(String path) async {
    final marker = File('$path.loading')..createSync(exclusive: true);
    // reuse-ok: test-real-sleep: simulated-latency: a native load that reads and installs overlap
    await Future<void>.delayed(loadTime);
    marker.deleteSync(); // Gone already: an IO error, as in Rust.
    if (fails) throw StateError('corrupt');
    mapped = path;
  }

  bool unloadFails = false;
  int unloads = 0;

  Future<void> unload() async {
    unloads++;
    if (unloadFails) throw StateError('busy');
    mapped = null;
  }
}

void main() {
  late Directory data;
  late DictStorage storage;
  late DictEngine engine;
  late DictDownloader catalog;
  late _Native native;

  void open() {
    storage = DictStorage(
      data,
      (lang) => engine.release(lang),
      resume: (lang) => engine.resume(lang),
    );
    engine = DictEngine(
      storage: () => storage,
      loaders: {ja: (path) => native.load(path)},
      unload: (_) => native.unload(),
    );
    catalog = DictDownloader(
      _Client(storage),
      storage,
      broken: engine.isBroken,
      install: (zip, dir, entry, token) async {
        await dir.create();
        await File('${dir.path}/data').writeAsString('x');
        return 1;
      },
    );
    engine.onLoadFailed = catalog.loadFailed;
  }

  setUp(() {
    data = Directory.systemTemp.createTempSync();
    native = _Native();
    open();
  });
  tearDown(() {
    engine.dispose();
    catalog.dispose();
    data.deleteSync(recursive: true);
  });

  Future<bool> used() => engine.read(ja, () async => native.mapped != null);
  // reuse-ok: test-real-sleep: simulated-latency: steps into the middle of the fake download or load above
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));
  void slowTransfer() => (catalog.client.fetcher as _Fetch).transfer =
      const Duration(milliseconds: 100);

  test('a cancelled repair still says the dictionary does not load', () async {
    await catalog.download(ja);
    native.fails = true;
    expect(await used(), isFalse);
    slowTransfer();
    final download = catalog.download(ja);
    await wait(40);
    await catalog.cancel(ja);
    await download;
    expect(await used(), isFalse);
    expect(catalog.statusOf(ja), const DictError(DictErrorKind.loadFailed));
  });

  test('a read that waited for a reinstall leaves a good status', () async {
    await catalog.download(ja);
    expect(await used(), isTrue);
    final reading = Completer<void>();
    final long = engine.read(ja, () => reading.future);
    final download = catalog.download(ja);
    await wait(60);
    final next = used(); // waits for the release
    reading.complete();
    await Future.wait([long, download]);
    expect(await next, isTrue);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
  });

  test('reads during a first install load it', () async {
    native.loadTime = const Duration(milliseconds: 10);
    var done = false;
    final download = catalog.download(ja).whenComplete(() => done = true);
    while (!done) {
      await used();
      await Future<void>.delayed(Duration.zero);
    }
    await download;
    expect(await used(), isTrue);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
  });

  test('cancelling an update while the old one loads', () async {
    await catalog.download(ja);
    slowTransfer();
    native.loadTime = const Duration(milliseconds: 200);
    final download = catalog.download(ja);
    await wait(50);
    final read = used();
    await catalog.cancel(ja);
    await download;
    expect(await read, isTrue);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
  });

  test('a repair of the same version drops what was read before', () async {
    await catalog.download(ja);
    final before = engine.versionOf(ja);
    native.fails = true;
    await used();
    native.fails = false;
    await catalog.download(ja);
    // Stored readings are keyed by this.
    expect(engine.versionOf(ja), isNot(before));
    expect(engine.versionOf(ja), startsWith('aaaaaaaa.'));
  });

  test('a dictionary that will not unload is not deleted', () async {
    await catalog.download(ja);
    expect(await used(), isTrue);
    final dir = storage.current(ja)!.dir;
    native.unloadFails = true;
    await engine.releaseUnused(); // idle: the failure is only logged
    expect(native.unloads, 1);
    await catalog.remove(ja);
    expect(native.unloads, 2);
    expect(dir.existsSync(), isTrue);
    expect(catalog.statusOf(ja), isA<DictError>());
  });

  test('a pointer that is not UTF-8 can be repaired', () async {
    await catalog.download(ja);
    File('${storage.root.path}/ja.json').writeAsBytesSync([0xff, 0xfe, 0x80]);
    catalog.dispose();
    open();
    await catalog.remove(ja);
    expect(catalog.statusOf(ja), isA<DictNotDownloaded>());
    await catalog.download(ja);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
  });
}
