import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';
import 'package:hilody/src/rust/api/error.dart';
import 'package:hilody/src/text/data/dict_catalog_client.dart';
import 'package:hilody/src/text/data/dict_downloader.dart';
import 'package:hilody/src/text/data/dict_storage.dart';
import 'package:hilody/src/text/domain/dict_status.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

import '../../plugins/data/services_test_support.dart';
import '../../support/async_settle.dart';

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

/// Says "cancelled" from the [at]th question on: a cancel at an exact point.
class _CancelAt extends CancelToken {
  _CancelAt(this.at);
  final int at;
  int asked = 0;
  @override
  bool get isCancelled => ++asked >= at;
}

/// A file whose delete lets [meanwhile] run to its end first.
class _BusyDelete extends Fake implements File {
  _BusyDelete(this.file, this.meanwhile);
  final File file;
  final Future<void> Function() meanwhile;
  @override
  String get path => file.path;
  @override
  Future<bool> exists() => file.exists();
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) async {
    await meanwhile();
    return file.delete();
  }
}

class _Fetcher extends FakeFetcher {
  _Fetcher() : super((_) async => network);
  int downloads = 0;
  String? stop;
  bool offline = false;
  FetchFailureKind? fails;
  final caps = <int?>[];

  /// Holds the transfer of a language open until completed or cancelled.
  final gates = <ReadingLang, Completer<void>>{};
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
    caps.add(maxBytes);
    await file.writeAsBytes([1]);
    // No total from the transport: the catalog's size must be used.
    onProgress?.call(1, null);
    onProgress?.call(2, null);
    if (stop == 'zip') cancel!.cancel();
    if (offline) return network;
    if (fails case final kind?) return Err(FetchFailure(kind));
    for (final MapEntry(key: lang, value: gate) in gates.entries) {
      if (!file.path.contains('-${lang.name}-')) continue;
      final cancelled = Completer<void>();
      cancel!.listen(cancelled.complete);
      await Future.any([gate.future, cancelled.future]);
      if (cancel.isCancelled) return network;
    }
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
  Object? sequence = 5;
  final installGates = <ReadingLang, Completer<void>>{};
  String jsonString() => jsonEncode({
    'version': 1,
    'sequence': ?sequence,
    'dicts': [...extras, entry],
  });
  DictDownloader open() {
    final result = DictDownloader(
      client,
      storage,
      install: (zip, dir, e, token) async {
        installs++;
        await installGates[e.language]?.future;
        expect(zip.existsSync(), isTrue, reason: 'swept while in use');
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
    sequence = 5;
    installGates.clear();
    fetch = _Fetcher();
    fetch.answer = (uri) async {
      final sig = uri.path.endsWith('.sig');
      if (stop == (sig ? 'signature' : 'catalog')) await catalog.cancel(ja);
      final raw = utf8.encode(jsonString());
      if (tamper) raw[0] ^= 1;
      return response(uri, sig ? List.filled(64, 1) : raw);
    };
    client = DictCatalogClient(
      fetcher: fetch,
      cache: storage.cache,
      formatVersion: () => 42,
      verify: ({required json, required sig}) async {
        final expected = jsonString();
        if (stop == 'verify') await catalog.cancel(ja);
        return valid && sig.length == 64 && utf8.decode(json) == expected;
      },
    );
    catalog = open();
  });
  tearDown(() async {
    await data.delete(recursive: true);
  });
  Map<String, Object> zhEntry() => {
    ...entry,
    'language': 'zh',
    'id': 'zh-jieba',
    'sha256': 'c' * 64,
  };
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
      // The queue waits for these, so they keep the short total limit.
      expect(fetch.calls.map((c) => c.policy), everyElement(NetPolicy.package));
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
    await File('${storage.root.path}/download-ja-9.tmp').create();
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

  for (final bad in [
    'https://github.com/hilody/hilody/releases/download/dicts-v1/../../../x/y/ja.zip',
    'https://github.com/hilody/hilody/releases/download/dicts-v1/%2e%2e/%2e%2e/ja.zip',
    'https://github.com/hilody/hilody/releases/download/dicts-v1/..%2fja.zip',
    'https://github.com/hilody/hilody/releases/download/dicts-v1/..',
    'https://github.com/hilody/hilody/releases/download/dicts-v1/ja.zip?x=1',
    'https://github.com/hilody/hilody/releases/download/dicts-v1/ja.zip#x',
  ]) {
    test('skip package url $bad', () async {
      entry['url'] = bad;
      await catalog.download(ja);
      expect(fetch.downloads, 0);
      expect(catalog.statusOf(ja), const DictError(DictErrorKind.corrupt));
    });
  }

  test('unpacked size above 256 MiB is skipped, at it is accepted', () async {
    entry['unpackedBytes'] = 256 * 1024 * 1024 + 1;
    await catalog.download(ja);
    expect(fetch.downloads, 0);
    expect(catalog.statusOf(ja), const DictError(DictErrorKind.corrupt));
    entry['unpackedBytes'] = 256 * 1024 * 1024;
    await catalog.download(ja);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
  });

  test(
    'the declared size caps the transfer; a larger zip is corrupt',
    () async {
      fetch.fails = FetchFailureKind.tooLarge;
      await catalog.download(ja);
      expect(fetch.caps, [123]);
      expect(catalog.statusOf(ja), const DictError(DictErrorKind.corrupt));
      clean();
    },
  );

  test('two languages cannot share one package id', () async {
    extras.add({...zhEntry(), 'id': entry['id']!});
    await catalog.download(ja);
    await catalog.download(zh);
    expect(catalog.statusOf(zh), const DictError(DictErrorKind.corrupt));
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
    expect(storage.current(ja), isNotNull);
    clean();
  });

  test('an older signed catalog is refused, an equal one is not', () async {
    await catalog.download(ja);
    final before = await storage.cache.readAsBytes();
    sequence = 4;
    await catalog.download(ja);
    expect(catalog.statusOf(ja), const DictError(DictErrorKind.signature));
    expect(await storage.cache.readAsBytes(), before);
    sequence = 5;
    await catalog.download(ja);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
    await storage.cache.writeAsString('broken');
    sequence = 1;
    await catalog.download(ja);
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
  });
  for (final bad in [null, 0, -1, '5', 1.5]) {
    test('a catalog with sequence $bad is corrupt', () async {
      sequence = bad;
      await catalog.download(ja);
      expect(fetch.downloads, 0);
      expect(catalog.statusOf(ja), const DictError(DictErrorKind.corrupt));
    });
  }

  test('a removal that fails halfway reopens as not downloaded', () async {
    await catalog.download(ja);
    final dir = storage.current(ja)!.dir;
    await Process.run('chmod', ['555', dir.path]);
    addTearDown(() => Process.run('chmod', ['-R', '755', dir.path]));
    await catalog.remove(ja);
    expect(dir.existsSync(), isTrue, reason: 'the delete must have failed');
    expect(catalog.statusOf(ja), const DictError(DictErrorKind.storage));
    expect(open().statusOf(ja), isA<DictNotDownloaded>());
    await Process.run('chmod', ['755', dir.path]);
  });

  test('opening the catalog sweeps leftovers, offline', () async {
    await storage.root.create();
    final zip = File('${storage.root.path}/download-ja-0.tmp');
    await zip.create();
    final staging = Directory('${storage.root.path}/ja-ipadic/aaaaaaaa.tmp');
    await staging.create(recursive: true);
    final reopened = open();
    await until(() => !zip.existsSync() && !staging.existsSync());
    expect(reopened.statusOf(ja), isA<DictNotDownloaded>());
    expect(fetch.calls, isEmpty);
  });

  test('a transfer that ends during a sweep does not break it', () async {
    await storage.root.create();
    final zip = storage.newArchive(ja)..createSync();
    await storage.discard(_BusyDelete(zip, storage.sweep));
    clean();
  });

  test('opening the catalog creates no directory', () async {
    await catalog.remove(ja); // queued behind the sweep
    expect(storage.root.existsSync(), isFalse);
  });

  test('a download waits, transfers, installs, then is there', () async {
    final events = <DictStatus>[];
    final sub = catalog.watch(ja).listen(events.add);
    expect(await catalog.download(ja), isFalse);
    await pumpEventQueue();
    await sub.cancel();
    final stages = [
      for (final e in events)
        if (e is DictDownloading) e.progress.stage else e.runtimeType,
    ];
    expect(stages, [
      DictNotDownloaded,
      DownloadStage.waiting,
      DownloadStage.downloading,
      DownloadStage.downloading,
      DownloadStage.installing,
      DictDownloaded,
    ]);
    final size = entry['sizeBytes']! as int;
    expect(
      [
        for (final e in events.sublist(2, 4).cast<DictDownloading>())
          (e.progress.received, e.progress.total),
      ],
      [(1, size), (2, size)],
    );
  });

  test('two transfers run side by side and both install', () async {
    extras.add(zhEntry());
    fetch.gates.addAll({ja: Completer(), zh: Completer()});
    final first = catalog.download(ja);
    await until(() => fetch.downloads == 1);
    final second = catalog.download(zh);
    await until(() => fetch.downloads == 2);
    fetch.gates[zh]!.complete();
    await second;
    expect(storage.current(zh)!.version, 'cccccccc');
    expect(catalog.statusOf(ja), isA<DictDownloading>());
    fetch.gates[ja]!.complete();
    await first;
    expect(storage.current(ja)!.version, 'aaaaaaaa');
    expect(storage.current(zh)!.version, 'cccccccc');
    clean();
  });

  test('a language can be removed while the other one downloads', () async {
    extras.add(zhEntry());
    await catalog.download(zh);
    fetch.gates[ja] = Completer();
    final pending = catalog.download(ja);
    await until(() => fetch.downloads == 2);
    await catalog.remove(zh);
    expect(catalog.statusOf(zh), isA<DictNotDownloaded>());
    expect(catalog.statusOf(ja), isA<DictDownloading>());
    fetch.gates[ja]!.complete();
    await pending;
    expect(catalog.statusOf(ja), isA<DictDownloaded>());
  });

  test('a queued job cancels at once and can start again', () async {
    extras.add(zhEntry());
    fetch.gates[zh] = Completer();
    installGates[ja] = Completer();
    final first = catalog.download(ja);
    await until(() => installs == 1);
    // The queue is held by the ja installation, so zh waits for its turn.
    final events = <DictStatus>[];
    final sub = catalog.watch(zh).listen(events.add);
    final dropped = catalog.download(zh);
    await catalog.cancel(zh);
    expect(catalog.statusOf(zh), isA<DictNotDownloaded>());
    final retry = catalog.download(zh);
    expect(catalog.statusOf(zh), isA<DictDownloading>());
    installGates[ja]!.complete();
    await Future.wait([first, dropped]);
    await until(() => fetch.downloads == 2);
    expect(catalog.statusOf(zh), isA<DictDownloading>());
    fetch.gates[zh]!.complete();
    await retry;
    expect(catalog.statusOf(zh), isA<DictDownloaded>());
    await pumpEventQueue();
    await sub.cancel();
    final phases = [for (final e in events) e.runtimeType];
    expect(
      [
        for (final (i, p) in phases.indexed)
          if (i == 0 || p != phases[i - 1]) p,
      ],
      [
        DictNotDownloaded,
        DictDownloading,
        DictNotDownloaded,
        DictDownloading,
        DictDownloaded,
      ],
    );
    clean();
  });

  test('cancel while a finished transfer waits to install', () async {
    extras.add(zhEntry());
    installGates[ja] = Completer();
    fetch.gates[ja] = Completer();
    final first = catalog.download(ja);
    fetch.gates[zh] = Completer();
    final dropped = catalog.download(zh);
    await until(() => fetch.downloads == 2);
    fetch.gates[ja]!.complete();
    await until(() => installs == 1);
    fetch.gates[zh]!.complete();
    await pumpEventQueue();
    // Still in line behind ja: not installing yet.
    expect(
      (catalog.statusOf(zh) as DictDownloading).progress.stage,
      DownloadStage.downloading,
    );
    await catalog.cancel(zh);
    expect(catalog.statusOf(zh), isA<DictNotDownloaded>());
    final retry = catalog.download(zh);
    installGates[ja]!.complete();
    expect(await dropped, isTrue);
    expect(await first, isFalse);
    await retry;
    expect(installs, 2);
    expect(storage.current(zh)!.version, 'cccccccc');
    expect(storage.current(ja)!.version, 'aaaaaaaa');
    clean();
  });

  test('a pointer that cannot be written keeps the old installation', () async {
    await catalog.download(ja);
    final old = storage.current(ja)!.dir;
    final block = Directory('${storage.root.path}/ja.json.tmp');
    await block.create();
    await catalog.download(ja);
    expect(installs, 2);
    expect(catalog.statusOf(ja), const DictError(DictErrorKind.storage));
    expect(await File('${old.path}/data').readAsString(), '1');
    expect(storage.current(ja), isNotNull);
    await block.delete();
    clean();
  });

  test('cancel right after the rename puts the old version back', () async {
    await catalog.download(ja);
    final old = storage.current(ja)!.dir;
    final fresh = (await client.refresh(CancelToken()))[ja]!;
    final staged = Directory('${old.path}.new');
    await staged.create();
    final token = _CancelAt(3); // before release, after release, after rename
    await storage.publish(fresh, staged, 7, token);
    expect(token.asked, 3);
    expect(await File('${old.path}/data').readAsString(), '1');
    expect(storage.current(ja)!.size, 100);
    expect(staged.existsSync(), isTrue);
  });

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
