import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_status.dart';
import 'package:hilody/src/lyrics/state/translation/translation_providers.dart';
import 'package:hilody/src/lyrics/state/translation/translation_view.dart';
import 'package:hilody/src/media/domain/track_id.dart';

import '../support/translation_harness.dart';
import '../support/translation_test_support.dart';

/// The lyrics shown change when a synced result swaps in for a plain one:
/// the translation follows the words, not the lyrics object.
void main() {
  late TranslationHarness t;
  late String svc;
  late TrackId id;

  setUp(() async {
    t = TranslationHarness();
    svc = await t.install();
    id = await t.song('a.flac');
    await t.turnOn();
    t.chooseService(svc);
  });
  tearDown(() => t.dispose());

  ProviderSubscription<TranslationView> watch() =>
      t.c.listen(trackTranslationProvider(id), (_, _) {});

  test(
    'the same words as synced lyrics keep the translation, nothing is sent',
    () async {
      t.h.runner.on(svc, 'translate.lines', (r, _) => translated(r));
      t.show(id, ['hello', 'world']);
      final sub = watch();
      await t.h.until(() => t.armed.isNotEmpty);
      t.armed.single.fire();
      await t.h.until(() => sub.read().status is StatusReady);
      final sent = t.h.runner.calls.length;
      final timers = t.timers.length;

      t.show(id, ['hello', 'world'], synced: true);
      await t.settle();

      expect(sub.read().status, isA<StatusReady>());
      expect(t.h.runner.calls, hasLength(sent));
      expect(
        t.timers.length,
        timers,
        reason: 'no new debounce for the same words',
      );
    },
  );

  test(
    'the same words keep the running job: it is not cancelled or resent',
    () async {
      final hand = HandRuns();
      t.h.runner.on(svc, 'translate.lines', hand.call);
      t.show(id, ['hello', 'world']);
      final sub = watch();
      await t.h.until(() => t.armed.isNotEmpty);
      t.armed.single.fire();
      await t.h.until(() => hand.running.length == 1);

      t.show(id, ['hello', 'world'], synced: true);
      await t.settle();
      expect(t.h.runner.calls, hasLength(1));
      hand.answer(translated);
      await t.h.until(() => sub.read().status is StatusReady);
      expect(t.h.runner.calls, hasLength(1));
    },
  );

  test('other words drop the old job and translate the new text', () async {
    final hand = HandRuns();
    t.h.runner.on(svc, 'translate.lines', hand.call);
    t.show(id, ['hello', 'world']);
    final sub = watch();
    await t.h.until(() => t.armed.isNotEmpty);
    t.armed.single.fire();
    await t.h.until(() => hand.running.length == 1);
    final first = t.timers.length;

    t.show(id, ['good', 'night'], synced: true);
    await t.h.until(() => t.timers.length > first);
    t.armed.single.fire();
    await t.settle();
    // The part of the old text in flight still finishes; nothing more of it
    // is sent, and the new text follows.
    hand.answer(translated);
    await t.h.until(() => t.h.runner.calls.length == 2);
    expect(sentLines(t.h.runner.calls.last), ['good', 'night']);
    hand.answer(translated);
    await t.h.until(() => sub.read().status is StatusReady);
    expect(
      t.h.runner.calls.where((c) => sentLines(c).contains('hello')),
      hasLength(1),
    );
  });
}
