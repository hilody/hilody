import 'dart:async';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/rust/api/text.dart';
import 'package:hilody/src/text/data/dict_engine.dart';
import 'package:hilody/src/text/data/dict_storage.dart';
import 'package:hilody/src/text/data/romanizer_native.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

const ja = ReadingLang.ja;
const ko = ReadingLang.ko;

void main() {
  late Directory data;
  late DictStorage storage;
  late DictEngine engine;
  late List<String> calls;
  late List<ReadingLang> failed;
  Completer<void>? loadGate;
  Completer<void>? unloadGate;
  var loadFails = false;

  DictEngine build() => DictEngine(
    storage: () => storage,
    loaders: {
      ja: (path) async {
        calls.add('load');
        await loadGate?.future;
        if (loadFails) throw StateError('corrupt');
      },
    },
    unload: (lang) async {
      calls.add('unload');
      await unloadGate?.future;
    },
  )..onLoadFailed = failed.add;

  Directory dir() => Directory('${storage.root.path}/ja-ipadic/aaaaaaaa');

  void install() {
    dir().createSync(recursive: true);
    File('${storage.root.path}/ja.json')
        .writeAsStringSync('{"id":"ja-ipadic","version":"aaaaaaaa","size":1}');
  }

  Future<void> read() => engine.read(ja, () async => calls.add('read'));

  setUp(() {
    data = Directory.systemTemp.createTempSync();
    calls = [];
    failed = [];
    loadGate = unloadGate = null;
    loadFails = false;
    storage = DictStorage(
      data,
      (lang) => engine.release(lang),
      resume: (lang) => engine.resume(lang),
    );
    engine = build();
  });
  tearDown(() {
    engine.dispose();
    data.deleteSync(recursive: true);
  });

  test('without a dictionary the batch runs and nothing loads', () async {
    await read();
    expect(calls, ['read']);
    expect(engine.versionOf(ja), isNull);
  });

  test('reads waiting together share one load, later ones reuse it', () async {
    install();
    loadGate = Completer<void>();
    final both = Future.wait([read(), read()]);
    await pumpEventQueue();
    expect(calls, ['load']);
    loadGate!.complete();
    await both;
    await read();
    expect(calls, ['load', 'read', 'read', 'read']);
    expect(engine.versionOf(ja), 'aaaaaaaa');
  });

  test('a leftover loading marker is never loaded again', () async {
    install();
    storage.marker(dir()).createSync();
    await read();
    await read();
    expect(calls, ['read', 'read']);
    expect(failed, [ja]);
    expect(engine.versionOf(ja), isNull);
  });

  test('a load failure is reported once and retried after a release', () async {
    install();
    loadFails = true;
    await read();
    await read();
    expect(calls, ['load', 'read', 'read']);
    expect(failed, [ja]);
    loadFails = false;
    await engine.release(ja);
    engine.resume(ja);
    calls.clear();
    await read();
    expect(calls, ['load', 'read']);
  });

  test(
    'removal waits for the running read and the unload before deleting',
    () async {
      install();
      final reading = Completer<void>();
      final first = engine.read(ja, () => reading.future);
      await pumpEventQueue();
      unloadGate = Completer<void>();
      final removed = storage.remove(ja);
      final late = read();
      await pumpEventQueue();
      expect(calls, ['load']);
      expect(dir().existsSync(), isTrue);
      reading.complete();
      await pumpEventQueue();
      expect(calls, ['load', 'unload']);
      expect(dir().existsSync(), isTrue, reason: 'deleted while mapped');
      expect(engine.versionOf(ja), isNull);
      unloadGate!.complete();
      await Future.wait([first, removed, late]);
      expect(dir().existsSync(), isFalse);
      expect(calls, ['load', 'unload', 'read']);
    },
  );

  test('a failed removal lets reads continue', () async {
    install();
    unloadGate = Completer<void>();
    final removed = expectLater(storage.remove(ja), throwsStateError);
    await pumpEventQueue();
    unloadGate!.completeError(StateError('busy'));
    await removed;
    unloadGate = null;
    calls.clear();
    await read();
    expect(calls, ['load', 'read']);
  });

  test('unloads after 60 idle seconds, not while reading', () {
    install();
    fakeAsync((async) {
      engine = build();
      final reading = Completer<void>();
      unawaited(read());
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 59));
      unawaited(engine.read(ja, () => reading.future));
      async.elapse(const Duration(minutes: 5));
      expect(calls, ['load', 'read']);
      reading.complete();
      async.elapse(const Duration(seconds: 59));
      expect(calls, ['load', 'read']);
      async.elapse(const Duration(seconds: 1));
      expect(calls, ['load', 'read', 'unload']);
      unawaited(read());
      async.flushMicrotasks();
      expect(calls, ['load', 'read', 'unload', 'load', 'read']);
      engine.dispose();
    });
  });

  test('memory pressure unloads only what no read uses', () async {
    install();
    final reading = Completer<void>();
    final running = engine.read(ja, () => reading.future);
    await pumpEventQueue();
    await engine.releaseUnused();
    expect(calls, ['load']);
    reading.complete();
    await running;
    await engine.releaseUnused();
    expect(calls, ['load', 'unload']);
  });

  test('the romanizer loads for Japanese and not for Korean', () async {
    install();
    final romanizer = RomanizerNative(
      dictionaries: () => engine,
      romanizeLinesFn: (texts, lang, {CancelToken? cancel}) async {
        calls.add(lang.name);
        return const ReadingBatchDto(lines: [], usedDictionary: false);
      },
    );
    await romanizer.read(['별'], ko);
    await romanizer.read(['星'], ja);
    expect(calls, ['ko', 'load', 'ja']);
  });

  test('reads continue after a sweep and after a replacement', () async {
    install();
    Directory('${storage.root.path}/ja-ipadic/bbbbbbbb').createSync();
    await storage.sweep();
    await read();
    final staged = Directory('${dir().path}.new')..createSync();
    await storage.publish(
      (
        id: 'ja-ipadic',
        language: ja,
        url: Uri(),
        sizeBytes: 1,
        unpackedBytes: 1,
        sha256: 'a' * 64,
        licence: '',
      ),
      staged,
      1,
      CancelToken(),
    );
    await read();
    expect(calls.where((c) => c == 'read'), hasLength(2));
    expect(calls, ['unload', 'load', 'read', 'unload', 'load', 'read']);
  }, timeout: const Timeout(Duration(seconds: 10)));
}
