import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/async/download_progress.dart';
import 'package:hilody/src/plugins/data/install/update_downloads.dart';
import 'package:hilody/src/plugins/domain/install/prepare_result.dart';

void main() {
  late UpdateDownloads downloads;
  setUp(() => downloads = UpdateDownloads());
  tearDown(() => downloads.dispose());

  Future<String> run(
    String id,
    StreamController<PrepareProgress> progress,
    Completer<String> result,
    Completer<void> written, [
    List<CancelToken>? tokens,
  ]) => downloads.track<String>(id, (cancel) async {
    tokens?.add(cancel);
    final value = await downloads.follow(id, progress.stream, result.future);
    await written.future;
    return value;
  }, cancelled: 'cancelled');

  test('waits, downloads, installs, then is gone', () async {
    final seen = <DownloadProgress?>[];
    final sub = downloads.watch().listen((m) => seen.add(m['a']));
    final progress = StreamController<PrepareProgress>(sync: true);
    final result = Completer<String>();
    final written = Completer<void>();
    final done = run('a', progress, result, written);
    progress.add(
      const PrepareProgress(PrepareStage.downloading, done: 1, total: 4),
    );
    progress.add(const PrepareProgress(PrepareStage.reading));
    result.complete('ok');
    written.complete();

    expect(await done, 'ok');
    await pumpEventQueue();
    expect(seen, [
      null,
      const DownloadProgress.waiting(),
      const DownloadProgress.downloading(1, 4),
      const DownloadProgress.installing(),
      null,
    ]);
    await sub.cancel();
  });

  test('a cancel while installing does nothing', () async {
    final progress = StreamController<PrepareProgress>(sync: true);
    final result = Completer<String>();
    final written = Completer<void>();
    final tokens = <CancelToken>[];
    final done = run('a', progress, result, written, tokens);
    result.complete('ok');
    await pumpEventQueue();
    downloads.cancel('a');
    downloads.cancel('unknown');

    expect(tokens.single.isCancelled, isFalse);
    expect(downloads.running['a'], const DownloadProgress.installing());
    written.complete();
    expect(await done, 'ok');
  });

  test('a body that throws still leaves', () async {
    await expectLater(
      downloads.track<int>(
        'a',
        (_) async => throw StateError('x'),
        cancelled: 0,
      ),
      throwsStateError,
    );
    expect(downloads.running, isEmpty);
  });

  test('two ids are independent, late events are dropped', () async {
    final progress = StreamController<PrepareProgress>(sync: true);
    final other = StreamController<PrepareProgress>(sync: true);
    final written = Completer<void>()..complete();
    final late = Completer<String>();
    final a = run('a', progress, late, written);
    final result = Completer<String>();
    final b = run('b', other, result, written);
    downloads.cancel('a');

    expect(await a, 'cancelled');
    progress.add(const PrepareProgress(PrepareStage.reading));
    expect(downloads.running.keys, ['b']);
    expect(downloads.running['b'], const DownloadProgress.waiting());
    result.complete('ok');
    expect(await b, 'ok');
    late.completeError(StateError('late'));
    await pumpEventQueue();
    expect(downloads.running, isEmpty);
  });
}
