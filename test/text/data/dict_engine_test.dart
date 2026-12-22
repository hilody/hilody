import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/rust/api/text.dart';
import 'package:hilody/src/text/data/dict_engine.dart';
import 'package:hilody/src/text/data/dict_storage.dart';
import 'package:hilody/src/text/data/romanizer_native.dart';
import 'package:hilody/src/text/domain/romanizer.dart';

const zh = ReadingLang.zh;
const ko = ReadingLang.ko;

void main() {
  test('every language that needs a dictionary has a native loader', () {
    expect(nativeDictLoaders.keys, {
      for (final lang in ReadingLang.values)
        if (lang.needsDictionary) lang,
    });
  });

  for (final lang in [ReadingLang.ja, zh]) {
    group(lang.name, () => _lifecycle(lang));
  }
}

void _lifecycle(ReadingLang lang) {
  final id = '${lang.name}-dict';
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
      for (final each in [ReadingLang.ja, zh])
        each: (path) async {
          if (each != lang) return;
          calls.add('load');
          await loadGate?.future;
          if (loadFails) throw StateError('corrupt');
        },
    },
    unload: (each) async {
      if (each != lang) return;
      calls.add('unload');
      await unloadGate?.future;
    },
  )..onLoadFailed = failed.add;

  Directory dir() => Directory('${storage.root.path}/$id/aaaaaaaa');

  void install() {
    dir().createSync(recursive: true);
    File('${storage.root.path}/${lang.name}.json')
        .writeAsStringSync('{"id":"$id","version":"aaaaaaaa","size":1}');
  }

  Future<void> read() => engine.read(lang, () async => calls.add('read'));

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
    expect(engine.versionOf(lang), isNull);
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
    expect(engine.versionOf(lang), 'aaaaaaaa');
  });

  test('a leftover loading marker is never loaded again', () async {
    install();
    storage.marker(dir()).createSync();
    await read();
    await read();
    expect(calls, ['read', 'read']);
    expect(failed, [lang]);
    expect(engine.versionOf(lang), isNull);
  });

  test('a load failure is reported once and retried after a release', () async {
    install();
    loadFails = true;
    await read();
    await read();
    expect(calls, ['load', 'unload', 'read', 'read']);
    expect(failed, [lang]);
    loadFails = false;
    await engine.release(lang);
    engine.resume(lang);
    calls.clear();
    await read();
    expect(calls, ['load', 'read']);
  });

  test(
    'removal waits for the running read and the unload before deleting',
    () async {
      install();
      final reading = Completer<void>();
      final first = engine.read(lang, () => reading.future);
      await pumpEventQueue();
      unloadGate = Completer<void>();
      final removed = storage.remove(lang);
      final late = read();
      await pumpEventQueue();
      expect(calls, ['load']);
      expect(dir().existsSync(), isTrue);
      reading.complete();
      await pumpEventQueue();
      expect(calls, ['load', 'unload']);
      expect(dir().existsSync(), isTrue, reason: 'deleted while mapped');
      expect(engine.versionOf(lang), isNull);
      unloadGate!.complete();
      await Future.wait([first, removed, late]);
      expect(dir().existsSync(), isFalse);
      expect(calls, ['load', 'unload', 'read']);
    },
  );

  test('a failed removal lets reads continue', () async {
    install();
    unloadGate = Completer<void>();
    final removed = expectLater(storage.remove(lang), throwsStateError);
    await pumpEventQueue();
    unloadGate!.completeError(StateError('busy'));
    await removed;
    unloadGate = null;
    calls.clear();
    await read();
    expect(calls, ['load', 'read']);
  });

  testWidgets('unloads after 60 idle seconds, not while reading', (
    tester,
  ) async {
    install();
    // Built here: its chain and timers then run on the fake clock.
    engine = build();
    final reading = Completer<void>();
    unawaited(read());
    await tester.pump(const Duration(seconds: 59));
    unawaited(engine.read(lang, () => reading.future));
    await tester.pump(const Duration(minutes: 5));
    expect(calls, ['load', 'read']);
    reading.complete();
    await tester.pump(const Duration(seconds: 59));
    expect(calls, ['load', 'read']);
    await tester.pump(const Duration(seconds: 1));
    expect(calls, ['load', 'read', 'unload']);
    unawaited(read());
    await tester.pump();
    expect(calls, ['load', 'read', 'unload', 'load', 'read']);
    engine.dispose();
  });

  test('memory pressure unloads only what no read uses', () async {
    install();
    final reading = Completer<void>();
    final running = engine.read(lang, () => reading.future);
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
    await romanizer.read(['星'], lang);
    expect(calls, ['ko', 'load', lang.name]);
  });

  test('a read given up while it waits loads nothing', () async {
    install();
    await engine.release(lang);
    calls.clear();
    final cancel = CancelToken();
    final waiting = engine.read(
      lang,
      () async => calls.add('read'),
      cancel: cancel,
    );
    cancel.cancel();
    engine.resume(lang);
    await waiting;
    expect(calls, ['read']);
  });

  test('a read that ends after dispose starts no idle timer', () async {
    engine = DictEngine(
      storage: () => storage,
      loaders: {lang: (_) async {}},
      unload: (_) async => calls.add('unload'),
      idle: Duration.zero,
    );
    install();
    final gate = Completer<void>();
    final running = engine.read(lang, () => gate.future);
    engine.dispose();
    gate.complete();
    await running;
    // reuse-ok: test-real-sleep: negative-wait: an idle timer of zero would have fired by then
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(calls, isEmpty);
  });

  test('reads continue after a sweep and after a replacement', () async {
    install();
    Directory('${storage.root.path}/$id/bbbbbbbb').createSync();
    await storage.sweep();
    await read();
    final staged = Directory('${dir().path}.new')..createSync();
    await storage.publish(
      (
        id: id,
        language: lang,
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
