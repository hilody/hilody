import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../support/async_settle.dart';
import 'support/prepare_support.dart';
import 'support/proxy_world.dart';

/// Regression guards, not a fix: a failed open is recorded and its
/// playthrough discarded, so a later open asks again. The coordinator half
/// is `test/playback/data/remote_open_coordinator_test.dart` ("a refusal
/// older than the window asks the port again").
void main() {
  late ProxyWorld w;

  setUp(() async => w = await ProxyWorld.start());
  tearDown(() => w.close());

  test('a failed open is recorded; a later open runs again', () async {
    w.runner.answerInOrder(w.installId, 'stream', [
      const RunUnavailable(RunUnavailableReason.notInstalled),
      RunOk('{"url":"$streamUrl","mimeType":"audio/mpeg"}'),
    ]);
    final u = w.url();
    expect(await w.open(u), isNull);
    expect(w.failureOf(u), isNotNull);
    expect(w.playthroughs.lookup(w.key(u)), isNull);
    w.manual.advance(const Duration(seconds: 11));
    expect((await w.open(u))?.format, 'mp3');
    expect(w.runner.calls, hasLength(2));
    expect(w.failureOf(u), isNull);
  });

  test('a failed prepare records nothing', () async {
    w.runner.answer(
      w.installId,
      'stream',
      const RunUnavailable(RunUnavailableReason.notInstalled),
    );
    final u = w.url();
    await w.prepare(u);
    await until(() => w.playthroughs.lookup(w.key(u)) == null);
    expect(w.failureOf(u), isNull);
    expect(w.memory.heldCount, 0);
  });
}
